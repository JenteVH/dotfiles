import importlib.util
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch, Mock


def load(name, file):
    spec = importlib.util.spec_from_file_location(name, Path(__file__).with_name(file))
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


g = load("guard", "display-guard.py")
locking = load("locking", "lock-before-sleep.py")
PANEL = dict(name="eDP-1", description="panel", width=2880, height=1800,
             disabled=False, dpmsStatus=True, focused=False)
EXT = dict(name="DP-1", description="ASUS serial", width=2560, height=1440,
           disabled=False, dpmsStatus=True, focused=True)
DRM = {n: dict(connected=True, enabled=True) for n in ("eDP-1", "DP-1")}


class PanelConfigTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.config = Path(tmp.name) / "monitors.conf"
        self.state = Path(tmp.name) / "panel.json"
        for target, value in (("CONFIG", self.config), ("PANEL_STATE", self.state)):
            patcher = patch.object(g, target, value)
            patcher.start()
            self.addCleanup(patcher.stop)

    def test_legacy_description_and_options_are_preserved(self):
        self.config.write_text("monitor=desc:panel,2880x1800@60,250x1440,1.5,vrr,0\n")
        self.assertEqual(g.panel_rule(PANEL), "eDP-1,2880x1800@60,250x1440,1.5,vrr,0")

    def test_v2_restores_geometry_and_colour_before_enabling(self):
        self.config.write_text("""# A different output must not be selected.
monitorv2 {
  output = DP-1
  mode = 1920x1080@60
  position = 0x0
  scale = 1
}
monitorv2 {
  output = desc:panel
  mode = 2880x1800@60
  position = 250x1440 # logical pixels
  scale = 1.5
  transform = 0
  bitdepth = 10
  cm = hdr
  icc = /tmp/panel profile.icc
  sdrbrightness = 1.2
}
""")
        self.assertEqual(g.panel_rule(PANEL), "eDP-1,2880x1800@60,250x1440,1.5")
        with patch.object(g, "hyprctl") as command:
            g.restore_panel(PANEL)
        self.assertIn(unittest.mock.call("keyword", "monitorv2[eDP-1]:position", "250x1440"), command.call_args_list)
        self.assertIn(unittest.mock.call("keyword", "monitorv2[eDP-1]:icc", "/tmp/panel profile.icc"), command.call_args_list)
        self.assertEqual(command.call_args_list[-1], unittest.mock.call("keyword", "monitorv2[eDP-1]:disabled", "0"))

    def test_disabled_v2_keeps_saved_open_lid_settings(self):
        self.config.write_text("""monitorv2 {
  output = eDP-1
  mode = 2880x1800@60
  position = -1920x0
  scale = 1.5
  cm = srgb
}
""")
        g.save_panel(PANEL)
        saved = json.loads(self.state.read_text())
        self.config.write_text("monitorv2 {\n  output = eDP-1\n  disabled = 1\n}\n")
        self.assertEqual(g.panel_settings(PANEL), saved)
        with patch.object(g, "hyprctl") as command:
            g.restore_panel(PANEL)
        self.assertIn(unittest.mock.call("keyword", "monitorv2[eDP-1]:position", "-1920x0"), command.call_args_list)

    def test_incomplete_v2_falls_back_to_legacy_saved_state(self):
        self.state.write_text(json.dumps({"rule": "eDP-1,2880x1800@60,0x0,1.8"}))
        self.config.write_text("monitorv2 {\n output = eDP-1\n mode = preferred\n}\n")
        with patch.object(g, "hyprctl") as command:
            g.restore_panel(PANEL)
        command.assert_called_once_with("keyword", "monitor", "eDP-1,2880x1800@60,0x0,1.8")

    def test_enabled_legacy_rule_replaces_cached_v2_settings(self):
        self.state.write_text(json.dumps({"rule": "old", "v2": {"cm": "hdr"}}))
        self.config.write_text("monitor=eDP-1,2880x1800@60,0x0,1.5\n")
        g.save_panel(PANEL)
        self.assertEqual(json.loads(self.state.read_text()), {"rule": "eDP-1,2880x1800@60,0x0,1.5"})


