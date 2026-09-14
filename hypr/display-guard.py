#!/usr/bin/env python3
"""Keep the laptop panel and external outputs usable across lid changes and resume."""

import argparse
import fcntl
import json
import os
from pathlib import Path
import subprocess
import sys
import time


PANEL = "eDP-1"
RUNTIME = Path(os.environ.get("XDG_RUNTIME_DIR", f"/run/user/{os.getuid()}"))
STATE = Path(os.environ.get("XDG_STATE_HOME", str(Path.home() / ".local/state"))) / "hypr-lid-panel.json"
RESUME_CHECKS_SECONDS = (4, 30)
RECOVERY_ATTEMPTS = 2
RECOVERY_TIMEOUT_SECONDS = 20
TOGGLE_TIMEOUT_SECONDS = 3
NOTICE = "Display recovery needed: press Super+Ctrl+Shift+F12"


def log(message):
    print(message, flush=True)


def run(*args):
    return subprocess.run(args, check=True, capture_output=True, text=True,
                          timeout=10).stdout.strip()


def hyprctl(*args):
    return run("hyprctl", *args)


def connect():
    signature = os.environ.get("HYPRLAND_INSTANCE_SIGNATURE", "")
    instances = json.loads(hyprctl("-j", "instances"))
    if any(i["instance"] == signature for i in instances):
        return
    if len(instances) != 1:
        raise RuntimeError("Cannot identify a single running Hyprland session")
    os.environ["HYPRLAND_INSTANCE_SIGNATURE"] = instances[0]["instance"]


def monitors():
    return json.loads(hyprctl("-j", "monitors", "all"))


def names(outputs):
    return ", ".join(m["name"] for m in outputs)


def lid_closed():
    states = list(Path("/proc/acpi/button/lid").glob("*/state"))
    return bool(states) and all("closed" in p.read_text() for p in states)


def backlight():
    candidates = [p for p in Path("/sys/class/backlight").iterdir()
                  if any(part.endswith("-" + PANEL) for part in p.resolve().parts)]
    if len(candidates) != 1:
        raise RuntimeError("Cannot identify the laptop panel's brightness control")
    return candidates[0]


def set_brightness(device, value):
    run("brightnessctl", "--device", device.name, "--min-value=0", "--quiet",
        "set", str(value))


def blank_panel(device):
    if not STATE.exists():
        saved = {"brightness": int((device / "brightness").read_text()),
                 "maximum": int((device / "max_brightness").read_text())}
        STATE.parent.mkdir(parents=True, exist_ok=True)
        temporary = STATE.with_suffix(".tmp")
        temporary.write_text(json.dumps(saved) + "\n")
        temporary.chmod(0o600)
        temporary.replace(STATE)
    set_brightness(device, 0)


def restore_panel():
    if not STATE.exists():
        return
    saved = json.loads(STATE.read_text())
    device = backlight()
    maximum = int((device / "max_brightness").read_text())
    value = round(saved["brightness"] * maximum / saved["maximum"])
    set_brightness(device, max(0, min(maximum, value)))
    STATE.unlink()


def driver_enabled(name):
    paths = list(Path("/sys/class/drm").glob("card*-" + name + "/enabled"))
    if len(paths) != 1:
        return None
    return paths[0].read_text().strip() == "enabled"


def failures(outputs):
    return [m for m in outputs
            if not m.get("disabled") and m.get("dpmsStatus", True)
            and (m["width"] <= 0 or m["height"] <= 0
                 or driver_enabled(m["name"]) is False)]


def docked(outputs):
    return any(m["name"] != PANEL and not m.get("disabled")
               and m["width"] > 0 and m["height"] > 0 for m in outputs)


def wait_for(done, timeout):
    deadline = time.monotonic() + timeout
    while True:
        outputs = monitors()
        if done(outputs) or time.monotonic() >= deadline:
            return outputs
        time.sleep(0.25)


def output_off(outputs, name):
    return not any(m["name"] == name and not m.get("disabled") for m in outputs)


def output_lit(outputs, name):
    return any(m["name"] == name and m["width"] > 0 and m["height"] > 0 for m in outputs)


def toggle(broken):
    for m in broken:
        name = m["name"]
        if name == PANEL:
            hyprctl("keyword", "monitor", f'{PANEL},preferred,{m["x"]}x{m["y"]},{m["scale"]}')
            wait_for(lambda outputs: output_lit(outputs, PANEL), TOGGLE_TIMEOUT_SECONDS)
            continue
        hyprctl("keyword", "monitor", f"{name},disable")
        wait_for(lambda outputs, name=name: output_off(outputs, name), TOGGLE_TIMEOUT_SECONDS)
    hyprctl("reload")
    return failures(wait_for(lambda outputs: not failures(outputs), RECOVERY_TIMEOUT_SECONDS))


