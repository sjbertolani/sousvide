#!/usr/bin/env python3
"""Discover candidate Joules; optionally enumerate GATT without application writes."""

from __future__ import annotations

import argparse
import asyncio
from datetime import datetime, timezone
import json
from pathlib import Path
import sys


SERVICES = {
    "700b4321-9836-4383-a2b2-31a9098d1473",
    "c6f2d9e3-49e7-4125-9014-bfc6d669ff00",
}


def arguments() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--seconds", type=float, default=12, help="Scan duration (default: 12)")
    parser.add_argument("--device", help="Exact platform identifier from an earlier scan")
    parser.add_argument("--inspect", action="store_true", help="Connect to --device and enumerate services")
    parser.add_argument("--all", action="store_true", help="Include all nearby devices, not only Joule candidates")
    parser.add_argument("--output", type=Path, help="Save JSON locally; existing files are not overwritten")
    args = parser.parse_args()
    if not 0 < args.seconds <= 120:
        parser.error("--seconds must be greater than zero and at most 120")
    if args.inspect and not args.device:
        parser.error("--inspect requires an explicit --device identifier")
    if args.output and args.output.exists():
        parser.error("--output already exists; choose a new session filename")
    return args


async def discover(args: argparse.Namespace) -> dict:
    # Keep argument help available even before installing Bluetooth dependencies.
    from bleak import BleakClient, BleakScanner

    found = await BleakScanner.discover(timeout=args.seconds, return_adv=True)
    records = []
    selected = None
    for device, advertisement in found.values():
        name = advertisement.local_name or device.name or ""
        uuids = [value.lower() for value in advertisement.service_uuids]
        exact = bool(args.device and device.address.casefold() == args.device.casefold())
        candidate = bool(SERVICES.intersection(uuids)) or any(
            token in name.casefold() for token in ("joule", "bsv600")
        )
        if not (args.all or candidate or exact):
            continue
        record = {
            "identifier": device.address,
            "name": name,
            "candidate_only_not_verified_model": candidate,
            "rssi": advertisement.rssi,
            "service_uuids": uuids,
            "manufacturer_data": {
                str(company): data.hex()
                for company, data in advertisement.manufacturer_data.items()
            },
            "service_data": {
                uuid: data.hex() for uuid, data in advertisement.service_data.items()
            },
        }
        records.append(record)
        if exact:
            selected = device

    result = {
        "timestamp_utc": datetime.now(timezone.utc).isoformat(),
        "application_commands_sent": False,
        "characteristic_values_read": False,
        "devices": sorted(records, key=lambda item: item["identifier"]),
        "inspection": None,
    }
    if args.inspect:
        if selected is None:
            raise RuntimeError("Selected identifier was not seen in this scan; no connection attempted")
        async with BleakClient(selected, timeout=20) as client:
            result["inspection"] = {
                "identifier": selected.address,
                "services": [
                    {
                        "uuid": service.uuid,
                        "characteristics": [
                            {
                                "uuid": char.uuid,
                                "handle": char.handle,
                                "properties": list(char.properties),
                                "descriptors": [
                                    {"uuid": desc.uuid, "handle": desc.handle}
                                    for desc in char.descriptors
                                ],
                            }
                            for char in service.characteristics
                        ],
                    }
                    for service in client.services
                ],
            }
    return result


def main() -> int:
    args = arguments()
    try:
        result = asyncio.run(discover(args))
        rendered = json.dumps(result, indent=2) + "\n"
        if args.output:
            args.output.parent.mkdir(parents=True, exist_ok=True)
            with args.output.open("x", encoding="utf-8") as output:
                output.write(rendered)
        print(rendered, end="")
        return 0
    except ImportError as error:
        print(f"Missing dependency: {error}. Install bleak in a local virtual environment.", file=sys.stderr)
    except Exception as error:
        print(f"Discovery failed: {error}", file=sys.stderr)
    return 1


if __name__ == "__main__":
    raise SystemExit(main())
