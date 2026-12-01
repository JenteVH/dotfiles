#!/usr/bin/env python3
"""Lock through Noctalia; only request suspend once Hyprland confirms locking."""
import argparse
import json
from pathlib import Path
import subprocess
import sys
import time


def locked():
    result = subprocess.run(["hyprctl", "-j", "locked"], capture_output=True,
                            text=True, check=True, timeout=1)
    return json.loads(result.stdout).get("locked") is True


def lock_session(timeout=4):
    if locked():
        return True
    process = subprocess.Popen(["qs", "ipc", "--any-display", "-c", "noctalia-shell",
                                "call", "lockScreen", "lock"], stdout=subprocess.DEVNULL)
    try:
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            if locked():
                return True
            time.sleep(0.1)
        return False
    finally:
        if process.poll() is None:
            process.terminate()
        process.wait(timeout=1)


def lid_still_needs_sleep():
    states = list(Path("/proc/acpi/button/lid").glob("*/state"))
    if not states or not all("closed" in p.read_text() for p in states):
        return False
    outputs = json.loads(subprocess.check_output(["hyprctl", "-j", "monitors", "all"], text=True, timeout=1))
    for m in outputs:
        if m["name"] == "eDP-1" or m.get("disabled") or m.get("width", 0) <= 0 or m.get("height", 0) <= 0:
            continue
        for p in Path("/sys/class/drm").glob("card*-" + m["name"]):
            if (p / "status").read_text().strip() == "connected":
                if not m.get("dpmsStatus", True) or (p / "enabled").read_text().strip() == "enabled":
                    return False
    return True


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--suspend", action="store_true")
    parser.add_argument("--lid", action="store_true")
    args = parser.parse_args()
    if args.lid and not lid_still_needs_sleep():
        return 0
    if not lock_session():
        print("Session lock was not confirmed; suspend was not requested.", file=sys.stderr)
        return 1
    if args.suspend and (not args.lid or lid_still_needs_sleep()):
        subprocess.run(["systemctl", "suspend"], check=True)
    return 0


if __name__ == "__main__":
    sys.exit(main())
