#!/usr/bin/env python3
"""Keep windows opaque by default; toggle HDR/SDR-aware transparency per monitor."""

import argparse
import fcntl
import json
import os
from pathlib import Path
import re
import select
import socket
import subprocess
import sys
import time


SDR_OPACITY = 0.95
HDR_OPACITY = 0.995
POLL_SECONDS = 2
DISPLAY_EVENTS = {b"monitoradded", b"monitoraddedv2", b"monitorremoved",
                  b"monitorremovedv2", b"configreloaded"}


def hyprctl(*args):
    return subprocess.check_output(["hyprctl", *args], text=True, timeout=3).strip()


def query(*args):
    return json.loads(hyprctl("-j", *args))


def transparent_opacities(monitor):
    opacity = (HDR_OPACITY
               if monitor.get("colorManagementPreset") in {"hdr", "hdredid"}
               else SDR_OPACITY)
    return (opacity,) * 3


def rule_name(name):
    if not re.fullmatch(r"[a-zA-Z0-9_.-]+", name):
        raise ValueError(f"Invalid monitor connector: {name!r}")
    return f"windowrule[monitor-transparency-{name}]"


def apply_rule(name, opacities):
    rule = rule_name(name)
    commands = [f"keyword {rule}:enable false"]
    if opacities is not None:
        values = " ".join(f"{value:g} override" for value in opacities)
        commands += [f"keyword {rule}:match:workspace m[{name}]",
                     f"keyword {rule}:opacity {values}",
                     f"keyword {rule}:enable true"]
    reply = hyprctl("--batch", "; ".join(commands))
    if reply.split() != ["ok"] * len(commands):
        raise RuntimeError(reply)


def representative_window(monitor):
    windows = [c for c in query("clients")
               if c.get("mapped") and c["monitor"] == monitor["id"]]
    return min(windows, default=None,
               key=lambda c: c["focusHistoryID"] if c["focusHistoryID"] >= 0 else float("inf"))


def window_opacity(client):
    selector = "address:" + client["address"]
    return (query("getprop", selector, "opacity")["opacity"],
            query("getprop", selector, "opacity_override")["opacity_override"])


def synchronize(previous, reset=False):
    monitors = query("monitors")
    current = {}
    for monitor in monitors:
        name = monitor["name"]
        identity = (monitor.get("description"), monitor.get("serial"))
        transparency = transparent_opacities(monitor)
        current[name] = (identity, transparency)
        if not reset and previous.get(name) == current[name]:
            continue
        values = (1.0,) * 3
        # Keep transparency enabled when this same display changes color mode.
        if not reset and name in previous and previous[name][0] == identity:
            client = representative_window(monitor)
            if client:
                opacity, override = window_opacity(client)
                if override and opacity < 0.999:
                    values = transparency
        apply_rule(name, values)
        print(f"{name}: {monitor.get('colorManagementPreset', 'srgb')} "
              f"opacity {values[0]:g}", flush=True)
    for name in previous.keys() - current.keys():
        apply_rule(name, None)
    return current


def toggle():
    monitor = next((m for m in query("monitors") if m.get("focused")), None)
    if monitor is None:
        return
    client = representative_window(monitor)
    if client is None:
        return
    opacity, override = window_opacity(client)
    effective = (opacity if override else
                 opacity * query("getoption", "decoration:active_opacity")["float"])
    values = (1.0,) * 3 if effective < 0.999 else transparent_opacities(monitor)
    apply_rule(monitor["name"], values)
    print(f"{monitor['name']}: opacity {values[0]:g}", flush=True)


def locked(action, *args, **kwargs):
    runtime = Path(os.environ["XDG_RUNTIME_DIR"])
    signature = os.environ["HYPRLAND_INSTANCE_SIGNATURE"]
    with (runtime / f"hypr-transparency-{signature}.lock").open("w") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        return action(*args, **kwargs)


def watch():
    runtime = Path(os.environ["XDG_RUNTIME_DIR"])
    signature = os.environ["HYPRLAND_INSTANCE_SIGNATURE"]
    with (runtime / f"hypr-opacity-watch-{signature}.lock").open("w") as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            return
        with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as events:
            events.connect(str(runtime / "hypr" / signature / ".socket2.sock"))
            previous, buffer = {}, b""
            reset, next_poll = True, 0
            while True:
                if time.monotonic() >= next_poll:
                    try:
                        previous = locked(synchronize, previous, reset=reset)
                        reset = False
                    except (OSError, ValueError, KeyError, RuntimeError, subprocess.SubprocessError) as error:
                        print(f"Opacity update deferred: {error}", file=sys.stderr, flush=True)
                    next_poll = time.monotonic() + POLL_SECONDS
                ready, _, _ = select.select([events], [], [], max(0, next_poll - time.monotonic()))
                if not ready:
                    continue
                data = events.recv(65536)
                if not data:
                    return
                buffer += data
                while b"\n" in buffer:
                    line, buffer = buffer.split(b"\n", 1)
                    event = line.split(b">>", 1)[0]
                    if event in DISPLAY_EVENTS:
                        reset |= event == b"configreloaded"
                        next_poll = 0


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=("watch", "toggle", "sync"))
    args = parser.parse_args()
    if args.action == "watch":
        watch()
    elif args.action == "toggle":
        locked(toggle)
    else:
        locked(synchronize, {}, reset=True)
