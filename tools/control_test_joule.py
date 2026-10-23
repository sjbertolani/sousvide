#!/usr/bin/env python3
"""Attended 30 C water-only start/stop test using the locally paired legacy Joule."""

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
from status_joule import decode


class CommandRejected(RuntimeError):
    def __init__(self, field, result):
        super().__init__(f"Command {field} rejected with result {result}")
        self.field = field
        self.result = result


def bytes_field(number, body):
    return varint(number * 8 + 2) + varint(len(body)) + body


def integer_field(number, value):
    return varint(number * 8) + varint(value)


def envelope(field, body, handle):
    if field not in (50, 52, 60, 70, 72, 95, 130):
        raise ValueError("Operation outside this start/stop test")
    return b"\x0d" + struct.pack("<I", handle) + b"\x2a\x00\x32\x00" + bytes_field(field, body)


def concurrency(sample):
    return integer_field(2, sample["feed_id"]) + integer_field(3, sample["sequence_number"])


def start_body(sample):
    # Fixed 30 C target; explicitly present MANUAL=0; no timer/delay/hold metadata.
    program = b"\x0d" + struct.pack("<f", 30.0) + b"\x28\x00"
    return bytes_field(1, program) + concurrency(sample)


def update_body():
    # UpdateProgramRequest: float setPoint=2; updateProgramType=4, REGULAR=1.
    return b"\x15" + struct.pack("<f", 29.0) + b"\x20\x01"


def require_idle(sample):
    if sample.get("error_state") != "NO_ERROR":
        raise RuntimeError("Active or unknown error state; heating test refused")
    if sample.get("motor_rpm") != 0 or sample.get("heater_pwm") != 0:
        raise RuntimeError("Cooker is active or output state unknown; heating test refused")
    temperature = sample.get("bath_temp_c")
    if not isinstance(temperature, (float, int)) or not math.isfinite(temperature) or not 5 <= temperature < 29:
        raise RuntimeError("Bath temperature outside this diagnostic's 5–29 C starting range")
    if "feed_id" not in sample or "sequence_number" not in sample:
        raise RuntimeError("Missing concurrency identifiers")


