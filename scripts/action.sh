#!/usr/bin/env bash
# Execute remove, remove-permanent, keep, clear-kept, preview-remove, preview-remove-permanent, or reveal.
# Usage: action.sh <category> <action> <json_items_payload> [custom_remove_cmd] [custom_perm_cmd]
# Outputs JSON: { ok, succeeded: [id...], failed: [{id, error}...], commands: [str...], freedBytes: int, summary }

set -u

CATEGORY="${1:-}"
ACTION="${2:-}"
PAYLOAD="${3:-[]}"
CUSTOM_REM_CMD="${4:-}"
CUSTOM_PERM_CMD="${5:-}"

STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/omarchy/stale-bot"
KEPT_FILE="$STATE_DIR/kept.tsv"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
mkdir -p "$STATE_DIR"

HOME_REAL=$(realpath -m "$HOME")

if [ "$ACTION" = "clear-kept" ]; then
  if [ -f "$KEPT_FILE" ]; then
    tmp=$(mktemp)
    awk -F'\t' -v cat="$CATEGORY" '$1 != cat' "$KEPT_FILE" > "$tmp" && mv "$tmp" "$KEPT_FILE"
  fi
  jq -cn --arg msg "Restored kept items for $CATEGORY" \
    '{ok:true, succeeded:[], failed:[], commands:[], freedBytes:0, summary:$msg}'
  exit 0
fi

# Delegate Dev & Doctor actions (except keep/clear-kept/reveal which are shared)
case "$CATEGORY" in
  dev-*|doc-*)
    if [ "$ACTION" != "keep" ] && [ "$ACTION" != "reveal" ]; then
      exec bash "$SCRIPT_DIR/dev_doctor.sh" action "$CATEGORY" "$ACTION" "$PAYLOAD"
    fi
    ;;
esac

