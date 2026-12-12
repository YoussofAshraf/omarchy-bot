#!/usr/bin/env bash
# Scan stale targets for usv.stale-bot and print a single JSON object.
# Usage: scan.sh <category> [min_file_mb] [stale_days] [project_dirs_csv] [custom_cmd] [custom_title]
# Built-in categories:
#   large-files | apps | docker-images | docker-containers | projects |
#   omarchy-plugins | build-artifacts | docker-volumes | dev-caches | downloads-trash | custom

set -u

CATEGORY="${1:-}"
MIN_MB="${2:-100}"
STALE_DAYS="${3:-30}"
PROJECT_DIRS_CSV="${4:-~/Projects,~/Work}"
CUSTOM_CMD="${5:-}"
CUSTOM_TITLE="${6:-Custom target}"

case "$MIN_MB" in ''|*[!0-9]*) MIN_MB=100 ;; esac
case "$STALE_DAYS" in ''|*[!0-9]*) STALE_DAYS=30 ;; esac

STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/omarchy/stale-bot"
KEPT_FILE="$STATE_DIR/kept.tsv"
mkdir -p "$STATE_DIR"
chmod 700 "$STATE_DIR" 2>/dev/null || true

now=$(date +%s)

# Load kept IDs for this category into an associative array
declare -A KEPT=()
kept_count=0
if [ -f "$KEPT_FILE" ]; then
  while IFS=$'\t' read -r kcat kid _rest; do
    [ -n "${kcat:-}" ] && [ -n "${kid:-}" ] || continue
    if [ "$kcat" = "$CATEGORY" ]; then
      KEPT["$kid"]=1
      kept_count=$((kept_count + 1))
    fi
  done < "$KEPT_FILE"
fi

is_kept() {
  local id="$1"
  [ -n "${KEPT[$id]+x}" ]
}

kept_json_array() {
  if [ "${#KEPT[@]}" -eq 0 ]; then
    echo '[]'
  else
    printf '%s\n' "${!KEPT[@]}" | jq -R . | jq -s .
  fi
}

filter_kept() {
  local raw="${1:-[]}"
  local karr
  karr=$(kept_json_array)
  jq -c --argjson kept "$karr" '[.[] | select(.id as $i | ($kept | index($i)) == null)]' <<<"$raw"
}

human_bytes() {
  local b="${1:-0}"
  awk -v b="$b" 'BEGIN {
    if (b >= 1073741824) printf "%.1f GB", b/1073741824;
    else if (b >= 1048576) printf "%.1f MB", b/1048576;
    else if (b >= 1024) printf "%.1f KB", b/1024;
    else printf "%d B", b;
  }'
}

emit_error() {
  local title="$1" msg="$2"
  jq -cn --arg cat "$CATEGORY" --arg title "$title" --arg err "$msg" --argjson kc "$kept_count" \
    '{category:$cat, title:$title, note:"", items:[], keptCount:$kc, error:$err}'
  exit 0
}

