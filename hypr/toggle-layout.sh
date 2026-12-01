#!/usr/bin/env bash
# Toggle the focused workspace between dwindle and scrolling.
set -euo pipefail

# Serialize rapid presses so each one sees the preceding layout change.
exec 9>"${XDG_RUNTIME_DIR:?}/hypr-toggle-layout-${HYPRLAND_INSTANCE_SIGNATURE:?}.lock"
flock 9

# An open scratchpad takes precedence over the regular workspace behind it.
workspace_id="$(hyprctl -j monitors | jq -er '
  .[] | select(.focused)
  | if .specialWorkspace.id != 0
    then .specialWorkspace.id
    else .activeWorkspace.id
    end
')"
workspace="$(hyprctl -j workspaces | jq -ce --argjson id "$workspace_id" '
  .[] | select(.id == $id)
')"
layout="$(jq -er '.tiledLayout' <<<"$workspace")"
selector="$(jq -er 'if .id < 0 then .name else (.id | tostring) end' <<<"$workspace")"

if [[ "$layout" == scrolling ]]; then
  next_layout=dwindle
else
  next_layout=scrolling
fi

# A runtime workspace rule leaves the global default and other workspaces alone.
# Reloading the config restores the configured layouts.
hyprctl keyword workspace "$selector, layout:$next_layout"
# Notify status bars even if no windows moved (for example, on an empty workspace).
exec hyprctl dispatch event workspace-layout
