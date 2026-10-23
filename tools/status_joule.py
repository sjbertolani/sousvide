#!/usr/bin/env python3
"""Read limits/events/telemetry with optional local authentication; never control heat."""

from __future__ import annotations

import argparse
import asyncio
from datetime import datetime, timezone
import json
import math
import os
from pathlib import Path
import secrets
import struct
import time

from identify_joule import SERVICE, WRITE, READ, NOTIFY, fields, varint


# Explicitly limited to diagnostic operations from the legacy schema.
OPERATIONS = {"limits": (180, b""), "recent_events": (92, b""),
              "live_feed": (70, b"\x08\x01"), "keepalive": (72, b"")}
STEPS = {0: "UNKNOWN", 1: "PRE_HEAT", 2: "WAIT_FOR_FOOD", 3: "COOK",
         4: "WAIT_FOR_REMOVE_FOOD", 5: "ERROR", 6: "WAIT_FOR_UPDATE"}
ERRORS = {0: "NO_ERROR", 1: "SOFT_ERROR", 2: "HARD_ERROR"}
REASONS = {0: "NO_REASON", 1: "HARDWARE_FAILURE", 2: "BUTTON_PRESSED",
           3: "LOW_WATER_LEVEL", 4: "TIPPED_OVER", 5: "OVERHEATING",
           6: "POWER_LOSS", 7: "HEATER_THERMISTOR", 8: "BATH_THERMISTOR",
           9: "PRESSURE_SENSOR", 10: "ACCELEROMETER", 11: "BAD_MOTOR",
           12: "STUCK_MOTOR", 13: "BAD_HEATER", 14: "FIRMWARE_CRASH"}


def request(operation: str, handle: int, key: bytes | None = None) -> bytes:
    if operation == "authenticate":
        if not key:
            raise ValueError("Local authentication requires a saved device key")
        field, body = 130, b"\x0a" + varint(len(key)) + key
    else:
        field, body = OPERATIONS[operation]
    return (b"\x0d" + struct.pack("<I", handle) + b"\x2a\x00\x32\x00"
            + varint(field * 8 + 2) + varint(len(body)) + body)


def values(data: bytes) -> dict:
    """Retain field presence; never interpret a missing sensor/enum as zero."""
    result = {}
    for number, wire, value in fields(data):
        if wire == 0:
            result[number] = value
        elif wire == 5:
            measured = struct.unpack("<f", value)[0]
            result[number] = {"float32": measured if math.isfinite(measured) else None, "hex": value.hex()}
            if not math.isfinite(measured):
                result[number]["validity"] = "non_finite"
        else:
            result[number] = {"wire": wire, "hex": value.hex()}
    return result


def decode(data: bytes) -> list[dict]:
    decoded = []
    for number, wire, body in fields(data):
        if wire != 2 or number not in (71, 90, 93, 181, 15, 17, 131):
            continue
        raw = values(body)
        item = {"message_field": number, "raw_fields": raw}
        if number == 90:
            item["kind"] = "telemetry"
            integer_names = {1: "feed_id", 2: "sequence_number", 3: "device_timestamp_ms",
                             12: "time_remaining_s", 54: "motor_rpm", 63: "motor_fault_flag_raw_unvalidated"}
            float_names = {10: "bath_temp_c", 50: "heater_temp_c", 52: "upper_board_temp_c",
                           53: "lower_board_temp_c", 55: "heater_pwm", 56: "motor_voltage",
                           57: "motor_pwm", 58: "motor_current", 61: "pressure"}
            for field, name in integer_names.items():
                if isinstance(raw.get(field), int):
                    item[name] = raw[field]
            if "motor_rpm" in item and item["motor_rpm"] & (1 << 31):
                item["motor_rpm"] = (item["motor_rpm"] & 0xffffffff) - (1 << 32)
            for field, name in float_names.items():
                if isinstance(raw.get(field), dict) and "float32" in raw[field]:
                    item[name] = raw[field]["float32"]
            if 4 in raw:
                item["error_state"] = ERRORS.get(raw[4], f"UNKNOWN_{raw[4]}")
            if 11 in raw:
                item["program_step"] = STEPS.get(raw[11], f"UNKNOWN_{raw[11]}")
        elif number == 93:
            item.update(kind="recent_event", event_type=raw.get(1),
                        event_reason=REASONS.get(raw.get(2), f"UNKNOWN_{raw.get(2)}"),
                        event_timestamp=raw.get(3))
        elif number == 181:
            item.update(kind="limits", result=raw.get(1), max_temp_c=raw.get(2, {}).get("float32"))
        elif number == 71:
            item.update(kind="feed_reply", result=raw.get(1))
        elif number == 131:
            item.update(kind="authentication_reply", result=raw.get(1, 0))
        else:
            item["kind"] = "unhandled" if number == 15 else "recipient_unavailable"
        decoded.append(item)
    return decoded


