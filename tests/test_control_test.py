"""Wire fixtures and failure cleanup for the bounded water-only experiment."""

import argparse
from pathlib import Path
import sys
import tempfile
import json
import unittest
from unittest.mock import AsyncMock, patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
import control_test_joule as control


def idle():
    return {"error_state": "NO_ERROR", "motor_rpm": 0, "heater_pwm": 0,
            "bath_temp_c": 21.5, "feed_id": 1, "sequence_number": 2}


class ControlWireTests(unittest.TestCase):
    def test_fixed_manual_30c_request(self):
        self.assertEqual(control.start_body(idle()).hex(), "0a070d0000f041280010011802")
        self.assertEqual(control.envelope(50, control.start_body(idle()), 0x12345678).hex(),
                         "0d785634122a00320092030d0a070d0000f041280010011802")
        self.assertEqual(control.envelope(60, control.concurrency(idle()), 0x12345678).hex(),
                         "0d785634122a003200e2030410011802")

    def test_error_clear_and_reset_not_supported(self):
        for operation in (104, 120, 1000):
            with self.subTest(operation=operation), self.assertRaises(ValueError):
                control.envelope(operation, b"", 1)

    def test_target_update_is_fixed_to_lower_temperature(self):
        self.assertEqual(control.update_body().hex(), "150000e8412001")

    def test_preflight_requires_explicit_idle_and_valid_temperature(self):
        control.require_idle(idle())
        for change in ({"error_state": "SOFT_ERROR"}, {"error_state": None},
                       {"motor_rpm": 1}, {"heater_pwm": None},
                       {"bath_temp_c": float("nan")}, {"bath_temp_c": 29}):
            with self.subTest(change=change), self.assertRaises(RuntimeError):
                control.require_idle({**idle(), **change})


class ControlCleanupTests(unittest.IsolatedAsyncioTestCase):
    async def test_idle_invalid_state_is_narrowly_handled(self):
        import time

        session = control.Session(AsyncMock(), {"events": [], "telemetry": []})
        session.latest = idle()
        session.send = AsyncMock(side_effect=control.CommandRejected(60, 8))

        async def feed():
            session.latest_at = time.monotonic()
            return session.latest

        session.feed = feed
        self.assertEqual(await session.stopped(allow_already_idle=True), "invalid_state_but_already_idle")
        with self.assertRaises(control.CommandRejected):
            await session.stopped()  # final stop still requires a successful reply
        session.send.side_effect = control.CommandRejected(60, 15)
        with self.assertRaises(control.CommandRejected):
            await session.stopped(allow_already_idle=True)

    async def test_lost_start_reply_still_stops(self):
        session = AsyncMock()
        session.latest = idle()
        session.feed.return_value = idle()
        session.stopped.return_value = "stop_acknowledged"

        async def send(field, *args, **kwargs):
            if field == 50:
                raise TimeoutError("simulated lost start reply")

        session.send.side_effect = send
        client = AsyncMock()
        client.services = unittest.mock.Mock()
        client.services.get_service.return_value = object()
        client.services.get_characteristic.return_value.properties = ["read", "write", "notify"]
        manager = AsyncMock()
        manager.__aenter__.return_value = client
        report = {"events": [], "requests": [], "telemetry": []}
        with tempfile.TemporaryDirectory() as directory:
            key_file = Path(directory) / "key.json"
            key_file.write_text(json.dumps({"device_identifier": "fixture-device", "secret_key_hex": "0102"}))
            args = argparse.Namespace(device="fixture-device", key_file=key_file)
            with patch("bleak.BleakScanner.find_device_by_address", new=AsyncMock(return_value=object())), \
                 patch("bleak.BleakClient", return_value=manager), \
                 patch.object(control, "Session", return_value=session):
                with self.assertRaises(TimeoutError):
                    await control.exercise(args, report)
        self.assertTrue(report["start_attempted"])
        self.assertTrue(report["final_stop_attempted"])
        self.assertTrue(report["final_stop_confirmed"])
        self.assertEqual(session.stopped.await_count, 2)  # preflight + failure cleanup
        client.stop_notify.assert_awaited_once()


if __name__ == "__main__":
    unittest.main()
