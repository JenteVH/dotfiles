#!/usr/bin/env python3
"""Coordinate lid state and display recovery without blocking lid-open events."""
import argparse
import fcntl
import json
import os
from pathlib import Path
import re
import signal
import socket
import subprocess
import sys
import time

PANEL = "eDP-1"
RUNTIME = Path(os.environ.get("XDG_RUNTIME_DIR", f"/run/user/{os.getuid()}"))
STATE = Path(os.environ.get("XDG_STATE_HOME", str(Path.home() / ".local/state")))
SOCKET = RUNTIME / "hypr-display-guard.sock"
CONFIG = Path.home() / ".config/hypr/monitors.conf"
PANEL_STATE = STATE / "hypr-display-panel.json"
OLD_BRIGHTNESS = STATE / "hypr-lid-panel.json"


def log(message):
    print(message, flush=True)


def run(*args):
    return subprocess.run(args, check=True, capture_output=True, text=True, timeout=2).stdout.strip()


def hyprctl(*args):
    result = run("hyprctl", *args)
    if args[0] in ("keyword", "dispatch", "reload") and result != "ok":
        raise RuntimeError(result)
    return result


def query(command):
    return json.loads(hyprctl("-j", *command.split()))


def connect():
    instances = query("instances")
    if any(i["instance"] == os.environ.get("HYPRLAND_INSTANCE_SIGNATURE") for i in instances):
        return
    if len(instances) != 1:
        raise RuntimeError("Cannot identify one running Hyprland session")
    os.environ["HYPRLAND_INSTANCE_SIGNATURE"] = instances[0]["instance"]


def lid_closed():
    paths = list(Path("/proc/acpi/button/lid").glob("*/state"))
    return all("closed" in p.read_text() for p in paths) if paths else None


def drm_state():
    result = {}
    for p in Path("/sys/class/drm").glob("card*-*/status"):
        try:
            result[p.parent.name.split("-", 1)[1]] = {
                "connected": p.read_text().strip() == "connected",
                "enabled": (p.parent / "enabled").read_text().strip() == "enabled"}
        except FileNotFoundError:
            pass
    return result


def healthy(m, drm, allow_sleep=False):
    if not m or m.get("disabled") or m.get("width", 0) <= 0 or m.get("height", 0) <= 0:
        return False
    d = drm.get(m["name"], {})
    if not d.get("connected"):
        return False
    return allow_sleep if not m.get("dpmsStatus", True) else d.get("enabled", False)


def find_output(target, outputs):
    key = "description" if target.get("description") else "name"
    return next((m for m in outputs if m.get(key) == target[key]), None)


def recovery_complete(targets, outputs, drm):
    # A missing/disabled target is a failure, not an empty successful result.
    return bool(targets) and all(healthy(find_output(t, outputs), drm, True) for t in targets)


def panel_settings(panel=None):
    """Read an enabled panel rule, retaining monitorv2 colour/HDR properties."""
    description = (panel or {}).get("description", "Samsung Display Corp. ATNA33AA08-0")
    identifiers = (PANEL, "desc:" + description)
    if CONFIG.exists():
        config = CONFIG.read_text()
        # Monique emits flat, multiline monitorv2 blocks. Ignore disabled or
        # incomplete blocks: a closed-lid save must retain the last open layout.
        blocks = re.findall(r"(?ms)^\s*monitorv2\s*\{\s*$(.*?)^\s*\}", config)
        for block in reversed(blocks):
            fields = {}
            for line in block.splitlines():
                key, sep, value = line.split("#", 1)[0].partition("=")
                if sep:
                    fields[key.strip()] = value.strip()
            if (fields.get("output") not in identifiers
                    or fields.get("disabled", "0").lower() in ("1", "true", "yes", "on")
                    or not all(fields.get(key) for key in ("mode", "position", "scale"))):
                continue
            rule = ",".join((PANEL, fields["mode"], fields["position"], fields["scale"]))
            return {"rule": rule, "v2": {key: value for key, value in fields.items()
                                        if key not in ("output", "disabled")}}
        for line in config.splitlines():
            line = line.split("#", 1)[0]
            if "=" not in line or line.split("=", 1)[0].strip() != "monitor":
                continue
            fields = line.split("=", 1)[1].split(",")
            if fields[0].strip() in identifiers and len(fields) >= 4 and fields[1].strip() != "disable":
                return {"rule": PANEL + "," + ",".join(fields[1:])}
    if PANEL_STATE.exists():
        return json.loads(PANEL_STATE.read_text())
    return {"rule": f"{PANEL},2880x1800@60,auto,1.8"}