async def query(args, report):
    from bleak import BleakClient, BleakScanner

    key = None
    if args.key_file:
        saved = json.loads(args.key_file.read_text())
        if saved.get("device_identifier", "").casefold() != args.device.casefold():
            raise ValueError("Saved key belongs to a different device identifier")
        key = bytes.fromhex(saved["secret_key_hex"])
        if not key:
            raise ValueError("Saved key is empty")
    device = await BleakScanner.find_device_by_address(args.device, timeout=12)
    if device is None:
        raise RuntimeError("Selected device not advertising; another app may hold its connection")
    async with BleakClient(device, timeout=20) as client:
        if not client.services.get_service(SERVICE):
            raise RuntimeError("Observed legacy profile absent; no commands sent")
        for uuid, prop in ((WRITE, "write"), (READ, "read"), (NOTIFY, "notify")):
            char = client.services.get_characteristic(uuid)
            if char is None or prop not in char.properties:
                raise RuntimeError(f"Missing expected {prop} characteristic; no commands sent")
        wake = asyncio.Event()
        start = time.monotonic()
        seen = set()

        def record(source, data):
            event = {"elapsed_s": round(time.monotonic() - start, 3), "source": source, "hex": bytes(data).hex()}
            report["events"].append(event)
            if source == "read" and data and bytes(data) not in seen:
                seen.add(bytes(data))
                try:
                    event["decoded"] = decode(bytes(data))
                    report["messages"].extend(event["decoded"])
                except (ValueError, TypeError, AttributeError) as error:
                    event["decode_error"] = str(error)

        def notify(_char, data):
            record("notification", data)
            wake.set()

        async def read_pending(timeout):
            try:
                await asyncio.wait_for(wake.wait(), timeout=timeout)
            except asyncio.TimeoutError:
                pass
            wake.clear()
            record("read", await client.read_gatt_char(READ))

        async def send(operation):
            packet = request(operation, secrets.randbits(32) or 1, key=key)
            report["requests"].append({"operation": operation, "hex": packet.hex(), "acknowledged": False})
            await client.write_gatt_char(WRITE, packet, response=True)
            report["requests"][-1]["acknowledged"] = True

        await client.start_notify(NOTIFY, notify)
        try:
            await asyncio.sleep(0.5)
            record("read", await client.read_gatt_char(READ))
            if key:
                await send("authenticate")
                deadline = time.monotonic() + 5
                auth = None
                while time.monotonic() < deadline:
                    await read_pending(0.75)
                    auth = next((m for m in report["messages"] if m["kind"] == "authentication_reply"), None)
                    if auth is not None:
                        break
                if auth is None or auth["result"] != 0:
                    raise RuntimeError("Saved-key authentication did not succeed; no status requests sent")
                report["authenticated"] = True
            for operation in ("limits", "recent_events", "live_feed"):
                await send(operation)
                await read_pending(1)
            deadline = time.monotonic() + 12
            keepalive_at = time.monotonic() + 3
            while time.monotonic() < deadline:
                if time.monotonic() >= keepalive_at:
                    await send("keepalive")
                    keepalive_at = time.monotonic() + 3
                await read_pending(0.75)
        finally:
            await client.stop_notify(NOTIFY)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--device", required=True)
    parser.add_argument("--output", required=True, type=Path)
    parser.add_argument("--key-file", type=Path, help="Optional locally paired device key; no cloud credentials")
    args = parser.parse_args()
    args.output.parent.mkdir(parents=True, exist_ok=True)
    with os.fdopen(os.open(args.output, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600), "w", encoding="utf-8") as output:
        report = {"timestamp_utc": datetime.now(timezone.utc).isoformat(),
                  "device_identifier": args.device, "heating_or_settings_commands": False,
                  "requests": [], "events": [], "messages": []}
        try:
            asyncio.run(asyncio.wait_for(query(args, report), timeout=55))
        except Exception as error:
            report["error"] = f"{type(error).__name__}: {error}"
        finally:
            output.write(json.dumps(report, indent=2, allow_nan=False) + "\n")
        telemetry = [m for m in report["messages"] if m["kind"] == "telemetry"]
        latest = {k: v for k, v in telemetry[-1].items() if k not in ("raw_fields", "message_field")} if telemetry else None
        print(json.dumps({"error": report.get("error"),
                          "authenticated": report.get("authenticated", False),
                          "requests": [{"operation": r["operation"], "acknowledged": r["acknowledged"]} for r in report["requests"]],
                          "replies": [{k: v for k, v in m.items() if k != "raw_fields"} for m in report["messages"] if m["kind"] != "telemetry"],
                          "telemetry_samples": len(telemetry), "latest_telemetry": latest}, indent=2, allow_nan=False))
        return 0 if report["messages"] and "error" not in report else 1


if __name__ == "__main__":
    raise SystemExit(main())
