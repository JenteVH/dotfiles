#!/usr/bin/env bash
# Toggle compositor opacity for every window, including focused/fullscreen ones.
set -euo pipefail

exec 9>"${XDG_RUNTIME_DIR:?}/hypr-transparency-${HYPRLAND_INSTANCE_SIGNATURE:?}.lock"
flock 9

# Read live state so the toggle also works after a config reload.
opacity="$(hyprctl -j getoption decoration:active_opacity | jq -er '
  .float | select(type == "number") | if . < 1 then "1" else "0.95" end
')"

hyprctl --batch "keyword decoration:active_opacity $opacity; keyword decoration:inactive_opacity $opacity; keyword decoration:fullscreen_opacity $opacity"
