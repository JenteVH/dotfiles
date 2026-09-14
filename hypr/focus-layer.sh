#!/usr/bin/env bash
# Focus the most recently used window in the other layout on this workspace.
set -euo pipefail

exec 9>"${XDG_RUNTIME_DIR:?}/hypr-focus-layer-${HYPRLAND_INSTANCE_SIGNATURE:?}.lock"
flock 9

active="$(hyprctl -j activewindow)"
[[ "$(jq -r '.address // empty' <<<"$active")" != "" ]] || exit 0
clients="$(hyprctl -j clients)"

target="$(jq -r --argjson active "$active" '
  [.[] | select(
    .workspace.id == $active.workspace.id
    and .floating != $active.floating
    and .mapped == true
    and .hidden != true
  )]
  # Zero is the most recent focus; -1 means the window has never been focused.
  | sort_by(if (.focusHistoryID // -1) < 0 then 2147483647 else .focusHistoryID end)
  | .[0].address // empty
' <<<"$clients")"

if [[ -n "$target" ]]; then
  hyprctl dispatch focuswindow "address:$target"
fi
