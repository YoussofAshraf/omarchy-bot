#!/usr/bin/env python3
"""
Race-safe, descriptor-pinned (O_NOFOLLOW + dir_fd), identity-verified filesystem
helper for Omarchy Bot.

Eliminates TOCTOU symlink-swap and entry-replacement hazards between scan time
and cleanup time:
  1. At scan time (`stamp-scan` / `capture_identity`), walks from HOME using
     O_RDONLY | O_DIRECTORY | O_NOFOLLOW on every path component and records
     the entry's (relPath, dev, ino, entryType, mtimeNs, size, parentDev, parentIno)
     as exact strings (avoiding IEEE-754 precision loss through QML JSON).
  2. At cleanup time (`remove` / `remove-permanent` / `remove-app-dir`),
     re-walks strictly from HOME with O_NOFOLLOW on every intermediate component,
     verifies the pinned parent directory's (dev, ino), verifies the leaf entry's
     (dev, ino, entryType) — plus (mtimeNs, size) for regular files — and performs
     deletion ONLY through open directory file descriptors (`unlinkat`, `rmdir`,
     `renameat` into FreeDesktop Trash). Never deletes by raw pathname.
"""

import datetime
import errno
import json
import os
import stat
import subprocess
import sys
import urllib.parse

HOME_REAL = os.path.realpath(os.path.expanduser("~"))

# Filesystem categories in scan.sh whose items carry filesystem paths under $HOME
FS_CATEGORIES = {
    "large-files",
    "projects",
    "build-artifacts",
    "downloads-trash",
    "dev-caches",
    "doc-duplicates",
}

NON_FS_KINDS = {"pacman-cache", "ollama-model"}


def _entry_type(mode: int) -> str:
    if stat.S_ISLNK(mode):
        return "symlink"
    if stat.S_ISDIR(mode):
        return "dir"
    if stat.S_ISREG(mode):
        return "file"
    return "other"


def _rel_parts_under_home(raw_path: str):
    """
    Validate raw_path is syntactically beneath HOME_REAL (or $HOME) without
    following symlinks, and return its normalized relative path components.
    """
    if not raw_path or "\x00" in raw_path:
        raise ValueError("Empty or invalid path")

    # Expand leading ~ if present
    expanded = os.path.expanduser(raw_path)
    if not os.path.isabs(expanded):
        raise ValueError("Path must be absolute")

    # Normalize lexical slashes / '.' without resolving symlinks
    norm = os.path.normpath(expanded)
    home_variants = [HOME_REAL]
    raw_home = os.path.normpath(os.path.expanduser("~"))
    if raw_home not in home_variants:
        home_variants.append(raw_home)

    rel = None
    for h in home_variants:
        if norm == h:
            raise ValueError("Refused: cannot target home directory itself")
        prefix = h.rstrip(os.sep) + os.sep
        if norm.startswith(prefix):
            rel = norm[len(prefix):]
            break

    if not rel:
        raise ValueError("Refused: path is outside home directory")

    parts = [p for p in rel.split(os.sep) if p and p != "."]
    if not parts or any(p == ".." for p in parts):
        raise ValueError("Refused: invalid relative path components")

    return parts