is_safe_home_path() {
  local raw="$1"
  [ -n "$raw" ] || return 1
  local resolved
  resolved=$(realpath -m "$raw" 2>/dev/null) || return 1
  [ "$resolved" != "$HOME_REAL" ] || return 1
  case "$resolved" in
    "$HOME_REAL"/*) return 0 ;;
    *) return 1 ;;
  esac
}

# Open / Reveal item location in file manager without deleting anything
if [ "$ACTION" = "reveal" ]; then
  target=$(jq -r '.[0].revealPath // .[0].path // ""' <<<"$PAYLOAD" 2>/dev/null)
  if [ -n "$target" ] && [ -e "$target" ]; then
    if [ -d "$target" ]; then
      open_dir="$target"
    else
      open_dir=$(dirname "$target")
    fi
    nohup xdg-open "$open_dir" >/dev/null 2>&1 &
    jq -cn --arg msg "Opened $open_dir" '{ok:true, succeeded:[], failed:[], commands:[], freedBytes:0, summary:$msg}'
  else
    jq -cn --arg msg "No filesystem path to reveal for this item." '{ok:false, succeeded:[], failed:[], commands:[], freedBytes:0, summary:$msg}'
  fi
  exit 0
fi

# Build exact bash command preview for selected items
build_preview_command() {
  local cat="$1" act="$2" path="$3" kind="$4"
  local qpath
  qpath=$(printf '%q' "$path")
  case "$cat" in
    large-files|projects|build-artifacts)
      if [ "$act" = "remove" ]; then echo "gio trash -- $qpath"
      else echo "rm -rf -- $qpath"; fi ;;
    downloads-trash)
      if [ "$kind" = "trash-item" ] || [ "$act" = "remove-permanent" ]; then
        echo "rm -rf -- $qpath"
      else
        echo "gio trash -- $qpath"
      fi ;;
    docker-containers)
      if [ "$act" = "remove" ]; then echo "docker rm -- $qpath"
      else echo "docker rm -f -v -- $qpath"; fi ;;
    docker-images)
      if [ "$act" = "remove" ]; then echo "docker rmi -- $qpath"
      else echo "docker rmi -f -- $qpath"; fi ;;
    docker-volumes)
      if [ "$kind" = "docker-buildcache" ]; then
        if [ "$act" = "remove" ]; then echo "docker builder prune -f --keep-storage=1GB"
        else echo "docker builder prune -af"; fi
      else
        if [ "$act" = "remove" ]; then echo "docker volume rm -- $qpath"
        else echo "docker volume rm -f -- $qpath"; fi
      fi ;;
    omarchy-plugins)
      if [ "$act" = "remove" ]; then echo "omarchy plugin disable $qpath"
      else echo "omarchy plugin remove $qpath --yes"; fi ;;
    dev-caches)
      if [ "$kind" = "pacman-cache" ]; then
        if [ "$act" = "remove" ]; then echo "pkexec paccache -rk2"
        else echo "pkexec pacman -Scc --noconfirm"; fi
      elif [ "$kind" = "ollama-model" ]; then
        echo "ollama rm $qpath"
      else
        if [ "$act" = "remove" ]; then echo "gio trash -- $qpath"
        else echo "rm -rf -- $qpath"; fi
      fi ;;
    apps)
      if [ "$kind" = "flatpak" ]; then
        if [ "$act" = "remove" ]; then echo "flatpak uninstall -y -- $qpath"
        else echo "flatpak uninstall -y --delete-data -- $qpath"; fi
      else
        if [ "$act" = "remove" ]; then echo "pkexec pacman -R --noconfirm -- $qpath"
        else echo "pkexec pacman -Rns --noconfirm -- $qpath"; fi
      fi ;;
    custom:*)
      if [ "$act" = "remove" ] && [ -n "$CUSTOM_REM_CMD" ]; then
        echo "${CUSTOM_REM_CMD//\{\}/$qpath}"
      elif [ "$act" = "remove-permanent" ] && [ -n "$CUSTOM_PERM_CMD" ]; then
        echo "${CUSTOM_PERM_CMD//\{\}/$qpath}"
      elif [ "$act" = "remove" ]; then
        echo "gio trash -- $qpath"
      else
        echo "rm -rf -- $qpath"
      fi ;;
    *) echo "# unsupported: $cat" ;;
  esac
}

mapfile -t ITEM_ROWS < <(jq -rc '.[] | [(.id // ""), (.path // ""), (.kind // ""), (.name // ""), (.sizeBytes // 0 | tostring)] | @tsv' <<<"$PAYLOAD" 2>/dev/null)

if [ "${#ITEM_ROWS[@]}" -eq 0 ]; then
  jq -cn '{ok:false, succeeded:[], failed:[], commands:[], freedBytes:0, summary:"No items selected."}'
  exit 0
fi

# Preview modes (dry-run — returns exact bash commands without executing anything)
if [ "$ACTION" = "preview-remove" ] || [ "$ACTION" = "preview-remove-permanent" ]; then
  real_act="${ACTION#preview-}"
  cmds='[]'
  for row in "${ITEM_ROWS[@]}"; do
    IFS=$'\t' read -r _id path kind _name _sz <<<"$row"
    c=$(build_preview_command "$CATEGORY" "$real_act" "$path" "$kind")
    cmds=$(jq -c --arg c "$c" '. + [$c]' <<<"$cmds")
  done
  jq -cn --argjson c "$cmds" '{ok:true, succeeded:[], failed:[], commands:$c, freedBytes:0, summary:"Command preview ready."}'
  exit 0
fi

succeeded='[]'
failed='[]'
freed_bytes=0

add_ok() {
  local id="$1" sz="${2:-0}"
  succeeded=$(jq -c --arg id "$id" '. + [$id]' <<<"$succeeded")
  case "$sz" in ''|*[!0-9]*) sz=0 ;; esac
  freed_bytes=$((freed_bytes + sz))
}
add_fail() {
  failed=$(jq -c --arg id "$1" --arg err "$2" '. + [{id:$id, error:$err}]' <<<"$failed")
}

# Handle Keep (universal)
if [ "$ACTION" = "keep" ]; then
  ts=$(date +%s)
  touch "$KEPT_FILE"
  for row in "${ITEM_ROWS[@]}"; do
    IFS=$'\t' read -r id _path _kind name _sz <<<"$row"
    [ -n "$id" ] || continue
    if ! grep -Fqx "$(printf '%s\t%s' "$CATEGORY" "$id")" <(cut -f1,2 "$KEPT_FILE" 2>/dev/null); then
      printf '%s\t%s\t%s\t%s\n' "$CATEGORY" "$id" "$ts" "${name//$'\t'/ }" >> "$KEPT_FILE"
    fi
    add_ok "$id" 0
  done
  n=$(jq 'length' <<<"$succeeded")
  jq -cn --argjson ok "$succeeded" --argjson fail "$failed" \
    --arg msg "Marked $n item(s) as Kept (hidden from future stale scans)." \
    '{ok:true, succeeded:$ok, failed:$fail, commands:[], freedBytes:0, summary:$msg}'
  exit 0
fi

pacman_pkgs=()
pacman_ids=()
pacman_sizes=()

for row in "${ITEM_ROWS[@]}"; do
  IFS=$'\t' read -r id path kind name sz <<<"$row"
  [ -n "$id" ] || continue

  case "$CATEGORY" in
    large-files|projects|build-artifacts)
      if ! is_safe_home_path "$path"; then
        add_fail "$id" "Refused: path is outside home directory"
        continue
      fi
      if [ ! -e "$path" ] && [ ! -L "$path" ]; then
        add_ok "$id" "$sz"; continue
      fi
      if [ "$ACTION" = "remove" ]; then
        if err=$(gio trash -- "$path" 2>&1); then add_ok "$id" "$sz"
        else add_fail "$id" "${err:-Failed to move to Trash}"; fi
      else
        if err=$(rm -rf -- "$path" 2>&1); then add_ok "$id" "$sz"
        else add_fail "$id" "${err:-Failed to permanently delete}"; fi
      fi
      ;;

    downloads-trash)
      if ! is_safe_home_path "$path"; then
        add_fail "$id" "Refused: path is outside home directory"
        continue
      fi
      if [ ! -e "$path" ] && [ ! -L "$path" ]; then
        add_ok "$id" "$sz"; continue
      fi
      if [ "$kind" = "trash-item" ] || [ "$ACTION" = "remove-permanent" ]; then
        # Also remove matching .trashinfo file if purging from Trash
        if err=$(rm -rf -- "$path" 2>&1); then
          if [ "$kind" = "trash-item" ]; then
            tinfo="$HOME_REAL/.local/share/Trash/info/$(basename "$path").trashinfo"
            [ -f "$tinfo" ] && rm -f -- "$tinfo" 2>/dev/null || true
          fi
          add_ok "$id" "$sz"
        else
          add_fail "$id" "${err:-Failed to delete}"
        fi
      else
        if err=$(gio trash -- "$path" 2>&1); then add_ok "$id" "$sz"
        else add_fail "$id" "${err:-Failed to move to Trash}"; fi
      fi
      ;;

    docker-containers)
      if [[ ! "$path" =~ ^[a-f0-9]{12,64}$ ]]; then
        add_fail "$id" "Invalid container ID"; continue
      fi
      if [ "$ACTION" = "remove" ]; then
        if err=$(docker rm -- "$path" 2>&1); then add_ok "$id" "$sz"
        else add_fail "$id" "$err"; fi
      else
        if err=$(docker rm -f -v -- "$path" 2>&1); then add_ok "$id" "$sz"
        else add_fail "$id" "$err"; fi
      fi
      ;;

    docker-images)
      if [[ ! "$path" =~ ^[a-f0-9]{12,64}$ ]]; then
        add_fail "$id" "Invalid image ID"; continue
      fi
      if [ "$ACTION" = "remove" ]; then
        if err=$(docker rmi -- "$path" 2>&1); then add_ok "$id" "$sz"
        else add_fail "$id" "$err"; fi
      else
        if err=$(docker rmi -f -- "$path" 2>&1); then add_ok "$id" "$sz"
        else add_fail "$id" "$err"; fi
      fi
      ;;

    docker-volumes)
      if [ "$kind" = "docker-buildcache" ]; then
        if [ "$ACTION" = "remove" ]; then
          if err=$(docker builder prune -f --keep-storage=1GB 2>&1); then add_ok "$id" "$sz"
          else add_fail "$id" "$err"; fi
        else
          if err=$(docker builder prune -af 2>&1); then add_ok "$id" "$sz"
          else add_fail "$id" "$err"; fi
        fi
      else
        if [[ ! "$path" =~ ^[A-Za-z0-9_.-]{1,128}$ ]]; then
          add_fail "$id" "Invalid volume name"; continue
        fi
        if [ "$ACTION" = "remove" ]; then
          if err=$(docker volume rm -- "$path" 2>&1); then add_ok "$id" "$sz"
          else add_fail "$id" "$err"; fi
        else
          if err=$(docker volume rm -f -- "$path" 2>&1); then add_ok "$id" "$sz"
          else add_fail "$id" "$err"; fi
        fi
      fi
      ;;

    omarchy-plugins)
      if [[ ! "$path" =~ ^[A-Za-z0-9_.-]{1,128}$ ]] || [ "$path" = "usv.stale-bot" ] || [ "$path" = "io.github.youssofashraf.stale-bot" ] || [ "$path" = "io.github.youssofashraf.omarchy-bot" ]; then
        add_fail "$id" "Invalid or protected plugin ID"; continue
      fi
      if [ "$ACTION" = "remove" ]; then
        if err=$(omarchy plugin disable "$path" 2>&1); then add_ok "$id" 0
        else add_fail "$id" "$err"; fi
      else
        if err=$(omarchy plugin remove "$path" --yes 2>&1); then add_ok "$id" "$sz"
        else add_fail "$id" "$err"; fi
      fi
      ;;

    dev-caches)
      if [ "$kind" = "pacman-cache" ]; then
        if [ "$ACTION" = "remove" ]; then
          if command -v paccache >/dev/null 2>&1; then
            if err=$(pkexec paccache -rk2 2>&1); then add_ok "$id" "$sz"
            else add_fail "$id" "$err"; fi
          else
            add_fail "$id" "paccache not installed"
          fi
        else
          if err=$(pkexec pacman -Scc --noconfirm 2>&1); then add_ok "$id" "$sz"
          else add_fail "$id" "$err"; fi
        fi
      elif [ "$kind" = "ollama-model" ]; then
        if [[ ! "$path" =~ ^[A-Za-z0-9._:/-]{1,128}$ ]]; then
          add_fail "$id" "Invalid Ollama model name"; continue
        fi
        if err=$(ollama rm "$path" 2>&1); then add_ok "$id" "$sz"
        else add_fail "$id" "$err"; fi
      else
        if ! is_safe_home_path "$path"; then
          add_fail "$id" "Refused: cache path outside home"; continue
        fi
        if [ "$ACTION" = "remove" ]; then
          if err=$(gio trash -- "$path" 2>&1); then add_ok "$id" "$sz"
          else add_fail "$id" "$err"; fi
        else
          if err=$(rm -rf -- "$path" 2>&1); then add_ok "$id" "$sz"
          else add_fail "$id" "$err"; fi
        fi
      fi
      ;;

    apps)
      if [ "$kind" = "flatpak" ]; then
        if [[ ! "$path" =~ ^[A-Za-z0-9._-]{3,128}$ ]]; then
          add_fail "$id" "Invalid Flatpak app ID"; continue
        fi
        if [ "$ACTION" = "remove" ]; then
          if err=$(flatpak uninstall -y -- "$path" 2>&1); then add_ok "$id" "$sz"
          else add_fail "$id" "$err"; fi
        else
          if err=$(flatpak uninstall -y --delete-data -- "$path" 2>&1); then add_ok "$id" "$sz"
          else add_fail "$id" "$err"; fi
        fi
      else
        if [[ ! "$path" =~ ^[A-Za-z0-9@._+-]{1,128}$ ]]; then
          add_fail "$id" "Invalid package name"; continue
        fi
        pacman_pkgs+=("$path")
        pacman_ids+=("$id")
        pacman_sizes+=("${sz:-0}")
      fi
      ;;

    custom:*)
      cmd_tpl=""
      if [ "$ACTION" = "remove" ] && [ -n "$CUSTOM_REM_CMD" ]; then cmd_tpl="$CUSTOM_REM_CMD"
      elif [ "$ACTION" = "remove-permanent" ] && [ -n "$CUSTOM_PERM_CMD" ]; then cmd_tpl="$CUSTOM_PERM_CMD"; fi
      if [ -n "$cmd_tpl" ]; then
        qpath=$(printf '%q' "$path")
        run_cmd="${cmd_tpl//\{\}/$qpath}"
        if err=$(bash -lc "$run_cmd" 2>&1); then add_ok "$id" "$sz"
        else add_fail "$id" "$err"; fi
      else
        if ! is_safe_home_path "$path"; then
          add_fail "$id" "Custom target needs a remove command or a home path"; continue
        fi
        if [ "$ACTION" = "remove" ]; then
          if err=$(gio trash -- "$path" 2>&1); then add_ok "$id" "$sz"
          else add_fail "$id" "$err"; fi
        else
          if err=$(rm -rf -- "$path" 2>&1); then add_ok "$id" "$sz"
          else add_fail "$id" "$err"; fi
        fi
      fi
      ;;

    *)
      add_fail "$id" "Unsupported category: $CATEGORY"
      ;;
  esac
done

if [ "${#pacman_pkgs[@]}" -gt 0 ]; then
  flags=(-R --noconfirm)
  [ "$ACTION" = "remove-permanent" ] && flags=(-Rns --noconfirm)
  if err=$(pkexec pacman "${flags[@]}" -- "${pacman_pkgs[@]}" 2>&1); then
    for i in "${!pacman_pkgs[@]}"; do
      pkg="${pacman_pkgs[$i]}"
      pid="${pacman_ids[$i]}"
      psz="${pacman_sizes[$i]}"
      if [ "$ACTION" = "remove-permanent" ]; then
        for sub in ".config/$pkg" ".cache/$pkg"; do
          target="$HOME_REAL/$sub"
          if [ -d "$target" ] && is_safe_home_path "$target"; then
            rm -rf -- "$target" 2>/dev/null || true
          fi
        done
      fi
      add_ok "$pid" "$psz"
    done
  else
    for pid in "${pacman_ids[@]}"; do
      add_fail "$pid" "${err:-Package removal failed or was cancelled}"
    done
  fi
fi

ok_n=$(jq 'length' <<<"$succeeded")
fail_n=$(jq 'length' <<<"$failed")

if [ "$ACTION" = "remove" ]; then
  verb="Removed"
  case "$CATEGORY" in
    large-files|projects|build-artifacts) verb="Moved to Trash" ;;
    omarchy-plugins) verb="Disabled" ;;
  esac
else
  verb="Permanently removed"
fi

if [ "$fail_n" -eq 0 ]; then
  summary="$verb $ok_n item(s)."
  ok_flag=true
elif [ "$ok_n" -eq 0 ]; then
  first_err=$(jq -r '.[0].error // "Action failed"' <<<"$failed")
  summary="Failed ($fail_n): $first_err"
  ok_flag=false
else
  summary="$verb $ok_n item(s), $fail_n failed."
  ok_flag=false
fi

jq -cn --argjson ok "$ok_flag" --argjson s "$succeeded" --argjson f "$failed" \
  --argjson fb "$freed_bytes" --arg msg "$summary" \
  '{ok:$ok, succeeded:$s, failed:$f, commands:[], freedBytes:$fb, summary:$msg}'
