# Offline Joule for iPhone — first native build

Open **[OfflineJoule.xcodeproj](OfflineJoule.xcodeproj)**. Choose the `OfflineJoule` scheme. The project references the repository's local Swift package; it has no third-party package dependencies and requires no project generator.

The source targets iOS 16 or later. It was built with Xcode 15.2 / Swift 5.9.2, including an unsigned arm64 device build and an iOS 17.2 simulator build. The owner's iPhone 17 reports iOS 26.6.2 and is visible as paired over USB. On November 9, Xcode 26.3 successfully built, signed, installed and launched the app on this physical iPhone. Real-phone linking, cooker control and lifecycle behavior remain to be tested.

## What this version includes

- Direct Core Bluetooth discovery and identity/status queries for the observed legacy `700b…` Joule profile.
- Button-authorized local linking and a device key stored in the iPhone Keychain, excluded from iCloud synchronization.
- Reuse of saved pairing and reconnection to the last selected cooker, without automatically starting or replaying cooking commands.
- Live bath temperature, device state, confirmed target, firmware details and clearly marked stale/disconnected readings.
- Manual start, target adjustment with program readback, and stop confirmation using the application reply plus fresh zero-output telemetry. Idle stop result 8 is handled only after state verification.
- A simple temperature wheel (0.1° increments) and hours/minutes wheels. No text-entry keyboard, timer-start picker, or food-added step. Start and Stop remain visible at the bottom while scrolling.
- Start requests a new reading before issuing any heating command. An idle cooker receives a manual start; an existing program receives a temperature update. The timer begins after acknowledgement and target readback, includes warmup, alerts at expiry, and continues holding temperature until Stop. Pressing Start again applies the selections and restarts the local timer.
- A saved countdown and local notification. A confirmed Stop cancels it; leaving the app does not. Bluetooth background mode, event-driven keepalives, state restoration initialized on background launch, and foreground status reconciliation are implemented. These do not guarantee that iOS will continuously execute the app or keep a connection after force-quit.

There is no login, backend, analytics SDK, remote recipe dependency or outbound HTTP client. Pairing happens on this phone. The app does not import the Mac research key or display raw pairing material. It sends ordinary program commands to the existing firmware and does not replace its temperature controller.

## Temperature plus time

For example, scroll to **33.6 °C**, **24 hours**, **0 minutes**, then press **Start**. Start checks fresh temperature/fault/concurrency data and verifies the applied program before beginning the countdown. Once linked, a stale cached reading no longer silently disables Start: tapping it requests new status and reports a specific failure if the cooker cannot be controlled. Current faults, missing data and unknown idle state still block heating commands.

The timer always includes warmup. When time expires, the phone alerts and Joule continues holding temperature. Stop is the explicit way to stop the cooker and cancel its timer. Changing the wheels takes effect when Start is pressed; if the cooker is already running, this updates its target and restarts the countdown. °C/°F units and connection details are available under the settings icon. Siri/voice commands are not implemented.

