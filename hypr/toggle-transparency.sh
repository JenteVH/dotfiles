#!/bin/sh
# Share the same HDR/SDR policy with the automatic monitor watcher.
exec /usr/bin/python3 "$HOME/.config/hypr/monitor-opacity.py" toggle
