#!/usr/bin/env bash
# Scanners & actions for Dev Radar and System Doctor modes in usv.stale-bot.
# Usage:
#   dev_doctor.sh scan <category> <stale_days> <dirs_csv>
#   dev_doctor.sh action <category> <action> <json_items_payload>
# Categories:
#   Dev:    dev-ports | dev-hogs | dev-docker-live | dev-git-dirty | dev-git-branches
#   Doctor: doc-services | doc-duplicates | doc-health

set -u

MODE="${1:-scan}"
CATEGORY="${2:-}"
ARG3="${3:-30}"
ARG4="${4:-~/Projects,~/Work}"

STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/omarchy/stale-bot"
KEPT_FILE="$STATE_DIR/kept.tsv"
mkdir -p "$STATE_DIR"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
python3 - "$MODE" "$CATEGORY" "$ARG3" "$ARG4" "$KEPT_FILE" "$SCRIPT_DIR" <<'PYEOF'
import hashlib, json, os, re, shlex, signal, subprocess, sys, time

mode = sys.argv[1]
category = sys.argv[2]
arg3 = sys.argv[3]
arg4 = sys.argv[4]
kept_file = sys.argv[5]
script_dir = sys.argv[6]
sys.path.insert(0, script_dir)
import safe_fs
home = os.path.expanduser("~")
now = int(time.time())

def human(b):
    b = max(0, int(b or 0))
    if b >= 1073741824: return f"{b/1073741824:.1f} GB"
    if b >= 1048576: return f"{b/1048576:.1f} MB"
    if b >= 1024: return f"{b/1024:.1f} KB"
    return f"{b} B"

def load_kept(cat):
    s = set()
    if os.path.isfile(kept_file):
        with open(kept_file, "r", errors="ignore") as f:
            for ln in f:
                parts = ln.rstrip("\n").split("\t")
                if len(parts) >= 2 and parts[0] == cat:
                    s.add(parts[1])
    return s

def resolve_dirs(csv_str, defaults):
    roots = []
    for raw in (csv_str or "").split(","):
        p = os.path.expanduser(raw.strip())
        if p and os.path.isdir(p) and p not in roots:
            roots.append(p)
    if not roots:
        for fb in defaults:
            p = os.path.expanduser(fb)
            if os.path.isdir(p) and p not in roots:
                roots.append(p)
    return roots

def is_safe_home(p):
    try:
        r = os.path.realpath(p)
        hr = os.path.realpath(home)
        return r != hr and r.startswith(hr + os.sep)
    except Exception:
        return False

def find_git_repos(roots):
    repos = []
    seen = set()
    for r in roots:
        if os.path.isdir(os.path.join(r, ".git")):
            if r not in seen:
                seen.add(r); repos.append(r)
            continue
        base_d = r.rstrip(os.sep).count(os.sep)
        for cur, subdirs, _files in os.walk(r):
            d = cur.count(os.sep) - base_d
            if ".git" in subdirs:
                if cur not in seen:
                    seen.add(cur); repos.append(cur)
                subdirs[:] = []
                continue
            if d >= 2:
                subdirs[:] = []
                continue
            subdirs[:] = [x for x in subdirs if not x.startswith(".") and x not in {"node_modules", "target", ".venv", "venv", "dist", "build"}]
    return repos[:120]

