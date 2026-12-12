#!/usr/bin/env bash
# Plugin & AI Agent discovery + launcher backend for usv.stale-bot
# Usage:
#   launcher.sh list-plugins
#   launcher.sh open-plugin <plugin_id>
#   launcher.sh list-agents
#   launcher.sh open-agent <agent_id> <desktop|cli>

set -u

CMD="${1:-}"
ARG2="${2:-}"
ARG3="${3:-}"

python3 - "$CMD" "$ARG2" "$ARG3" <<'PYEOF'
import json, os, re, shlex, shutil, subprocess, sys, time

cmd = sys.argv[1] if len(sys.argv) > 1 else ""
arg2 = sys.argv[2] if len(sys.argv) > 2 else ""
arg3 = sys.argv[3] if len(sys.argv) > 3 else ""
home = os.path.expanduser("~")

# Ensure user/mise/omarchy bin paths are searchable even from minimal shell environments
EXTRA_PATHS = [
    os.path.join(home, ".local", "state", "omarchy", "agent-accounts", "bin"),
    os.path.join(home, ".local", "bin"),
    os.path.join(home, ".local", "share", "mise", "shims"),
    os.path.join(home, ".npm-global", "bin"),
    os.path.join(home, ".bun", "bin"),
    os.path.join(home, ".cargo", "bin"),
    "/usr/local/bin",
    "/usr/bin",
    "/bin",
]
cur_path = os.environ.get("PATH", "")
path_parts = [p for p in EXTRA_PATHS if os.path.isdir(p)] + [p for p in cur_path.split(":") if p]
seen_p = set()
merged_path = ":".join([p for p in path_parts if not (p in seen_p or seen_p.add(p))])
os.environ["PATH"] = merged_path

def which(bin_name):
    return shutil.which(bin_name, path=merged_path)

def run_out(args, timeout=4):
    try:
        r = subprocess.run(args, capture_output=True, text=True, timeout=timeout)
        return r.returncode, (r.stdout or "").strip(), (r.stderr or "").strip()
    except Exception as e:
        return 1, "", str(e)

def parse_desktop_file(fp):
    data = {}
    in_main = False
    try:
        with open(fp, "r", encoding="utf-8", errors="ignore") as f:
            for raw in f:
                line = raw.strip()
                if not line or line.startswith("#"):
                    continue
                if line.startswith("["):
                    in_main = (line == "[Desktop Entry]")
                    continue
                if in_main and "=" in line:
                    k, v = line.split("=", 1)
                    data[k.strip()] = v.strip()
    except Exception:
        return None
    if not data.get("Name") or not data.get("Exec"):
        return None
    if data.get("NoDisplay", "").lower() == "true" or data.get("Hidden", "").lower() == "true":
        return None
    data["_path"] = fp
    data["_file"] = os.path.basename(fp)
    return data

def clean_exec(exec_str):
    # Strip Freedesktop field codes (%u, %U, %f, %F, %i, %c, %k)
    cleaned = re.sub(r"\s+%[fFuUdDnNickvm]", "", exec_str or "").strip()
    return cleaned

def load_desktop_entries():
    entries = []
    seen_files = set()
    dirs = [
        os.path.join(home, ".local", "share", "applications"),
        "/usr/local/share/applications",
        "/usr/share/applications",
    ]
    for d in dirs:
        if not os.path.isdir(d):
            continue
        try:
            for fn in sorted(os.listdir(d)):
                if not fn.endswith(".desktop") or fn in seen_files:
                    continue
                fp = os.path.join(d, fn)
                if not os.path.isfile(fp):
                    continue
                parsed = parse_desktop_file(fp)
                if parsed:
                    seen_files.add(fn)
                    entries.append(parsed)
        except Exception:
            pass
    return entries

