#!/usr/bin/env python3
"""Recover floating windows stranded by monitor reconnects, without changing focus."""

import argparse
import fcntl
import json
import os
from pathlib import Path
import select
import socket
import subprocess
import sys
import time


POLL_SECONDS = 2
SETTLE_SECONDS = 3
DISPLAY_EVENTS = {b"monitoradded", b"monitoraddedv2", b"monitorremoved",
                  b"monitorremovedv2", b"configreloaded", b"moveworkspacev2"}


def hyprctl(*args):
    return subprocess.check_output(["hyprctl", *args], text=True, timeout=3).strip()


def snapshot():
    return {name: json.loads(hyprctl("-j", name))
            for name in ("monitors", "workspaces", "clients")}


def identity(client):
    return client["address"], client["pid"]


def eligible(client):
    return (client.get("floating") and client.get("mapped")
            and not client.get("hidden") and not client.get("pinned")
            and not client.get("fullscreen") and client["workspace"]["id"] > 0)


def bounds(monitor):
    width, height = monitor["width"], monitor["height"]
    if monitor.get("transform", 0) % 2:
        width, height = height, width
    left, top, right, bottom = monitor.get("reserved", [0, 0, 0, 0])
    return (monitor["x"] + left, monitor["y"] + top,
            monitor["x"] + width / monitor["scale"] - right,
            monitor["y"] + height / monitor["scale"] - bottom)


def assigned_monitor(client, state):
    # The workspace is authoritative: client.monitor can be stale after hotplug.
    workspace = next((w for w in state["workspaces"]
                      if w["id"] == client["workspace"]["id"]), None)
    if workspace is None:
        return None
    return next((m for m in state["monitors"]
                 if m["id"] == workspace["monitorID"] and not m.get("disabled")
                 and m.get("dpmsStatus", True)), None)


def accessible(client, monitor):
    left, top, right, bottom = bounds(monitor)
    x, y = client["at"]
    width, height = client["size"]
    return (min(x + width, right) - max(x, left) >= min(width, 48)
            and min(y + height, bottom) - max(y, top) >= min(height, 32))


def topology(state):
    return tuple(sorted((m["id"], m["name"], m["x"], m["y"], m["width"],
                         m["height"], m["scale"], m.get("transform", 0),
                         m.get("disabled", False), m.get("dpmsStatus", True),
                         tuple(m.get("reserved", []))) for m in state["monitors"]))


def remember(state, previous):
    alive = {identity(c) for c in state["clients"]}
    saved = {key: value for key, value in previous.items() if key in alive}
    for client in state["clients"]:
        monitor = assigned_monitor(client, state)
        if not eligible(client) or monitor is None or not accessible(client, monitor):
            continue
        left, top, right, bottom = bounds(monitor)
        saved[identity(client)] = ((client["at"][0] - left) / (right - left),
                                   (client["at"][1] - top) / (bottom - top))
    return saved


def recovery_plan(state, saved):
    moves = []
    for client in state["clients"]:
        monitor = assigned_monitor(client, state)
        if not eligible(client) or monitor is None or accessible(client, monitor):
            continue
        left, top, right, bottom = bounds(monitor)
        width, height = client["size"]
        prior = saved.get(identity(client))
        if prior is None:
            x, y = (left + right - width) / 2, (top + bottom - height) / 2
        else:
            x, y = left + prior[0] * (right - left), top + prior[1] * (bottom - top)
        # Keep the top-left accessible even for windows larger than the screen.
        x = round(max(left + 8, min(x, right - width - 8)))
        y = round(max(top + 8, min(y, bottom - height - 8)))
        moves.append({"identity": identity(client), "workspace": client["workspace"]["id"],
                      "monitor": monitor["name"], "at": [x, y]})
    return moves


def repair(state, saved, dry_run=False):
    plan = recovery_plan(state, saved)
    if dry_run:
        print(json.dumps(plan, indent=2))
        return
    for move in plan:
        # Moving an emulator also moves its toolbar. Refresh before each dispatch
        # so linked windows do not get moved twice, and closed windows are skipped.
        current = snapshot()
        if topology(current) != topology(state):
            return
        client = next((c for c in current["clients"]
                       if identity(c) == move["identity"]), None)
        if client is None or not eligible(client) or client["workspace"]["id"] != move["workspace"]:
            continue
        monitor = assigned_monitor(client, current)
        if monitor is None or monitor["name"] != move["monitor"] or accessible(client, monitor):
            continue
        dx, dy = (move["at"][axis] - client["at"][axis] for axis in (0, 1))
        response = hyprctl("--", "dispatch", "movewindowpixel",
                           f"{dx} {dy},address:{client['address']}")
        if response != "ok":
            raise RuntimeError(response)
        print(f"Recovered {client['class']} {client['address']} on {monitor['name']} "
              f"to {move['at']}", flush=True)


class Recovery:
    def __init__(self):
        self.saved = {}
        self.previous_topology = None
        self.last_tick = None
        self.deadline = None
        self.passes = 0

    def changed(self, now):
        self.deadline = now + SETTLE_SECONDS
        self.passes = 3

    def tick(self, state, now, recover=repair):
        current = topology(state)
        if (current != self.previous_topology
                or (self.last_tick is not None and now - self.last_tick > 3 * POLL_SECONDS)):
            self.changed(now)
        self.previous_topology, self.last_tick = current, now
        # Preserve the last good positions while outputs power down/reconnect.
        if not state["monitors"] or any(not m.get("dpmsStatus", True) for m in state["monitors"]):
            return
        if self.deadline is not None:
            if now >= self.deadline:
                recover(state, self.saved)
                self.passes -= 1
                self.deadline = now + POLL_SECONDS if self.passes else None
            return
        self.saved = remember(state, self.saved)


def watch():
    runtime = Path(os.environ["XDG_RUNTIME_DIR"])
    signature = os.environ["HYPRLAND_INSTANCE_SIGNATURE"]
    with (runtime / f"hypr-float-recovery-{signature}.lock").open("w") as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            return
        with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as events:
            events.connect(str(runtime / "hypr" / signature / ".socket2.sock"))
            recovery = Recovery()
            buffer = b""
            next_poll = 0
            print("Watching display reconnects and wake events", flush=True)
            while True:
                # CLOCK_BOOTTIME also advances during suspend.
                now = time.clock_gettime(time.CLOCK_BOOTTIME)
                if now >= next_poll:
                    try:
                        recovery.tick(snapshot(), now)
                    except (OSError, ValueError, RuntimeError, subprocess.SubprocessError) as error:
                        print(f"Recovery deferred: {error}", file=sys.stderr, flush=True)
                        recovery.changed(now)
                    next_poll = now + POLL_SECONDS
                ready, _, _ = select.select([events], [], [], max(0, next_poll - now))
                if not ready:
                    continue
                data = events.recv(65536)
                if not data:
                    return  # This compositor session ended.
                buffer += data
                while b"\n" in buffer:
                    line, buffer = buffer.split(b"\n", 1)
                    if line.split(b">>", 1)[0] in DISPLAY_EVENTS:
                        recovery.changed(time.clock_gettime(time.CLOCK_BOOTTIME))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--watch", action="store_true", help="watch this Hyprland session")
    parser.add_argument("--dry-run", action="store_true", help="print proposed moves only")
    args = parser.parse_args()
    if args.watch and args.dry_run:
        parser.error("--watch and --dry-run cannot be combined")
    if args.watch:
        watch()
    else:
        repair(snapshot(), {}, dry_run=args.dry_run)


if __name__ == "__main__":
    main()
