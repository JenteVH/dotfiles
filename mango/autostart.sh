#!/bin/bash
dbus-update-activation-environment --systemd WAYLAND_DISPLAY XDG_CURRENT_DESKTOP XDG_SESSION_TYPE
systemctl --user import-environment WAYLAND_DISPLAY XDG_CURRENT_DESKTOP XDG_SESSION_TYPE
/usr/lib/polkit-gnome/polkit-gnome-authentication-agent-1 &
sleep 1
systemctl --user restart noctalia-shell.service