def get_ipc_methods():
    """Return {target_name: set(method_names)} from live omarchy-shell."""
    targets = {}
    omarchy_path = os.environ.get("OMARCHY_PATH") or "/usr/share/omarchy"
    rc, out, _ = run_out(["qs", "-p", os.path.join(omarchy_path, "shell"), "ipc", "show"], timeout=3)
    if rc != 0 or not out:
        return targets
    cur = None
    for ln in out.splitlines():
        m = re.match(r"^target\s+(\S+)", ln)
        if m:
            cur = m.group(1)
            targets.setdefault(cur, set())
            continue
        if cur:
            fm = re.match(r"^\s+function\s+([A-Za-z0-9_]+)\(", ln)
            if fm:
                targets[cur].add(fm.group(1))
    return targets

def spawn_detached(argv):
    subprocess.Popen(
        argv,
        stdin=subprocess.DEVNULL,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
        start_new_session=True,
        env=os.environ.copy(),
    )

# =========================================================================
# 1) OMARCHY PLUGINS: LIST & OPEN
# =========================================================================
def list_plugins():
    rc, out, err = run_out(["omarchy", "plugin", "list", "--json"], timeout=4)
    if rc != 0 or not out:
        print(json.dumps({"ok": False, "error": err or "Could not list plugins", "plugins": []}))
        return
    try:
        raw = json.loads(out)
    except Exception:
        print(json.dumps({"ok": False, "error": "Invalid plugin list JSON", "plugins": []}))
        return

    ipc = get_ipc_methods()
    plugins = []
    for p in raw:
        pid = p.get("id", "")
        if not pid or pid in ("io.github.youssofashraf.omarchy-bot", "io.github.youssofashraf.stale-bot", "usv.stale-bot"):
            continue
        kinds = p.get("kinds") or []
        if kinds == ["bar"]:
            continue
        enabled = bool(p.get("enabled", False))
        first_party = bool(p.get("firstParty", False))
        name = p.get("name") or pid

        methods = ipc.get(pid, set())
        has_ipc_open = any(m in methods for m in ("open", "toggle", "show"))
        has_ui = any(k in kinds for k in ("overlay", "panel", "menu", "bar-widget")) or has_ipc_open

        if "overlay" in kinds:
            kind_badge = "overlay"
            icon = "\U000F02C5"  # layers/overlay
        elif "panel" in kinds:
            kind_badge = "panel"
            icon = "\U000F05AF"  # window
        elif "menu" in kinds:
            kind_badge = "menu"
            icon = "\U000F035C"  # menu
        elif "bar-widget" in kinds:
            kind_badge = "widget"
            icon = "\U000F0431"  # puzzle
        else:
            kind_badge = "service"
            icon = "\U000F0493"  # cog

        # Friendly priority: UI-openable 3rd-party & enabled plugins first, pure services last
        sort_group = 0 if (enabled and has_ui and not first_party) else (
                     1 if (enabled and has_ui) else (
                     2 if (not enabled and has_ui) else 3))

        plugins.append({
            "id": pid,
            "name": name,
            "kinds": kinds,
            "kindBadge": kind_badge,
            "icon": icon,
            "enabled": enabled,
            "firstParty": first_party,
            "hasUi": has_ui,
            "hasIpcOpen": has_ipc_open,
            "sortGroup": sort_group,
        })

    plugins.sort(key=lambda x: (x["sortGroup"], x["name"].lower()))
    print(json.dumps({"ok": True, "plugins": plugins}))

