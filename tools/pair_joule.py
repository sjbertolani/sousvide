#!/usr/bin/env python3
"""Authorize locally with the physical button and save a device key; never heat."""

from __future__ import annotations

import argparse
import asyncio
from datetime import datetime, timezone
import json
import os
from pathlib import Path
import secrets
import struct
import time

from identify_joule import SERVICE, WRITE, READ, NOTIFY, fields, varint


def packet(field: int, body: bytes = b"") -> bytes:
    if field not in (120, 125, 130):
        raise ValueError("Only key-exchange, cancel and submit-key operations allowed")
    return (b"\x0d" + struct.pack("<I", secrets.randbits(32) or 1)
            + b"\x2a\x00\x32\x00" + varint(field * 8 + 2) + varint(len(body)) + body)


async def pair(args, report):
    from bleak import BleakClient, BleakScanner

    device = await BleakScanner.find_device_by_address(args.device, timeout=12)
    if device is None:
        raise RuntimeError("Selected device not advertising; close Breville+ and retry")
    async with BleakClient(device, timeout=20) as client:
        if not client.services.get_service(SERVICE):
            raise RuntimeError("Expected legacy service absent")
        for uuid, prop in ((WRITE, "write"), (READ, "read"), (NOTIFY, "notify")):
            char = client.services.get_characteristic(uuid)
            if char is None or prop not in char.properties:
                raise RuntimeError(f"Required {prop} characteristic absent")
        wake = asyncio.Event()
        start = time.monotonic()

        def notify(_char, data):
            report["events"].append({"source": "notification", "hex": bytes(data).hex(), "elapsed_s": round(time.monotonic() - start, 3)})
            wake.set()

        async def exchange(field, expected, body=b"", timeout=10):
            outgoing = packet(field, body)
            report["requests"].append({"field": field, "hex": outgoing.hex()})
            await client.write_gatt_char(WRITE, outgoing, response=True)
            if field == 120:
                print("Pairing request sent. Press the Joule's top button ONCE now; do not hold it.", flush=True)
            deadline = time.monotonic() + timeout
            while time.monotonic() < deadline:
                try:
                    await asyncio.wait_for(wake.wait(), timeout=0.75)
                except asyncio.TimeoutError:
                    pass
                wake.clear()
                raw = bytes(await client.read_gatt_char(READ))
                event = {"source": "read", "hex": raw.hex(), "elapsed_s": round(time.monotonic() - start, 3)}
                report["events"].append(event)
                try:
                    for number, wire, value in fields(raw):
                        if number == expected and wire == 2:
                            return list(fields(value))
                except ValueError as error:
                    event["decode_error"] = str(error)
            raise TimeoutError(f"No application reply field {expected} within {timeout} seconds")

        await client.start_notify(NOTIFY, notify)
        try:
            await asyncio.sleep(0.5)
            initial = bytes(await client.read_gatt_char(READ))
            report["events"].append({"source": "initial_read", "hex": initial.hex()})
            try:
                reply = await exchange(120, 121, timeout=60)
            except TimeoutError:
                # End only this key-exchange attempt; never reset existing pairing.
                await client.write_gatt_char(WRITE, packet(125), response=True)
                report["cancel_exchange_sent"] = True
                raise
            key = next((v for n, w, v in reply if n == 1 and w == 2), None)
            result = next((v for n, w, v in reply if n == 2 and w == 0), 0)
            report["exchange_result"] = result
            if result != 0 or not key:
                raise RuntimeError(f"Key exchange rejected or empty key; result={result}")
            # Preserve a received key even if immediate authentication fails.
            # File was opened exclusively with 0600 permissions before any BLE action.
            saved = {"device_identifier": args.device, "secret_key_hex": key.hex(), "authenticated": False}
            args.key_stream.write(json.dumps(saved, indent=2) + "\n")
            args.key_stream.flush()
            report["key_saved"] = True
            submission = b"\x0a" + varint(len(key)) + key
            auth_reply = await exchange(130, 131, body=submission)
            auth_result = next((v for n, w, v in auth_reply if n == 1 and w == 0), 0)
            report["authentication_result"] = auth_result
            if auth_result != 0:
                raise RuntimeError(f"Local key rejected; result={auth_result}")
            saved["authenticated"] = True
            args.key_stream.seek(0)
            args.key_stream.truncate()
            args.key_stream.write(json.dumps(saved, indent=2) + "\n")
            args.key_stream.flush()
            report["authenticated"] = True
        finally:
            await client.stop_notify(NOTIFY)


def private_file(path):
    path.parent.mkdir(parents=True, exist_ok=True)
    return os.fdopen(os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600), "w", encoding="utf-8")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--device", required=True)
    parser.add_argument("--output", type=Path, required=True, help="Private raw capture; can contain keys")
    parser.add_argument("--key-file", type=Path, required=True, help="New private key file; never overwritten")
    args = parser.parse_args()
    report = {"timestamp_utc": datetime.now(timezone.utc).isoformat(), "authenticated": False,
              "heating_or_error_clear_commands": False, "requests": [], "events": []}
    with private_file(args.output) as output, private_file(args.key_file) as key_stream:
        args.key_stream = key_stream
        try:
            asyncio.run(asyncio.wait_for(pair(args, report), timeout=110))
        except Exception as error:
            report["error"] = f"{type(error).__name__}: {error}"
        finally:
            output.write(json.dumps(report, indent=2) + "\n")
        print(json.dumps({k: v for k, v in report.items() if k not in ("requests", "events")}, indent=2))
    return 0 if report["authenticated"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
