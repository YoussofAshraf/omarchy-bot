#!/usr/bin/env bash
# Fast directory browser & quick-pick home folder listing for usv.stale-bot.
# Usage:
#   folders.sh home             -> lists top-level non-hidden directories in $HOME
#   folders.sh list <dir_path>  -> lists subdirectories inside <dir_path> + parent path

set -u

CMD="${1:-home}"
TARGET="${2:-$HOME}"

python3 - "$CMD" "$TARGET" <<'PYEOF'
import json, os, sys

cmd = sys.argv[1]
raw = sys.argv[2]
home = os.path.expanduser("~")

def tilde(p):
    if p == home:
        return "~"
    if p.startswith(home + os.sep):
        return "~" + p[len(home):]
    return p

if cmd == "home":
    out = []
    try:
        entries = sorted(os.scandir(home), key=lambda e: e.name.lower())
        for e in entries:
            if e.name.startswith(".") or not e.is_dir(follow_symlinks=False):
                continue
            out.append({
                "name": e.name,
                "path": tilde(e.path),
                "absPath": e.path,
                "isGit": os.path.isdir(os.path.join(e.path, ".git"))
            })
    except Exception:
        pass
    print(json.dumps({"home": home, "folders": out}))
    sys.exit(0)

cur = os.path.realpath(os.path.expanduser(raw or home))
if not os.path.isdir(cur):
    cur = home

parent = os.path.dirname(cur) if cur != "/" else "/"
subdirs = []
try:
    entries = sorted(os.scandir(cur), key=lambda e: e.name.lower())
    for e in entries:
        if e.name.startswith(".") or not e.is_dir(follow_symlinks=False):
            continue
        has_children = False
        try:
            for sub in os.scandir(e.path):
                if not sub.name.startswith(".") and sub.is_dir(follow_symlinks=False):
                    has_children = True
                    break
        except Exception:
            pass
        subdirs.append({
            "name": e.name,
            "path": tilde(e.path),
            "absPath": e.path,
            "isGit": os.path.isdir(os.path.join(e.path, ".git")),
            "hasChildren": has_children
        })
except Exception:
    pass

print(json.dumps({
    "current": tilde(cur),
    "absCurrent": cur,
    "parent": tilde(parent),
    "canGoUp": cur != home and cur != "/",
    "folders": subdirs[:120]
}))
PYEOF