def open_plugin(pid):
    if not re.match(r"^[A-Za-z0-9._-]+$", pid or ""):
        print(json.dumps({"ok": False, "summary": "Invalid plugin ID"}))
        return

    # Fetch metadata for this plugin
    rc, out, _ = run_out(["omarchy", "plugin", "list", "--json"], timeout=4)
    meta = None
    try:
        for p in json.loads(out or "[]"):
            if p.get("id") == pid:
                meta = p
                break
    except Exception:
        pass

    if not meta:
        print(json.dumps({"ok": False, "summary": f"Plugin not found: {pid}"}))
        return

    name = meta.get("name") or pid
    kinds = meta.get("kinds") or []
    was_disabled = not bool(meta.get("enabled", False))

    if was_disabled:
        run_out(["omarchy", "plugin", "enable", pid], timeout=6)
        time.sleep(0.35)

    # Special payloads for known plugins
    payload = "{}"
    if pid == "omarchy.menu":
        payload = '{"menu":"root"}'
    elif pid == "flux":
        payload = '{"page":"chat"}'
    elif pid == "mani4.linear-board":
        payload = '{"toggle":true}'

    # 1) Try native omarchy-shell shell summon (handles overlays, panels, menus, AND bar-widgets on bar!)
    if any(k in kinds for k in ("overlay", "panel", "menu", "bar-widget")):
        rc_s, out_s, _ = run_out(["omarchy-shell", "shell", "summon", pid, payload], timeout=3)
        if rc_s == 0 and out_s == "ok":
            extra = " (enabled first)" if was_disabled else ""
            print(json.dumps({"ok": True, "summary": f"Opened {name}{extra}", "dismiss": True}))
            return

    # 2) Try direct IPC target methods: open -> toggle -> show
    ipc = get_ipc_methods()
    methods = ipc.get(pid, set())
    for m in ("open", "toggle", "show"):
        if m in methods:
            rc_m, _, _ = run_out(["omarchy-shell", pid, m], timeout=3)
            if rc_m == 0:
                extra = " (enabled first)" if was_disabled else ""
                print(json.dumps({"ok": True, "summary": f"Opened {name}{extra}", "dismiss": True}))
                return

    # 3) Check if this plugin wraps a companion desktop binary (e.g. marciobbj.omapkg -> omapkg)
    short = pid.split(".")[-1]
    if short and which(short):
        spawn_detached([short])
        print(json.dumps({"ok": True, "summary": f"Launched {name}", "dismiss": True}))
        return

    # 4) Service-only or non-mounted bar-widget fallback:
    #    Check short service IPC names (nightlight, idle, notifications, media, etc.)
    if short in ipc:
        for m in ("toggle", "show", "open"):
            if m in ipc[short]:
                run_out(["omarchy-shell", short, m], timeout=3)
                print(json.dumps({"ok": True, "summary": f"Toggled {name}", "dismiss": True}))
                return

    # 5) Open plugin folder if third-party directory exists, else report enabled/service status
    user_dir = os.path.join(home, ".config", "omarchy", "plugins", pid)
    if os.path.isdir(user_dir):
        if was_disabled:
            print(json.dumps({"ok": True, "summary": f"Enabled {name} (background service)", "dismiss": False}))
        else:
            spawn_detached(["xdg-open", user_dir])
            print(json.dumps({"ok": True, "summary": f"{name} has no popup — opened plugin folder", "dismiss": False}))
        return

    print(json.dumps({
        "ok": True,
        "summary": f"{name} is a background service" + (" (now enabled)" if was_disabled else " (already active)"),
        "dismiss": False,
    }))

