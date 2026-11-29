![You wouldn't steal a sous vide!](ios/Artwork/you-wouldnt-steal-a-sous-vide.png)

<p align="center">
  <img src="SousVide-46-60-lowres.gif" alt="Offline Joule demo" width="95%">
</p>

[Watch the demo on YouTube](https://youtu.be/DbXigIjLNoc).

# Offline Joule for iPhone

Build an iPhone app that controls a Joule directly over Bluetooth, without a Breville account or internet connection for setup and cooking.

Read the story: [Own Your Sous Vide](https://medium.com/@steve.bertolani/f76cc973ba89).

Research started October 18, 2026. Latest hardware results: **October 20, 2026**. Project documentation updated **November 29, 2026**.

## One repository

This repository includes the native iPhone app and all supporting code; no separate app repository or remote package checkout is required.

| Location | Contents |
|---|---|
| [ios/](ios/README.md) | Xcode project, SwiftUI app, notifications and app icon |
| [Sources/](Sources) | Shared Bluetooth client, protocol codec, timer model and read-only Mac probe |
| [tests/](tests) | Swift and Python tests |
| [tools/](tools) | Bluetooth research utilities, IPA packaging and icon generation |
| [research/](research) | Protocol findings, hardware evidence and remaining validation |

## Native iPhone app

The first **SwiftUI + Core Bluetooth** application is implemented. Open [ios/OfflineJoule.xcodeproj](ios/OfflineJoule.xcodeproj) and follow the [build/install guide](ios/README.md). It includes local linking, Keychain pairing, live temperature, scroll-wheel temperature and hours/minutes controls, and persistent Start/Stop buttons. There is no numeric keyboard or timer-start/food-added option. The timer starts after the cooker confirms heating start and target readback, so warmup counts toward the duration. Expiry alerts and keeps holding temperature. Start fetches fresh status before acting, instead of remaining disabled because a cached reading aged out. There are no third-party dependencies or server/account flows.

**Installed and launched on the physical iPhone on November 9, 2026.** Xcode 26.3 built the arm64 app, automatic signing succeeded with the owner's Personal Team, signature verification passed, and `devicectl` installed and launched it on the iPhone 17 running iOS 26.6.2. Developer Mode is enabled and developer services are available. Real iPhone pairing, UI/control, timer notification and background/reconnection tests remain pending. Earlier validation includes twenty-one Swift protocol/state/timer tests, simulator inspection, and native Mac authentication/status against the actual cooker. See [implementation evidence and limits](research/NATIVE_APP_2026-10-20.md).

The alternative `omarchy-apple-dev` / xtool installation route has been inspected, but not installed or tested for this app. Siri/voice commands are not implemented. Once a timer countdown begins, its scheduled local alert can be delivered with the app closed if notifications are allowed. Leaving the app does not send Stop. Bluetooth callbacks maintain keepalives, supported restoration/reconnection runs when possible, and returning to the app refreshes state without replaying a heating command. Full phone background/cooking validation remains pending.

## Current status

**Local pairing, live telemetry, manual start, temperature adjustment, and stop all work over Bluetooth.** Our client obtained a local key without supplying a Breville account or cloud token, reused it across new connections, and completed two brief water-only control tests. A change from 30 °C to 29 °C was acknowledged and verified by reading the program back. Both runs ended with an acknowledged stop and fresh zero heater output/motor speed. The returned serial number and firmware match the Breville+ app.

| Device detail | Confirmed value |
|---|---|
| Model reported by Breville+ | `CSJ100` |
| Hardware revision returned over BLE | `JA` |
| Host / application firmware | `175` |
| ESP firmware | `v3.1.3` |
| API version | `13` |
| Observed Bluetooth service | Legacy Joule service; UUID omitted from this overview |

The initial product link was for the Joule Turbo. This actual device exposes the legacy Joule protocol; the public retail-model mapping for the app's `CSJ100` identifier remains unresolved. Implementation will follow the measured device behavior. See the [hardware report](research/HARDWARE_DISCOVERY_2026-10-20.md) for the request/reply sequence, provenance, and limitations.

The owner confirmed a **steady white light** after the control tests. A subsequent [power-cycle test](research/POWER_CYCLE_2026-10-20.md) successfully reused the saved key without another button press and received thirteen status samples at approximately **28.00 °C**, with heater output **0**, motor RPM **0**, and `NO_ERROR`. No explicit error-clear or reset command was sent. See also [manual control results](research/MANUAL_CONTROL_2026-10-20.md) and [local pairing/status results](research/LOCAL_PAIRING_AND_STATUS_2026-10-20.md).

**Router-block result:** saved-key authentication, live status, manual start, change/readback to 29 °C, and stop all succeeded after the owner reported blocking the Joule in the router. A subsequent restart with that block retained also allowed saved-key authentication and twelve live status samples, without another button press. Latest readings: approximately 29.38 °C, zero heater output/motor speed, and `NO_ERROR`. See [router-block evidence and isolation limits](research/ROUTER_BLOCK_2026-10-20.md). Router enforcement has not been independently inspected; control commands were tested before that last restart, and status/authentication afterward.

**Not yet demonstrated:** first-time commissioning without prior Breville setup, long cooking sessions, temperature calibration, or cooker control from the actual iPhone app. The experiments establish the core local protocol on this already configured cooker, not a finished offline product.

This repository contains the first native app, research, and desktop diagnostic utilities. It does not yet contain a decompiled Breville application or firmware dump. Raw local Bluetooth results and pairing keys are excluded from Git.

## Implementation direction

Use **SwiftUI + Core Bluetooth** to communicate directly with the observed service, store any paired-device key in the local Keychain, and bundle required assets and presets. No backend is planned. Apple's installation/signing requirements are separate from account-free cooker operation; free Xcode provisioning requires periodic reinstallation, as covered in the [iPhone specification](research/IOS_SPEC.md).

Next milestones:

1. Test local linking, live temperature, controls and confirmed stop in the installed iPhone app. Installation, launch, Developer Mode and Apple signing are complete.
2. Validate reconnect, locked-phone behavior, timers, and long sessions.
3. Investigate first-time commissioning without prior official-app setup.
4. Decompile the official app and audit temperature regulation, supervisory shutdown thresholds, and firmware-enforced protections; see the [control and safety audit plan](research/CONTROL_AND_SAFETY_AUDIT.md).

Turbo/Primetime recipe acceleration is outside the initial manual-control implementation.

## Privacy and publication

Documentation uses placeholders for device-specific Bluetooth identifiers, and the cooker's advertised name is redacted from the hardware report. The README omits the full service UUID; shared protocol UUIDs remain in implementation/research files because they identify the Joule interface rather than a particular appliance. Keys, serial numbers, raw authenticated captures and local build products belong in ignored directories. Personal Apple signing settings stay in ignored `ios/Signing.local.xcconfig`; the shared project does not contain a fixed development team.

Earlier versions of the hardware report still contain the previous advertised name; current-file device-name redactions do not remove those historical versions. The repository has not been made public as part of this update.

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

[pair_joule.py](tools/pair_joule.py) obtains a local key through the pairing exchange, prompts for a single physical button press, submits the returned key, and saves it with owner-only permissions. [status_joule.py](tools/status_joule.py) uses that saved key to read limits, recent events and live telemetry without cooking commands. [control_test_joule.py](tools/control_test_joule.py) is a separate attended water-only experiment that **does heat the water** and then attempts/verifies stopping; it is not a general-purpose cooking app.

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

# Pair locally; use a new output/key filename, and press the top button once when prompted.
.venv/bin/python tools/pair_joule.py --device '<identifier from scan>' --output captures/pairing.json --key-file captures/local-key.json

# Authenticate with the saved local key and read status without starting a cook.
.venv/bin/python tools/status_joule.py --device '<identifier from scan>' --key-file captures/local-key.json --output captures/status.json
```

Use a new output filename for each run; the tools refuse to overwrite existing captures. On macOS the identifier is generally a Core Bluetooth UUID, not a Bluetooth MAC address. If discovery misses the expected name/service, `--all` includes all nearby devices for manual identification. GATT inspection temporarily occupies the cooker connection and disconnects on completion. A sandbox can prevent adapter access even when macOS Bluetooth is available.

## Evidence and validation

Completed: real discovery, identity, local key exchange, saved-key authentication on new connections and after power loss, live telemetry, manual start, setpoint change/readback, and verified stop. Status/control also succeeded under the owner-reported router block, with authentication/status repeated after restart. Independent verification of network isolation, first-time commissioning and long sessions remain pending.

Twelve Python tests cover packet fixtures, decoding, preflight handling, and stop cleanup after a simulated lost start reply. Twenty-one Swift tests cover native protocol/state handling, timer behavior, and fresh-state start/update decisions. Run them with:

```sh
.venv/bin/python -m unittest discover -s tests -v
swift test
```

`captures/`, `private-analysis/`, `.venv/`, and Python caches are ignored. Keep raw traces, serial numbers, peripheral identifiers, APKs, firmware binaries, and pairing keys there rather than committing them. The hardware report records capture hashes so local evidence can be checked without publishing its contents.