def panel_rule(panel=None):
    return panel_settings(panel)["rule"]


def restore_panel(panel=None):
    settings = panel_settings(panel)
    if settings.get("v2"):
        # Use the connector to override the guard's temporary disable rule.
        # Reapply all saved properties, including ICC/HDR fields that cannot be
        # represented by the older comma-separated monitor syntax.
        for key, value in settings["v2"].items():
            hyprctl("keyword", f"monitorv2[{PANEL}]:{key}", value)
        hyprctl("keyword", f"monitorv2[{PANEL}]:disabled", "0")
    else:
        hyprctl("keyword", "monitor", panel_rule(panel))


def save_panel(panel):
    if not panel or panel.get("disabled") or panel.get("width", 0) <= 0:
        return
    value = json.dumps(panel_settings(panel)) + "\n"
    if not PANEL_STATE.exists() or PANEL_STATE.read_text() != value:
        PANEL_STATE.parent.mkdir(parents=True, exist_ok=True)
        tmp = PANEL_STATE.with_suffix(".tmp")
        tmp.write_text(value)
        tmp.replace(PANEL_STATE)


def restore_brightness():
    # One-time migration if the old guard left the backlight at zero.
    if not OLD_BRIGHTNESS.exists():
        return
    saved = json.loads(OLD_BRIGHTNESS.read_text())
    devices = [p for p in Path("/sys/class/backlight").iterdir()
               if any(part.endswith("-" + PANEL) for part in p.resolve().parts)]
    if len(devices) != 1:
        raise RuntimeError("Cannot identify panel backlight")
    device = devices[0]
    maximum = int((device / "max_brightness").read_text())
    value = round(saved["brightness"] * maximum / saved["maximum"])
    run("brightnessctl", "-d", device.name, "--min-value=0", "-q", "set", str(max(0, min(maximum, value))))
    OLD_BRIGHTNESS.unlink()


