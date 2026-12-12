# Omarchy Bot

An animated, keyboard-first **6-mode corner companion** for **Omarchy Quattro** — combining a Hyprland-tiled stale-file & cache sweeper, Dev Radar, System Doctor, Focus Buddy, universal Omarchy Plugin Launcher, and AI Agent Launcher (with an automatic Desktop vs CLI chooser) wrapped in a gamified desktop companion.

![Omarchy Bot hero preview](preview.png)

## Highlights

- **6 Modes, One Keybind (`SUPER + SHIFT + C`):** Switch instantly with `←` / `→` or `1`–`6`:
  1. **Sweep:** 10 built-in stale scanners (large files, unused apps, Docker images, Docker containers, Docker volumes & BuildKit cache, unopened project folders, inactive Omarchy plugins, build artifacts like `node_modules`/`target`/`.venv`, package & dev caches including Ollama/uv/npm/pnpm/cargo/go/pip/mise, Downloads & Trash) + custom bash targets + 1-click **Sniff biggest mess!** hunter.
  2. **Dev Radar:** Listening Ports (SIGTERM / SIGKILL / Open in browser), RAM & CPU Hogs, Running Docker Containers (Stop / Restart), Dirty & Unpushed Git Repos, and Merged Branches & Worktrees.
  3. **System Doctor:** Failed & Background systemd services, SHA-256 Duplicate Large Files, and System Health & Pending Updates.
  4. **Focus Buddy:** 15m / 25m / 50m Focus Sprint timer (`+100 XP`), hourly hydration/stretch reminders, and 1-click Quick Pinned Commands.
  5. **Plugins Launcher:** Open any installed Omarchy plugin (overlays, panels, menus, bar widgets) with `/` quick filter, `All` / `3rd` / `Core` chips, star favorites (`★`), and automatic enable-on-launch.
  6. **AI Agents Launcher:** Auto-discovers installed AI Desktop apps and CLI tools (Claude, T3 Code, Antigravity, Gemini, Codex, OpenCode, Cursor, Windsurf, Hermes, Ollama, Pi, Aider, Copilot, Goose, SurfSense, LM Studio, and more). When **both Desktop and CLI** are installed, presents a keyboard-navigable **Desktop App vs CLI Terminal** chooser (`1` / `2` or `←`/`→` + `Enter`).

![Omarchy Bot 6 modes showcase](docs/showcase-modes.png)

- **Native Hyprland-Tiled Results Window:** Opens in your active tiling / dwindle / scrolling layout while the bot stays in the corner saying *"here you are"* and tracking your cursor. Multi-select rows to **Remove**, **Remove permanently** (with inline confirmation + `Preview cmd` exact bash command drawer), or **Keep**. The results window stays open after every action until you close it, and closing it returns the bot to its menu.
- **Visual Target-Folder Picker:** Toggle scanned folders (`~/Projects`, `~/Work`, `~/Downloads`, etc.) or drill down into subdirectories right inside the results window — no manual path typing.
- **Addictive Companion Progression:**
  - **Live Animations:** Vacuum cleaner in hand on open, live eye/head cursor tracking, vacuum sweep & combo-pitched chimes on clean, confetti burst, rosy pet/poke interactions, live RAM/Disk stress alerts, and sleepy `zZz` idle.
  - **XP, Ranks, Daily Quests & Trophy Shelf:** Earn XP for every MB swept, `BOSS +200 XP` (1 GB+) hog cleared, combo chain (`x2`–`x5`), sprint completed, and agent launched.
  - **Unlockable Wardrobe & Personalities:** Unlock Cyber Shades (Lv.2), Cat Ears (Lv.3), Golden Crown (Lv.4), Wizard Hat (Lv.5), and Neon Halo + Golden Vacuum (Lv.6). Switch between **Buddy**, **Sarcastic Janitor**, **Cyber AI**, and **Zen** voices in `Edit me`.
  - **Universal Instant Search (`/`):** Fuzzy-jump across all scans, Dev/Doctor checks, Focus sprints (`25m`), installed plugins, and AI agents from one bar.
  - **Mini Pet Mode (`p`):** Collapse the bubble and pin the animated bot to any corner without stealing keyboard focus.

