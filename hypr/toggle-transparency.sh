#!/usr/bin/env bash
# Toggle opacity for windows on the focused monitor, including future windows.
set -euo pipefail

exec 9>"${XDG_RUNTIME_DIR:?}/hypr-transparency-${HYPRLAND_INSTANCE_SIGNATURE:?}.lock"
flock 9

# Capture the monitor once, so moving focus during this command cannot change
# which output is affected. Monitor connector names are used in a rule selector.
monitor="$(hyprctl -j monitors | jq -cer '.[] | select(.focused) | {id, name}')"
monitor_id="$(jq -r '.id' <<< "$monitor")"
monitor_name="$(jq -r '.name' <<< "$monitor")"
[[ "$monitor_name" =~ ^[a-zA-Z0-9_.-]+$ ]] || exit 1

# Read the most recently focused window on this monitor, including inactive
# workspaces. No window means there is nothing to toggle yet. Reading the live
# rule and global multiplier keeps the toggle correct after config reloads.
address="$(hyprctl -j clients | jq -r --argjson monitor "$monitor_id" '
  [.[] | select(.monitor == $monitor and .mapped)]
  | sort_by(if .focusHistoryID >= 0 then .focusHistoryID else 2147483647 end)
  | .[0].address // empty
')"
[[ -n "$address" ]] || exit 0

window_opacity="$(hyprctl -j getprop "address:$address" opacity | jq -er '.opacity | select(type == "number")')"
window_override="$(hyprctl -j getprop "address:$address" opacity_override | jq -r '.opacity_override')"
base_opacity="$(hyprctl -j getoption decoration:active_opacity | jq -er '.float | select(type == "number")')"
opacity="$(jq -nr --argjson window "$window_opacity" --argjson override "$window_override" --argjson base "$base_opacity" '
  (if $override then $window else $window * $base end)
  | if . < 0.999 then "1" else "0.95" end
')"

# A named rule is replaced in place, so repeated toggles do not accumulate rules.
# Matching the workspace's monitor also covers new windows and window moves.
# Override all three states to avoid multiplying the global 0.95 a second time.
rule="windowrule[monitor-transparency-$monitor_name]"
reply="$(hyprctl --batch "keyword $rule:enable false; keyword $rule:match:workspace m[$monitor_name]; keyword $rule:opacity $opacity override $opacity override $opacity override; keyword $rule:enable true")"
if [[ "$(sed '/^[[:space:]]*$/d' <<< "$reply")" != $'ok\nok\nok\nok' ]]; then
  printf '%s\n' "$reply" >&2
  exit 1
fi
printf '%s: opacity %s\n' "$monitor_name" "$opacity"