class Controller:
    def __init__(self, now=time.monotonic):
        self.now = now
        self.previous_lid = None
        self.topology = None
        self.changed_at = now()
        self.panel_next = 0
        self.sleeping = False
        self.resume_until = 0
        self.recovery = None
        self.retry_after = 0
        self.manual = False
        self.wake = False
        self.suspend_process = None
        self.suspend_after = 0
        self.panel_workspaces = {}
        self.panel_return = False
        self.known = {}
        self.unusable_since = None

    def prepare_sleep(self, sleeping):
        self.sleeping = sleeping
        if sleeping:
            log("Pausing display handling for sleep")
            if self.recovery:
                hyprctl("reload")  # Clear a transient recovery disable rule.
                self.recovery = None
        else:
            log("Resume: restoring current lid/display policy")
            self.wake = True
            self.retry_after = self.panel_next = 0
            self.changed_at = self.now()
            self.resume_until = self.now() + 10
            self.suspend_after = self.now() + 10

    def apply_panel(self, outputs, drm, closed, changed):
        panel = next((m for m in outputs if m["name"] == PANEL), None)
        external = any(m["name"] != PANEL and healthy(m, drm, True) for m in outputs)
        disable = closed is True and external and self.recovery is None
        if self.now() < self.panel_next:
            return
        if disable:
            if panel and not panel.get("disabled"):
                save_panel(panel)
                if not self.panel_return:
                    self.panel_workspaces = {w["id"]: None for w in query("workspaces")
                                             if w["monitor"] == PANEL and w["id"] > 0}
                hyprctl("keyword", "monitor", PANEL + ",disable")
                self.panel_next = self.now() + 0.4
                self.panel_return = True
                log("Closed lid: removed internal panel from the desktop")
            elif self.panel_workspaces and any(v is None for v in self.panel_workspaces.values()):
                for w in query("workspaces"):
                    if w["id"] in self.panel_workspaces and w["monitor"] != PANEL:
                        self.panel_workspaces[w["id"]] = w["monitor"]
        else:
            if not panel or panel.get("disabled") or panel.get("width", 0) <= 0:
                restore_panel(panel)
                self.panel_next = self.now() + 1
                log("Restoring internal panel")
            if closed is not True:
                restore_brightness()
                if panel and (changed or self.wake) and not panel.get("dpmsStatus", True):
                    hyprctl("dispatch", "dpms", "on", PANEL)
                if healthy(panel, drm) and self.panel_return:
                    focused = next((m["name"] for m in outputs if m.get("focused")), PANEL)
                    for w in query("workspaces"):
                        if self.panel_workspaces.get(w["id"]) == w["monitor"]:
                            hyprctl("dispatch", "moveworkspacetomonitor", f'{w["id"]} {PANEL}')
                    if focused != PANEL:
                        hyprctl("dispatch", "focusmonitor", focused)
                    self.panel_workspaces = {}
                    self.panel_return = False
                save_panel(panel)

    def disable_targets(self, targets):
        log("Recovering: " + ", ".join(t["name"] for t in targets))
        for t in targets:
            if t["name"] == PANEL:
                restore_panel(t)
            else:
                hyprctl("keyword", "monitor", t["name"] + ",disable")

    def start_recovery(self, targets):
        self.manual = False
        if not targets:
            return
        self.recovery = {"targets": targets, "phase": "off", "due": self.now() + 0.5,
                         "deadline": self.now() + 12, "stable": None, "attempt": 1}
        self.disable_targets(targets)

    def recovery_tick(self, outputs, drm):
        r = self.recovery
        if not r or self.now() < r["due"]:
            return
        if r["phase"] == "off":
            hyprctl("reload")
            r.update(phase="wait", due=self.now() + 0.5, deadline=self.now() + 12)
            return
        if recovery_complete(r["targets"], outputs, drm):
            if r["stable"] is None:
                r["stable"] = self.now()
            if self.now() - r["stable"] >= 2:
                log("Recovery verified: expected outputs stayed healthy for two seconds")
                self.recovery = None
                self.panel_next = 0
                return
        else:
            r["stable"] = None
        if self.now() < r["deadline"]:
            return
        if r["attempt"] < 2:
            r.update(attempt=2, phase="off", due=self.now() + 0.5, stable=None)
            self.disable_targets([find_output(t, outputs) or t for t in r["targets"]])
        else:
            log("Recovery failed: expected outputs missing or inactive")
            hyprctl("notify", "0", "8000", "rgb(ffbb55)", "Display recovery failed; Super+Ctrl+Shift+F12 retries")
            self.recovery = None
            self.retry_after = self.now() + 60

    def request_suspend(self):
        if self.suspend_process and self.suspend_process.poll() is None:
            return
        # The helper refuses to request sleep without compositor-confirmed lock.
        self.suspend_process = subprocess.Popen(
            [sys.executable, str(Path(__file__).with_name("lock-before-sleep.py")), "--suspend", "--lid"])
        self.suspend_after = self.now() + 30

    def tick(self):
        if self.sleeping:
            return
        outputs, drm, closed = query("monitors all"), drm_state(), lid_closed()
        self.known.update({m["name"]: m for m in outputs})
        changed = closed != self.previous_lid
        if changed:
            self.previous_lid = closed
            self.panel_next = 0
            self.changed_at = self.now()
            log(f"Lid: {closed}")
        topology = tuple(sorted((n, d["connected"]) for n, d in drm.items()))
        if topology != self.topology:
            self.topology = topology
            self.changed_at = self.now()
            if not self.recovery:
                self.retry_after = 0
        self.apply_panel(outputs, drm, closed, changed)
        if self.wake:
            for m in outputs:
                if not m.get("disabled") and (m["name"] != PANEL or closed is not True):
                    hyprctl("dispatch", "dpms", "on", m["name"])
            self.wake = False
        self.recovery_tick(outputs, drm)
        broken = [m for m in outputs if not m.get("disabled") and m.get("dpmsStatus", True)
                  and not (m["name"] == PANEL and closed is True)
                  and drm.get(m["name"], {}).get("connected") and not healthy(m, drm)]
        present = {m["name"] for m in outputs}
        broken.extend(self.known.get(n, {"name": n}) for n, d in drm.items()
                      if d["connected"] and n not in present and n != PANEL
                      and not self.known.get(n, {}).get("disabled"))
        if not self.recovery and self.now() >= self.retry_after and (self.manual or self.now() - self.changed_at >= 2):
            if self.manual and not broken:
                # A dark screen can still report connected/enabled. Honor the
                # user's explicit retry even when software cannot see the fault.
                broken = [m for m in outputs if m["name"] != PANEL
                          and not m.get("disabled")
                          and drm.get(m["name"], {}).get("connected")]
            self.start_recovery(broken)
        usable = any(m["name"] != PANEL and healthy(m, drm, True) for m in outputs)
        if closed is not True or usable:
            self.unusable_since = None
        elif self.unusable_since is None:
            self.unusable_since = self.now()
        connected = any(n != PANEL and d["connected"] for n, d in drm.items())
        grace = 30 if connected else 2
        if (closed is True and not usable and not self.recovery and self.now() >= self.suspend_after
                and self.now() - self.unusable_since >= grace and self.now() >= self.resume_until):
            self.request_suspend()