![Omarchy Bot wardrobe, universal search, and Mini Pet Mode](docs/showcase-customize.png)

## Installation

Install directly with the Omarchy CLI:

```bash
omarchy plugin add https://github.com/YoussofAshraf/omarchy-bot
omarchy restart shell
```

### Add a Hyprland Keybinding (Optional)

Omarchy Bot never modifies your Hyprland configuration automatically. To summon it with `SUPER + SHIFT + C`, add this line to `~/.config/hypr/bindings.lua` and run `hyprctl reload`:

```lua
o.bind("SUPER + SHIFT + C", "Omarchy Bot", { panel = "io.github.youssofashraf.omarchy-bot" })
```

You can also summon or toggle it directly from the terminal:

```bash
omarchy-shell shell toggle io.github.youssofashraf.omarchy-bot
```

## Keyboard Shortcuts

| Where | Keys | Action |
|---|---|---|
| Bot Hub | `←` / `→` / `Tab` or `1`–`6` | Switch between all 6 modes |
| Bot Hub | `↑` / `↓` or `j` / `k`, `Enter` | Navigate list & open/launch |
| Bot Hub | `/` | Universal instant search across all 6 modes |
| Bot Hub | `q` | Toggle Daily Quests & Trophy Shelf |
| Bot Hub | `p` | Pin to corner (**Mini Pet Mode**) |
| Bot Hub | `e` | Open **Edit me** (corner, size, wardrobe, voices, rules) |
| Agent Chooser | `←` / `→` or `1` / `2`, `Enter` | Choose **Desktop App** vs **CLI Terminal** (`Esc` back) |
| Results Window | `↑` / `↓`, `Space`, `Ctrl+A` | Navigate & multi-select rows |
| Results Window | `/`, `Ctrl+O`, `p`, `F5`, `Esc` | Filter, reveal folder, preview exact command, rescan, close |

## External Dependencies

**Required (included with Omarchy Quattro):**
- `omarchy-shell` / Quickshell (`qs`), `bash`, `python3`, `find`, `du`, `ps`, `ss`

**Optional (gracefully skipped when absent):**
- `docker` (for Docker images, containers, volumes, and live container management)
- `git` (for Dirty & Unpushed Git Repos and Merged Branches & Worktrees)
- `pacman` / `paccache` / `flatpak` (for unused app & package cache management)
- `systemctl` (for Failed & Background Services inspection and restarts)
- `pkexec` (polkit authentication prompt only when you explicitly confirm system package or system-service actions; the plugin never stores or touches passwords)
- `pw-play` / `paplay` (optional synthesized vacuum chime, toggleable in `Edit me`)
- `notify-send` (optional low-disk alerts and Focus Sprint completion notifications)
- `xdg-open`, `xdg-terminal-exec` (opening folders and launching CLI agents in a terminal)

## Permissions & Safety

- All destructive actions require explicit row selection; **Remove permanently** always requires inline confirmation, and **Preview cmd (`p`)** lets you inspect the exact bash command before running it.
- File and folder deletions never operate on raw pathnames: every scanned entry captures its `(dev, ino, entryType, parentDev, parentIno, mtimeNs, size)` identity fingerprint at scan time, and cleanup (`scripts/safe_fs.py`) traverses strictly from `$HOME` with `O_NOFOLLOW | O_DIRECTORY`, verifies the entry has not been replaced or modified since scan, and performs removal via pinned directory file descriptors (`unlinkat`, `rmdir`, and atomic non-replacing `renameat2(..., RENAME_NOREPLACE)` to FreeDesktop Trash that preserves existing orphaned Trash payloads and fails closed across filesystems).
- User settings are stored only in `~/.config/omarchy/stale-bot.json`, and state (kept items, XP, quests, trophies, favorites) in `~/.local/state/omarchy/stale-bot/`.
- No telemetry, no network calls, and no external downloads.

## Removal

```bash
omarchy plugin remove io.github.youssofashraf.omarchy-bot
omarchy restart shell
```

Optionally remove your keybinding from `~/.config/hypr/bindings.lua` and delete saved state/settings:

```bash
rm -rf ~/.config/omarchy/stale-bot.json ~/.local/state/omarchy/stale-bot ~/.cache/omarchy/stale-bot
```

## License

[MIT License](LICENSE)
