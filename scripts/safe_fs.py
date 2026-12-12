#!/usr/bin/env python3
"""
Race-safe, descriptor-pinned (O_NOFOLLOW + dir_fd), identity-verified filesystem
helper for Omarchy Bot.

Eliminates TOCTOU symlink-swap, entry-replacement, and Trash-clobber hazards:
  1. At scan time (`stamp-scan` / `capture_identity`), walks from HOME using
     O_RDONLY | O_DIRECTORY | O_NOFOLLOW on every path component and records
     the entry's (relPath, dev, ino, entryType, mtimeNs, size, parentDev, parentIno)
     as exact strings (avoiding IEEE-754 precision loss through QML JSON).
  2. At cleanup time (`remove` / `remove-permanent` / `remove-app-dir`),
     re-walks strictly from HOME with O_NOFOLLOW on every intermediate component,
     verifies the pinned parent directory's (dev, ino), verifies the leaf entry's
     (dev, ino, entryType) — plus (mtimeNs, size) for regular files — and performs
     deletion ONLY through open directory file descriptors:
       - Permanent removal: `unlinkat` / `rmdir` via open dir FDs (mount-bounded).
       - Move to Trash: `renameat2(..., RENAME_NOREPLACE)` via open dir FDs,
         picking a fresh slot on `EEXIST` so orphaned Trash payloads are never
         overwritten, and failing closed when cross-filesystem (`st_dev` mismatch
         or `EXDEV`) or when `RENAME_NOREPLACE` is unavailable.
"""

import ctypes
import datetime
import errno
import json
import os
import re
import shlex
import signal
import stat
import subprocess
import sys
import urllib.parse

HOME_REAL = os.path.realpath(os.path.expanduser("~"))
RENAME_NOREPLACE = 1
PKG_NAME_RE = re.compile(r"^[A-Za-z0-9@._+-]{1,128}$")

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

_LIBC = None


def _get_libc():
    global _LIBC
    if _LIBC is None:
        libc = ctypes.CDLL(None, use_errno=True)
        if not hasattr(libc, "renameat2"):
            raise OSError(errno.ENOSYS, "renameat2 is unavailable on this platform")
        fn = libc.renameat2
        fn.argtypes = [
            ctypes.c_int,
            ctypes.c_char_p,
            ctypes.c_int,
            ctypes.c_char_p,
            ctypes.c_uint,
        ]
        fn.restype = ctypes.c_int
        _LIBC = libc
    return _LIBC