def watch():
    import gi
    gi.require_version("Gio", "2.0")
    from gi.repository import Gio, GLib, GLibUnix
    with (RUNTIME / "hypr-display-guard.lock").open("w") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        connect()
        controller = Controller()
        bus = Gio.bus_get_sync(Gio.BusType.SYSTEM, None)
        def prepare(_bus, _sender, _path, _iface, _signal, parameters):
            try:
                controller.prepare_sleep(parameters.unpack()[0])
            except Exception as error:
                log(f"Sleep event deferred: {error}")
        bus.signal_subscribe("org.freedesktop.login1", "org.freedesktop.login1.Manager", "PrepareForSleep",
                             "/org/freedesktop/login1", None, Gio.DBusSignalFlags.NONE, prepare)
        SOCKET.unlink(missing_ok=True)
        ipc = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM)
        ipc.bind(str(SOCKET))
        SOCKET.chmod(0o600)
        ipc.setblocking(False)
        loop = GLib.MainLoop()
        def message(_fd, _condition):
            command = ipc.recv(128).decode()
            if command == "recover":
                controller.manual, controller.wake, controller.retry_after = True, True, 0
            elif command == "wake":
                controller.wake = True
            controller.panel_next = 0
            return True
        GLib.io_add_watch(ipc.fileno(), GLib.IO_IN, message)
        last_error = [0.0]
        def tick():
            try:
                controller.tick()
            except Exception as error:
                if not (RUNTIME / "hypr" / os.environ["HYPRLAND_INSTANCE_SIGNATURE"] / ".socket.sock").exists():
                    loop.quit()
                    return False
                if time.monotonic() - last_error[0] > 10:
                    log(f"Display check deferred: {error}")
                    last_error[0] = time.monotonic()
            return True
        GLib.timeout_add(500, tick)
        for signum in (signal.SIGTERM, signal.SIGINT):
            GLibUnix.signal_add(GLib.PRIORITY_DEFAULT, signum, lambda: loop.quit() or False)
        log("Watching lid, connector state, DPMS, and resume")
        try:
            loop.run()
        finally:
            ipc.close()
            SOCKET.unlink(missing_ok=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    group = parser.add_mutually_exclusive_group()
    for name in ("watch", "recover", "status", "wake"):
        group.add_argument("--" + name, action="store_true")
    args = parser.parse_args()
    if args.watch:
        watch()
    elif args.status:
        connect()
        outputs, drm = query("monitors all"), drm_state()
        print(json.dumps({"lid_closed": lid_closed(), "daemon_socket": SOCKET.exists(),
                          "locked": query("locked")["locked"], "outputs": [
                              {"name": m["name"], "disabled": m.get("disabled"), "dpms": m.get("dpmsStatus"),
                               "healthy": healthy(m, drm), "mode": f'{m["width"]}x{m["height"]}'} for m in outputs]}, indent=2))
    else:
        command = "recover" if args.recover else "wake" if args.wake else "reconcile"
        with socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM) as ipc:
            ipc.sendto(command.encode(), str(SOCKET))


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, RuntimeError, subprocess.SubprocessError) as error:
        print(f"Display guard: {error}", file=sys.stderr)
        sys.exit(1)