# =========================================================================
# 2) INSTALLED AI AGENTS: DISCOVER (DESKTOP + CLI) & LAUNCH
# =========================================================================
AGENT_CATALOG = [
    {
        "id": "claude",
        "name": "Claude",
        "icon": "\U000F06A9",
        "desktop_files": ["com.anthropic.Claude.desktop", "claude-desktop.desktop", "claude.desktop"],
        "desktop_bins": ["claude-desktop"],
        "cli_bins": ["claude"],
        "cli_label": "claude (Claude Code CLI)",
        "omarchy_agent": None,
    },
    {
        "id": "t3code",
        "name": "T3 Code",
        "icon": "\U000F018D",
        "desktop_files": ["t3code.desktop"],
        "desktop_bins": [],
        "cli_bins": ["t3"],
        "cli_label": "t3 (T3 Code CLI)",
        "omarchy_agent": None,
    },
    {
        "id": "antigravity",
        "name": "Antigravity",
        "icon": "\u2726",
        "desktop_files": ["antigravity.desktop", "com.google.Antigravity.desktop"],
        "desktop_bins": ["antigravity"],
        "cli_bins": ["agy"],
        "cli_label": "agy (Antigravity CLI)",
        "omarchy_agent": "agy",
    },
    {
        "id": "codex",
        "name": "Codex",
        "icon": "\U000F0169",
        "desktop_files": ["codex.desktop", "com.openai.Codex.desktop", "openai-codex.desktop"],
        "desktop_bins": ["codex-desktop"],
        "cli_bins": ["codex"],
        "cli_label": "codex (OpenAI Codex CLI)",
        "omarchy_agent": "codex",
    },
    {
        "id": "gemini",
        "name": "Gemini",
        "icon": "\u2726",
        "desktop_files": ["gemini.desktop", "google-gemini.desktop"],
        "desktop_bins": [],
        "cli_bins": ["gemini"],
        "cli_label": "gemini (Gemini CLI)",
        "omarchy_agent": None,
    },
    {
        "id": "opencode",
        "name": "OpenCode",
        "icon": "\U000F018D",
        "desktop_files": ["opencode.desktop", "ai.opencode.OpenCode.desktop"],
        "desktop_bins": ["opencode-desktop"],
        "cli_bins": ["opencode"],
        "cli_label": "opencode (OpenCode CLI)",
        "omarchy_agent": "opencode",
    },
    {
        "id": "cursor",
        "name": "Cursor",
        "icon": "\U000F018D",
        "desktop_files": ["cursor.desktop", "cursor-url-handler.desktop"],
        "desktop_bins": ["cursor"],
        "cli_bins": ["cursor-agent", "cursor"],
        "cli_label": "cursor-agent / cursor CLI",
        "omarchy_agent": None,
    },
    {
        "id": "windsurf",
        "name": "Windsurf",
        "icon": "\U000F018D",
        "desktop_files": ["windsurf.desktop"],
        "desktop_bins": ["windsurf"],
        "cli_bins": ["windsurf"],
        "cli_label": "windsurf CLI",
        "omarchy_agent": None,
    },
    {
        "id": "hermes",
        "name": "Hermes",
        "icon": "\U000F06A9",
        "desktop_files": ["hermes.desktop"],
        "desktop_bins": [],
        "cli_bins": ["hermes", "hermes-agent"],
        "cli_label": "hermes (Hermes Agent CLI)",
        "omarchy_agent": None,
    },
    {
        "id": "pi",
        "name": "Pi Agent",
        "icon": "\U000F018D",
        "desktop_files": [],
        "desktop_bins": [],
        "cli_bins": ["pi"],
        "cli_label": "pi (Pi Coding Agent CLI)",
        "omarchy_agent": None,
    },
    {
        "id": "ollama",
        "name": "Ollama",
        "icon": "\U000F01BC",
        "desktop_files": ["ollama.desktop"],
        "desktop_bins": [],
        "cli_bins": ["ollama"],
        "cli_label": "ollama (Local Models CLI)",
        "omarchy_agent": None,
    },
    {
        "id": "aider",
        "name": "Aider",
        "icon": "\U000F018D",
        "desktop_files": [],
        "desktop_bins": [],
        "cli_bins": ["aider"],
        "cli_label": "aider CLI",
        "omarchy_agent": None,
    },
    {
        "id": "copilot",
        "name": "GitHub Copilot",
        "icon": "\U000F02A4",
        "desktop_files": [],
        "desktop_bins": [],
        "cli_bins": ["copilot", "github-copilot-cli"],
        "cli_label": "copilot CLI",
        "omarchy_agent": None,
    },
    {
        "id": "amp",
        "name": "Amp",
        "icon": "\U000F018D",
        "desktop_files": ["amp.desktop"],
        "desktop_bins": [],
        "cli_bins": ["amp"],
        "cli_label": "amp CLI",
        "omarchy_agent": None,
    },
    {
        "id": "goose",
        "name": "Goose",
        "icon": "\U000F06A9",
        "desktop_files": ["goose.desktop"],
        "desktop_bins": ["goose-desktop"],
        "cli_bins": ["goose"],
        "cli_label": "goose CLI",
        "omarchy_agent": None,
    },
    {
        "id": "chatgpt",
        "name": "ChatGPT",
        "icon": "\U000F06A9",
        "desktop_files": ["chatgpt.desktop", "ChatGPT.desktop"],
        "desktop_bins": [],
        "cli_bins": [],
        "cli_label": "",
        "omarchy_agent": None,
    },
    {
        "id": "surfsense",
        "name": "SurfSense",
        "icon": "\U000F02D1",
        "desktop_files": ["surfsense-local.desktop", "surfsense.desktop"],
        "desktop_bins": ["surfsense"],
        "cli_bins": [],
        "cli_label": "",
        "omarchy_agent": None,
    },
    {
        "id": "lmstudio",
        "name": "LM Studio",
        "icon": "\U000F01BC",
        "desktop_files": ["lm-studio.desktop", "lmstudio.desktop"],
        "desktop_bins": ["lm-studio"],
        "cli_bins": ["lms"],
        "cli_label": "lms (LM Studio CLI)",
        "omarchy_agent": None,
    },
    {
        "id": "kimi",
        "name": "Kimi",
        "icon": "\u2726",
        "desktop_files": ["kimi.desktop"],
        "desktop_bins": [],
        "cli_bins": ["kimi"],
        "cli_label": "kimi CLI",
        "omarchy_agent": None,
    },
    {
        "id": "qwen",
        "name": "Qwen Code",
        "icon": "\u2726",
        "desktop_files": [],
        "desktop_bins": [],
        "cli_bins": ["qwen"],
        "cli_label": "qwen CLI",
        "omarchy_agent": None,
    },
]