def _renameat2_noreplace(src_dir_fd: int, src_name: str, dst_dir_fd: int, dst_name: str):
    """
    Execute Linux renameat2(src_dir_fd, src_name, dst_dir_fd, dst_name, RENAME_NOREPLACE).
    Atomically fails with EEXIST if dst_name already exists (file, symlink, or dir)
    and never replaces an existing destination entry.
    """
    libc = _get_libc()
    src_b = os.fsencode(src_name)
    dst_b = os.fsencode(dst_name)
    ctypes.set_errno(0)
    rc = libc.renameat2(src_dir_fd, src_b, dst_dir_fd, dst_b, RENAME_NOREPLACE)
    if rc != 0:
        err = ctypes.get_errno()
        raise OSError(err, os.strerror(err))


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

    expanded = os.path.expanduser(raw_path)
    if not os.path.isabs(expanded):
        raise ValueError("Path must be absolute")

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
    atomic, non-replacing renameat2(parent_fd, leaf, trash_files_fd, cand, RENAME_NOREPLACE).

    - Fails closed if source and Trash are on different filesystems (no raw-pathname
      `gio trash` fallback that could lose descriptor verification).
    - Never overwrites an existing Trash payload even if its `.trashinfo` is missing:
      on EEXIST from RENAME_NOREPLACE, cleans up the provisional `.trashinfo` and
      retries with a fresh candidate name.
    """
    trash_files_fd = _ensure_home_subdir_nofollow([".local", "share", "Trash", "files"])
    trash_info_fd = _ensure_home_subdir_nofollow([".local", "share", "Trash", "info"])
    try:
        tf_stat = os.fstat(trash_files_fd)
        if tf_stat.st_dev != st.st_dev:
            raise ValueError(
                "Refused: target is on a different filesystem than ~/.local/share/Trash — "
                "verified Trash move is unavailable (use Remove permanently after confirming)"
            )

        orig_full = os.path.join(HOME_REAL, *rel_parts)
        enc_path = urllib.parse.quote(orig_full, safe="/")
        stem, ext = os.path.splitext(leaf)

        for idx in range(0, 10000):
            cand = leaf if idx == 0 else f"{stem}.{idx}{ext}"
            info_name = f"{cand}.trashinfo"
            try:
                info_fd = os.open(
                    info_name,
                    os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW,
                    0o600,
                    dir_fd=trash_info_fd,
                )
            except FileExistsError:
                continue

            try:
                del_date = datetime.datetime.now().strftime("%Y-%m-%dT%H:%M:%S")
                content = f"[Trash Info]\nPath={enc_path}\nDeletionDate={del_date}\n".encode("utf-8")
                os.write(info_fd, content)
            except Exception:
                os.close(info_fd)
                try:
                    os.unlink(info_name, dir_fd=trash_info_fd)
                except Exception:
                    pass
                raise
            os.close(info_fd)

            try:
                # Kernel-atomic no-replace move between pinned directory FDs!
                _renameat2_noreplace(parent_fd, leaf, trash_files_fd, cand)
                return cand
            except OSError as e:
                # Remove provisional .trashinfo before retrying or failing closed
                try:
                    os.unlink(info_name, dir_fd=trash_info_fd)
                except Exception:
                    pass
                if e.errno == errno.EEXIST:
                    # Orphaned payload already occupies Trash/files/<cand>; pick a fresh name!
                    continue
                if e.errno == errno.EXDEV:
                    raise ValueError(
                        "Refused: cross-filesystem Trash move is unavailable while preserving "
                        "descriptor verification (use Remove permanently after confirming)"
                    )
                if e.errno in (errno.ENOSYS, errno.EINVAL, errno.EOPNOTSUPP):
                    raise ValueError(
                        "Refused: filesystem does not support atomic no-replace Trash move "
                        "(RENAME_NOREPLACE unavailable)"
                    )
                raise

        raise RuntimeError("Could not allocate an unused Trash slot after 10000 attempts")
    finally:
        os.close(trash_files_fd)
        os.close(trash_info_fd)


def _remove_trashinfo_for_leaf(leaf: str):
    """Safely remove ~/.local/share/Trash/info/<leaf>.trashinfo using O_NOFOLLOW."""
    if not leaf or "/" in leaf or leaf in (".", ".."):
        return
    try:
        pfd, fname, _ = _open_parent_nofollow([".local", "share", "Trash", "info", f"{leaf}.trashinfo"])
    except Exception:
        return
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


def validate_pkg_list(pkgs):
    """Validate and return a canonical sorted deduplicated list of pacman package names."""
    if not isinstance(pkgs, list) or not pkgs:
        raise ValueError("Refused: missing reviewed package list — rescan first")
    clean = []
    seen = set()
    for raw in pkgs:
        name = str(raw or "").strip()
        if not PKG_NAME_RE.match(name):
            raise ValueError(f"Refused: invalid package name in removal plan: {name!r}")
        if name not in seen:
            seen.add(name)
            clean.append(name)
    clean.sort()
    return clean


def format_orphan_removal_preview(item: dict) -> str:
    """Return the concrete privileged command listing every reviewed orphan package."""
    pkgs = item.get("orphanPkgs")
    if isinstance(pkgs, list) and pkgs:
        try:
            clean = validate_pkg_list(pkgs)
            return "pkexec pacman -Rns --noconfirm -- " + " ".join(shlex.quote(p) for p in clean)
        except ValueError:
            pass
    return "# Rescan required to generate concrete orphan package removal plan"


def remove_verified_orphans(item: dict, query_fn=None, exec_fn=None):
    """
    Bind privileged orphan cleanup strictly to the exact package list reviewed by the user:
      1. Validate the concrete `orphanPkgs` captured at scan time.
      2. Re-query current orphans via `pacman -Qdtq`.
      3. Fail closed if the current orphan set differs in any way from the reviewed set.
      4. Invoke `pkexec pacman -Rns --noconfirm -- <exact reviewed pkgs>`.
    """
    reviewed = validate_pkg_list(item.get("orphanPkgs"))
    if query_fn is None:
        def query_fn():
            out = subprocess.check_output(["pacman", "-Qdtq"], text=True, stderr=subprocess.DEVNULL)
            return [ln.strip() for ln in out.splitlines() if ln.strip()]
    if exec_fn is None:
        def exec_fn(argv):
            return subprocess.check_output(argv, stderr=subprocess.STDOUT, text=True)

    current_raw = query_fn()
    current = sorted({p.strip() for p in current_raw if p and p.strip()})
    if current != reviewed:
        added = sorted(set(current) - set(reviewed))
        removed = sorted(set(reviewed) - set(current))
        parts = []
        if added:
            parts.append(f"+{len(added)} new")
        if removed:
            parts.append(f"-{len(removed)} resolved")
        diff_note = f" ({', '.join(parts)})" if parts else ""
        raise ValueError(
            f"Refused: orphan package list changed since scan{diff_note} — "
            "rescan and review the updated removal plan before confirming"
        )

    cmd = ["pkexec", "pacman", "-Rns", "--noconfirm", "--"] + reviewed
    exec_fn(cmd)
    return reviewed


def capture_proc_identity(pid):
    """
    Capture process identity (pid, starttime ticks from /proc/<pid>/stat, real uid)
    to prevent signaling an unrelated process if a PID is recycled after scan.
    """
    pid_s = str(pid or "").strip()
    if not pid_s.isdigit():
        return None
    try:
        with open(f"/proc/{pid_s}/stat", "r", encoding="utf-8", errors="ignore") as f:
            raw_stat = f.read()
        rparen = raw_stat.rfind(")")
        if rparen < 0:
            return None
        fields = raw_stat[rparen + 2:].split()
        # Field 22 in /proc/[pid]/stat is starttime -> index 19 after ') ' (field 3 is index 0)
        if len(fields) <= 19:
            return None
        starttime = fields[19]
        uid = ""
        with open(f"/proc/{pid_s}/status", "r", encoding="utf-8", errors="ignore") as f:
            for ln in f:
                if ln.startswith("Uid:"):
                    uid = ln.split()[1]
                    break
        if not uid or not starttime.isdigit():
            return None
        return {"pid": pid_s, "starttime": starttime, "uid": uid}
    except Exception:
        return None


def signal_verified_process(item: dict, sig: int):
    """
    Verify process identity (pid, starttime, uid == current user) and send signal
    via Linux pidfd_open + pidfd_send_signal so a recycled PID is never signaled.
    """
    pid_s = str(item.get("path") or "").strip()
    if not pid_s.isdigit():
        raise ValueError("Invalid PID")
    ident = item.get("procIdentity")
    if not isinstance(ident, dict):
        raise ValueError("Refused: missing process identity fingerprint — rescan first")
    if str(ident.get("pid") or "") != pid_s:
        raise ValueError("Refused: PID mismatch against scanned process identity")
    my_uid = str(os.getuid())
    if str(ident.get("uid") or "") != my_uid:
        raise ValueError("Refused: cannot signal process owned by another user")

    pid_int = int(pid_s)
    if hasattr(os, "pidfd_open") and hasattr(signal, "pidfd_send_signal"):
        try:
            pidfd = os.pidfd_open(pid_int, 0)
        except ProcessLookupError:
            raise ValueError("Process already exited")
        try:
            live = capture_proc_identity(pid_int)
            if not live or live["starttime"] != str(ident.get("starttime")) or live["uid"] != my_uid:
                raise ValueError("Refused: process exited or PID was reused since scan — rescan first")
            signal.pidfd_send_signal(pidfd, sig)
            return
        finally:
            os.close(pidfd)

    live = capture_proc_identity(pid_int)
    if not live or live["starttime"] != str(ident.get("starttime")) or live["uid"] != my_uid:
        raise ValueError("Refused: process exited or PID was reused since scan — rescan first")
    os.kill(pid_int, sig)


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
