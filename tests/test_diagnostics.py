"""Offline wire and decoding checks; these never connect to Bluetooth."""

import json
from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
import identify_joule as identity
import pair_joule as pairing
import status_joule as status


class DiagnosticWireTests(unittest.TestCase):
    def test_requests_match_independent_wire_fixtures(self):
        expected = {
            "limits": "0d785634122a003200a20b00",
            "recent_events": "0d785634122a003200e20500",
            "live_feed": "0d785634122a003200b204020801",
            "keepalive": "0d785634122a003200c20400",
        }
        for operation, wire in expected.items():
            with self.subTest(operation=operation):
                self.assertEqual(status.request(operation, 0x12345678).hex(), wire)

    def test_cooking_and_error_clear_are_not_exposed(self):
        for number in (50, 52, 60, 104, 1000):
            with self.subTest(number=number), self.assertRaises(ValueError):
                pairing.packet(number)
        with self.assertRaises(KeyError):
            status.request("start_cook", 1)
        with self.assertRaises(ValueError):
            status.request("authenticate", 1)

    def test_temperature_and_missing_state(self):
        # Envelope field 90; field 10 float32=53.5. No error/program state fields.
        reading = status.decode(bytes.fromhex("d205055500005642"))[0]
        self.assertEqual(reading["bath_temp_c"], 53.5)
        self.assertNotIn("error_state", reading)
        self.assertNotIn("program_step", reading)
        self.assertNotIn("heater_pwm", reading)

    def test_nonfinite_auxiliary_value_stays_valid_json(self):
        # Envelope field 90; inner field 64 float32=positive infinity.
        reading = status.decode(bytes.fromhex("d2050685040000807f"))[0]
        auxiliary = reading["raw_fields"][64]
        self.assertIsNone(auxiliary["float32"])
        self.assertEqual(auxiliary["hex"], "0000807f")
        self.assertEqual(auxiliary["validity"], "non_finite")
        json.dumps(reading, allow_nan=False)

    def test_recent_event_is_separate_from_current_state(self):
        # Reply field 93; event type 2, reason 4 (tipped over), timestamp 0.
        event = status.decode(bytes.fromhex("ea0506080210041800"))[0]
        self.assertEqual(event["kind"], "recent_event")
        self.assertEqual(event["event_reason"], "TIPPED_OVER")
        self.assertNotIn("error_state", event)

    def test_truncated_messages_do_not_become_telemetry(self):
        for packet in ("d2050555", "d205", "00", "80"):
            with self.subTest(packet=packet), self.assertRaises(ValueError):
                status.decode(bytes.fromhex(packet))


if __name__ == "__main__":
    unittest.main()
