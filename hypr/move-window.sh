#!/usr/bin/env bash
# Nudge floating windows by pixels; move tiled windows within their layout.
set -euo pipefail

step=40
direction=${1:?usage: move-window.sh l|r|u|d}
case "$direction" in
  l) delta="-$step 0" ;;
  r) delta="$step 0" ;;
  u) delta="0 -$step" ;;
  d) delta="0 $step" ;;
  *) echo "move-window.sh: invalid direction: $direction" >&2; exit 2 ;;
esac

active=$(hyprctl -j activewindow)
address=$(jq -r '.address // empty' <<<"$active")
[[ -n "$address" ]] || exit 0

if jq -e '.floating == true' <<<"$active" >/dev/null; then
  # End option parsing so a leftward delta such as -40 is passed as data.
  exec hyprctl -- dispatch movewindowpixel "$delta,address:$address"
else
  exec hyprctl dispatch movewindow "$direction"
fi
