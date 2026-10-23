# Native application implementation — October 20, 2026

A first SwiftUI iPhone app and a shared Swift/Core Bluetooth package now exist. See [build and installation instructions](../ios/README.md). The prior research-only status is superseded by this implementation; the application is not yet installed or hardware-tested on the iPhone.

## Concrete implementation

The Swift package implements the packet shapes verified by Python hardware tests: identity, local key exchange/submission, limits, recent events, live feed, keepalive, manual start, target update, program description, and stop. It preserves explicitly present zero/default fields, matches request handles, waits for both GATT acknowledgement and application response, bounds payloads to Core Bluetooth's supported write size, and sends no reset/error-clear operations.

The native adapter uses the legacy alert-then-read path, not the initially researched Turbo GATT profile. Local pairing keys are stored with `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly` and synchronizable=false. The iPhone's peripheral identifier is separate from the Mac's; keys are not bundled or imported from research artifacts.

The UI includes temperature and state, link/connect actions, manual controls, units, device details, and an optional locally scheduled reminder. Start requires current temperature/error/concurrency data and an explicitly confirmed action. Failed/uncertain control replies block repeated starts until the device is synchronized. Stop remains available during other operations, cancels the app's pending operation, and requires fresh zero outputs before confirming completion. A reminder is an alert, not a shutdown timer.

Duplicated or older telemetry sequence numbers do not refresh the sample timestamp. Sequence wrap is handled within a feed; old connection values are marked unverified after disconnect. Foreground re-entry refreshes status without replaying a start. Background Bluetooth and state-restoration hooks are implemented, but their long-session behavior is not yet tested on a physical iPhone.

## Executed verification

- Swift package compiled using Xcode 15.2 / Swift 5.9.2 on the Mac.
- Twelve Swift protocol/state tests passed, including exact start/update/stop wire fixtures, malformed input, default/presence semantics, device-result field selection, finite temperatures, stale values and sequence ordering.
- Simulator application build succeeded and was installed/launched in the existing iPhone 15 Pro / iOS 17.2 simulator. The first-launch screen was visually inspected. The simulator reported Bluetooth unavailable as expected; this is not a BLE hardware test.
- Unsigned physical iPhone arm64 build succeeded. No signing identity or profile was created, and no app was installed on the owner's phone.
- A native Swift/Core Bluetooth executable authenticated with the real cooker using a memory-only copy of the research key, identified host firmware 175, and read real idle telemetry (about 29.40 °C, motor 0 RPM, heater PWM 0). It sent no heating commands. This establishes native transport/status compatibility separately from the earlier Python control tests.

## Deployment findings

The connected iPhone is paired over USB and reports iOS 26.6.2. Its Developer Mode is disabled. The Mac's code-signing identity inventory reports zero valid identities. These are confirmed installation prerequisites, not grounds to infer a cooker/cloud problem. Xcode 15.2 sees the phone through CoreDevice, but its ability to deploy/debug this much newer OS remains unverified until Developer Mode and signing are configured.

No Apple account was added, no certificate requested, no toolchain upgraded, and no iPhone settings changed by the agent. Installing a custom native app uses Apple's signing system; the app itself requires no vendor account or runtime internet service.

## Remaining validation

Install the signed app, pair on the iPhone, read live state, and repeat attended manual-control tests. Then check disconnect/reconnect, background/lock, force-quit/relaunch, reminder delivery, a running device on reconnect, and phone/radio loss. Do not infer long-term safety or regulation behavior from a successful short command test. The official-app/firmware safety audit remains explicitly planned.