def discover_agents():
    desktop_entries = load_desktop_entries()
    by_filename = {e["_file"].lower(): e for e in desktop_entries}
    known_ids = set()
    found = []

    for spec in AGENT_CATALOG:
        # 1) Detect Desktop App (excluding omarchy-agent-*.desktop which are terminal wrappers)
        desktop_cmd = ""
        desktop_label = ""
        for df in spec["desktop_files"]:
            entry = by_filename.get(df.lower())
            if entry:
                ex = clean_exec(entry.get("Exec", ""))
                # Ensure it's not a terminal wrapper or url-handler
                if ex and "omarchy-agent" not in ex and "open-url" not in ex and "url-handler" not in df.lower():
                    desktop_cmd = ex
                    desktop_label = entry.get("Name") or spec["name"]
                    break
        if not desktop_cmd:
            for db in spec["desktop_bins"]:
                p = which(db)
                if p:
                    desktop_cmd = shlex.quote(p)
                    desktop_label = f"{spec['name']} Desktop"
                    break

        # 2) Detect CLI tool
        cli_bin = ""
        cli_path = ""
        for cb in spec["cli_bins"]:
            p = which(cb)
            if p:
                cli_bin = cb
                cli_path = p
                break

        has_desktop = bool(desktop_cmd)
        has_cli = bool(cli_path)
        if not has_desktop and not has_cli:
            continue

        known_ids.add(spec["id"])
        # Build clean CLI command
        if has_cli:
            if spec["id"] == "ollama":
                cli_cmd = "ollama list; echo ''; echo 'Run a model with: ollama run <model>'; exec bash"
            elif spec["omarchy_agent"] and which("omarchy-agent"):
                cli_cmd = f"__omarchy_agent__:{spec['omarchy_agent']}"
            else:
                cli_cmd = f"{shlex.quote(cli_path)}; exec bash"
        else:
            cli_cmd = ""

        found.append({
            "id": spec["id"],
            "name": spec["name"],
            "icon": spec["icon"],
            "hasDesktop": has_desktop,
            "hasCli": has_cli,
            "desktopLabel": (desktop_label or f"{spec['name']} Desktop") if has_desktop else "",
            "desktopCmd": desktop_cmd,
            "cliLabel": (spec["cli_label"] or f"{cli_bin} CLI") if has_cli else "",
            "cliCmd": cli_cmd,
            "cliBin": cli_bin,
        })

    # Also auto-discover any extra omarchy-agent-*.desktop not already in catalog
    for e in desktop_entries:
        fn = e["_file"]
        m = re.match(r"^omarchy-agent-([a-z0-9_-]+)\.desktop$", fn, re.I)
        if not m:
            continue
        aid = m.group(1).lower()
        if aid in known_ids or any(a.get("cliBin") == aid for a in found):
            continue
        ex = clean_exec(e.get("Exec", ""))
        found.append({
            "id": aid,
            "name": e.get("Name") or aid.title(),
            "icon": "\U000F018D",
            "hasDesktop": False,
            "hasCli": True,
            "desktopLabel": "",
            "desktopCmd": "",
            "cliLabel": f"{aid} (Omarchy Agent CLI)",
            "cliCmd": f"__raw__:{ex}",
            "cliBin": aid,
        })

    # Sort: agents with BOTH Desktop + CLI first, then Desktop-only, then CLI-only, alphabetically within group
    found.sort(key=lambda a: (
        0 if (a["hasDesktop"] and a["hasCli"]) else (1 if a["hasDesktop"] else 2),
        a["name"].lower()
    ))
    return found

