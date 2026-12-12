#!/usr/bin/env bash
# Background check for low disk space desktop notifications & scheduled bot reminders.
# Usage: monitor.sh <low_disk_gb> <schedule_mode>
#   low_disk_gb: 0 = disabled, >0 = notify when free space on $HOME falls below N GB
#   schedule_mode: off | daily | weekly
# Prints JSON: { notifyDisk: bool, summonBot: bool, freeGb: int, message: string }

set -u

LOW_DISK_GB="${1:-25}"
SCHEDULE_MODE="${2:-off}"
case "$LOW_DISK_GB" in ''|*[!0-9]*) LOW_DISK_GB=0 ;; esac

STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/omarchy/stale-bot"
STATE_FILE="$STATE_DIR/monitor.json"
mkdir -p "$STATE_DIR"

now=$(date +%s)
last_disk_notify=0
last_schedule_summon=0
if [ -f "$STATE_FILE" ]; then
  last_disk_notify=$(jq -r '.lastDiskNotify // 0' "$STATE_FILE" 2>/dev/null || echo 0)
  last_schedule_summon=$(jq -r '.lastScheduleSummon // 0' "$STATE_FILE" 2>/dev/null || echo 0)
fi

free_gb=$(df -BG --output=avail "$HOME" 2>/dev/null | tail -n 1 | tr -dc '0-9')
[ -n "$free_gb" ] || free_gb=999

notify_disk=false
summon_bot=false
msg=""

# 1) Low disk space desktop notification (rate-limited to once per 6 hours)
if [ "$LOW_DISK_GB" -gt 0 ] && [ "$free_gb" -lt "$LOW_DISK_GB" ]; then
  if [ $((now - last_disk_notify)) -ge 21600 ]; then
    notify_disk=true
    last_disk_notify="$now"
    msg="Only ${free_gb} GB free on disk (threshold: ${LOW_DISK_GB} GB). Press SUPER + SHIFT + C to summon Stale Bot."
    if command -v notify-send >/dev/null 2>&1; then
      notify-send -u normal -a "Stale Bot" -i drive-harddisk "Stale Bot: Low Disk Space" "$msg" 2>/dev/null || true
    fi
  fi
fi

# 2) Scheduled bot auto-summon (daily = 86400s, weekly = 604800s)
interval=0
case "$SCHEDULE_MODE" in
  daily)  interval=86400 ;;
  weekly) interval=604800 ;;
esac

if [ "$interval" -gt 0 ]; then
  if [ "$last_schedule_summon" -eq 0 ]; then
    # First time enabled: start counting from now instead of firing immediately
    last_schedule_summon="$now"
  elif [ $((now - last_schedule_summon)) -ge "$interval" ]; then
    summon_bot=true
    last_schedule_summon="$now"
  fi
fi

jq -cn --argjson d "$last_disk_notify" --argjson s "$last_schedule_summon" \
  '{lastDiskNotify:$d, lastScheduleSummon:$s}' > "$STATE_FILE"

jq -cn --argjson nd "$notify_disk" --argjson sb "$summon_bot" --argjson fg "$free_gb" --arg msg "$msg" \
  '{notifyDisk:$nd, summonBot:$sb, freeGb:$fg, message:$msg}'