def _open_parent_nofollow(parts):
    """
    Walk from HOME_REAL down to the parent of `parts[-1]` using O_NOFOLLOW | O_DIRECTORY
    at EVERY component. Returns (parent_fd, leaf_name, parent_stat).
    Raises OSError (e.g. ELOOP, ENOENT, ENOTDIR) if any component is a symlink or missing.
    """
    cur_fd = os.open(HOME_REAL, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
    try:
        for comp in parts[:-1]:
            nxt_fd = os.open(comp, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW, dir_fd=cur_fd)
            os.close(cur_fd)
            cur_fd = nxt_fd
        pstat = os.fstat(cur_fd)
        return cur_fd, parts[-1], pstat
    except Exception:
        os.close(cur_fd)
        raise


def capture_identity(raw_path: str):
    """
    Capture the exact scan-time identity of `raw_path` using O_NOFOLLOW traversal
    from HOME_REAL. Returns a JSON-serializable dict (all large ints as strings)
    or None if the path cannot be safely resolved under HOME without symlinks.
    """
    try:
        parts = _rel_parts_under_home(raw_path)
        parent_fd, leaf, pstat = _open_parent_nofollow(parts)
        try:
            st = os.lstat(leaf, dir_fd=parent_fd)
            etype = _entry_type(st.st_mode)
            if etype == "other":
                return None
            return {
                "relPath": "/".join(parts),
                "dev": str(st.st_dev),
                "ino": str(st.st_ino),
                "entryType": etype,
                "mtimeNs": str(st.st_mtime_ns),
                "size": str(st.st_size),
                "parentDev": str(pstat.st_dev),
                "parentIno": str(pstat.st_ino),
            }
        finally:
            os.close(parent_fd)
    except Exception:
        return None


def _verify_identity(parent_fd: int, leaf: str, pstat: os.stat_result, ident: dict):
    """
    Verify both the pinned parent directory and the leaf entry match the
    exact scan-time identity. Raises ValueError if anything changed or was swapped.
    """
    if not isinstance(ident, dict):
        raise ValueError("Refused: missing scan identity fingerprint — rescan first")

    exp_pdev = str(ident.get("parentDev") or "")
    exp_pino = str(ident.get("parentIno") or "")
    exp_dev = str(ident.get("dev") or "")
    exp_ino = str(ident.get("ino") or "")
    exp_type = str(ident.get("entryType") or "")
    exp_mtime = str(ident.get("mtimeNs") or "")
    exp_size = str(ident.get("size") or "")

    if not (exp_dev and exp_ino and exp_type and exp_pdev and exp_pino):
        raise ValueError("Refused: incomplete scan identity fingerprint — rescan first")

    if str(pstat.st_dev) != exp_pdev or str(pstat.st_ino) != exp_pino:
        raise ValueError("Refused: parent directory changed since scan — rescan to confirm")

    st = os.lstat(leaf, dir_fd=parent_fd)
    cur_type = _entry_type(st.st_mode)

    if cur_type != exp_type:
        raise ValueError(f"Refused: entry type changed ({exp_type} -> {cur_type}) since scan")
    if str(st.st_dev) != exp_dev or str(st.st_ino) != exp_ino:
        raise ValueError("Refused: entry was replaced since scan (inode mismatch) — rescan to confirm")
    if exp_type == "file":
        if exp_mtime and str(st.st_mtime_ns) != exp_mtime:
            raise ValueError("Refused: file was modified since scan — rescan to confirm")
        if exp_size and str(st.st_size) != exp_size:
            raise ValueError("Refused: file size changed since scan — rescan to confirm")

    return st


def _rmtree_fd(dir_fd: int, root_dev: int):
    """
    Recursively remove all contents inside an already-opened directory fd.
    Never follows symlinks (O_NOFOLLOW) and never crosses filesystem boundaries
    (st_dev != root_dev).
    """
    for name in os.listdir(dir_fd):
        cst = os.lstat(name, dir_fd=dir_fd)
        if stat.S_ISDIR(cst.st_mode) and not stat.S_ISLNK(cst.st_mode):
            if cst.st_dev != root_dev:
                raise ValueError(f"Refused: encountered mount point '{name}' inside directory")
            child_fd = os.open(name, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW, dir_fd=dir_fd)
            try:
                f_st = os.fstat(child_fd)
                if f_st.st_dev != cst.st_dev or f_st.st_ino != cst.st_ino:
                    raise ValueError(f"Refused: subdirectory '{name}' changed during removal")
                _rmtree_fd(child_fd, root_dev)
            finally:
                os.close(child_fd)
            os.rmdir(name, dir_fd=dir_fd)
        else:
            os.unlink(name, dir_fd=dir_fd)


def _unlink_verified(parent_fd: int, leaf: str, st: os.stat_result):
    """Permanently delete a verified leaf (file, symlink, or dir) via parent_fd only."""
    if stat.S_ISDIR(st.st_mode) and not stat.S_ISLNK(st.st_mode):
        target_fd = os.open(leaf, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW, dir_fd=parent_fd)
        try:
            fst = os.fstat(target_fd)
            if fst.st_dev != st.st_dev or fst.st_ino != st.st_ino:
                raise ValueError("Refused: directory was replaced right before removal")
            _rmtree_fd(target_fd, fst.st_dev)
        finally:
            os.close(target_fd)
        # Re-check leaf identity before rmdir
        st2 = os.lstat(leaf, dir_fd=parent_fd)
        if st2.st_dev != st.st_dev or st2.st_ino != st.st_ino:
            raise ValueError("Refused: directory changed before final rmdir")
        os.rmdir(leaf, dir_fd=parent_fd)
    else:
        os.unlink(leaf, dir_fd=parent_fd)


def _ensure_home_subdir_nofollow(rel_parts):
    """Open or create a subdirectory chain under HOME_REAL strictly with O_NOFOLLOW."""
    cur_fd = os.open(HOME_REAL, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
    try:
        for comp in rel_parts:
            try:
                nxt_fd = os.open(comp, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW, dir_fd=cur_fd)
            except FileNotFoundError:
                os.mkdir(comp, 0o700, dir_fd=cur_fd)
                nxt_fd = os.open(comp, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW, dir_fd=cur_fd)
            os.close(cur_fd)
            cur_fd = nxt_fd
        return cur_fd
    except Exception:
        os.close(cur_fd)
        raise


def _trash_verified(parent_fd: int, leaf: str, st: os.stat_result, rel_parts):
    """
    Move a verified entry to the FreeDesktop Trash (~/.local/share/Trash) using
    atomic renameat(parent_fd, leaf, trash_files_fd, unique_name) when on the
    same filesystem. Falls back to `gio trash` only on EXDEV after re-verifying.
    """
    trash_files_fd = _ensure_home_subdir_nofollow([".local", "share", "Trash", "files"])
    trash_info_fd = _ensure_home_subdir_nofollow([".local", "share", "Trash", "info"])
    try:
        tf_stat = os.fstat(trash_files_fd)
        orig_full = os.path.join(HOME_REAL, *rel_parts)

        if tf_stat.st_dev != st.st_dev:
            # Cross-filesystem (e.g., separate mount under $HOME): re-verify then delegate to gio trash
            st2 = os.lstat(leaf, dir_fd=parent_fd)
            if st2.st_dev != st.st_dev or st2.st_ino != st.st_ino:
                raise ValueError("Refused: entry changed before move to Trash")
            res = subprocess.run(["gio", "trash", "--", orig_full], capture_output=True, text=True)
            if res.returncode != 0:
                raise RuntimeError((res.stderr or res.stdout or "gio trash failed").strip())
            return

        # Reserve unique .trashinfo atomically with O_CREAT | O_EXCL | O_NOFOLLOW
        base = leaf
        stem, ext = os.path.splitext(base)
        info_fd = None
        chosen = None
        for idx in range(0, 10000):
            cand = base if idx == 0 else f"{stem}.{idx}{ext}"
            info_name = f"{cand}.trashinfo"
            try:
                info_fd = os.open(
                    info_name,
                    os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW,
                    0o600,
                    dir_fd=trash_info_fd,
                )
                chosen = cand
                break
            except FileExistsError:
                continue
        if info_fd is None or chosen is None:
            raise RuntimeError("Could not allocate Trash slot")

        try:
            del_date = datetime.datetime.now().strftime("%Y-%m-%dT%H:%M:%S")
            enc_path = urllib.parse.quote(orig_full, safe="/")
            content = f"[Trash Info]\nPath={enc_path}\nDeletionDate={del_date}\n".encode("utf-8")
            os.write(info_fd, content)
            os.close(info_fd)
            info_fd = None

            # Atomic kernel renameat between pinned directory FDs!
            os.rename(leaf, chosen, src_dir_fd=parent_fd, dst_dir_fd=trash_files_fd)
        except Exception:
            if info_fd is not None:
                try:
                    os.close(info_fd)
                except Exception:
                    pass
            try:
                os.unlink(f"{chosen}.trashinfo", dir_fd=trash_info_fd)
            except Exception:
                pass
            raise
    finally:
        os.close(trash_files_fd)
        os.close(trash_info_fd)


def _remove_trashinfo_for_leaf(leaf: str):
    """Safely remove ~/.local/share/Trash/info/<leaf>.trashinfo using O_NOFOLLOW."""
    if not leaf or "/" in leaf or leaf in (".", ".."):
        return
    try:
        info_fd = _open_parent_nofollow([".local", "share", "Trash", "info", f"{leaf}.trashinfo"])
    except Exception:
        return
    pfd, fname, _ = info_fd
    try:
        st = os.lstat(fname, dir_fd=pfd)
        if stat.S_ISREG(st.st_mode) and not stat.S_ISLNK(st.st_mode):
            os.unlink(fname, dir_fd=pfd)
    except Exception:
        pass
    finally:
        os.close(pfd)


def safe_delete_item(item: dict, mode: str, kind: str = ""):
    """
    Validate scan-time identity and remove (`remove` -> Trash, `remove-permanent` -> unlink/rmdir).
    Returns (ok: bool, message: str).
    """
    raw_path = str(item.get("path") or "")
    ident = item.get("fsIdentity")

    try:
        parts = _rel_parts_under_home(raw_path)
    except ValueError as e:
        return False, str(e)

    if not isinstance(ident, dict):
        return False, "Refused: missing scan identity fingerprint — rescan to verify entry"

    exp_rel = str(ident.get("relPath") or "")
    if exp_rel != "/".join(parts):
        return False, "Refused: item path does not match scanned relative path"

    try:
        parent_fd, leaf, pstat = _open_parent_nofollow(parts)
    except FileNotFoundError:
        # Already gone
        return True, "Already removed"
    except OSError as e:
        if e.errno == errno.ELOOP:
            return False, "Refused: symlink detected in target path"
        return False, f"Refused: cannot open parent safely ({e.strerror or e})"

    try:
        try:
            st = _verify_identity(parent_fd, leaf, pstat, ident)
        except FileNotFoundError:
            return True, "Already removed"
        except ValueError as e:
            return False, str(e)

        if mode == "remove" and kind != "trash-item":
            _trash_verified(parent_fd, leaf, st, parts)
        else:
            _unlink_verified(parent_fd, leaf, st)
            if kind == "trash-item":
                _remove_trashinfo_for_leaf(leaf)
        return True, "Removed safely"
    except OSError as e:
        if e.errno == errno.ELOOP:
            return False, "Refused: symlink swap detected during cleanup"
        return False, f"Cleanup failed: {e.strerror or e}"
    except Exception as e:
        return False, str(e)
    finally:
        os.close(parent_fd)


def safe_remove_app_subdir(top_dir: str, pkg_name: str):
    """
    Safely remove ~/.config/<pkg_name> or ~/.cache/<pkg_name> strictly via O_NOFOLLOW
    dir_fd traversal (no symlinks followed, no raw pathname rm -rf).
    """
    if top_dir not in (".config", ".cache"):
        return False, "Invalid app config root"
    if not pkg_name or "/" in pkg_name or pkg_name in (".", ".."):
        return False, "Invalid package directory name"
    try:
        parent_fd, leaf, _ = _open_parent_nofollow([top_dir, pkg_name])
    except FileNotFoundError:
        return True, "Not present"
    except OSError:
        return False, "Skipped symlinked app directory"

    try:
        st = os.lstat(leaf, dir_fd=parent_fd)
        if not stat.S_ISDIR(st.st_mode) or stat.S_ISLNK(st.st_mode):
            return False, "Skipped non-directory or symlink"
        _unlink_verified(parent_fd, leaf, st)
        return True, "Removed"
    except Exception as e:
        return False, str(e)
    finally:
        os.close(parent_fd)


def stamp_scan_payload(raw_json: str) -> str:
    """
    Read scan.sh's JSON payload and attach `fsIdentity` to every filesystem item
    located beneath HOME_REAL (skipping non-FS categories like docker/apps/plugins).
    """
    data = json.loads(raw_json)
    cat = str(data.get("category") or "")
    items = data.get("items")
    if not isinstance(items, list):
        return raw_json

    is_fs_cat = (cat in FS_CATEGORIES) or cat.startswith("custom:")
    if not is_fs_cat:
        return raw_json

    for it in items:
        if not isinstance(it, dict):
            continue
        kind = str(it.get("kind") or "")
        if kind in NON_FS_KINDS:
            continue
        p = str(it.get("path") or "")
        if p and not it.get("fsIdentity"):
            ident = capture_identity(p)
            if ident is not None:
                it["fsIdentity"] = ident

    return json.dumps(data)


def main():
    if len(sys.argv) < 2:
        print(json.dumps({"ok": False, "error": "Missing command"}))
        sys.exit(1)

    cmd = sys.argv[1]
    if cmd == "stamp-scan":
        raw = sys.stdin.read()
        try:
            sys.stdout.write(stamp_scan_payload(raw))
        except Exception:
            sys.stdout.write(raw)
        return

    if cmd in ("remove", "remove-permanent"):
        item_json = sys.argv[2] if len(sys.argv) > 2 else "{}"
        kind = sys.argv[3] if len(sys.argv) > 3 else ""
        try:
            item = json.loads(item_json)
        except Exception:
            print(json.dumps({"ok": False, "error": "Malformed item payload"}))
            sys.exit(1)
        ok, msg = safe_delete_item(item, cmd, kind)
        print(json.dumps({"ok": ok, "error": "" if ok else msg, "summary": msg}))
        sys.exit(0 if ok else 1)

    if cmd == "remove-app-dir":
        top_dir = sys.argv[2] if len(sys.argv) > 2 else ""
        pkg = sys.argv[3] if len(sys.argv) > 3 else ""
        ok, msg = safe_remove_app_subdir(top_dir, pkg)
        print(json.dumps({"ok": ok, "error": "" if ok else msg}))
        sys.exit(0 if ok else 1)

    print(json.dumps({"ok": False, "error": f"Unknown command: {cmd}"}))
    sys.exit(1)


if __name__ == "__main__":
    main()
