#!/usr/bin/env python3
"""Send only IdentifyCirculatorRequest on the observed legacy Joule BLE profile."""

from __future__ import annotations

import argparse
import asyncio
from datetime import datetime, timezone
import json
from pathlib import Path
import secrets
import struct
import time


SERVICE = "700b4321-9836-4383-a2b2-31a9098d1473"
WRITE = "700b4322-9836-4383-a2b2-31a9098d1473"
READ = "700b4323-9836-4383-a2b2-31a9098d1473"
NOTIFY = "700b4325-9836-4383-a2b2-31a9098d1473"


def varint(value: int) -> bytes:
    result = bytearray()
    while value >= 128:
        result.append((value & 127) | 128)
        value >>= 7
    result.append(value)
    return bytes(result)


def read_varint(data: bytes, pos: int) -> tuple[int, int]:
    value = 0
    for shift in range(0, 70, 7):
        if pos >= len(data):
            raise ValueError("Truncated varint")
        byte = data[pos]
        pos += 1
        if shift == 63 and byte > 1:
            raise ValueError("Varint exceeds uint64")
        value |= (byte & 127) << shift
        if not byte & 128:
            return value, pos
    raise ValueError("Varint too long")


def fields(data: bytes) -> list[tuple[int, int, int | bytes]]:
    if len(data) > 65536:
        raise ValueError("Message exceeds diagnostic size bound")
    result = []
    pos = 0
    while pos < len(data):
        tag, pos = read_varint(data, pos)
        number, wire = tag >> 3, tag & 7
        if not 0 < number < (1 << 29):
            raise ValueError("Invalid field number")
        if wire == 0:
            value, pos = read_varint(data, pos)
        else:
            if wire == 2:
                length, pos = read_varint(data, pos)
            elif wire in (1, 5):
                length = 8 if wire == 1 else 4
            else:
                raise ValueError(f"Unsupported wire type {wire}")
            if length > len(data) - pos:
                raise ValueError("Truncated field")
            value = data[pos:pos + length]
            pos += length
        result.append((number, wire, value))
    return result


def identify_request(handle: int) -> bytes:
    # Legacy schema: fixed32 handle=1, required bytes sender=5/recipient=6,
    # empty IdentifyCirculatorRequest=152. No other operation is exposed here.
    return b"\x0d" + struct.pack("<I", handle) + b"\x2a\x00\x32\x00" + varint(152 * 8 + 2) + b"\x00"


def decode_identity(data: bytes) -> list[dict]:
    names = {
        1: "name", 2: "firmware_version", 3: "hardware_version",
        4: "serial_number", 5: "ble_mac_address", 6: "softdevice_version",
        7: "bootloader_version", 8: "app_firmware_version",
        9: "esp_firmware_version", 10: "certificate_version", 11: "model_number",
        12: "api_version", 13: "hardware_options", 14: "build_date",
    }
    replies = []
    for number, wire, value in fields(data):
        if number != 153 or wire != 2:
            continue
        identity = {}
        for inner, kind, val in fields(value):
            key = names.get(inner, f"unknown_field_{inner}")
            if inner <= 11 and kind == 2:
                identity[key] = val.decode("utf-8", errors="replace")
            elif kind == 0:
                identity[key] = val
            else:
                identity[key] = {"wire_type": kind, "hex": val.hex()}
        replies.append(identity)
    return replies


async def query(args: argparse.Namespace, report: dict) -> None:
    from bleak import BleakClient, BleakScanner

    device = await BleakScanner.find_device_by_address(args.device, timeout=12)
    if device is None:
        raise RuntimeError("Selected Joule was not seen; no command sent")
    report["advertised_name"] = device.name
    async with BleakClient(device, timeout=20) as client:
        if not client.services.get_service(SERVICE):
            raise RuntimeError("Expected legacy service absent; no command sent")
        for uuid, prop in ((WRITE, "write"), (READ, "read"), (NOTIFY, "notify")):
            char = client.services.get_characteristic(uuid)
            if char is None or prop not in char.properties:
                raise RuntimeError(f"Expected {prop} property absent on {uuid}; no command sent")

        wake = asyncio.Event()
        start = time.monotonic()

        def record(source: str, data: bytes) -> None:
            event = {"elapsed_seconds": round(time.monotonic() - start, 3), "source": source, "hex": bytes(data).hex()}
            if source != "notification":
                try:
                    event["fields"] = [{"number": n, "wire_type": w} for n, w, _ in fields(bytes(data))]
                    identities = decode_identity(bytes(data))
                    if identities:
                        event["identity_replies"] = identities
                        report["identity_replies"].extend(identities)
                except ValueError as error:
                    event["parse_error"] = str(error)
            report["events"].append(event)

        def notified(_char, data):
            record("notification", data)
            wake.set()

        await client.start_notify(NOTIFY, notified)
        try:
            await asyncio.sleep(0.5)
            initial = await client.read_gatt_char(READ)
            record("initial_read", initial)
            wake.clear()
            payload = identify_request(secrets.randbits(32) or 1)
            report["request_hex"] = payload.hex()
            report["request_attempted"] = True
            await client.write_gatt_char(WRITE, payload, response=True)
            report["gatt_write_acknowledged"] = True
            deadline = time.monotonic() + 10
            while time.monotonic() < deadline:
                try:
                    await asyncio.wait_for(wake.wait(), timeout=min(0.75, max(0.01, deadline - time.monotonic())))
                except asyncio.TimeoutError:
                    pass
                wake.clear()
                response = await client.read_gatt_char(READ)
                record("response_read", response)
                # An initial queued identity does not establish a response to this request.
                if report["events"][-1].get("identity_replies"):
                    break
        finally:
            await client.stop_notify(NOTIFY)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--device", required=True)
    parser.add_argument("--output", required=True, type=Path)
    args = parser.parse_args()
    args.output.parent.mkdir(parents=True, exist_ok=True)
    # Reserve the result path before any hardware operations; save partial evidence on failure.
    with args.output.open("x", encoding="utf-8") as output:
        report = {
            "timestamp_utc": datetime.now(timezone.utc).isoformat(),
            "device_identifier": args.device,
            "operation": "identify_only",
            "request_attempted": False,
            "gatt_write_acknowledged": False,
            "heating_or_settings_commands": False,
            "identity_replies": [],
            "events": [],
        }
        try:
            asyncio.run(asyncio.wait_for(query(args, report), timeout=55))
        except Exception as error:
            report["error"] = f"{type(error).__name__}: {error}"
        finally:
            output.write(json.dumps(report, indent=2) + "\n")
        # Identity payload includes private identifiers; keep those in the local capture.
        public = {k: v for k, v in report.items() if k not in ("events", "identity_replies", "device_identifier")}
        public["identity_replies"] = [{k: v for k, v in item.items() if k not in ("serial_number", "ble_mac_address")} for item in report["identity_replies"]]
        public["event_count"] = len(report["events"])
        print(json.dumps(public, indent=2))
        return 0 if report["identity_replies"] and "error" not in report else 1


if __name__ == "__main__":
    raise SystemExit(main())