def recover_outputs(broken, attempts):
    for attempt in range(1, attempts + 1):
        log(f"Recovering outputs, attempt {attempt}: {names(broken)}")
        broken = toggle(broken)
        if not broken:
            log("All enabled displays are healthy.")
            return []
    log("Still failing: " + names(broken))
    return broken


def wake_panel(outputs):
    panel = next((m for m in outputs if m["name"] == PANEL), None)
    if panel and not panel.get("disabled") and not panel.get("dpmsStatus", True):
        hyprctl("dispatch", "dpms", "on", PANEL)
        time.sleep(0.5)
        return monitors()
    return outputs


def reconcile():
    closed = lid_closed()
    outputs = monitors()
    if closed and docked(outputs):
        blank_panel(backlight())
    else:
        restore_panel()
    if not closed:
        outputs = wake_panel(outputs)
    broken = failures(outputs)
    if broken:
        broken = recover_outputs(broken, RECOVERY_ATTEMPTS)
    if broken:
        hyprctl("notify", "0", "8000", "rgb(ffbb55)", NOTICE)
        raise RuntimeError("Outputs still not active: " + names(broken))


def switch_console(vt):
    run("busctl", "--system", "--allow-interactive-authorization=no", "--timeout=5",
        "call", "org.freedesktop.login1", "/org/freedesktop/login1/seat/seat0",
        "org.freedesktop.login1.Seat", "SwitchTo", "u", str(vt))


def reset_controllers():
    session = run("loginctl", "show-seat", "seat0", "-p", "ActiveSession", "--value")
    info = dict(line.split("=", 1) for line in run(
        "loginctl", "show-session", session, "-p", "User", "-p", "VTNr",
        "-p", "Type").splitlines())
    vt = int(info.get("VTNr", "0"))
    if info.get("User") != str(os.getuid()) or info.get("Type") != "wayland" or vt < 1:
        raise RuntimeError("Recovery requires your active Wayland console session")
    log("Resetting display controllers; returning to this desktop automatically.")
    other = 2
    if vt == 2:
        other = 3
    try:
        switch_console(other)
        time.sleep(2)
    finally:
        switch_console(vt)
    time.sleep(0.5)


def recover():
    if not lid_closed():
        restore_panel()
    broken = failures(monitors())
    if not broken:
        log("All enabled displays are healthy; no reset needed.")
        return
    broken = recover_outputs(broken, 1)
    if not broken:
        return
    reset_controllers()
    broken = recover_outputs(failures(monitors()), 1)
    if broken:
        raise RuntimeError("Still not active: " + names(broken))
    log("Recovered displays and restored the saved monitor layout.")


def status():
    broken = failures(monitors())
    if broken:
        log("Displays requiring recovery: " + names(broken))
        return 1
    log("All enabled displays are healthy.")
    return 0


def guarded(action):
    with (RUNTIME / "hypr-display-guard.lock").open("w") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        connect()
        return action()


def resumed():
    try:
        guarded(reconcile)
    except (OSError, ValueError, RuntimeError, subprocess.SubprocessError) as error:
        log(f"Display guard: {error}")
    return False


def watch():
    import gi
    gi.require_version("Gio", "2.0")
    from gi.repository import Gio, GLib

    def on_prepare_for_sleep(_bus, _sender, _path, _interface, _signal, parameters):
        if parameters.unpack()[0]:
            log("System is going to sleep.")
            return
        log("System resumed; checking displays.")
        for delay in RESUME_CHECKS_SECONDS:
            GLib.timeout_add_seconds(delay, resumed)

    bus = Gio.bus_get_sync(Gio.BusType.SYSTEM, None)
    bus.signal_subscribe("org.freedesktop.login1", "org.freedesktop.login1.Manager",
                         "PrepareForSleep", "/org/freedesktop/login1", None,
                         Gio.DBusSignalFlags.NONE, on_prepare_for_sleep)
    log("Watching for system resume.")
    GLib.MainLoop().run()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--recover", action="store_true", help="recover stuck displays, escalating to a console reset")
    mode.add_argument("--status", action="store_true", help="check displays without changing them")
    mode.add_argument("--watch", action="store_true", help="reconcile displays after every system resume")
    args = parser.parse_args()
    if args.watch:
        watch()
        return 0
    if args.status:
        return guarded(status)
    if args.recover:
        guarded(recover)
        return 0
    guarded(reconcile)
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (OSError, ValueError, RuntimeError, subprocess.SubprocessError) as error:
        print(f"Display guard: {error}", file=sys.stderr)
        sys.exit(1)
