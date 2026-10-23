# Offline Joule for iPhone — first native build

Open **[OfflineJoule.xcodeproj](OfflineJoule.xcodeproj)**. Choose the `OfflineJoule` scheme. The project references the repository's local Swift package; it has no third-party package dependencies and requires no project generator.

The source targets iOS 16 or later. It was built with Xcode 15.2 / Swift 5.9.2, including an unsigned arm64 device build and an iOS 17.2 simulator build. The owner's iPhone 17 reports iOS 26.6.2 and is visible as paired over USB. Installation and real iPhone behavior have **not** been verified yet. An old Xcode build succeeding does not establish compatibility of its device-debugging tools with iOS 26.

## What this version includes

- Direct Core Bluetooth discovery and identity/status queries for the observed legacy `700b…` Joule profile.
- Button-authorized local linking and a device key stored in the iPhone Keychain, excluded from iCloud synchronization.
- Reuse of saved pairing and reconnection to the last selected cooker, without automatically starting or replaying cooking commands.
- Live bath temperature, device state, confirmed target, firmware details and clearly marked stale/disconnected readings.
- Manual start, target adjustment with program readback, and stop confirmation using the application reply plus fresh zero-output telemetry. Idle stop result 8 is handled only after state verification.
- °C/°F display and temperature plus duration controls in minutes or hours, including fractional hours. Timer options: on confirmed heating start (the owner's chosen default; includes warmup), on observing the target (within 0.3 °C), or after tapping **Food added**. Starting a cook arms its timer only after successful program acknowledgement and target readback. The owner's chosen end behavior is an alert while continuing to hold temperature.
- A saved countdown and local notification. Timer expiry alerts and **keeps holding temperature**; it does not send a stop command. Once counting down, a scheduled notification does not depend on the app continuing to run, provided notifications are allowed. Preheat detection requires the app to receive fresh Bluetooth telemetry; keep it open and connected until the countdown begins. If that observation is missed, timing starts when the target is next observed. No guaranteed background preheat detection or autonomous timed shutdown is claimed.
- Local notification scheduling, Bluetooth background-mode declaration and central state restoration. These platform hooks are implemented but need real-phone lifecycle testing; they do not guarantee continuous app execution.

There is no login, backend, analytics SDK, remote recipe dependency or outbound HTTP client. Pairing happens on this phone. The app does not import the Mac research key or display raw pairing material. It sends ordinary program commands to the existing firmware and does not replace its temperature controller.

## Temperature plus time

For example, enter **54.5 °C**, **1.5 hours**, leave **When heating starts** selected, then **Start heating**. The countdown begins after the cooker confirms the program start and target readback, including the warmup period. When time expires, the phone alerts you and Joule continues holding temperature. You can alternatively count from observing the target or explicitly tap **Food added**. This build uses form controls; Siri/voice commands are not implemented.

You can also set a timer for an already running cook. Cancelling the timer leaves heating running. A confirmed **Stop cooker** cancels it; a lost Bluetooth connection does not. The timer deadline survives app relaunch. Changing the target does not restart an existing countdown; a timer still waiting for its original target will continue waiting until you cancel and set a replacement.

The reviewed original-profile implementation in [`joule-ble`](https://github.com/arcsur/joule-ble/blob/06e5e811a472bf16e478c578fd248b79f0a5a5ba/src/joule_ble/client.py) sends `MANUAL` without `cookTime` and manages timing in software. That is a reference implementation, not proof this appliance cannot support any device timer. Our hardware tests have verified manual commands, not timed firmware completion. ChefSteps confirms that [Joule continues cooking after losing its phone/network connection](https://support.chefsteps.com/hc/en-us/articles/214790967-Will-Joule-keep-cooking-if-my-phone-dies-or-shuts-off-or-my-WiFi-or-Bluetooth-goes-down). Autonomous timed shutdown remains a separate protocol/firmware investigation; a phone-local notification is not a shutdown mechanism.

## Install on the connected iPhone

Latest device check: Developer Mode is **enabled**, and the phone is paired over USB. `security find-identity -v -p codesigning` still reports zero valid signing identities. Xcode 15.2's `devicectl` also reports that the developer disk image could not be mounted, with `ddiServicesAvailable: false`; device debugging remains unverified.

1. Developer Mode is now enabled on the connected iPhone; this prerequisite is complete.
2. In Xcode, open **Settings → Accounts** and sign in to the Apple Account you want to use for development.
3. Open this project, select the `OfflineJoule` app target, and open **Signing & Capabilities**. Keep automatic signing enabled and choose your team. Change the bundle identifier if Xcode reports a conflict.
4. Select the connected iPhone as the run destination and press **Run**. Complete any device trust/developer prompts. If the old Xcode tools refuse the phone's newer iOS version, use a compatible newer Xcode and reopen the same project. No global toolchain was changed by this implementation.

These are Apple installation requirements, not a Breville account or an app login. A free Personal Team can be used for development; its provisioning expires after seven days and requires rebuilding/reinstallation. No paid developer membership is required merely to begin this personal device test. See [Apple's device-run instructions](https://help.apple.com/xcode/mac/current/en.lproj/dev5a825a1ca.html) and [Personal Team limits](https://developer.apple.com/help/account/basics/about-your-developer-account).

## First cooker session

1. Leave Breville+ and the Mac's BLE probes disconnected. The cooker accepts one BLE client at a time.
2. Open Offline Joule, allow Bluetooth, and tap **Find my Joule**.
3. Select the nearby cooker, tap **Link with Joule**, and press its top button once when requested. Do not hold the button down.
4. Wait for live temperature and a current device state. The app queries the device's temperature limit and reads any existing program. It does not start a program on connection.
5. Begin with an attended water-only test. Enter a target and use **Start heating**, then **Change target**, then **Stop cooker**. Look for the stop confirmation; a disconnected app cannot claim it stopped the appliance.

Do not claim a fault has cleared merely because a historical event is no longer shown. This app does not send clear-error or reset operations. The [planned control/safety audit](../research/CONTROL_AND_SAFETY_AUDIT.md), steady-temperature behavior, fresh/reset commissioning, and long unattended runs remain outstanding.

## Build and test

From the repository root:

```sh
swift test
xcodebuild -project ios/OfflineJoule.xcodeproj -scheme OfflineJoule \
  -configuration Debug -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath build-ios CODE_SIGNING_ALLOWED=NO build
xcodebuild -project ios/OfflineJoule.xcodeproj -scheme OfflineJoule \
  -configuration Debug -sdk iphoneos -destination 'generic/platform=iOS' \
  -derivedDataPath build-ios CODE_SIGNING_ALLOWED=NO build
```

The device command produces an **unsigned** application, not an installable signed release. The simulator cannot test real BLE. The Swift tests cover packets, message handling, state presence, finite values, duplicate/out-of-order telemetry and freshness; they do not substitute for real iPhone testing.

The shared native Bluetooth client was also tested on this Mac using the actual cooker, a memory-only copy of the existing local key, and **status-only commands**:

```sh
swift run joule-probe --device '<Mac peripheral UUID>' --key-file captures/local-key.json
```

The probe has no heating CLI route. Its successful run identified host firmware 175 and read the actual cooker as idle with zero outputs. This validates the native adapter's status/authentication path, not the iPhone's Keychain, pairing UI, heating buttons or background operation.

## Source map

| Location | Role |
|---|---|
| `Sources/JouleCore` | Dependency-free protobuf wire codec, command encoding and parsed device state |
| `Sources/JouleBluetooth` | Core Bluetooth lifecycle, request matching, write queue, telemetry freshness and local key storage |
| `Sources/JouleProbe` | Read-only native hardware probe for development |
| `Tests/JouleCoreTests` | Portable Swift protocol/state tests |
| `ios/OfflineJoule` | SwiftUI controls, device details and local reminders |

The code-drawn icon can be regenerated with `swiftc tools/draw_app_icon.swift -framework AppKit -o .build/draw-app-icon` followed by `.build/draw-app-icon`, from the repository root on a Mac.
