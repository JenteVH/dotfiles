#!/usr/bin/env bash
# Resize scrolling columns directly so they can grow past the viewport edge.
set -euo pipefail

case "${1:-}" in
  grow) column_delta=+0.1; pixel_delta='10% 0' ;;
  shrink) column_delta=-0.1; pixel_delta='-10% 0' ;;
  *) echo 'usage: resize-width.sh grow|shrink' >&2; exit 2 ;;
esac

active=$(hyprctl -j activewindow)
address=$(jq -r '.address // empty' <<<"$active")
[[ -n "$address" ]] || exit 0

if jq -e '.floating == false' <<<"$active" >/dev/null; then
  workspace_id=$(jq -er '.workspace.id' <<<"$active")
  layout=$(hyprctl -j workspaces | jq -r --argjson id "$workspace_id" '
    .[] | select(.id == $id) | .tiledLayout
  ')
  if [[ "$layout" == scrolling ]]; then
    exec hyprctl dispatch layoutmsg "colresize $column_delta"
  fi
fi

exec hyprctl -- dispatch resizeactive "$pixel_delta"
