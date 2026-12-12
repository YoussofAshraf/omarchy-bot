#!/usr/bin/env bash
# Persistent gamification stats (XP, Rank, Wardrobe unlocks, Daily Quests, Trophies,
# Live System Pulse, Favorites & Most-Used Tracking) + Biggest-Mess Sniffer.
# Usage:
#   stats.sh read [low_disk_gb]
#   stats.sh award <freed_bytes> <items_count> [combo] [boss_count] [event_type]
#   stats.sh pet
#   stats.sh launch <kind> <id> <label> [mode]
#   stats.sh toggle-fav <kind> <id> <label> [mode]
#   stats.sh sniff [min_mb] [stale_days] [project_dirs]

set -u

CMD="${1:-read}"
STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/omarchy/stale-bot"
STATS_FILE="$STATE_DIR/stats.json"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
mkdir -p "$STATE_DIR"

python3 - "$CMD" "$STATS_FILE" "$SCRIPT_DIR" "${2:-0}" "${3:-0}" "${4:-1}" "${5:-0}" "${6:-}" <<'PYEOF'
import datetime, json, os, shutil, subprocess, sys

cmd = sys.argv[1]
stats_file = sys.argv[2]
script_dir = sys.argv[3]
arg2 = sys.argv[4]
arg3 = sys.argv[5]
arg4 = sys.argv[6]
arg5 = sys.argv[7]
arg6 = sys.argv[8]

RANKS = [
    (0,    1, "Rookie Sweeper"),
    (150,  2, "Dust Buster"),
    (400,  3, "Turbo Vacuum"),
    (900,  4, "Disk Ninja"),
    (1800, 5, "Byte Hunter"),
    (3500, 6, "Cleanliness Legend"),
]

def rank_info(xp):
    lvl, name, cur_floor, nxt = 1, RANKS[0][2], 0, RANKS[1][0]
    for idx, (req, l, rname) in enumerate(RANKS):
        if xp >= req:
            lvl, name, cur_floor = l, rname, req
            nxt = RANKS[idx + 1][0] if idx + 1 < len(RANKS) else req + 2000
    return lvl, name, cur_floor, nxt

def human(b):
    if b >= 1073741824: return f"{b/1073741824:.1f} GB"
    if b >= 1048576: return f"{b/1048576:.1f} MB"
    if b >= 1024: return f"{b/1024:.1f} KB"
    return f"{int(b)} B"

def load():
    today_s = datetime.date.today().isoformat()
    base = {
        "xp": 0,
        "totalFreedBytes": 0,
        "totalCleanedItems": 0,
        "streakDays": 0,
        "lastCleanDate": "",
        "petCount": 0,
        "sessionBonus": 0,
        "totalLaunches": 0,
        "totalSprints": 0,
        "bossesDefeated": 0,
        "questDate": today_s,
        "todayFreedBytes": 0,
        "todaySprints": 0,
        "todayLaunches": 0,
        "claimedQuests": [],
        "favorites": [],       # list of {key, kind, id, label, mode}
        "usageCounts": {},     # key -> {kind, id, label, mode, count}
    }
    if os.path.isfile(stats_file):
        try:
            d = json.loads(open(stats_file).read())
            if isinstance(d, dict):
                base.update(d)
        except Exception:
            pass
    # Reset daily counters if calendar day changed
    if base.get("questDate") != today_s:
        base["questDate"] = today_s
        base["todayFreedBytes"] = 0
        base["todaySprints"] = 0
        base["todayLaunches"] = 0
        base["claimedQuests"] = []
    return base

def save(d):
    with open(stats_file, "w") as f:
        json.dump(d, f, indent=2)

def evaluate_quests(d):
    """Evaluate 3 daily quests and auto-award newly completed quests."""
    claimed = set(d.get("claimedQuests") or [])
    quests_spec = [
        {
            "id": "sweep_500mb",
            "title": "Sweep 500 MB today",
            "rewardXp": 150,
            "current": int(d.get("todayFreedBytes", 0)),
            "target": 500 * 1024 * 1024,
            "progressLabel": f"{human(int(d.get('todayFreedBytes', 0)))} / 500 MB",
        },
        {
            "id": "focus_sprint",
            "title": "Complete 1 Focus Sprint",
            "rewardXp": 100,
            "current": int(d.get("todaySprints", 0)),
            "target": 1,
            "progressLabel": f"{min(1, int(d.get('todaySprints', 0)))} / 1",
        },
        {
            "id": "launch_item",
            "title": "Launch 2 Plugins or Agents",
            "rewardXp": 50,
            "current": int(d.get("todayLaunches", 0)),
            "target": 2,
            "progressLabel": f"{min(2, int(d.get('todayLaunches', 0)))} / 2",
        },
    ]
    newly_completed = []
    bonus_xp = 0
    out_quests = []
    for q in quests_spec:
        done = q["current"] >= q["target"]
        if done and q["id"] not in claimed:
            claimed.add(q["id"])
            bonus_xp += q["rewardXp"]
            newly_completed.append(q["title"])
        pct = min(100, int(round((q["current"] / max(1, q["target"])) * 100)))
        out_quests.append({
            "id": q["id"],
            "title": q["title"],
            "rewardXp": q["rewardXp"],
            "done": done,
            "pct": pct,
            "progressLabel": q["progressLabel"],
        })
    if bonus_xp > 0:
        d["xp"] = int(d.get("xp", 0)) + bonus_xp
        d["claimedQuests"] = sorted(claimed)
    return out_quests, newly_completed, bonus_xp