def list_agents():
    agents = discover_agents()
    print(json.dumps({"ok": True, "agents": agents}))

def open_agent(agent_id, mode):
    agents = discover_agents()
    target = next((a for a in agents if a["id"] == agent_id), None)
    if not target:
        print(json.dumps({"ok": False, "summary": f"Agent not found: {agent_id}"}))
        return

    if mode == "desktop" and target["hasDesktop"]:
        try:
            argv = shlex.split(target["desktopCmd"])
            spawn_detached(argv)
            print(json.dumps({"ok": True, "summary": f"Launched {target['name']} (Desktop)", "dismiss": True}))
            return
        except Exception as e:
            print(json.dumps({"ok": False, "summary": f"Failed to launch Desktop: {e}"}))
            return

    if mode == "cli" and target["hasCli"]:
        cli_cmd = target["cliCmd"]
        try:
            if cli_cmd.startswith("__omarchy_agent__:"):
                ag = cli_cmd.split(":", 1)[1]
                spawn_detached(["omarchy-agent", "--agent", ag, f"--app-id=org.omarchy.{ag}"])
            elif cli_cmd.startswith("__raw__:"):
                argv = shlex.split(cli_cmd.split(":", 1)[1])
                spawn_detached(argv)
            else:
                term = which("xdg-terminal-exec") or which("ghostty") or which("foot") or which("alacritty") or which("kitty")
                if not term:
                    print(json.dumps({"ok": False, "summary": "No terminal emulator found"}))
                    return
                if os.path.basename(term) == "xdg-terminal-exec":
                    spawn_detached([term, "bash", "-lc", cli_cmd])
                else:
                    spawn_detached([term, "-e", "bash", "-lc", cli_cmd])
            print(json.dumps({"ok": True, "summary": f"Opened {target['name']} (CLI)", "dismiss": True}))
            return
        except Exception as e:
            print(json.dumps({"ok": False, "summary": f"Failed to launch CLI: {e}"}))
            return

    print(json.dumps({"ok": False, "summary": f"{target['name']} does not have {mode} installed"}))

if cmd == "list-plugins":
    list_plugins()
elif cmd == "open-plugin":
    open_plugin(arg2)
elif cmd == "list-agents":
    list_agents()
elif cmd == "open-agent":
    open_agent(arg2, arg3)
else:
    print(json.dumps({"ok": False, "error": "Unknown command"}))
PYEOF
