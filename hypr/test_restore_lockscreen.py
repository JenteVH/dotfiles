import importlib.util
import json
import unittest
from pathlib import Path
from unittest.mock import patch
import subprocess

spec = importlib.util.spec_from_file_location("restore", Path(__file__).with_name("restore-lockscreen.py"))
r = importlib.util.module_from_spec(spec)
spec.loader.exec_module(r)


class RestoreTests(unittest.TestCase):
    def setUp(self):
        self.clock = 0
        self.environment = patch.dict(r.os.environ, {
            "XDG_CURRENT_DESKTOP": "Hyprland",
            "HYPRLAND_INSTANCE_SIGNATURE": "test-session",
        })
        self.environment.start()
        self.addCleanup(self.environment.stop)
        for p in [patch.object(r.time, "monotonic", side_effect=lambda: self.clock),
                  patch.object(r.time, "sleep", side_effect=self.advance)]:
            p.start()
            self.addCleanup(p.stop)

    def advance(self, seconds):
        self.clock += seconds

    def test_unlocked_session_is_untouched(self):
        with patch.object(r, "compositor_locked", return_value=False), patch.object(r, "ipc") as ipc:
            self.assertEqual(r.restore(123), 0)
            ipc.assert_not_called()

    def test_other_desktop_is_untouched_even_with_stale_hyprland_environment(self):
        with patch.dict(r.os.environ, {"XDG_CURRENT_DESKTOP": "niri"}), patch.object(r, "compositor_locked") as locked:
            self.assertEqual(r.restore(123), 0)
            locked.assert_not_called()

    def test_retries_startup_then_restores_only_new_shell(self):
        responses = [subprocess.CalledProcessError(1, "qs"),
                     json.dumps({"state": {"lockScreenActive": False}}), "",
                     json.dumps({"state": {"lockScreenActive": True}})]
        with patch.object(r, "compositor_locked", return_value=True), patch.object(r, "ipc", side_effect=responses) as ipc:
            self.assertEqual(r.restore(123), 0)
            self.assertEqual(ipc.call_args_list[2].args, (123, "call", "lockScreen", "lock"))
            self.assertEqual(ipc.call_count, 4)

    def test_existing_prompt_is_not_relocked(self):
        with patch.object(r, "compositor_locked", return_value=True), patch.object(r, "ipc", return_value='{"state":{"lockScreenActive":true}}') as ipc:
            self.assertEqual(r.restore(123), 0)
            ipc.assert_called_once_with(123, "call", "state", "all")

    def test_unlock_during_readiness_check_is_respected(self):
        with patch.object(r, "compositor_locked", side_effect=[True, False]), patch.object(r, "ipc", return_value='{"state":{"lockScreenActive":false}}') as ipc:
            self.assertEqual(r.restore(123), 0)
            ipc.assert_called_once_with(123, "call", "state", "all")

    def test_unavailable_shell_times_out_without_unlocking(self):
        with patch.object(r, "compositor_locked", return_value=True), patch.object(r, "ipc", side_effect=subprocess.TimeoutExpired("qs", 2)) as ipc:
            self.assertEqual(r.restore(123, timeout=1), 1)
            self.assertEqual(ipc.call_count, 4)
            self.assertTrue(all(c.args == (123, "call", "state", "all") for c in ipc.call_args_list))


if __name__ == "__main__":
    unittest.main()
