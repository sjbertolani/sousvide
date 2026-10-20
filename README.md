# Offline Joule for iPhone

Build an iPhone app that controls a Joule directly over Bluetooth, without a Breville account or internet connection for setup and cooking.

Research started October 18, 2026. Latest hardware results: **October 20, 2026**.

## Current status

**Direct Bluetooth communication works.** Discovery, service enumeration, and a single identity request succeeded on the owner's cooker without supplying a Breville account, bearer token, or pairing key. The returned serial number and firmware match the Breville+ app.

| Device detail | Confirmed value |
|---|---|
| Model reported by Breville+ | `CSJ100` |
| Hardware revision returned over BLE | `JA` |
| Host / application firmware | `175` |
| ESP firmware | `v3.1.3` |
| API version | `13` |
| Observed Bluetooth service | `700b4321-9836-4383-a2b2-31a9098d1473` |

The initial product link was for the Joule Turbo. This actual device exposes the legacy Joule protocol; the public retail-model mapping for the app's `CSJ100` identifier remains unresolved. Implementation will follow the measured device behavior. See the [hardware report](research/HARDWARE_DISCOVERY_2026-10-20.md) for the request/reply sequence, provenance, and limitations.

**Not yet demonstrated:** temperature telemetry, local authorization for cooking controls, start/stop, first-time commissioning, or operation with the cooker's internet access blocked. No heating or settings changes have been sent. A readable identity does not establish permission to control cooking.

This repository contains research and two diagnostic utilities. It does not yet contain a working iPhone app, a decompiled Breville application, or a firmware dump. Raw local Bluetooth results exist but are excluded from Git.

## Implementation direction

Use **SwiftUI + Core Bluetooth** to communicate directly with the observed service, store any paired-device key in the local Keychain, and bundle required assets and presets. No backend is planned. Apple's installation/signing requirements are separate from account-free cooker operation; free Xcode provisioning requires periodic reinstallation, as covered in the [iPhone specification](research/IOS_SPEC.md).

Next milestones:

1. Read status and temperature without changing a cooking program.
2. Establish the local authorization sequence for cooking commands.
3. Validate manual start, setpoint adjustment, and stop in an attended water-only test.
4. Repeat with phone internet and cooker WAN access unavailable, then test reconnect and power-cycle behavior.
5. Build and validate the native iPhone app around the proven protocol.

Turbo/Primetime recipe acceleration is outside the initial manual-control implementation.

## Research

Earlier documents preserve the initial Turbo investigation; the October 20 hardware report and current status above take precedence for this actual device.

1. [Findings and feasibility](research/FINDINGS.md): evidence, existing projects, transport candidates, limitations, and recommendation.
2. [Reverse-engineering procedure](research/REVERSE_ENGINEERING.md): app acquisition/decompilation, iPhone and Android Bluetooth captures, firmware routes, and experiments.
3. [iPhone implementation specification](research/IOS_SPEC.md): architecture, pairing, offline behavior, timer semantics, installation, and acceptance tests.
4. [Source audit](research/SOURCE_AUDIT.md): exact revisions inspected and contradictions that must be resolved.
5. [Evidence template](research/DEVICE_SESSION.md): record the actual cooker's model, firmware, services, and test results.
6. [REA analysis workflow](research/REA_WORKFLOW.md): use the owner's local reverse-engineering toolkit for APK, bundle, and native-code analysis.

## Run the diagnostics

[discover_joule.py](tools/discover_joule.py) scans advertisements and optionally enumerates a selected device's GATT services. It sends no application commands or characteristic-value reads. [identify_joule.py](tools/identify_joule.py) subscribes to the observed legacy notification characteristic, sends one identity request, and reads the reply. It exposes no heating, pairing, or settings operations. These are desktop research tools, not the iPhone app.

Tested on this Mac with Python **3.11.5**, [Bleak](https://github.com/hbldh/bleak) **3.0.2**, and PyObjC **12.2.2**. Set up a local Python environment:

```sh
python3 -m venv .venv
.venv/bin/python -m pip install -r requirements.txt
```

Close Breville+ and other Bluetooth clients before connecting. Keep the cooker powered on and idle. Allow Bluetooth access when macOS requests it.

```sh
# Discover candidates and obtain this computer's peripheral identifier.
.venv/bin/python tools/discover_joule.py --output captures/advertisements.json

# Enumerate services on the selected device without application commands.
.venv/bin/python tools/discover_joule.py --device '<identifier from scan>' --inspect --output captures/gatt.json

# Send one identity request on the verified legacy profile.
.venv/bin/python tools/identify_joule.py --device '<identifier from scan>' --output captures/identity.json
```

Use a new output filename for each run; the tools refuse to overwrite existing captures. On macOS the identifier is generally a Core Bluetooth UUID, not a Bluetooth MAC address. If discovery misses the expected name/service, `--all` includes all nearby devices for manual identification. GATT inspection temporarily occupies the cooker connection and disconnects on completion. A sandbox can prevent adapter access even when macOS Bluetooth is available.

## Evidence and validation

Completed: real advertisement discovery, GATT inventory, and an identity request/reply on this cooker; Python syntax and CLI argument checks; an explicit wire fixture confirming the identity probe contains only envelope fields and request field 152. Cooking and fully offline operation remain untested.

`captures/`, `private-analysis/`, `.venv/`, and Python caches are ignored. Keep raw traces, serial numbers, peripheral identifiers, APKs, firmware binaries, and pairing keys there rather than committing them. The hardware report records capture hashes so local evidence can be checked without publishing its contents.