def evaluate_trophies(d):
    freed = int(d.get("totalFreedBytes", 0))
    items = int(d.get("totalCleanedItems", 0))
    streak = int(d.get("streakDays", 0))
    launches = int(d.get("totalLaunches", 0))
    pets = int(d.get("petCount", 0))
    bosses = int(d.get("bossesDefeated", 0))
    return [
        {"id": "first_sweep", "name": "First Sweep",  "icon": "\u2726",     "desc": "Clean your first stale item", "unlocked": items >= 1},
        {"id": "gb_club",     "name": "1 GB Club",    "icon": "\U000F01B4", "desc": "Reclaim 1 GB lifetime",       "unlocked": freed >= 1073741824},
        {"id": "titan_10gb",  "name": "10 GB Titan",  "icon": "\u265B",     "desc": "Reclaim 10 GB lifetime",      "unlocked": freed >= 10 * 1073741824},
        {"id": "boss_slayer", "name": "Boss Slayer",  "icon": "\U000F0238", "desc": "Sweep a 1 GB+ BOSS hog",      "unlocked": bosses >= 1},
        {"id": "streak_3",    "name": "3-Day Streak", "icon": "\U000F051F", "desc": "Sweep 3 days in a row",       "unlocked": streak >= 3},
        {"id": "ai_pilot",    "name": "Power Pilot",  "icon": "\U000F0431", "desc": "Launch 3 plugins or agents",  "unlocked": launches >= 3},
        {"id": "best_friend", "name": "Best Friend",  "icon": "\u2665",     "desc": "Pet the bot 5 times",         "unlocked": pets >= 5},
    ]