class DisplayTests(unittest.TestCase):
    def setUp(self):
        self.clock = 100.0
        self.controller = g.Controller(lambda: self.clock)
        self.outputs = [PANEL.copy(), EXT.copy()]
        self.drm = {k: v.copy() for k, v in DRM.items()}
        self.lid = False
        self.calls = []
        self.patches = [patch.object(g, "query", side_effect=self.query),
                        patch.object(g, "hyprctl", side_effect=lambda *a: self.calls.append(a) or "ok"),
                        patch.object(g, "drm_state", side_effect=lambda: self.drm),
                        patch.object(g, "lid_closed", side_effect=lambda: self.lid),
                        patch.object(g, "save_panel"), patch.object(g, "restore_brightness"),
                        patch.object(g, "panel_settings", return_value={"rule": "eDP-1,2880x1800@60,0x0,1.8"}),
                        patch.object(self.controller, "request_suspend")]
        for p in self.patches:
            p.start()
        self.addCleanup(lambda: [p.stop() for p in reversed(self.patches)])

    def query(self, name):
        if name == "monitors all":
            return self.outputs
        if name == "workspaces":
            return [dict(id=11, monitor="eDP-1")]
        raise AssertionError(name)

    def advance(self, seconds=1):
        self.clock += seconds
        self.controller.tick()

    def test_close_docked_removes_panel(self):
        self.lid = True
        self.controller.tick()
        self.assertIn(("keyword", "monitor", "eDP-1,disable"), self.calls)
        self.controller.request_suspend.assert_not_called()

    def test_open_restores_even_during_recovery(self):
        self.lid = True
        self.controller.tick()
        self.controller.start_recovery([dict(EXT, width=0)])
        self.outputs[0]["disabled"] = True
        self.calls.clear()
        self.lid = False
        self.advance(0.1)
        self.assertEqual(self.calls[0], ("keyword", "monitor", "eDP-1,2880x1800@60,0x0,1.8"))

    def test_closed_resume_reapplies_lid_after_recovery(self):
        self.lid = True
        self.outputs[1]["width"] = 0
        self.controller.tick()
        self.advance(3)
        self.assertIsNotNone(self.controller.recovery)
        self.advance(1)
        self.outputs[1] = EXT.copy()
        self.advance(1)
        self.advance(2)
        self.assertIsNone(self.controller.recovery)
        self.advance(1)
        self.assertIn(("keyword", "monitor", "eDP-1,disable"), self.calls)

    def test_missing_target_never_reports_recovery(self):
        self.assertFalse(g.recovery_complete([EXT], [PANEL], self.drm))
        self.assertFalse(g.recovery_complete([], [PANEL], self.drm))
        self.assertFalse(g.recovery_complete([EXT], [dict(EXT, disabled=True)], self.drm))

    def test_renumbered_connector_matches_description(self):
        self.assertTrue(g.recovery_complete([EXT], [dict(EXT, name="DP-8")],
                                           {"DP-8": dict(connected=True, enabled=True)}))
        self.assertFalse(g.recovery_complete([EXT], [dict(EXT, description="different display")], self.drm))

    def test_driver_failure_is_not_usable(self):
        self.drm["DP-1"]["enabled"] = False
        self.assertFalse(g.healthy(EXT, self.drm))
        self.lid = True
        self.controller.tick()
        self.assertNotIn(("keyword", "monitor", "eDP-1,disable"), self.calls)

    def test_intentional_dpms_off_is_not_recovered_or_suspended(self):
        self.lid = True
        self.outputs[1]["dpmsStatus"] = False
        self.drm["DP-1"]["enabled"] = False
        self.controller.tick()
        self.advance(40)
        self.assertIsNone(self.controller.recovery)
        self.controller.request_suspend.assert_not_called()
        self.assertFalse(any(a[:3] == ("dispatch", "dpms", "on") for a in self.calls))

    def test_undock_closed_suspends_after_debounce(self):
        self.lid = True
        self.controller.tick()
        self.outputs = [PANEL.copy()]
        self.drm["DP-1"]["connected"] = False
        self.advance(1)
        self.controller.request_suspend.assert_not_called()
        self.advance(3)
        self.controller.request_suspend.assert_called_once()

    def test_open_cancels_pending_lid_suspend(self):
        self.outputs = [PANEL.copy()]
        self.drm["DP-1"]["connected"] = False
        self.lid = True
        self.controller.tick()
        self.lid = False
        self.advance(3)
        self.controller.request_suspend.assert_not_called()

    def test_resume_closed_docked_does_not_wake_panel(self):
        self.lid = True
        self.controller.prepare_sleep(False)
        self.controller.tick()
        self.assertNotIn(("dispatch", "dpms", "on", "eDP-1"), self.calls)
        self.assertIn(("dispatch", "dpms", "on", "DP-1"), self.calls)

    def test_no_actions_during_suspend(self):
        self.controller.sleeping = True
        self.controller.tick()
        self.assertEqual(self.calls, [])

    def test_reopen_returns_migrated_workspaces_but_respects_manual_moves(self):
        self.controller.panel_return = True
        self.controller.panel_workspaces = {11: "DP-1", 12: "DP-1"}
        with patch.object(g, "query", return_value=[dict(id=11, monitor="DP-1"), dict(id=12, monitor="DP-2")]):
            self.controller.apply_panel(self.outputs, self.drm, False, True)
        self.assertIn(("dispatch", "moveworkspacetomonitor", "11 eDP-1"), self.calls)
        self.assertNotIn(("dispatch", "moveworkspacetomonitor", "12 eDP-1"), self.calls)

    def test_failed_recovery_is_bounded_and_has_cooldown(self):
        self.controller.start_recovery([EXT])
        self.outputs = [PANEL.copy()]
        for _ in range(2):
            self.clock += 1
            self.controller.recovery_tick(self.outputs, self.drm)
            self.clock += 13
            self.controller.recovery_tick(self.outputs, self.drm)
        self.assertIsNone(self.controller.recovery)
        self.assertGreater(self.controller.retry_after, self.clock)
        self.assertTrue(any(c[0] == "notify" for c in self.calls))

    def test_unknown_lid_keeps_panel_and_never_suspends(self):
        self.lid = None
        self.controller.tick()
        self.advance(40)
        self.controller.request_suspend.assert_not_called()
        self.assertNotIn(("keyword", "monitor", "eDP-1,disable"), self.calls)

    def test_recovery_needs_stable_interval(self):
        self.controller.start_recovery([EXT])
        self.advance(1)
        self.advance(1)
        self.assertIsNotNone(self.controller.recovery)
        self.outputs[1]["width"] = 0
        self.advance(1)
        self.outputs[1] = EXT.copy()
        self.advance(1)
        self.advance(1)
        self.assertIsNotNone(self.controller.recovery)
        self.advance(1)
        self.assertIsNone(self.controller.recovery)

    def test_manual_recovery_resets_external_even_when_driver_reports_healthy(self):
        self.controller.manual = True
        self.controller.tick()
        self.assertIsNotNone(self.controller.recovery)
        self.assertEqual(self.controller.recovery["targets"], [EXT])
        self.assertIn(("keyword", "monitor", "DP-1,disable"), self.calls)
        self.assertFalse(self.controller.manual)

    def test_manual_recovery_preserves_disabled_and_disconnected_outputs(self):
        self.outputs.extend([dict(EXT, name="DP-2", disabled=True),
                             dict(EXT, name="DP-3")])
        self.drm.update({"DP-2": dict(connected=True, enabled=False),
                         "DP-3": dict(connected=False, enabled=False)})
        self.controller.manual = True
        self.controller.tick()
        self.assertIsNotNone(self.controller.recovery)
        self.assertEqual(self.controller.recovery["targets"], [EXT])

    def test_manual_recovery_targets_known_failure_before_healthy_outputs(self):
        self.outputs.append(dict(EXT, name="DP-2", description="second external"))
        self.drm["DP-2"] = dict(connected=True, enabled=True)
        self.drm["DP-1"]["enabled"] = False
        self.controller.manual = True
        self.controller.tick()
        self.assertEqual(self.controller.recovery["targets"], [EXT])


class LockTests(unittest.TestCase):
    def test_does_not_suspend_if_lock_failed(self):
        with patch.object(locking.sys, "argv", ["lock", "--suspend"]), patch.object(locking, "lock_session", return_value=False), patch.object(locking.subprocess, "run") as command:
            self.assertEqual(locking.main(), 1)
            command.assert_not_called()

    def test_lid_reopened_during_lock_cancels_suspend(self):
        with patch.object(locking.sys, "argv", ["lock", "--suspend", "--lid"]), patch.object(locking, "lid_still_needs_sleep", side_effect=[True, False]), patch.object(locking, "lock_session", return_value=True), patch.object(locking.subprocess, "run") as command:
            self.assertEqual(locking.main(), 0)
            command.assert_not_called()

    def test_confirmed_lock_allows_suspend(self):
        with patch.object(locking.sys, "argv", ["lock", "--suspend"]), patch.object(locking, "lock_session", return_value=True), patch.object(locking.subprocess, "run") as command:
            self.assertEqual(locking.main(), 0)
            command.assert_called_once_with(["systemctl", "suspend"], check=True)


if __name__ == "__main__":
    unittest.main()