scan_large_files() {
  local title="Stale large files"
  local tmp_tsv
  tmp_tsv=$(mktemp "$STATE_DIR/scan.XXXXXX")
  trap 'rm -f "$tmp_tsv"' RETURN

  # Build array of scan roots from PROJECT_DIRS_CSV if passed (defaults to $HOME when "~" or empty)
  local roots=()
  local scope_label="~"
  if [ -n "$PROJECT_DIRS_CSV" ] && [ "$PROJECT_DIRS_CSV" != "~" ]; then
    local IFS=','
    for raw in $PROJECT_DIRS_CSV; do
      local trimmed="${raw#"${raw%%[![:space:]]*}"}"
      trimmed="${trimmed%"${trimmed##*[![:space:]]}"}"
      local exp="${trimmed/#\~/$HOME}"
      [ -d "$exp" ] && roots+=("$exp")
    done
    [ "${#roots[@]}" -gt 0 ] && scope_label="$PROJECT_DIRS_CSV"
  fi
  [ "${#roots[@]}" -eq 0 ] && roots=("$HOME")

  find "${roots[@]}" \
    \( -path "$HOME/.git" -o -path "$HOME/.cache" -o -path "$HOME/.local/share/Trash" \
       -o -path "$HOME/.local/share/omarchy" -o -path "$HOME/.t3" \
       -o -path "$HOME/.cargo" -o -path "$HOME/.rustup" -o -path "$HOME/.npm" \
       -o -path "$HOME/.nvm" -o -path "$HOME/.local/share/mise" \
       -o -path "$HOME/.local/share/containers" -o -path "$HOME/.local/share/Steam" \
       -o -name ".git" -o -name "node_modules" -o -name ".venv" -o -name "venv" \
       -o -name "__pycache__" -o -name "target" \) -prune \
    -o -type f -size +"${MIN_MB}"M -printf '%s\t%T@\t%A@\t%p\n' 2>/dev/null \
    | sort -rn -k1,1 | head -n 200 > "$tmp_tsv"

  local rows='[]'
  while IFS=$'\t' read -r sz mtime_f atime_f fpath; do
    [ -n "${fpath:-}" ] || continue
    is_kept "$fpath" && continue
    local mt at newest age_days last_date fname rel_dir sz_h
    mt="${mtime_f%%.*}"
    at="${atime_f%%.*}"
    newest="$mt"
    if [ "${at:-0}" -gt "${newest:-0}" ] 2>/dev/null; then newest="$at"; fi
    age_days=$(( (now - newest) / 86400 ))
    [ "$age_days" -lt 0 ] && age_days=0
    [ "$age_days" -ge "$STALE_DAYS" ] || continue

    last_date=$(date -d "@$newest" '+%Y-%m-%d' 2>/dev/null || echo "unknown")
    fname=$(basename "$fpath")
    rel_dir=$(dirname "$fpath")
    rel_dir="${rel_dir/#$HOME/\~}"
    sz_h=$(human_bytes "$sz")

    rows=$(jq -c \
      --arg id "$fpath" \
      --arg name "$fname" \
      --arg path "$fpath" \
      --arg detail "$rel_dir" \
      --arg size "$sz_h" \
      --argjson sizeBytes "${sz:-0}" \
      --argjson ageDays "$age_days" \
      --arg lastUsed "$last_date" \
      --arg kind "file" \
      '. + [{id:$id, name:$name, path:$path, detail:$detail, size:$size, sizeBytes:$sizeBytes, ageDays:$ageDays, lastUsed:$lastUsed, kind:$kind}]' \
      <<<"$rows")
  done < "$tmp_tsv"

  jq -cn --arg cat "$CATEGORY" --arg title "$title" --argjson items "$rows" --argjson kc "$kept_count" \
    --arg note "Files >= ${MIN_MB} MB in ${scope_label} untouched for >= ${STALE_DAYS} days" \
    '{category:$cat, title:$title, note:$note, items:$items, keptCount:$kc, error:""}'
}

scan_apps() {
  local title="Stale apps"
  local py_out='[]'
  if command -v pacman >/dev/null 2>&1; then
    py_out=$(python3 - "$STALE_DAYS" "$now" <<'PYEOF'
import json, os, re, subprocess, sys, time
from datetime import datetime

stale_days = int(sys.argv[1])
now = int(sys.argv[2])

PROTECTED = {
    "omarchy", "hyprland", "quickshell", "alacritty", "ghostty", "kitty", "foot",
    "firefox", "chromium", "brave-bin", "google-chrome", "neovim", "vim", "nano",
    "base", "base-devel", "linux", "linux-zen", "linux-lts", "systemd", "pacman",
    "networkmanager", "pipewire", "wireplumber", "xdg-desktop-portal-hyprland",
    "waybar", "walker", "mako", "swayosd", "hyprlock", "hypridle", "hyprsunset",
    "nautilus", "dolphin", "thunar", "btop", "htop", "git", "docker", "mise",
    "polkit-gnome", "wl-clipboard", "grim", "slurp", "satty", "obs-studio",
    "xdg-desktop-portal-gtk", "xdg-desktop-portal", "xdg-desktop-portal-gnome"
}

try:
    qe = subprocess.check_output(["pacman", "-Qeq"], text=True, stderr=subprocess.DEVNULL).splitlines()
except Exception:
    print("[]"); sys.exit(0)

qe_set = set(qe)
if not qe_set:
    print("[]"); sys.exit(0)

try:
    ql = subprocess.check_output(["pacman", "-Ql"] + sorted(qe_set), text=True, stderr=subprocess.DEVNULL)
except Exception:
    ql = ""

pkg_desktops, pkg_bins = {}, {}
for line in ql.splitlines():
    parts = line.split(" ", 1)
    if len(parts) != 2: continue
    pkg, path = parts[0], parts[1].strip()
    if path.startswith("/usr/share/applications/") and path.endswith(".desktop"):
        pkg_desktops.setdefault(pkg, []).append(path)
    elif path.startswith("/usr/bin/") and not path.endswith("/"):
        pkg_bins.setdefault(pkg, []).append(path)

candidate_pkgs = sorted(p for p in pkg_desktops if p not in PROTECTED and not p.startswith("omarchy"))
qi_map = {}
if candidate_pkgs:
    try:
        qi = subprocess.check_output(["pacman", "-Qi"] + candidate_pkgs, text=True, stderr=subprocess.DEVNULL, env={**os.environ, "LC_ALL": "C"})
    except Exception:
        qi = ""
    cur = {}
    for line in qi.splitlines():
        if not line.strip():
            if "Name" in cur: qi_map[cur["Name"]] = cur
            cur = {}; continue
        if ":" in line and not line.startswith(" "):
            k, v = line.split(":", 1)
            cur[k.strip()] = v.strip()
    if "Name" in cur: qi_map[cur["Name"]] = cur

def parse_size(s):
    m = re.match(r"([0-9.]+)\s*([KMGTP]?i?B)", s or "")
    if not m: return 0
    val = float(m.group(1))
    mult = {"B": 1, "KB": 1024, "KIB": 1024, "MB": 1024**2, "MIB": 1024**2, "GB": 1024**3, "GIB": 1024**3}
    return int(val * mult.get(m.group(2).upper(), 1))

def human(b):
    if b >= 1073741824: return f"{b/1073741824:.1f} GB"
    if b >= 1048576: return f"{b/1048576:.1f} MB"
    if b >= 1024: return f"{b/1024:.1f} KB"
    return f"{b} B"

def parse_install_ts(s):
    if not s: return 0
    for fmt in ("%a %d %b %Y %I:%M:%S %p %Z", "%a %b %d %H:%M:%S %Y", "%a %d %b %Y %H:%M:%S %Z"):
        try: return int(datetime.strptime(s, fmt).timestamp())
        except Exception: pass
    parts = s.rsplit(" ", 1)
    if len(parts) == 2:
        for fmt in ("%a %d %b %Y %I:%M:%S %p", "%a %d %b %Y %H:%M:%S"):
            try: return int(datetime.strptime(parts[0], fmt).timestamp())
            except Exception: pass
    return 0

def desktop_display_name(paths):
    for p in paths:
        try:
            with open(p, "r", errors="ignore") as f:
                for ln in f:
                    if ln.startswith("Name="): return ln.split("=", 1)[1].strip()
        except Exception: pass
    return ""

home = os.path.expanduser("~")
out = []
for pkg in candidate_pkgs:
    info = qi_map.get(pkg, {})
    desc = info.get("Description", "")
    sz_bytes = parse_size(info.get("Installed Size", "0 B"))
    last_ts = parse_install_ts(info.get("Install Date", ""))
    ver = info.get("Version", "")

    for bp in pkg_bins.get(pkg, [])[:5]:
        try:
            st = os.stat(bp)
            if st.st_atime > last_ts: last_ts = int(st.st_atime)
        except Exception: pass
    for cfg_base in (os.path.join(home, ".config"), os.path.join(home, ".local", "share"), os.path.join(home, ".cache")):
        cand = os.path.join(cfg_base, pkg)
        if os.path.exists(cand):
            try:
                st = os.stat(cand)
                if st.st_mtime > last_ts: last_ts = int(st.st_mtime)
            except Exception: pass

    if last_ts <= 0: last_ts = now
    age_days = max(0, (now - last_ts) // 86400)
    if age_days < stale_days: continue

    disp = desktop_display_name(pkg_desktops.get(pkg, []))
    label = f"{disp} ({pkg})" if disp and disp.lower() != pkg.lower() else pkg
    out.append({
        "id": f"pacman:{pkg}", "name": label, "path": pkg,
        "detail": f"pacman · v{ver} · {desc[:70]}",
        "size": human(sz_bytes), "sizeBytes": sz_bytes,
        "ageDays": age_days, "lastUsed": time.strftime("%Y-%m-%d", time.localtime(last_ts)),
        "kind": "pacman"
    })

try:
    fp = subprocess.check_output(["flatpak", "list", "--app", "--columns=application,name,size"], text=True, stderr=subprocess.DEVNULL)
    for ln in fp.splitlines():
        cols = ln.split("\t")
        if len(cols) < 2: continue
        app_id, name = cols[0].strip(), cols[1].strip()
        sz_str = cols[2].strip() if len(cols) > 2 else "0 B"
        data_dir = os.path.join(home, ".var", "app", app_id)
        last_ts = 0
        if os.path.exists(data_dir):
            try: last_ts = int(os.stat(data_dir).st_mtime)
            except Exception: pass
        if last_ts <= 0: last_ts = now - stale_days * 86400
        age_days = max(0, (now - last_ts) // 86400)
        if age_days < stale_days: continue
        sz_b = parse_size(sz_str.replace("\xa0", " "))
        out.append({
            "id": f"flatpak:{app_id}", "name": name or app_id, "path": app_id,
            "detail": f"flatpak · {app_id}",
            "size": human(sz_b) if sz_b > 0 else sz_str, "sizeBytes": sz_b,
            "ageDays": age_days, "lastUsed": time.strftime("%Y-%m-%d", time.localtime(last_ts)),
            "kind": "flatpak"
        })
except Exception:
    pass

out.sort(key=lambda x: (-x["ageDays"], -x["sizeBytes"]))
print(json.dumps(out[:150]))
PYEOF
)
  fi

  local rows
  rows=$(filter_kept "$py_out")
  jq -cn --arg cat "$CATEGORY" --arg title "$title" --argjson items "$rows" --argjson kc "$kept_count" \
    --arg note "User-installed apps inactive for >= ${STALE_DAYS} days" \
    '{category:$cat, title:$title, note:$note, items:$items, keptCount:$kc, error:""}'
}

scan_docker_images() {
  local title="Stale docker images"
  command -v docker >/dev/null 2>&1 || emit_error "$title" "Docker is not installed."
  docker info >/dev/null 2>&1 || emit_error "$title" "Docker daemon is not running or inaccessible."

  local py_out
  py_out=$(python3 - "$now" <<'PYEOF'
import json, subprocess, sys, time
from datetime import datetime

now = int(sys.argv[1])

def parse_size(s):
    s = (s or "").split()[0].replace(",", "")
    if not s: return 0
    num, unit = "", ""
    for ch in s:
        if ch.isdigit() or ch == ".": num += ch
        else: unit += ch
    val = float(num or 0)
    u = unit.upper()
    if u.startswith("G"): return int(val * 1073741824)
    if u.startswith("M"): return int(val * 1048576)
    if u.startswith("K"): return int(val * 1024)
    return int(val)

def inspect_imgs(args):
    res = set()
    try:
        out = subprocess.check_output(args, text=True, stderr=subprocess.DEVNULL)
        for line in out.splitlines():
            if line.strip():
                try:
                    iid = subprocess.check_output(["docker", "image", "inspect", "--format", "{{.Id}}", line.strip()], text=True, stderr=subprocess.DEVNULL).strip()
                    res.add(iid)
                except Exception: pass
    except Exception: pass
    return res

running_imgs = inspect_imgs(["docker", "ps", "--no-trunc", "--format", "{{.Image}}"])
stopped_imgs = inspect_imgs(["docker", "ps", "-a", "--filter", "status=exited", "--filter", "status=created", "--filter", "status=dead", "--no-trunc", "--format", "{{.Image}}"])

try:
    raw = subprocess.check_output(["docker", "images", "--no-trunc", "--format", "{{.ID}}\t{{.Repository}}\t{{.Tag}}\t{{.Size}}\t{{.CreatedAt}}"], text=True, stderr=subprocess.DEVNULL)
except Exception:
    print("[]"); sys.exit(0)

seen, items = set(), []
for line in raw.splitlines():
    parts = line.split("\t")
    if len(parts) < 5: continue
    full_id, repo, tag, sz, created_at = parts
    if full_id in running_imgs: continue
    short_id = full_id.replace("sha256:", "")[:12]
    key = f"{short_id}:{repo}:{tag}"
    if key in seen: continue
    seen.add(key)

    ts = now
    try:
        dt_part = " ".join(created_at.split()[:2])
        ts = int(datetime.strptime(dt_part, "%Y-%m-%d %H:%M:%S").timestamp())
    except Exception: pass
    age_days = max(0, (now - ts) // 86400)
    is_dangling = (repo == "<none>" or tag == "<none>")
    status = "dangling" if is_dangling else ("used by stopped container" if full_id in stopped_imgs else "unused (no running container)")
    name = f"<dangling> ({short_id})" if is_dangling else f"{repo}:{tag}"
    items.append({
        "id": short_id, "name": name, "path": short_id,
        "detail": f"id: {short_id} · {status}",
        "size": sz, "sizeBytes": parse_size(sz),
        "ageDays": age_days, "lastUsed": time.strftime("%Y-%m-%d", time.localtime(ts)),
        "kind": "docker-image"
    })

items.sort(key=lambda x: (-x["sizeBytes"], -x["ageDays"]))
print(json.dumps(items[:200]))
PYEOF
)

  local rows
  rows=$(filter_kept "$py_out")
  jq -cn --arg cat "$CATEGORY" --arg title "$title" --argjson items "$rows" --argjson kc "$kept_count" \
    --arg note "Docker images not used by any running container" \
    '{category:$cat, title:$title, note:$note, items:$items, keptCount:$kc, error:""}'
}

scan_docker_containers() {
  local title="Stale docker containers"
  command -v docker >/dev/null 2>&1 || emit_error "$title" "Docker is not installed."
  docker info >/dev/null 2>&1 || emit_error "$title" "Docker daemon is not running or inaccessible."

  local py_out
  py_out=$(python3 - "$now" <<'PYEOF'
import json, subprocess, sys, time
from datetime import datetime

now = int(sys.argv[1])
try:
    ids = subprocess.check_output(
        ["docker", "ps", "-aq", "--filter", "status=exited", "--filter", "status=created", "--filter", "status=dead"],
        text=True, stderr=subprocess.DEVNULL
    ).split()
except Exception:
    print("[]"); sys.exit(0)

if not ids:
    print("[]"); sys.exit(0)

try:
    insp = json.loads(subprocess.check_output(["docker", "inspect", "--size"] + ids, text=True, stderr=subprocess.DEVNULL))
except Exception:
    insp = []

items = []
for c in insp:
    cid = (c.get("Id") or "")[:12]
    name = (c.get("Name") or "").lstrip("/") or cid
    image = (c.get("Config") or {}).get("Image") or "unknown"
    state = c.get("State") or {}
    status = state.get("Status") or "exited"
    fin = state.get("FinishedAt") or ""
    ref_time = fin if fin and not fin.startswith("0001") else (c.get("Created") or "")
    ts = now
    if ref_time:
        try: ts = int(datetime.strptime(ref_time.split(".")[0].rstrip("Z"), "%Y-%m-%dT%H:%M:%S").timestamp())
        except Exception: pass
    age_days = max(0, (now - ts) // 86400)
    sz_b = int(c.get("SizeRw") or 0) + int(c.get("SizeRootFs") or 0)
    if sz_b >= 1073741824: sz_h = f"{sz_b/1073741824:.1f} GB"
    elif sz_b >= 1048576: sz_h = f"{sz_b/1048576:.1f} MB"
    elif sz_b >= 1024: sz_h = f"{sz_b/1024:.1f} KB"
    else: sz_h = f"{sz_b} B"

    items.append({
        "id": cid, "name": name, "path": cid,
        "detail": f"id: {cid} · image: {image} · status: {status}",
        "size": sz_h, "sizeBytes": sz_b,
        "ageDays": age_days, "lastUsed": time.strftime("%Y-%m-%d", time.localtime(ts)),
        "kind": "docker-container"
    })

items.sort(key=lambda x: (-x["ageDays"], -x["sizeBytes"]))
print(json.dumps(items[:200]))
PYEOF
)

  local rows
  rows=$(filter_kept "$py_out")
  jq -cn --arg cat "$CATEGORY" --arg title "$title" --argjson items "$rows" --argjson kc "$kept_count" \
    --arg note "Stopped, exited, created, or dead Docker containers" \
    '{category:$cat, title:$title, note:$note, items:$items, keptCount:$kc, error:""}'
}

scan_docker_volumes() {
  local title="Stale Docker volumes & BuildKit cache"
  command -v docker >/dev/null 2>&1 || emit_error "$title" "Docker is not installed."
  docker info >/dev/null 2>&1 || emit_error "$title" "Docker daemon is not running or inaccessible."

  local py_out
  py_out=$(python3 - "$now" <<'PYEOF'
import json, subprocess, sys, time
from datetime import datetime

now = int(sys.argv[1])

def parse_size(s):
    s = (s or "").split()[0].replace(",", "")
    if not s: return 0
    num, unit = "", ""
    for ch in s:
        if ch.isdigit() or ch == ".": num += ch
        else: unit += ch
    val = float(num or 0)
    u = unit.upper()
    if u.startswith("G"): return int(val * 1073741824)
    if u.startswith("M"): return int(val * 1048576)
    if u.startswith("K"): return int(val * 1024)
    return int(val)

def human(b):
    if b >= 1073741824: return f"{b/1073741824:.1f} GB"
    if b >= 1048576: return f"{b/1048576:.1f} MB"
    if b >= 1024: return f"{b/1024:.1f} KB"
    return f"{b} B"

items = []

# 1) Dangling (unused) Docker volumes with exact sizes from docker system df -v
vol_sizes = {}
build_cache_size = 0
build_cache_reclaim = 0
try:
    dfv = subprocess.check_output(["docker", "system", "df", "-v", "--format", "{{json .}}"], text=True, stderr=subprocess.DEVNULL)
    data = json.loads(dfv)
    for v in (data.get("Volumes") or []):
        vol_sizes[v.get("Name", "")] = parse_size(v.get("Size", "0B"))
    for bc in (data.get("BuildCache") or []):
        if not bc.get("InUse", False):
            build_cache_size += parse_size(bc.get("Size", "0B"))
            build_cache_reclaim += 1
except Exception:
    # Fallback to docker system df
    try:
        df_lines = subprocess.check_output(["docker", "system", "df", "--format", "{{.Type}}\t{{.Size}}\t{{.Reclaimable}}"], text=True, stderr=subprocess.DEVNULL)
        for ln in df_lines.splitlines():
            parts = ln.split("\t")
            if len(parts) >= 2 and "Build Cache" in parts[0]:
                build_cache_size = parse_size(parts[1])
    except Exception:
        pass

if build_cache_size > 0:
    items.append({
        "id": "docker-buildcache",
        "name": "Docker BuildKit Cache",
        "path": "docker-buildcache",
        "detail": f"Unused BuildKit layers ({build_cache_reclaim or 'multiple'} entries) · safe prune keeps recent 1 GB",
        "size": human(build_cache_size),
        "sizeBytes": build_cache_size,
        "ageDays": 0,
        "lastUsed": time.strftime("%Y-%m-%d", time.localtime(now)),
        "kind": "docker-buildcache"
    })

try:
    dangling = subprocess.check_output(["docker", "volume", "ls", "-q", "-f", "dangling=true"], text=True, stderr=subprocess.DEVNULL).splitlines()
except Exception:
    dangling = []

if dangling:
    try:
        insp = json.loads(subprocess.check_output(["docker", "volume", "inspect"] + dangling, text=True, stderr=subprocess.DEVNULL))
    except Exception:
        insp = []
    for v in insp:
        vname = v.get("Name", "")
        if not vname: continue
        driver = v.get("Driver", "local")
        created = v.get("CreatedAt", "")
        ts = now
        if created:
            try: ts = int(datetime.strptime(created[:19], "%Y-%m-%dT%H:%M:%S").timestamp())
            except Exception: pass
        age_days = max(0, (now - ts) // 86400)
        sz_b = vol_sizes.get(vname, 0)
        disp = vname[:24] + "..." if len(vname) > 28 else vname
        items.append({
            "id": f"vol:{vname}",
            "name": disp,
            "path": vname,
            "detail": f"dangling volume · driver: {driver} · full: {vname}",
            "size": human(sz_b),
            "sizeBytes": sz_b,
            "ageDays": age_days,
            "lastUsed": time.strftime("%Y-%m-%d", time.localtime(ts)),
            "kind": "docker-volume"
        })

items.sort(key=lambda x: (-x["sizeBytes"], -x["ageDays"]))
print(json.dumps(items[:200]))
PYEOF
)

  local rows
  rows=$(filter_kept "$py_out")
  jq -cn --arg cat "$CATEGORY" --arg title "$title" --argjson items "$rows" --argjson kc "$kept_count" \
    --arg note "Unused Docker volumes and reclaimable BuildKit cache" \
    '{category:$cat, title:$title, note:$note, items:$items, keptCount:$kc, error:""}'
}

scan_projects() {
  local title="Stale and not opened projects folders"
  local py_out
  py_out=$(python3 - "$STALE_DAYS" "$now" "$PROJECT_DIRS_CSV" <<'PYEOF'
import json, os, subprocess, sys, time

stale_days = int(sys.argv[1])
now = int(sys.argv[2])
dirs_csv = sys.argv[3]
home = os.path.expanduser("~")

roots = []
for raw in dirs_csv.split(","):
    p = os.path.expanduser(raw.strip())
    if p and os.path.isdir(p) and p not in roots:
        roots.append(p)
if not roots:
    for fb in ("Projects", "Work", "Code", "dev"):
        p = os.path.join(home, fb)
        if os.path.isdir(p): roots.append(p)

SKIP_NAMES = {"node_modules", ".git", ".venv", "venv", "__pycache__", "target", "dist", "build", ".next"}

def human(b):
    if b >= 1073741824: return f"{b/1073741824:.1f} GB"
    if b >= 1048576: return f"{b/1048576:.1f} MB"
    if b >= 1024: return f"{b/1024:.1f} KB"
    return f"{b} B"

def project_last_activity(proj_dir):
    newest = int(os.stat(proj_dir).st_mtime)
    if os.path.isdir(os.path.join(proj_dir, ".git")):
        try:
            ct = int(subprocess.check_output(["git", "-C", proj_dir, "log", "-1", "--format=%ct"], text=True, stderr=subprocess.DEVNULL).strip() or "0")
            if ct > newest: newest = ct
        except Exception: pass
    base_depth = proj_dir.rstrip(os.sep).count(os.sep)
    for cur, subdirs, files in os.walk(proj_dir):
        depth = cur.count(os.sep) - base_depth
        subdirs[:] = [d for d in subdirs if d not in SKIP_NAMES and not d.startswith(".")]
        if depth >= 3: subdirs[:] = []
        for fn in files[:200]:
            try:
                st = os.lstat(os.path.join(cur, fn))
                if st.st_mtime > newest: newest = int(st.st_mtime)
            except Exception: pass
    return newest

def dir_size_bytes(path):
    try: return int(subprocess.check_output(["du", "-sb", path], text=True, stderr=subprocess.DEVNULL).split()[0])
    except Exception: return 0

candidates = []
for r in roots:
    try: entries = sorted(os.scandir(r), key=lambda e: e.name.lower())
    except Exception: continue
    for e in entries:
        if e.is_dir(follow_symlinks=False) and not e.name.startswith("."):
            candidates.append(e.path)

items = []
for p in candidates[:120]:
    last_ts = project_last_activity(p)
    age_days = max(0, (now - last_ts) // 86400)
    if age_days < stale_days: continue
    sz_b = dir_size_bytes(p)
    is_git = os.path.isdir(os.path.join(p, ".git"))
    rel = p.replace(home, "~", 1) if p.startswith(home) else p
    items.append({
        "id": p, "name": os.path.basename(p), "path": p,
        "detail": f"{rel} · {'git repo' if is_git else 'folder'}",
        "size": human(sz_b), "sizeBytes": sz_b,
        "ageDays": age_days, "lastUsed": time.strftime("%Y-%m-%d", time.localtime(last_ts)),
        "kind": "project"
    })

items.sort(key=lambda x: (-x["ageDays"], -x["sizeBytes"]))
print(json.dumps(items[:150]))
PYEOF
)

  local rows
  rows=$(filter_kept "$py_out")
  jq -cn --arg cat "$CATEGORY" --arg title "$title" --argjson items "$rows" --argjson kc "$kept_count" \
    --arg note "Project folders in ${PROJECT_DIRS_CSV} untouched for >= ${STALE_DAYS} days" \
    '{category:$cat, title:$title, note:$note, items:$items, keptCount:$kc, error:""}'
}

scan_omarchy_plugins() {
  local title="Stale Omarchy plugins"
  local py_out
  py_out=$(python3 - "$STALE_DAYS" "$now" <<'PYEOF'
import json, os, subprocess, sys, time

stale_days = int(sys.argv[1])
now = int(sys.argv[2])
plugins_dir = os.path.expanduser("~/.config/omarchy/plugins")

def human(b):
    if b >= 1073741824: return f"{b/1073741824:.1f} GB"
    if b >= 1048576: return f"{b/1048576:.1f} MB"
    if b >= 1024: return f"{b/1024:.1f} KB"
    return f"{b} B"

def dir_size(p):
    try: return int(subprocess.check_output(["du", "-sb", p], text=True, stderr=subprocess.DEVNULL).split()[0])
    except Exception: return 0

try:
    plist = json.loads(subprocess.check_output(["omarchy", "plugin", "list", "--json"], text=True, stderr=subprocess.DEVNULL))
except Exception:
    print("[]"); sys.exit(0)

items = []
for p in plist:
    if p.get("firstParty", False):
        continue
    pid = p.get("id", "")
    if not pid or pid in ("usv.stale-bot", "io.github.youssofashraf.stale-bot", "io.github.youssofashraf.omarchy-bot"):
        continue
    pdir = os.path.join(plugins_dir, pid)
    if not os.path.isdir(pdir):
        continue

    enabled = bool(p.get("enabled", False))
    active = bool(p.get("active", True))
    name = p.get("name") or pid
    kinds = ", ".join(p.get("kinds") or [])

    # Determine newest activity (git commit or file mtime)
    last_ts = int(os.stat(pdir).st_mtime)
    if os.path.isdir(os.path.join(pdir, ".git")):
        try:
            ct = int(subprocess.check_output(["git", "-C", pdir, "log", "-1", "--format=%ct"], text=True, stderr=subprocess.DEVNULL).strip() or "0")
            if ct > last_ts: last_ts = ct
        except Exception: pass
    for root_d, subdirs, files in os.walk(pdir):
        subdirs[:] = [d for d in subdirs if d != ".git"]
        for fn in files[:100]:
            try:
                mt = int(os.lstat(os.path.join(root_d, fn)).st_mtime)
                if mt > last_ts: last_ts = mt
            except Exception: pass

    age_days = max(0, (now - last_ts) // 86400)
    # Include disabled plugins, inactive (unloaded/unopened) plugins, OR plugins untouched >= stale_days
    if enabled and active and age_days < stale_days:
        continue

    sz_b = dir_size(pdir)
    if not enabled:
        status = "disabled"
    elif not active:
        status = f"inactive / not opened ({age_days}d)"
    else:
        status = f"enabled · untouched {age_days}d"
    items.append({
        "id": pid,
        "name": f"{name} ({pid})" if name != pid else pid,
        "path": pid,
        "revealPath": pdir,
        "detail": f"{status} · {kinds} · Remove disables, Permanent uninstalls",
        "size": human(sz_b),
        "sizeBytes": sz_b,
        "ageDays": age_days,
        "lastUsed": time.strftime("%Y-%m-%d", time.localtime(last_ts)),
        "kind": "omarchy-plugin"
    })

items.sort(key=lambda x: (0 if "disabled" in x["detail"] else 1, -x["ageDays"], -x["sizeBytes"]))
print(json.dumps(items[:150]))
PYEOF
)

  local rows
  rows=$(filter_kept "$py_out")
  jq -cn --arg cat "$CATEGORY" --arg title "$title" --argjson items "$rows" --argjson kc "$kept_count" \
    --arg note "Disabled or untouched (>= ${STALE_DAYS}d) third-party Omarchy plugins" \
    '{category:$cat, title:$title, note:$note, items:$items, keptCount:$kc, error:""}'
}

scan_build_artifacts() {
  local title="Stale project build artifacts"
  local py_out
  py_out=$(python3 - "$STALE_DAYS" "$now" "$PROJECT_DIRS_CSV" <<'PYEOF'
import json, os, subprocess, sys, time

stale_days = int(sys.argv[1])
now = int(sys.argv[2])
dirs_csv = sys.argv[3]
home = os.path.expanduser("~")

TARGET_DIRS = {"node_modules", "target", ".venv", "venv", "dist", "build", ".next", ".nuxt", ".turbo", "__pycache__", ".gradle", "vendor"}
roots = []
for raw in dirs_csv.split(","):
    p = os.path.expanduser(raw.strip())
    if p and os.path.isdir(p) and p not in roots:
        roots.append(p)
if not roots:
    for fb in ("Projects", "Work", "Code", "dev"):
        p = os.path.join(home, fb)
        if os.path.isdir(p): roots.append(p)

def human(b):
    if b >= 1073741824: return f"{b/1073741824:.1f} GB"
    if b >= 1048576: return f"{b/1048576:.1f} MB"
    if b >= 1024: return f"{b/1024:.1f} KB"
    return f"{b} B"

def dir_size(p):
    try: return int(subprocess.check_output(["du", "-sb", p], text=True, stderr=subprocess.DEVNULL).split()[0])
    except Exception: return 0

found = []
for r in roots:
    base_depth = r.rstrip(os.sep).count(os.sep)
    for cur, subdirs, _files in os.walk(r):
        depth = cur.count(os.sep) - base_depth
        if depth > 4:
            subdirs[:] = []
            continue
        keep_walk = []
        for d in subdirs:
            full = os.path.join(cur, d)
            if d in TARGET_DIRS:
                found.append(full)
            elif d != ".git" and not d.startswith("."):
                keep_walk.append(d)
        subdirs[:] = keep_walk

items = []
for p in found[:200]:
    try:
        st = os.stat(p)
        last_ts = int(st.st_mtime)
    except Exception:
        continue
    sz_b = dir_size(p)
    if sz_b < 5 * 1048576:  # skip tiny <5 MB artifacts to stay high-signal
        continue
    age_days = max(0, (now - last_ts) // 86400)
    # Include if older than stale_days OR large (> 150 MB)
    if age_days < stale_days and sz_b < 150 * 1048576:
        continue
    parent_name = os.path.basename(os.path.dirname(p))
    art_name = os.path.basename(p)
    rel = p.replace(home, "~", 1) if p.startswith(home) else p
    items.append({
        "id": p,
        "name": f"{parent_name} / {art_name}",
        "path": p,
        "detail": f"{rel} · rebuildable artifact (source code untouched)",
        "size": human(sz_b),
        "sizeBytes": sz_b,
        "ageDays": age_days,
        "lastUsed": time.strftime("%Y-%m-%d", time.localtime(last_ts)),
        "kind": "artifact"
    })

items.sort(key=lambda x: (-x["sizeBytes"], -x["ageDays"]))
print(json.dumps(items[:150]))
PYEOF
)

  local rows
  rows=$(filter_kept "$py_out")
  jq -cn --arg cat "$CATEGORY" --arg title "$title" --argjson items "$rows" --argjson kc "$kept_count" \
    --arg note "Rebuildable node_modules / target / .venv / dist folders (>= 5 MB)" \
    '{category:$cat, title:$title, note:$note, items:$items, keptCount:$kc, error:""}'
}

scan_dev_caches() {
  local title="Stale package & dev caches"
  local py_out
  py_out=$(python3 - "$now" <<'PYEOF'
import json, os, subprocess, sys, time

now = int(sys.argv[1])
home = os.path.expanduser("~")

def human(b):
    if b >= 1073741824: return f"{b/1073741824:.1f} GB"
    if b >= 1048576: return f"{b/1048576:.1f} MB"
    if b >= 1024: return f"{b/1024:.1f} KB"
    return f"{b} B"

def dir_size(p):
    try: return int(subprocess.check_output(["du", "-sb", p], text=True, stderr=subprocess.DEVNULL).split()[0])
    except Exception: return 0

# Known cache locations
CACHES = [
    ("cache:pacman", "Pacman package cache", "/var/cache/pacman/pkg", "pacman-cache", "Remove keeps last 2 versions (paccache); Permanent clears all"),
    ("cache:yay", "AUR cache (yay)", os.path.join(home, ".cache/yay"), "dir-cache", "AUR build & source cache"),
    ("cache:paru", "AUR cache (paru)", os.path.join(home, ".cache/paru"), "dir-cache", "AUR build & source cache"),
    ("cache:npm", "npm cache", os.path.join(home, ".npm/_cacache"), "dir-cache", "Node.js npm package cache"),
    ("cache:pnpm", "pnpm store", os.path.join(home, ".local/share/pnpm/store"), "dir-cache", "pnpm content-addressable store"),
    ("cache:bun", "Bun install cache", os.path.join(home, ".bun/install/cache"), "dir-cache", "Bun package cache"),
    ("cache:cargo", "Cargo registry cache", os.path.join(home, ".cargo/registry/cache"), "dir-cache", "Rust crate tarballs"),
    ("cache:pip", "pip cache", os.path.join(home, ".cache/pip"), "dir-cache", "Python pip wheel cache"),
    ("cache:uv", "uv cache", os.path.join(home, ".cache/uv"), "dir-cache", "Python uv package cache"),
    ("cache:go", "Go build cache", os.path.join(home, ".cache/go-build"), "dir-cache", "Go compiler build cache"),
    ("cache:mise", "mise downloads cache", os.path.join(home, ".cache/mise"), "dir-cache", "mise tool downloads cache"),
    ("cache:thumbnails", "Desktop thumbnails cache", os.path.join(home, ".cache/thumbnails"), "dir-cache", "Regenerated automatically"),
]

items = []
for cid, label, path, kind, desc in CACHES:
    if not os.path.isdir(path):
        continue
    sz_b = dir_size(path)
    if sz_b < 5 * 1048576:  # ignore tiny caches < 5 MB
        continue
    try: mt = int(os.stat(path).st_mtime)
    except Exception: mt = now
    age_days = max(0, (now - mt) // 86400)
    rel = path.replace(home, "~", 1) if path.startswith(home) else path
    items.append({
        "id": cid, "name": label, "path": path,
        "detail": f"{rel} · {desc}",
        "size": human(sz_b), "sizeBytes": sz_b,
        "ageDays": age_days, "lastUsed": time.strftime("%Y-%m-%d", time.localtime(mt)),
        "kind": kind
    })

# Ollama models (individual models so user can drop huge unused LLMs cleanly!)
ollama_blobs = os.path.join(home, ".ollama/models/blobs")
if os.path.isdir(ollama_blobs):
    try:
        ol = subprocess.check_output(["ollama", "list"], text=True, stderr=subprocess.DEVNULL).splitlines()
        for ln in ol[1:]:
            parts = ln.split()
            if len(parts) < 4: continue
            model_name = parts[0]
            sz_num, sz_unit = parts[2], parts[3]
            mult = {"B": 1, "KB": 1024, "MB": 1048576, "GB": 1073741824}.get(sz_unit.upper(), 1)
            sz_b = int(float(sz_num) * mult)
            items.append({
                "id": f"ollama:{model_name}",
                "name": f"Ollama model: {model_name}",
                "path": model_name,
                "revealPath": ollama_blobs,
                "detail": f"ollama · id {parts[1]} · runs 'ollama rm {model_name}'",
                "size": f"{sz_num} {sz_unit}",
                "sizeBytes": sz_b,
                "ageDays": 0,
                "lastUsed": " ".join(parts[4:]),
                "kind": "ollama-model"
            })
    except Exception:
        sz_b = dir_size(ollama_blobs)
        if sz_b >= 50 * 1048576:
            items.append({
                "id": "cache:ollama-blobs", "name": "Ollama model blobs", "path": ollama_blobs,
                "detail": "~/.ollama/models/blobs · local LLM weights",
                "size": human(sz_b), "sizeBytes": sz_b,
                "ageDays": 0, "lastUsed": time.strftime("%Y-%m-%d", time.localtime(now)),
                "kind": "dir-cache"
            })

items.sort(key=lambda x: -x["sizeBytes"])
print(json.dumps(items[:100]))
PYEOF
)

  local rows
  rows=$(filter_kept "$py_out")
  jq -cn --arg cat "$CATEGORY" --arg title "$title" --argjson items "$rows" --argjson kc "$kept_count" \
    --arg note "Reclaimable system/developer caches and local Ollama models (>= 5 MB)" \
    '{category:$cat, title:$title, note:$note, items:$items, keptCount:$kc, error:""}'
}

scan_downloads_trash() {
  local title="Stale Downloads & Trash"
  local py_out
  py_out=$(python3 - "$STALE_DAYS" "$now" <<'PYEOF'
import json, os, subprocess, sys, time

stale_days = int(sys.argv[1])
now = int(sys.argv[2])
home = os.path.expanduser("~")
dl_dir = os.path.join(home, "Downloads")
trash_dir = os.path.join(home, ".local/share/Trash/files")

def human(b):
    if b >= 1073741824: return f"{b/1073741824:.1f} GB"
    if b >= 1048576: return f"{b/1048576:.1f} MB"
    if b >= 1024: return f"{b/1024:.1f} KB"
    return f"{b} B"

def entry_size(p):
    if os.path.isfile(p) or os.path.islink(p):
        try: return os.lstat(p).st_size
        except Exception: return 0
    try: return int(subprocess.check_output(["du", "-sb", p], text=True, stderr=subprocess.DEVNULL).split()[0])
    except Exception: return 0

items = []

# 1) All items currently sitting in Trash (regardless of age)
if os.path.isdir(trash_dir):
    try:
        for e in os.scandir(trash_dir):
            p = e.path
            try: mt = int(e.stat(follow_symlinks=False).st_mtime)
            except Exception: mt = now
            sz_b = entry_size(p)
            age_days = max(0, (now - mt) // 86400)
            items.append({
                "id": p, "name": e.name, "path": p,
                "detail": "In Trash (~/.local/share/Trash) · ready to purge",
                "size": human(sz_b), "sizeBytes": sz_b,
                "ageDays": age_days, "lastUsed": time.strftime("%Y-%m-%d", time.localtime(mt)),
                "kind": "trash-item"
            })
    except Exception: pass

# 2) Items in ~/Downloads older than stale_days
if os.path.isdir(dl_dir):
    try:
        for e in os.scandir(dl_dir):
            if e.name.startswith("."): continue
            p = e.path
            try: st = e.stat(follow_symlinks=False)
            except Exception: continue
            mt = int(st.st_mtime)
            age_days = max(0, (now - mt) // 86400)
            if age_days < stale_days: continue
            sz_b = entry_size(p)
            kind_lbl = "folder" if e.is_dir(follow_symlinks=False) else "file"
            items.append({
                "id": p, "name": e.name, "path": p,
                "detail": f"~/Downloads · {kind_lbl}",
                "size": human(sz_b), "sizeBytes": sz_b,
                "ageDays": age_days, "lastUsed": time.strftime("%Y-%m-%d", time.localtime(mt)),
                "kind": "download-item"
            })
    except Exception: pass

items.sort(key=lambda x: (-x["sizeBytes"], -x["ageDays"]))
print(json.dumps(items[:200]))
PYEOF
)

  local rows
  rows=$(filter_kept "$py_out")
  jq -cn --arg cat "$CATEGORY" --arg title "$title" --argjson items "$rows" --argjson kc "$kept_count" \
    --arg note "Items in Trash plus ~/Downloads untouched for >= ${STALE_DAYS} days" \
    '{category:$cat, title:$title, note:$note, items:$items, keptCount:$kc, error:""}'
}

scan_custom() {
  local title="$CUSTOM_TITLE"
  if [ -z "$CUSTOM_CMD" ]; then
    emit_error "$title" "Custom scan command is empty."
  fi

  local py_out
  py_out=$(python3 - "$CUSTOM_CMD" "$now" <<'PYEOF'
import json, os, subprocess, sys, time

cmd = sys.argv[1]
now = int(sys.argv[2])

def human(b):
    if b >= 1073741824: return f"{b/1073741824:.1f} GB"
    if b >= 1048576: return f"{b/1048576:.1f} MB"
    if b >= 1024: return f"{b/1024:.1f} KB"
    return f"{b} B"

try:
    out = subprocess.check_output(["bash", "-lc", cmd], text=True, stderr=subprocess.STDOUT, timeout=30)
except Exception as e:
    print(json.dumps({"error": str(e), "items": []}))
    sys.exit(0)

out = out.strip()
if not out:
    print(json.dumps({"error": "", "items": []}))
    sys.exit(0)

# Accept JSON array OR newline-separated paths/lines (optional tab-separated: path\tdetail\tsizeBytes\tageDays)
items = []
try:
    parsed = json.loads(out)
    if isinstance(parsed, list):
        for idx, it in enumerate(parsed[:200]):
            if isinstance(it, dict):
                p = str(it.get("path") or it.get("id") or f"item-{idx}")
                items.append({
                    "id": str(it.get("id") or p),
                    "name": str(it.get("name") or os.path.basename(p) or p),
                    "path": p,
                    "detail": str(it.get("detail") or p),
                    "size": str(it.get("size") or human(int(it.get("sizeBytes") or 0))),
                    "sizeBytes": int(it.get("sizeBytes") or 0),
                    "ageDays": int(it.get("ageDays") or 0),
                    "lastUsed": str(it.get("lastUsed") or ""),
                    "kind": "custom"
                })
        print(json.dumps({"error": "", "items": items}))
        sys.exit(0)
except Exception:
    pass

for ln in out.splitlines()[:200]:
    ln = ln.strip()
    if not ln: continue
    parts = ln.split("\t")
    p = parts[0].strip()
    detail = parts[1].strip() if len(parts) > 1 else p
    sz_b = int(parts[2]) if len(parts) > 2 and parts[2].isdigit() else 0
    age_d = int(parts[3]) if len(parts) > 3 and parts[3].isdigit() else 0
    if os.path.exists(p):
        try:
            st = os.lstat(p)
            if sz_b == 0 and os.path.isfile(p): sz_b = st.st_size
            if age_d == 0: age_d = max(0, (now - int(st.st_mtime)) // 86400)
        except Exception: pass
    items.append({
        "id": p,
        "name": os.path.basename(p) or p,
        "path": p,
        "detail": detail,
        "size": human(sz_b) if sz_b > 0 else "—",
        "sizeBytes": sz_b,
        "ageDays": age_d,
        "lastUsed": "",
        "kind": "custom"
    })

print(json.dumps({"error": "", "items": items}))
PYEOF
)

  local err items_raw rows
  err=$(jq -r '.error // ""' <<<"$py_out")
  if [ -n "$err" ]; then
    emit_error "$title" "$err"
  fi
  items_raw=$(jq -c '.items // []' <<<"$py_out")
  rows=$(filter_kept "$items_raw")
  jq -cn --arg cat "$CATEGORY" --arg title "$title" --argjson items "$rows" --argjson kc "$kept_count" \
    --arg note "Custom bash scan: $CUSTOM_CMD" \
    '{category:$cat, title:$title, note:$note, items:$items, keptCount:$kc, error:""}'
}

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

run_stamped() {
  "$@" | python3 "$SCRIPT_DIR/safe_fs.py" stamp-scan
}

case "$CATEGORY" in
  large-files)       run_stamped scan_large_files ;;
  apps)              scan_apps ;;
  docker-images)     scan_docker_images ;;
  docker-containers) scan_docker_containers ;;
  docker-volumes)    scan_docker_volumes ;;
  projects)          run_stamped scan_projects ;;
  omarchy-plugins)   scan_omarchy_plugins ;;
  build-artifacts)   run_stamped scan_build_artifacts ;;
  dev-caches)        run_stamped scan_dev_caches ;;
  downloads-trash)   run_stamped scan_downloads_trash ;;
  dev-*|doc-*)       exec bash "$SCRIPT_DIR/dev_doctor.sh" scan "$CATEGORY" "$STALE_DAYS" "$PROJECT_DIRS_CSV" ;;
  custom:*)          run_stamped scan_custom ;;
  *)                 emit_error "Unknown category" "Unsupported stale category: $CATEGORY" ;;
esac