def system_pulse(low_disk_gb=25):
    # RAM from /proc/meminfo
    mem_total = 1
    mem_avail = 1
    try:
        with open("/proc/meminfo") as f:
            for ln in f:
                if ln.startswith("MemTotal:"):
                    mem_total = max(1, int(ln.split()[1]) * 1024)
                elif ln.startswith("MemAvailable:"):
                    mem_avail = max(0, int(ln.split()[1]) * 1024)
    except Exception:
        pass
    mem_used = max(0, mem_total - mem_avail)
    ram_pct = int(round((mem_used / max(1, mem_total)) * 100))
    ram_used_gb = round(mem_used / (1024 ** 3), 1)
    ram_total_gb = round(mem_total / (1024 ** 3), 1)

    # CPU load percentage relative to logical cores
    cpu_pct = 0
    try:
        load1 = os.getloadavg()[0]
        cpus = max(1, os.cpu_count() or 1)
        cpu_pct = min(100, int(round((load1 / cpus) * 100)))
    except Exception:
        pass

    # Time of day bucket
    hr = datetime.datetime.now().hour
    if 5 <= hr < 12:
        tod = "morning"
    elif 12 <= hr < 17:
        tod = "afternoon"
    elif 17 <= hr < 22:
        tod = "evening"
    else:
        tod = "night"

    u = shutil.disk_usage(os.path.expanduser("~"))
    free_gb = int(u.free // (1024 ** 3))
    total_gb = max(1, int(u.total // (1024 ** 3)))

    alert_type = ""
    alert_text = ""
    if ram_pct >= 82:
        alert_type = "ram"
        alert_text = f"RAM is at {ram_pct}% ({ram_used_gb}/{ram_total_gb} GB) — hunt hogs?"
    elif low_disk_gb > 0 and free_gb <= low_disk_gb:
        alert_type = "disk"
        alert_text = f"Only {free_gb} GB free on disk — sniff biggest mess?"

    return {
        "ramPct": ram_pct,
        "ramUsedGb": ram_used_gb,
        "ramTotalGb": ram_total_gb,
        "cpuPct": cpu_pct,
        "timeOfDay": tod,
        "diskFreeGb": free_gb,
        "diskTotalGb": total_gb,
        "alertType": alert_type,
        "alertText": alert_text,
    }

def disk_score(d, free_gb, total_gb):
    free_pct = (free_gb / max(1, total_gb)) * 100.0
    base_score = min(82.0, free_pct * 2.1 + 22.0)
    bonus = min(18.0, d.get("streakDays", 0) * 3.0 + min(12.0, d.get("sessionBonus", 0)))
    return max(12, min(100, int(round(base_score + bonus))))

def build_quick_rail(d):
    """Return top 3 favorite / most-used plugins & agents for instant 1-click access."""
    favs = d.get("favorites") or []
    fav_keys = {f.get("key") for f in favs if isinstance(f, dict)}
    rail = []
    seen = set()
    for f in favs:
        if isinstance(f, dict) and f.get("key") and f["key"] not in seen:
            item = dict(f)
            item["starred"] = True
            rail.append(item)
            seen.add(f["key"])
    usage = list((d.get("usageCounts") or {}).values())
    usage.sort(key=lambda x: -int(x.get("count", 0)))
    for u in usage:
        k = u.get("key")
        if k and k not in seen:
            item = dict(u)
            item["starred"] = k in fav_keys
            rail.append(item)
            seen.add(k)
        if len(rail) >= 4:
            break
    return rail[:4], sorted(fav_keys)

def decorate(d, extra=None, low_disk_gb=25):
    quests, newly_done, q_xp = evaluate_quests(d)
    if q_xp > 0:
        save(d)
    lvl, rank, floor_xp, next_xp = rank_info(int(d.get("xp", 0)))
    pulse = system_pulse(low_disk_gb)
    score = disk_score(d, pulse["diskFreeGb"], pulse["diskTotalGb"])
    trophies = evaluate_trophies(d)
    unlocked_trophies = sum(1 for t in trophies if t["unlocked"])
    done_quests = sum(1 for q in quests if q["done"])
    quick_rail, fav_keys = build_quick_rail(d)

    out = {
        "xp": int(d.get("xp", 0)),
        "level": lvl,
        "rank": rank,
        "floorXp": floor_xp,
        "nextLevelXp": next_xp,
        "totalFreedBytes": int(d.get("totalFreedBytes", 0)),
        "totalFreedHuman": human(int(d.get("totalFreedBytes", 0))),
        "totalCleanedItems": int(d.get("totalCleanedItems", 0)),
        "streakDays": int(d.get("streakDays", 0)),
        "petCount": int(d.get("petCount", 0)),
        "diskFreeGb": pulse["diskFreeGb"],
        "diskTotalGb": pulse["diskTotalGb"],
        "diskCleanScore": score,
        "ramPct": pulse["ramPct"],
        "ramUsedGb": pulse["ramUsedGb"],
        "ramTotalGb": pulse["ramTotalGb"],
        "cpuPct": pulse["cpuPct"],
        "timeOfDay": pulse["timeOfDay"],
        "alertType": pulse["alertType"],
        "alertText": pulse["alertText"],
        "quests": quests,
        "questsDone": done_quests,
        "questsTotal": len(quests),
        "newlyCompletedQuests": newly_done,
        "questBonusXp": q_xp,
        "trophies": trophies,
        "trophiesUnlocked": unlocked_trophies,
        "trophiesTotal": len(trophies),
        "quickRail": quick_rail,
        "favoriteKeys": fav_keys,
    }
    if extra:
        out.update(extra)
    return out

if cmd == "sniff":
    min_mb = arg2 if arg2.isdigit() and int(arg2) > 0 else "100"
    stale_days = arg3 if arg3.isdigit() else "30"
    proj_dirs = arg4 or "~/Projects,~/Work"
    scan_sh = os.path.join(script_dir, "scan.sh")
    candidates = [
        ("docker-images", "Stale docker images"),
        ("dev-caches", "Stale package & dev caches"),
        ("downloads-trash", "Stale Downloads & Trash"),
        ("build-artifacts", "Stale project build artifacts"),
        ("docker-volumes", "Stale Docker volumes & BuildKit cache"),
        ("docker-containers", "Stale docker containers"),
        ("large-files", "Stale large files"),
        ("projects", "Stale and not opened projects folders"),
        ("omarchy-plugins", "Stale Omarchy plugins"),
    ]
    best = None
    for cat, label in candidates:
        try:
            raw = subprocess.check_output(
                ["bash", scan_sh, cat, min_mb, stale_days, proj_dirs],
                text=True, stderr=subprocess.DEVNULL, timeout=12
            )
            res = json.loads(raw)
            items = res.get("items") or []
            if not items:
                continue
            tot = sum(int(i.get("sizeBytes") or 0) for i in items)
            score = tot + len(items) * 5_000_000
            if best is None or score > best["score"]:
                best = {
                    "category": cat,
                    "title": res.get("title") or label,
                    "totalBytes": tot,
                    "totalHuman": human(tot),
                    "count": len(items),
                    "score": score,
                }
        except Exception:
            continue
    if best:
        print(json.dumps({"found": True, **{k: v for k, v in best.items() if k != "score"}}))
    else:
        print(json.dumps({"found": False, "category": "", "title": "", "totalBytes": 0, "totalHuman": "0 B", "count": 0}))
    sys.exit(0)

d = load()

if cmd == "award":
    freed = max(0, int(arg2)) if arg2.isdigit() else 0
    items_n = max(0, int(arg3)) if arg3.isdigit() else 0
    combo = max(1, min(5, int(arg4))) if arg4.isdigit() else 1
    boss_n = max(0, int(arg5)) if arg5.isdigit() else 0
    ev_type = arg6 or "clean"
    old_lvl = rank_info(int(d.get("xp", 0)))[0]

    base_xp = items_n * 25 + min(600, int(freed // (5 * 1024 * 1024)))
    if items_n > 0 and base_xp < 25:
        base_xp = 25
    combo_bonus = int(round(base_xp * (combo - 1) * 0.25))
    boss_bonus = boss_n * 200
    xp_gain = base_xp + combo_bonus + boss_bonus

    today = datetime.date.today()
    today_s = today.isoformat()
    last_s = d.get("lastCleanDate", "")
    if last_s != today_s:
        if last_s:
            try:
                prev = datetime.date.fromisoformat(last_s)
                d["streakDays"] = int(d.get("streakDays", 0)) + 1 if (today - prev).days == 1 else 1
            except Exception:
                d["streakDays"] = 1
        else:
            d["streakDays"] = 1
        d["lastCleanDate"] = today_s

    d["xp"] = int(d.get("xp", 0)) + xp_gain
    d["totalFreedBytes"] = int(d.get("totalFreedBytes", 0)) + freed
    d["todayFreedBytes"] = int(d.get("todayFreedBytes", 0)) + freed
    d["totalCleanedItems"] = int(d.get("totalCleanedItems", 0)) + items_n
    d["bossesDefeated"] = int(d.get("bossesDefeated", 0)) + boss_n
    if ev_type == "sprint":
        d["todaySprints"] = int(d.get("todaySprints", 0)) + 1
        d["totalSprints"] = int(d.get("totalSprints", 0)) + 1
    d["sessionBonus"] = min(15, int(d.get("sessionBonus", 0)) + max(2, items_n * 2))
    save(d)
    out = decorate(d, {"xpGained": xp_gain, "bossDefeated": boss_n > 0, "combo": combo})
    out["leveledUp"] = out["level"] > old_lvl
    print(json.dumps(out))

elif cmd == "pet":
    old_lvl = rank_info(int(d.get("xp", 0)))[0]
    d["petCount"] = int(d.get("petCount", 0)) + 1
    d["xp"] = int(d.get("xp", 0)) + 5
    save(d)
    out = decorate(d, {"xpGained": 5})
    out["leveledUp"] = out["level"] > old_lvl
    print(json.dumps(out))

elif cmd == "launch":
    kind = arg2 or "plugin"
    item_id = arg3 or ""
    label = arg4 or item_id
    mode = arg5 or ""
    if item_id:
        key = f"{kind}:{item_id}" + (f":{mode}" if mode else "")
        uc = d.get("usageCounts") or {}
        rec = uc.get(key) or {"key": key, "kind": kind, "id": item_id, "label": label, "mode": mode, "count": 0}
        rec["label"] = label
        rec["count"] = int(rec.get("count", 0)) + 1
        uc[key] = rec
        d["usageCounts"] = uc
        d["totalLaunches"] = int(d.get("totalLaunches", 0)) + 1
        d["todayLaunches"] = int(d.get("todayLaunches", 0)) + 1
        d["xp"] = int(d.get("xp", 0)) + 10
        save(d)
    print(json.dumps(decorate(d, {"xpGained": 10})))

elif cmd == "toggle-fav":
    kind = arg2 or "plugin"
    item_id = arg3 or ""
    label = arg4 or item_id
    mode = arg5 or ""
    if item_id:
        key = f"{kind}:{item_id}" + (f":{mode}" if mode else "")
        favs = [f for f in (d.get("favorites") or []) if isinstance(f, dict)]
        exists = any(f.get("key") == key for f in favs)
        if exists:
            favs = [f for f in favs if f.get("key") != key]
        else:
            favs.insert(0, {"key": key, "kind": kind, "id": item_id, "label": label, "mode": mode})
        d["favorites"] = favs[:12]
        save(d)
    print(json.dumps(decorate(d)))

else:
    low_gb = int(arg2) if arg2.isdigit() else 25
    print(json.dumps(decorate(d, low_disk_gb=low_gb)))
PYEOF