The reviewed original-profile implementation in [`joule-ble`](https://github.com/arcsur/joule-ble/blob/06e5e811a472bf16e478c578fd248b79f0a5a5ba/src/joule_ble/client.py) manages original-profile timing in software. Our app also uses a phone-local deadline; no autonomous timed shutdown is claimed. ChefSteps documents that [Joule continues cooking after losing its phone/network connection](https://support.chefsteps.com/hc/en-us/articles/214790967-Will-Joule-keep-cooking-if-my-phone-dies-or-shuts-off-or-my-WiFi-or-Bluetooth-goes-down). This app never stops a cook solely because it enters the background. Local notifications are scheduled independently of app execution once allowed. See [Apple's Bluetooth background limits](https://developer.apple.com/library/archive/documentation/NetworkingInternetWeb/Conceptual/CoreBluetooth_concepts/CoreBluetoothBackgroundProcessingForIOSApps/PerformingTasksWhileYourAppIsInTheBackground.html).

## Install on the connected iPhone

**November 9 installation retry:** Xcode **26.3 (17C529)** is installed at `~/Downloads/Xcode.app` and its first-launch setup is complete. Its device tools recognize the connected iPhone 17 running iOS 26.6.2, with Developer Mode **enabled** and **`ddiServicesAvailable: true`**. The previous developer-image compatibility failure with Xcode 15.2 is resolved. Both unsigned and signed arm64 builds completed successfully. After the owner selected a Personal Team, automatic provisioning/signing and strict signature verification succeeded; `devicectl` then installed and launched the app on the phone. The system-wide command-line selection currently points to Command Line Tools; use the new Xcode explicitly for these commands:

```sh
DEVELOPER_DIR="$HOME/Downloads/Xcode.app/Contents/Developer" xcodebuild -version
```

No global Xcode selection was changed by this retry. A valid development identity is now present and a Personal Team is selected. Physical installation and launch succeeded; pairing, UI/control, timer notifications and lifecycle validation remain pending. No Apple account email, certificate fingerprint, team ID or phone identifier is recorded here. Apple's [Xcode 26.3 release notes](https://developer.apple.com/documentation/xcode-release-notes/xcode-26_3-release-notes) list macOS 15.6+ support; this Mac runs macOS 15.7.9.

1. Developer Mode is now enabled on the connected iPhone; this prerequisite is complete.
2. In Xcode, open **Settings → Accounts** and sign in to the Apple Account you want to use for development.
3. Open this project, select the `OfflineJoule` app target, and open **Signing & Capabilities**. Keep automatic signing enabled and choose your team. Change the bundle identifier if Xcode reports a conflict.
4. Select the connected iPhone as the run destination and press **Run**. Complete any device trust/developer prompts. If the old Xcode tools refuse the phone's newer iOS version, use a compatible newer Xcode and reopen the same project. No global toolchain was changed by this implementation.

The project reads optional signing settings from ignored `ios/Signing.local.xcconfig`, so the owner's team is not committed. You can select your own team in Xcode, or create that local file with `DEVELOPMENT_TEAM = YOUR_TEAM_ID`. No Apple password or signing key belongs in a config file.

These are Apple installation requirements, not a Breville account or an app login. A free Personal Team can be used for development; its provisioning expires after seven days and requires rebuilding/reinstallation. No paid developer membership is required merely to begin this personal device test. See [Apple's device-run instructions](https://help.apple.com/xcode/mac/current/en.lproj/dev5a825a1ca.html) and [Personal Team limits](https://developer.apple.com/help/account/basics/about-your-developer-account).

## Sideload when Xcode cannot deploy to the phone

This fallback was prepared when Xcode 15.2 could build the app but could not mount the phone developer image and signing was unavailable. The upgrade to Xcode 26.3 and Personal Team setup have since enabled successful installation/launch, so this fallback was not needed or tested end-to-end.

Build an unsigned IPA from the repository root:

```sh
python3 tools/package_ios_ipa.py
```

The output is `build-ios/sideload/OfflineJoule-unsigned.ipa`, in an ignored build directory. The script checks the device platform, arm64 executable, archive integrity, and application layout. **The output still needs real Apple provisioning/signing; it cannot be installed as-is.**

[Sideloadly](https://sideloadly.io/) advertises macOS 10.12+ and iOS 7–27+ support, including free Apple Accounts. Load the IPA, select the USB-connected iPhone, sign in directly in the installer, and start installation. Leave bundle-ID changes and code/tweak injection disabled for the initial test. Free-account installs expire after seven days unless refreshed. These are upstream compatibility claims, not a completed installation test of our app. Do not put Apple credentials into this repository or chat.

The open-source alternative is [xtool](https://github.com/xtool-org/xtool); the previously inspected [omarchy-apple-dev](https://github.com/joshuaswarren/omarchy-apple-dev) scripts primarily target Linux and should not be run wholesale on this Mac. Native xtool macOS setup must be assessed separately. Both routes still require Apple signing. The normal Xcode route has now installed and launched the app. Keychain pairing, BLE controls, background behavior and timer notifications remain unverified on the phone until tested.

## First cooker session

1. Leave Breville+ and the Mac's BLE probes disconnected. The cooker accepts one BLE client at a time.
2. Open Offline Joule, allow Bluetooth, and tap **Find my Joule**.
3. Select the nearby cooker, tap **Link with Joule**, and press its top button once when requested. Do not hold the button down.
4. Wait for live temperature and a current device state. The app queries the device's temperature limit and reads any existing program. It does not start a program on connection.
5. Begin with an attended water-only test. Enter a target and use **Start**, then adjust the temperature and press **Start** again, then **Stop**. Look for the stop confirmation; a disconnected app cannot claim it stopped the appliance.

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

The app icon uses the original “You wouldn’t steal a sous vide” writeup artwork in `ios/Artwork/`, fitted without cropping onto an opaque black square. All required icon sizes can be regenerated with `swiftc tools/draw_app_icon.swift -o .build/draw-app-icon` followed by `.build/draw-app-icon`, from the repository root on a Mac.