# ================================ SCANNERS ================================
def scan_dev_ports():
    items = []
    seen = set()
    try:
        out = subprocess.check_output(["ss", "-tulpnH"], text=True, stderr=subprocess.DEVNULL)
    except Exception:
        out = ""
    for ln in out.splitlines():
        parts = ln.split()
        if len(parts) < 5: continue
        proto = parts[0]
        local = parts[4]
        port_m = re.search(r":(\d+)$", local)
        if not port_m: continue
        port = port_m.group(1)
        proc_blob = " ".join(parts[6:]) if len(parts) > 6 else ""
        pm = re.search(r'"([^"]+)",pid=(\d+)', proc_blob)
        if not pm: continue
        pname, pid = pm.group(1), pm.group(2)
        key = f"{pid}:{port}:{proto}"
        if key in seen: continue
        seen.add(key)

        cmdline = ""
        rss_bytes = 0
        try:
            cmdline = open(f"/proc/{pid}/cmdline", "rb").read().replace(b"\x00", b" ").decode("utf-8", "ignore").strip()
            for sl in open(f"/proc/{pid}/status", "r", errors="ignore"):
                if sl.startswith("VmRSS:"):
                    rss_bytes = int(sl.split()[1]) * 1024
                    break
        except Exception:
            pass
        proc_id = safe_fs.capture_proc_identity(pid)
        items.append({
            "id": key,
            "name": f":{port}  {pname} (PID {pid})",
            "path": pid,
            "port": port,
            "detail": f"{proto.upper()} {local} · {(cmdline or pname)[:95]}",
            "size": human(rss_bytes) if rss_bytes > 0 else "—",
            "sizeBytes": rss_bytes,
            "ageDays": 0,
            "lastUsed": f"port {port}",
            "kind": "port",
            "procIdentity": proc_id
        })
    items.sort(key=lambda x: (int(x.get("port") or 0), -x["sizeBytes"]))
    return "Listening Ports", "Active local TCP/UDP ports · Stop (SIGTERM), Force Kill (SIGKILL), or Open in Browser", items

def scan_dev_hogs():
    items = []
    my_uid = str(os.getuid())
    try:
        out = subprocess.check_output(
            ["ps", "-eo", "uid,pid,rss,pcpu,comm,args", "--sort=-rss", "--no-headers"],
            text=True, stderr=subprocess.DEVNULL
        )
    except Exception:
        out = ""
    SKIP = {"systemd", "Hyprland", "quickshell", "omarchy-shell", "pipewire", "wireplumber", "dbus-daemon", "dbus-broker"}
    for ln in out.splitlines():
        parts = ln.strip().split(None, 5)
        if len(parts) < 5: continue
        uid, pid, rss_kb, pcpu, comm = parts[0], parts[1], parts[2], parts[3], parts[4]
        args = parts[5] if len(parts) > 5 else comm
        if uid != my_uid or comm in SKIP:
            continue
        rss_b = int(rss_kb) * 1024 if rss_kb.isdigit() else 0
        cpu_f = float(pcpu) if re.match(r"^[0-9.]+$", pcpu) else 0.0
        if rss_b < 80 * 1048576 and cpu_f < 10.0:
            continue
        proc_id = safe_fs.capture_proc_identity(pid)
        items.append({
            "id": f"pid:{pid}",
            "name": f"{comm} (PID {pid})",
            "path": pid,
            "detail": f"CPU {cpu_f:.1f}% · {args[:95]}",
            "size": human(rss_b),
            "sizeBytes": rss_b,
            "ageDays": int(round(cpu_f)),
            "lastUsed": f"{cpu_f:.1f}% CPU",
            "kind": "process",
            "procIdentity": proc_id
        })
        if len(items) >= 45:
            break
    return "RAM & CPU Hogs", "User processes using >= 80 MB RAM or >= 10% CPU · Stop (SIGTERM) or Force Kill (SIGKILL)", items

def scan_dev_docker_live():
    items = []
    try:
        out = subprocess.check_output(
            ["docker", "ps", "--format", "{{.ID}}\t{{.Names}}\t{{.Image}}\t{{.Status}}\t{{.Ports}}"],
            text=True, stderr=subprocess.DEVNULL
        )
    except Exception:
        return "Running Docker Containers", "Docker daemon unavailable or no running containers", []
    for ln in out.splitlines():
        parts = ln.split("\t")
        if len(parts) < 4: continue
        cid, name, image, status = parts[0], parts[1], parts[2], parts[3]
        ports = parts[4] if len(parts) > 4 else ""
        items.append({
            "id": cid,
            "name": name,
            "path": cid,
            "detail": f"id: {cid} · {image} · {ports or 'no exposed ports'}",
            "size": status,
            "sizeBytes": 0,
            "ageDays": 0,
            "lastUsed": status,
            "kind": "docker-live"
        })
    return "Running Docker Containers", "Live containers · Stop or Restart without leaving the window", items

