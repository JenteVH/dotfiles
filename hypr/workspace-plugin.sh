#!/usr/bin/env bash
# Load the user-installed plugin built for this compositor's exact ABI.
set -euo pipefail

exec 9>"${XDG_RUNTIME_DIR:?}/hypr-workspace-plugin-${HYPRLAND_INSTANCE_SIGNATURE:?}.lock"
flock 9

plugins="$(hyprctl -j plugin list)"
if jq -e 'any(.[]; .name == "split-monitor-workspaces")' <<<"$plugins" >/dev/null; then
  exit 0
fi

version="$(hyprctl -j version)"
abi="$(jq -er '.abiHash' <<<"$version")"
plugin="${XDG_DATA_HOME:-$HOME/.local/share}/hyprland/plugins/$abi/split-monitor-workspaces.so"
if [[ ! -r "$plugin" ]]; then
  message="Workspace plugin needs rebuilding for Hyprland $(jq -r '.version' <<<"$version"). See ~/.config/hypr/README.md."
  printf '%s\n' "$message" >&2
  notify-send "Hyprland workspaces" "$message" || true
  exit 1
fi

hyprctl plugin load "$plugin"