class Session:
    def __init__(self, client, report):
        self.client = client
        self.report = report
        self.wake = asyncio.Event()
        self.latest = None
        self.latest_at = 0
        self.seen = set()
        self.frames = []
        self.started_at = time.monotonic()
        self.keepalive_at = time.monotonic() + 2

    def notification(self, _char, data):
        self.report["events"].append({"source": "notification", "hex": bytes(data).hex()})
        self.wake.set()

    async def read(self, timeout=0.4):
        try:
            await asyncio.wait_for(self.wake.wait(), timeout=timeout)
        except asyncio.TimeoutError:
            pass
        self.wake.clear()
        raw = bytes(await self.client.read_gatt_char(READ))
        event = {"source": "read", "elapsed_s": round(time.monotonic() - self.started_at, 3), "hex": raw.hex()}
        self.report["events"].append(event)
        if raw and raw not in self.seen:
            self.seen.add(raw)
            try:
                parsed = fields(raw)
                self.frames.append(parsed)
                event["decoded"] = decode(raw)
                for item in event["decoded"]:
                    if item["kind"] == "telemetry":
                        self.latest = item
                        self.latest_at = time.monotonic()
                        self.report["telemetry"].append({"elapsed_s": event["elapsed_s"], **item})
            except ValueError as error:
                event["decode_error"] = str(error)
        if time.monotonic() >= self.keepalive_at:
            await self.send(72)
            self.keepalive_at = time.monotonic() + 2

    async def send(self, field, body=b"", reply=None, result_field=1):
        handle = secrets.randbits(32) or 1
        raw = envelope(field, body, handle)
        entry = {"field": field, "handle": handle, "hex": raw.hex(), "gatt_acknowledged": False}
        self.report["requests"].append(entry)
        first_frame = len(self.frames)
        await self.client.write_gatt_char(WRITE, raw, response=True)
        entry["gatt_acknowledged"] = True
        if reply is None:
            return
        deadline = time.monotonic() + 6
        while time.monotonic() < deadline:
            await self.read()
            for frame in self.frames[first_frame:]:
                echoed = next((struct.unpack("<I", value)[0] for number, wire, value in frame if number == 1 and wire == 5), None)
                if echoed != handle:
                    continue
                for number, wire, value in frame:
                    if number == reply and wire == 2:
                        decoded_fields = fields(value)
                        results = [(w, v) for n, w, v in decoded_fields if n == result_field]
                        if results and (len(results) != 1 or results[0][0] != 0):
                            raise RuntimeError("Malformed command result")
                        result = results[0][1] if results else 0
                        entry["application_result"] = result
                        if result != 0:
                            raise CommandRejected(field, result)
                        return decoded_fields
        raise TimeoutError(f"No matching application reply {reply} for command {field}")

    async def feed(self):
        await self.send(70, b"\x08\x01", reply=71)
        start = time.monotonic()
        deadline = start + 5
        while time.monotonic() < deadline:
            if self.latest is not None and self.latest_at >= start - 0.1:
                return self.latest
            await self.read()
        raise TimeoutError("No fresh telemetry")

    async def stopped(self, allow_already_idle=False):
        disposition = "stop_acknowledged"
        try:
            await self.send(60, concurrency(self.latest), reply=61)
        except CommandRejected as error:
            if not (allow_already_idle and error.field == 60 and error.result == 8):
                raise
            # A recognized stop request can reject INVALID_STATE when no program
            # is running. Require both prior and subsequent idle measurements.
            require_idle(self.latest)
            disposition = "invalid_state_but_already_idle"
        stop_at = time.monotonic()
        await self.feed()
        deadline = time.monotonic() + 5
        while time.monotonic() < deadline:
            sample = self.latest or {}
            if self.latest_at >= stop_at and sample.get("motor_rpm") == 0 and sample.get("heater_pwm") == 0:
                if disposition != "stop_acknowledged":
                    require_idle(sample)
                return disposition
            await self.read()
        raise RuntimeError("Stop acknowledged but zero outputs not confirmed")