def scan_dev_git_dirty():
    roots = resolve_dirs(arg4, ["~/Projects", "~/Work"])
    repos = find_git_repos(roots)
    items = []
    for repo in repos:
        try:
            st = subprocess.check_output(["git", "-C", repo, "status", "--porcelain"], text=True, stderr=subprocess.DEVNULL).splitlines()
            branch = subprocess.check_output(["git", "-C", repo, "rev-parse", "--abbrev-ref", "HEAD"], text=True, stderr=subprocess.DEVNULL).strip()
            ahead = 0
            try:
                ab = subprocess.check_output(["git", "-C", repo, "rev-list", "--count", "@{u}..HEAD"], text=True, stderr=subprocess.DEVNULL).strip()
                ahead = int(ab or 0)
            except Exception:
                pass
            stashes = len(subprocess.check_output(["git", "-C", repo, "stash", "list"], text=True, stderr=subprocess.DEVNULL).splitlines())
            last_ts = int(subprocess.check_output(["git", "-C", repo, "log", "-1", "--format=%ct"], text=True, stderr=subprocess.DEVNULL).strip() or str(now))
        except Exception:
            continue
        if not st and ahead == 0 and stashes == 0:
            continue
        flags = []
        if st: flags.append(f"{len(st)} dirty")
        if ahead: flags.append(f"{ahead} unpushed")
        if stashes: flags.append(f"{stashes} stash")
        age_d = max(0, (now - last_ts) // 86400)
        rel = repo.replace(home, "~", 1) if repo.startswith(home) else repo
        items.append({
            "id": repo,
            "name": f"{os.path.basename(repo)} ({branch})",
            "path": repo,
            "detail": f"{rel} · {', '.join(flags)}",
            "size": f"{len(st) + ahead} chg",
            "sizeBytes": (len(st) + ahead) * 1024,
            "ageDays": age_d,
            "lastUsed": time.strftime("%Y-%m-%d", time.localtime(last_ts)),
            "kind": "git-repo"
        })
    items.sort(key=lambda x: (-x["sizeBytes"], -x["ageDays"]))
    return "Dirty & Unpushed Git Repos", "Git repos with uncommitted edits, stashes, or unpushed commits · Open Terminal or Git Pull", items

def scan_dev_git_branches():
    roots = resolve_dirs(arg4, ["~/Projects", "~/Work"])
    repos = find_git_repos(roots)
    items = []
    for repo in repos:
        rname = os.path.basename(repo)
        # 1) Merged local branches (excluding main/master/dev/current)
        try:
            cur_b = subprocess.check_output(["git", "-C", repo, "rev-parse", "--abbrev-ref", "HEAD"], text=True, stderr=subprocess.DEVNULL).strip()
            merged = subprocess.check_output(["git", "-C", repo, "branch", "--merged"], text=True, stderr=subprocess.DEVNULL).splitlines()
            for ln in merged:
                b = ln.strip().lstrip("* ").strip()
                if not b or b in {"main", "master", "develop", "dev", cur_b} or b.startswith("("):
                    continue
                items.append({
                    "id": f"branch:{repo}:{b}",
                    "name": f"{rname} → {b}",
                    "path": f"{repo}\n{b}",
                    "revealPath": repo,
                    "detail": f"Merged local branch in {repo.replace(home, '~', 1)}",
                    "size": "branch",
                    "sizeBytes": 1024,
                    "ageDays": 0,
                    "lastUsed": "merged",
                    "kind": "git-branch"
                })
        except Exception:
            pass
        # 2) Extra git worktrees
        try:
            wt = subprocess.check_output(["git", "-C", repo, "worktree", "list", "--porcelain"], text=True, stderr=subprocess.DEVNULL)
            blocks = [blk for blk in wt.strip().split("\n\n") if blk.strip()]
            for blk in blocks[1:]:  # skip primary worktree
                wpath = ""
                wbranch = ""
                for l in blk.splitlines():
                    if l.startswith("worktree "): wpath = l.split(" ", 1)[1].strip()
                    elif l.startswith("branch "): wbranch = l.split(" ", 1)[1].strip().replace("refs/heads/", "")
                if wpath:
                    items.append({
                        "id": f"wt:{repo}:{wpath}",
                        "name": f"{rname} [worktree: {os.path.basename(wpath)}]",
                        "path": f"{repo}\n{wpath}",
                        "revealPath": wpath,
                        "detail": f"Worktree {wpath.replace(home, '~', 1)} ({wbranch or 'detached'})",
                        "size": "worktree",
                        "sizeBytes": 2048,
                        "ageDays": 0,
                        "lastUsed": "worktree",
                        "kind": "git-worktree"
                    })
        except Exception:
            pass
    return "Merged Branches & Worktrees", "Already-merged local branches and extra git worktrees · Delete / Prune safely", items[:150]

def scan_doc_services():
    items = []
    # Failed system & user units first
    for scope, flag in (("user", ["--user"]), ("system", [])):
        try:
            out = subprocess.check_output(
                ["systemctl"] + flag + ["--failed", "--no-legend", "--plain", "--no-pager"],
                text=True, stderr=subprocess.DEVNULL
            )
            for ln in out.splitlines():
                cols = ln.split(None, 4)
                if len(cols) < 4: continue
                unit = cols[0]
                desc = cols[4] if len(cols) > 4 else ""
                items.append({
                    "id": f"{scope}:{unit}",
                    "name": f"[FAILED] {unit}",
                    "path": unit,
                    "detail": f"{scope} unit · {cols[2]}/{cols[3]} · {desc[:70]}",
                    "size": "failed",
                    "sizeBytes": 10000,
                    "ageDays": 1,
                    "lastUsed": scope,
                    "kind": f"systemd-{scope}"
                })
        except Exception:
            pass
    # Active user services (helpful to restart/stop background daemons)
    try:
        out = subprocess.check_output(
            ["systemctl", "--user", "list-units", "--type=service", "--state=running", "--no-legend", "--plain", "--no-pager"],
            text=True, stderr=subprocess.DEVNULL
        )
        for ln in out.splitlines()[:35]:
            cols = ln.split(None, 4)
            if len(cols) < 4: continue
            unit = cols[0]
            if any(x in unit for x in ("dbus", "pipewire", "wireplumber", "xdg-desktop", "hypr", "omarchy-shell")):
                continue
            desc = cols[4] if len(cols) > 4 else ""
            items.append({
                "id": f"user:{unit}",
                "name": unit,
                "path": unit,
                "detail": f"user service · running · {desc[:75]}",
                "size": "running",
                "sizeBytes": 1000,
                "ageDays": 0,
                "lastUsed": "user",
                "kind": "systemd-user"
            })
    except Exception:
        pass
    return "Failed & Background Services", "Failed systemd units & user background services · Restart or Stop/Disable", items

def scan_doc_duplicates():
    roots = resolve_dirs(arg4, ["~/Downloads", "~/Documents", "~/Pictures", "~/Videos"])
    size_groups = {}
    SKIP = {".git", "node_modules", ".venv", "venv", "target", ".cache"}
    for r in roots:
        for cur, subdirs, files in os.walk(r):
            subdirs[:] = [d for d in subdirs if not d.startswith(".") and d not in SKIP]
            for fn in files:
                if fn.startswith("."): continue
                p = os.path.join(cur, fn)
                try:
                    st = os.lstat(p)
                    if not os.path.isfile(p) or os.path.islink(p): continue
                    if st.st_size < 2 * 1048576:  # >= 2 MB for fast high-value duplicate detection
                        continue
                    size_groups.setdefault(st.st_size, []).append((p, int(st.st_mtime)))
                except Exception:
                    pass

    def partial_hash(path):
        h = hashlib.sha256()
        with open(path, "rb") as f:
            h.update(f.read(65536))
            f.seek(0, os.SEEK_END)
            sz = f.tell()
            if sz > 131072:
                f.seek(sz - 65536)
                h.update(f.read(65536))
        return h.hexdigest()

    def full_hash(path):
        h = hashlib.sha256()
        with open(path, "rb") as f:
            for chunk in iter(lambda: f.read(1048576), b""):
                h.update(chunk)
        return h.hexdigest()

    items = []
    for sz in sorted(size_groups.keys(), reverse=True):
        group = size_groups[sz]
        if len(group) < 2: continue
        by_partial = {}
        for p, mt in group:
            try: by_partial.setdefault(partial_hash(p), []).append((p, mt))
            except Exception: pass
        for pgrp in by_partial.values():
            if len(pgrp) < 2: continue
            by_full = {}
            for p, mt in pgrp:
                try: by_full.setdefault(full_hash(p), []).append((p, mt))
                except Exception: pass
            for fgrp in by_full.values():
                if len(fgrp) < 2: continue
                # Keep the oldest path as the "original", flag newer copies as removable duplicates
                fgrp.sort(key=lambda x: (x[1], len(x[0])))
                orig_rel = fgrp[0][0].replace(home, "~", 1)
                for dup_path, mt in fgrp[1:]:
                    age_d = max(0, (now - mt) // 86400)
                    ident = safe_fs.capture_identity(dup_path)
                    if ident is None:
                        continue
                    items.append({
                        "id": dup_path,
                        "name": os.path.basename(dup_path),
                        "path": dup_path,
                        "detail": f"Duplicate of {orig_rel} · in {os.path.dirname(dup_path).replace(home, '~', 1)}",
                        "size": human(sz),
                        "sizeBytes": sz,
                        "ageDays": age_d,
                        "lastUsed": time.strftime("%Y-%m-%d", time.localtime(mt)),
                        "kind": "duplicate",
                        "fsIdentity": ident
                    })
                    if len(items) >= 150:
                        break
    items.sort(key=lambda x: -x["sizeBytes"])
    return "Duplicate Large Files", "Exact SHA-256 duplicate files (>= 2 MB) — originals stay untouched!", items

def scan_doc_health():
    items = []
    # 1) Orphaned Arch packages — bind exact full sorted package list at scan time
    try:
        raw_orphans = subprocess.check_output(["pacman", "-Qdtq"], text=True, stderr=subprocess.DEVNULL).splitlines()
        orphans = safe_fs.validate_pkg_list(raw_orphans) if raw_orphans else []
        if orphans:
            preview_names = ", ".join(orphans[:8]) + (f" (+{len(orphans) - 8} more)" if len(orphans) > 8 else "")
            items.append({
                "id": "health:orphans",
                "name": f"Orphaned pacman packages ({len(orphans)})",
                "path": " ".join(orphans),
                "orphanPkgs": orphans,
                "detail": "Exact removal plan: " + preview_names,
                "size": f"{len(orphans)} pkgs",
                "sizeBytes": len(orphans) * 5 * 1048576,
                "ageDays": 0,
                "lastUsed": "pacman -Qdtq",
                "kind": "health-orphans"
            })
    except Exception:
        pass
    # 2) Journald disk usage
    try:
        ju = subprocess.check_output(["journalctl", "--disk-usage"], text=True, stderr=subprocess.DEVNULL).strip()
        m = re.search(r"([0-9.]+)([KMGT])", ju)
        sz_b = 0
        if m:
            mult = {"K": 1024, "M": 1048576, "G": 1073741824, "T": 1099511627776}[m.group(2)]
            sz_b = int(float(m.group(1)) * mult)
        if sz_b >= 100 * 1048576:
            items.append({
                "id": "health:journal",
                "name": "Systemd journal logs",
                "path": "journal-vacuum",
                "detail": f"{ju} · Vacuum keeps recent 100M / 7 days",
                "size": human(sz_b),
                "sizeBytes": sz_b,
                "ageDays": 0,
                "lastUsed": "journalctl",
                "kind": "health-journal"
            })
    except Exception:
        pass
    # 3) Pending pacman updates (checkupdates if available)
    try:
        if subprocess.call(["which", "checkupdates"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL) == 0:
            upd = subprocess.check_output(["checkupdates"], text=True, stderr=subprocess.DEVNULL, timeout=10).splitlines()
            if upd:
                items.append({
                    "id": "health:updates",
                    "name": f"Pending system updates ({len(upd)})",
                    "path": "system-update",
                    "detail": ", ".join(u.split()[0] for u in upd[:6]) + ("..." if len(upd) > 6 else ""),
                    "size": f"{len(upd)} pkgs",
                    "sizeBytes": len(upd) * 2 * 1048576,
                    "ageDays": 0,
                    "lastUsed": "pacman",
                    "kind": "health-updates"
                })
    except Exception:
        pass
    # 4) Failed units summary
    try:
        fu = subprocess.check_output(["systemctl", "--failed", "--no-legend", "--plain"], text=True, stderr=subprocess.DEVNULL).splitlines()
        if fu:
            items.append({
                "id": "health:failed-units",
                "name": f"Failed systemd units ({len(fu)})",
                "path": "reset-failed",
                "detail": ", ".join(l.split()[0] for l in fu[:4]),
                "size": f"{len(fu)} units",
                "sizeBytes": 1024,
                "ageDays": 0,
                "lastUsed": "systemd",
                "kind": "health-failed"
            })
    except Exception:
        pass
    return "System Health & Updates", "Orphan packages, journal log bloat, pending updates, and failed units", items

if mode == "scan":
    kept = load_kept(category)
    handlers = {
        "dev-ports": scan_dev_ports,
        "dev-hogs": scan_dev_hogs,
        "dev-docker-live": scan_dev_docker_live,
        "dev-git-dirty": scan_dev_git_dirty,
        "dev-git-branches": scan_dev_git_branches,
        "doc-services": scan_doc_services,
        "doc-duplicates": scan_doc_duplicates,
        "doc-health": scan_doc_health,
    }
    fn = handlers.get(category)
    if not fn:
        print(json.dumps({"category": category, "title": category, "note": "", "items": [], "keptCount": len(kept), "error": f"Unknown category {category}"}))
        sys.exit(0)
    title, note, raw_items = fn()
    filtered = [it for it in raw_items if it["id"] not in kept]
    print(json.dumps({"category": category, "title": title, "note": note, "items": filtered, "keptCount": len(kept), "error": ""}))
    sys.exit(0)

# ================================ ACTIONS ================================
action = arg3
try:
    items = json.loads(arg4 or "[]")
except Exception:
    items = []

def preview_cmd_for(cat, act, it):
    p = str(it.get("path") or "")
    kind = str(it.get("kind") or "")
    qp = shlex.quote(p)
    if cat in ("dev-ports", "dev-hogs"):
        return f"kill -9 {p}" if act == "remove-permanent" else f"kill -15 {p}"
    if cat == "dev-docker-live":
        return f"docker restart {qp}" if act == "remove-permanent" else f"docker stop {qp}"
    if cat == "dev-git-dirty":
        return f"git -C {qp} pull --ff-only" if act == "remove-permanent" else f"xdg-terminal-exec --dir={qp}"
    if cat == "dev-git-branches":
        parts = p.split("\n", 1)
        if len(parts) == 2:
            repo, target = shlex.quote(parts[0]), shlex.quote(parts[1])
            if kind == "git-worktree":
                return f"git -C {repo} worktree remove {'--force ' if act == 'remove-permanent' else ''}-- {target}"
            return f"git -C {repo} branch {'-D' if act == 'remove-permanent' else '-d'} -- {target}"
    if cat == "doc-services":
        prefix = "systemctl --user" if kind == "systemd-user" else "pkexec systemctl"
        return f"{prefix} stop {qp}" if act == "remove-permanent" else f"{prefix} restart {qp}"
    if cat == "doc-duplicates":
        return f"safe-delete (verified) -- {qp}" if act == "remove-permanent" else f"safe-trash (verified) -- {qp}"
    if cat == "doc-health":
        if kind == "health-orphans": return safe_fs.format_orphan_removal_preview(it)
        if kind == "health-journal": return "pkexec journalctl --vacuum-size=100M"
        if kind == "health-updates": return "xdg-terminal-exec -e bash -lc 'sudo pacman -Syu; read -p \"Press Enter...\"'"
        if kind == "health-failed": return "pkexec systemctl reset-failed && systemctl --user reset-failed"
    return f"# {cat} {act} {qp}"

if action in ("preview-remove", "preview-remove-permanent"):
    real_act = action.replace("preview-", "")
    cmds = [preview_cmd_for(category, real_act, it) for it in items]
    print(json.dumps({"ok": True, "succeeded": [], "failed": [], "commands": cmds, "freedBytes": 0, "summary": "Command preview ready."}))
    sys.exit(0)

succeeded, failed = [], []
freed_bytes = 0

for it in items:
    iid = str(it.get("id") or "")
    p = str(it.get("path") or "")
    kind = str(it.get("kind") or "")
    sz = int(it.get("sizeBytes") or 0)
    try:
        if category in ("dev-ports", "dev-hogs"):
            sig = signal.SIGKILL if action == "remove-permanent" else signal.SIGTERM
            safe_fs.signal_verified_process(it, sig)
            succeeded.append(iid); freed_bytes += sz

        elif category == "dev-docker-live":
            if not re.match(r"^[a-f0-9]{12,64}$", p): raise ValueError("Invalid container ID")
            sub = "restart" if action == "remove-permanent" else "stop"
            subprocess.check_output(["docker", sub, p], stderr=subprocess.STDOUT, text=True)
            succeeded.append(iid)

        elif category == "dev-git-dirty":
            if not is_safe_home(p): raise ValueError("Path outside home")
            if action == "remove-permanent":
                subprocess.check_output(["git", "-C", p, "pull", "--ff-only"], stderr=subprocess.STDOUT, text=True)
                succeeded.append(iid)
            else:
                subprocess.Popen(["xdg-terminal-exec", f"--dir={p}"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
                # Don't remove row on Open Terminal, just report ok
                failed.append({"id": "__info__", "error": ""}) if False else None
                succeeded.append("__noop__")

        elif category == "dev-git-branches":
            parts = p.split("\n", 1)
            if len(parts) != 2 or not is_safe_home(parts[0]): raise ValueError("Invalid repo target")
            repo, target = parts[0], parts[1]
            if kind == "git-worktree":
                cmd = ["git", "-C", repo, "worktree", "remove"] + (["--force"] if action == "remove-permanent" else []) + ["--", target]
            else:
                cmd = ["git", "-C", repo, "branch", "-D" if action == "remove-permanent" else "-d", "--", target]
            subprocess.check_output(cmd, stderr=subprocess.STDOUT, text=True)
            succeeded.append(iid)

        elif category == "doc-services":
            if not re.match(r"^[A-Za-z0-9@._:-]{1,128}$", p): raise ValueError("Invalid unit name")
            verb = "stop" if action == "remove-permanent" else "restart"
            cmd = (["systemctl", "--user", verb, p] if kind == "systemd-user" else ["pkexec", "systemctl", verb, p])
            subprocess.check_output(cmd, stderr=subprocess.STDOUT, text=True)
            succeeded.append(iid)

        elif category == "doc-duplicates":
            ok_del, msg_del = safe_fs.safe_delete_item(it, action, kind)
            if not ok_del:
                raise ValueError(msg_del)
            succeeded.append(iid); freed_bytes += sz

        elif category == "doc-health":
            if kind == "health-orphans":
                safe_fs.remove_verified_orphans(it)
                succeeded.append(iid); freed_bytes += sz
            elif kind == "health-journal":
                subprocess.check_output(["pkexec", "journalctl", "--vacuum-size=100M"], stderr=subprocess.STDOUT, text=True)
                succeeded.append(iid); freed_bytes += sz
            elif kind == "health-updates":
                subprocess.Popen(["xdg-terminal-exec", "-e", "bash", "-lc", "sudo pacman -Syu; echo; read -p 'Done! Press Enter to close...'"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
                succeeded.append("__noop__")
            elif kind == "health-failed":
                subprocess.call(["systemctl", "--user", "reset-failed"], stderr=subprocess.DEVNULL)
                subprocess.check_output(["pkexec", "systemctl", "reset-failed"], stderr=subprocess.STDOUT, text=True)
                succeeded.append(iid)
        else:
            raise ValueError(f"Unsupported category: {category}")
    except subprocess.CalledProcessError as e:
        failed.append({"id": iid, "error": (e.output or str(e)).strip()[:180]})
    except Exception as e:
        failed.append({"id": iid, "error": str(e)[:180]})

real_ok = [x for x in succeeded if x != "__noop__"]
noop_n = sum(1 for x in succeeded if x == "__noop__")

if failed and not succeeded:
    summary = f"Failed ({len(failed)}): {failed[0]['error']}"
    ok = False
elif noop_n > 0 and not real_ok:
    summary = f"Launched terminal for {noop_n} item(s)."
    ok = True
else:
    summary = f"Completed action on {len(real_ok)} item(s)" + (f", {len(failed)} failed." if failed else ".")
    ok = len(failed) == 0

print(json.dumps({"ok": ok, "succeeded": real_ok, "failed": failed, "commands": [], "freedBytes": freed_bytes, "summary": summary}))
PYEOF
