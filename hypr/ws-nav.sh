#!/usr/bin/env bash
# Per-monitor workspace navigation by VISIBLE POSITION on the focused monitor.
#
# Why this exists: split-monitor-workspaces' `split-workspace N` is *block-based* — it
# always targets the focused monitor's assigned block (e.g. with monitor_priority the 3rd
# monitor owns workspaces 19-27), regardless of what's actually shown. When you unplug a
# monitor, its workspaces migrate onto the survivor but are NOT in the survivor's block, so
# split-workspace can't reach them and `Super+N` no longer matches the bar's Nth label.
#
# This helper instead navigates the workspaces *currently on the focused monitor*, sorted by
# id (== Noctalia's per-output label order). In normal multi-monitor use this is identical to
# split-workspace (a monitor only holds its own block); after a disconnect it correctly reaches
# the migrated workspaces too. The plugin still owns per-monitor workspace creation/persistence.
#
#   ws-nav.sh go N         focus the Nth workspace on the focused monitor
#   ws-nav.sh move N        move the active window to the Nth workspace (and follow it)
#   ws-nav.sh all N         focus the Nth workspace on every monitor, restoring monitor focus
#   ws-nav.sh next|prev     focus next/previous workspace on the focused monitor (wraps)
#   ws-nav.sh movenext|moveprev   move the active window to next/previous (wraps)
set -euo pipefail

mode="${1:?usage: ws-nav.sh go|move|all N | next|prev | movenext|moveprev}"

if [[ "$mode" = all ]]; then
  if [[ $# != 2 || ! $2 =~ ^[1-9]$ ]]; then
    echo "ws-nav.sh: all needs a workspace number from 1 to 9" >&2
    exit 2
  fi
  # Rapid presses must finish one monitor sequence before starting the next.
  exec 9>"${XDG_RUNTIME_DIR:?}/hypr-workspace-all-${HYPRLAND_INSTANCE_SIGNATURE:?}.lock"
  flock 9
fi

mons="$(hyprctl -j monitors)"
mon="$(jq '[.[] | select(.focused)][0].id' <<<"$mons")"
[[ "$mon" != null ]] || exit 0
workspaces="$(hyprctl -j workspaces)"

if [[ "$mode" = all ]]; then
  original="$(jq -r '.[] | select(.focused) | .name' <<<"$mons")"
  restore_focus() {
    hyprctl dispatch focusmonitor "$original" >/dev/null || true
  }
  trap restore_focus EXIT

  # Use the same visible positions as go/move, including migrated workspaces.
  # Clamp each monitor independently and visit the original monitor last.
  targets="$(jq -r --argjson monitors "$mons" --argjson n "$2" '
    [.[] | select(.id > 0)] as $workspaces
    | $monitors | sort_by(.focused)[]
    | . as $monitor
    | [$workspaces[] | select(.monitorID == $monitor.id)] | sort_by(.id)
    | select(length > 0)
    | .[([$n, length] | min) - 1].id as $workspace
    | [$monitor.name, $workspace] | @tsv
  ' <<<"$workspaces")"

  while IFS=$'\t' read -r output target; do
    [[ -n "$output" ]] || continue
    hyprctl dispatch focusmonitor "$output"
    hyprctl dispatch workspace "$target"
  done <<<"$targets"
  exit 0
fi

active="$(jq --argjson m "$mon" '.[] | select(.id==$m) | .activeWorkspace.id' <<<"$mons")"

# Workspace ids on the focused monitor, ascending (matches the bar's left-to-right order)
# Special workspaces (negative ids) must not shift the numbered shortcuts.
mapfile -t ids < <(jq --argjson m "$mon" '[.[] | select(.monitorID==$m and .id > 0)] | sort_by(.id)[].id' <<<"$workspaces")
count=${#ids[@]}
[ "$count" -eq 0 ] && exit 0

# Index of the currently-active workspace within that list
cur=0
for i in "${!ids[@]}"; do [ "${ids[$i]}" -eq "$active" ] && { cur=$i; break; }; done

case "$mode" in
  go|move)
    n="${2:?need a workspace number}"
    if [ "$n" -ge 1 ] && [ "$n" -le "$count" ]; then
      target="${ids[$((n-1))]}"
      if [[ "$mode" = move ]]; then
        hyprctl dispatch movetoworkspace "$target"
      else
        hyprctl dispatch workspace "$target"
      fi
    else
      # Asked for a position beyond what's on this monitor → let the plugin create the
      # Nth workspace in this monitor's block (keeps new workspaces monitor-local).
      if [[ "$mode" = move ]]; then
        hyprctl dispatch split-movetoworkspace "$n"
      else
        hyprctl dispatch split-workspace "$n"
      fi
    fi
    ;;
  next)     hyprctl dispatch workspace        "${ids[$(((cur+1)%count))]}" ;;
  prev)     hyprctl dispatch workspace        "${ids[$(((cur-1+count)%count))]}" ;;
  movenext) hyprctl dispatch movetoworkspace  "${ids[$(((cur+1)%count))]}" ;;
  moveprev) hyprctl dispatch movetoworkspace  "${ids[$(((cur-1+count)%count))]}" ;;
  *) echo "ws-nav.sh: unknown mode '$mode'" >&2; exit 1 ;;
esac