async def exercise(args, report):
    from bleak import BleakClient, BleakScanner

    saved = json.loads(args.key_file.read_text())
    if saved.get("device_identifier", "").casefold() != args.device.casefold():
        raise ValueError("Key file is for another device")
    key = bytes.fromhex(saved["secret_key_hex"])
    if not key:
        raise ValueError("Empty saved key")
    device = await BleakScanner.find_device_by_address(args.device, timeout=12)
    if device is None:
        raise RuntimeError("Device not advertising; no control attempted")
    async with BleakClient(device, timeout=20) as client:
        if not client.services.get_service(SERVICE):
            raise RuntimeError("Expected service absent")
        for uuid, prop in ((WRITE, "write"), (READ, "read"), (NOTIFY, "notify")):
            char = client.services.get_characteristic(uuid)
            if char is None or prop not in char.properties:
                raise RuntimeError(f"Missing {prop} characteristic")
        session = Session(client, report)
        await client.start_notify(NOTIFY, session.notification)
        try:
            await asyncio.sleep(0.5)
            await session.read(0.01)
            await session.send(130, bytes_field(1, key), reply=131)
            report["authenticated"] = True
            require_idle(await session.feed())
            disposition = await session.stopped(allow_already_idle=True)
            report["preflight_stop_disposition"] = disposition
            report["preflight_idle_confirmed"] = True
            require_idle(await session.feed())
            print(f"Preflight: no error and fresh zero outputs ({disposition}). Starting 30 C water-only test.", flush=True)
            report["start_attempted"] = True
            try:
                await session.send(50, start_body(session.latest), reply=51)
                report["start_acknowledged"] = True
                print("Start accepted. Observing for 12 seconds, then stopping.", flush=True)
                observation_start = time.monotonic()
                deadline = observation_start + 12
                update_sent = False
                while time.monotonic() < deadline:
                    await session.read()
                    sample = session.latest or {}
                    if time.monotonic() - session.latest_at > 3:
                        raise RuntimeError("Telemetry went stale during heating test")
                    if sample.get("error_state") != "NO_ERROR":
                        raise RuntimeError("Device reported active/unknown error during test")
                    temperature = sample.get("bath_temp_c")
                    if temperature is None or not math.isfinite(temperature) or temperature > 31:
                        raise RuntimeError("Unexpected bath temperature during test")
                    if sample.get("motor_rpm", 0) != 0:
                        report["motor_activity_observed"] = True
                    if sample.get("heater_pwm", 0) > 0:
                        report["heater_activity_observed"] = True
                    if getattr(args, "exercise_setpoint_change", False) and not update_sent and time.monotonic() - observation_start >= 4:
                        update_sent = True
                        await session.send(52, update_body(), reply=53)
                        report["setpoint_update_acknowledged"] = True
                        description = await session.send(95, integer_field(1, session.latest["feed_id"]), reply=96, result_field=3)
                        program = next((value for number, wire, value in description if number == 2 and wire == 2), None)
                        if program is None:
                            raise RuntimeError("Program description omitted after target update")
                        target = next((struct.unpack("<f", value)[0] for number, wire, value in fields(program) if number == 1 and wire == 5), None)
                        report["reported_target_after_update_c"] = target
                        if target != 29.0:
                            raise RuntimeError("Device did not report the expected 29 C updated target")
                        print("Target update accepted; device program reports 29 C. Continuing brief observation before stop.", flush=True)
            finally:
                # Execute for start rejection, lost reply, monitoring error, and cancellation.
                report["final_stop_attempted"] = True
                try:
                    await session.stopped()
                    report["final_stop_confirmed"] = True
                    print("Final stop acknowledged; fresh telemetry confirms zero heater output and motor RPM.", flush=True)
                except BaseException as error:
                    report["final_stop_error"] = f"{type(error).__name__}: {error}"
                    print("STOP NOT CONFIRMED. Unplug the cooker now.", flush=True)
                    raise
        finally:
            await client.stop_notify(NOTIFY)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--device", required=True)
    parser.add_argument("--key-file", required=True, type=Path)
    parser.add_argument("--output", required=True, type=Path)
    parser.add_argument("--water-bath-confirmed", required=True, action="store_true")
    parser.add_argument("--exercise-setpoint-change", action="store_true", help="Also test lowering the target from 30 C to 29 C")
    args = parser.parse_args()
    args.output.parent.mkdir(parents=True, exist_ok=True)
    report = {"timestamp_utc": datetime.now(timezone.utc).isoformat(), "target_c": 30,
              "start_attempted": False, "final_stop_confirmed": False,
              "error_clear_sent": False, "requests": [], "events": [], "telemetry": []}
    with os.fdopen(os.open(args.output, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600), "w", encoding="utf-8") as output:
        try:
            asyncio.run(asyncio.wait_for(exercise(args, report), timeout=100))
        except (Exception, KeyboardInterrupt) as error:
            report["error"] = f"{type(error).__name__}: {error}"
        finally:
            output.write(json.dumps(report, indent=2, allow_nan=False) + "\n")
        public = {k: v for k, v in report.items() if k not in ("events", "requests", "telemetry")}
        public["telemetry_samples"] = len(report["telemetry"])
        if report["telemetry"]:
            public["bath_temp_first_c"] = report["telemetry"][0].get("bath_temp_c")
            public["bath_temp_last_c"] = report["telemetry"][-1].get("bath_temp_c")
        print(json.dumps(public, indent=2))
    return 0 if report.get("start_acknowledged") and report["final_stop_confirmed"] and "error" not in report else 1


if __name__ == "__main__":
    raise SystemExit(main())
