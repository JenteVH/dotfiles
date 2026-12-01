#!/usr/bin/env python3
"""Restore Noctalia's prompt after a shell restart in a locked Hyprland session."""
import argparse
import json
import os
import subprocess
import sys
import time


def compositor_locked():
    result = subprocess.run(["hyprctl", "-j", "locked"], check=True,
                            capture_output=True, text=True, timeout=2)
    return json.loads(result.stdout)["locked"] is True


def ipc(pid, *command):
    # Target only the new service process, never a shell on another display.
    result = subprocess.run(["qs", "ipc", "--pid", str(pid), *command],
                            check=True, capture_output=True, text=True, timeout=2)
    return result.stdout


def restore(pid, timeout=20):
    # This service is also used under Niri. Do not select an arbitrary compositor.
    desktop = os.environ.get("XDG_CURRENT_DESKTOP", "").lower().split(":")
    if "hyprland" not in desktop or not os.environ.get("HYPRLAND_INSTANCE_SIGNATURE"):
        return 0
    deadline = time.monotonic() + timeout
    last_error = "Noctalia's lock screen did not become active"
    while time.monotonic() < deadline:
        try:
            if not compositor_locked():
                return 0
            state = json.loads(ipc(pid, "call", "state", "all"))["state"]
            if state["lockScreenActive"] is True:
                print("Noctalia lock prompt is active; compositor remains locked.", flush=True)
                return 0
            # Recheck after the IPC wait in case the user unlocked meanwhile.
            if not compositor_locked():
                return 0
            ipc(pid, "call", "lockScreen", "lock")
        except (OSError, ValueError, KeyError, subprocess.SubprocessError) as error:
            last_error = str(error)
        time.sleep(0.25)
    print(f"Lock prompt recovery timed out: {last_error}. Session was not unlocked.",
          file=sys.stderr)
    return 1


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--pid", required=True, type=int)
    return restore(parser.parse_args().pid)


if __name__ == "__main__":
    sys.exit(main())
