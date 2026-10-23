# iPhone application specification

The first native iPhone implementation now exists; see the [build/install guide](../ios/README.md). Direct manual Bluetooth control has been demonstrated on the owner's CSJ100-reported device; see [hardware results](MANUAL_CONTROL_2026-10-20.md). Physical iPhone installation, offline commissioning and lifecycle behavior remain unverified. Earlier Turbo-specific terminology below describes the initial design and must be adapted to the observed legacy profile. The owner's selected timer policy is countdown from confirmed heating start (including warmup), then alert and continue holding temperature.

## User experience

Open the app → allow Bluetooth → choose the nearby cooker → press its button if required → set temperature → start. No signup screen, email field, password, cooker Wi-Fi setup, analytics consent, recipe download, or server endpoint. Pairing material remains on this phone.

The main screen shows measured bath temperature, requested target, confirmed device state, connection freshness, optional cook timer, and a prominent Stop control. Distinguish “command pending” from “confirmed heating” and “stopped.” If disconnected, show that the app cannot currently verify the cooker state. A Stop tap cannot stop a device over a broken Bluetooth link; never show a successful stop without a device acknowledgement or verified state transition.

Version one supports manual constant-temperature cooking, °C/°F display, local presets, local notifications, reconnection, and diagnostic export. Turbo/Primetime recipes require separate protocol and algorithm validation.

## Components

```mermaid
flowchart LR
  UI[SwiftUI controls] --> Session[Cook session state]
  Session --> Client[Serialized command client]
  Client --> Codec[Verified protobuf codec]
  Codec --> BLE[Core Bluetooth transport]
  BLE <--> Cooker[Joule Turbo firmware]
  Client <--> Keys[Local Keychain]
  Session <--> Store[Local settings and history]
  Session --> Alerts[Local notifications]
```

Use Swift and SwiftUI with Core Bluetooth directly. [SwiftProtobuf](https://github.com/apple/swift-protobuf) is a suitable codec if the recovered schema is accurate; check generated field-presence behavior against recorded packets. A small independently implemented codec is another option for the verified subset, but it must preserve wire types, required/default presence, and unknown-field tolerance. A generated codec does not solve outer transport framing.

| Module | Responsibilities |
|---|---|
| `BLETransport` | Discover/select peripheral, enumerate profile, subscribe, bound writes to supported sizes, serialize reads/writes, deliver timestamped raw events. |
| `TurboProfile` | Confirmed characteristic mapping and any endpoint/proximity/transport setup. Keep legacy Joule behavior separate. |
| `ProtocolCodec` | Message encoding/decoding with verified field presence and actual frame boundaries. |
| `JouleClient` | Request correlation, authentication, command result handling, fresh status, timeout recovery. |
| `CookSession` | Confirmed state, pending user intent, preheat/food-added/timer semantics, persistence and recovery. |
| `PairingStore` | Keychain entries keyed to stable verified device identity; never log secrets. |
| `Diagnostics` | Local export of model/firmware/services/result codes; raw sensitive capture only in an explicit research mode. |

Add `NSBluetoothAlwaysUsageDescription` with a plain explanation. Use the background Bluetooth central mode if needed and supported by the chosen signing/capability configuration. Implement central state restoration and lifecycle recovery. Apple permits background BLE events but does not promise uninterrupted app execution; a long cook cannot depend on the app running continuously. Current iOS also has newer background/Live Activity facilities, which are optional rather than a substitute for autonomous cooker behavior. [Core Bluetooth](https://developer.apple.com/documentation/corebluetooth), [background processing](https://developer.apple.com/library/archive/documentation/NetworkingInternetWeb/Conceptual/CoreBluetooth_concepts/CoreBluetoothBackgroundProcessingForIOSApps/PerformingTasksWhileYourAppIsInTheBackground.html)

## Pairing and protocol state

Suggested states: Bluetooth unavailable → scanning → connecting → discovering profile → establishing transport → awaiting physical authorization / submitting stored key → authenticated → synchronizing status → ready. Connection and authentication are separate states.

Store a newly received key only with its device identity and the result of verified authentication. If a saved key is rejected, explain the need to authorize locally again. Do not start a cook during reconnect or automatically repeat a previous start after app relaunch. Validate whether pairing a second client revokes the first and what a firmware update or factory reset does to keys.

Use the platform peripheral UUID to reconnect on iOS, together with validated device information; do not ask the user for a BLE MAC address. Any protobuf routing address is a separate concept. Discover service/characteristic properties before enabling commands. For unrecognized firmware/profile combinations, preserve the diagnostic path and avoid claiming known compatibility.

Queue requests and correlate replies with the actual protocol's identifiers. Confirm whether handles are echoed, whether only one request per type may be outstanding, and whether current feed/sequence values are required to mutate a program. Refresh state after a lost reply before deciding whether a retry is appropriate.

## Temperature and timers

Keep transport values in Celsius if confirmed by capture. Convert only for display/input. Validate finite values and device-reported/documented limits; do not inherit the reference library's 99 °C ceiling blindly. Preserve the firmware's temperature loop and fault responses.

The owner specifically requires a later decompilation/control audit to establish temperature-threshold shutdowns and feedback behavior. Follow the [control and safety audit plan](CONTROL_AND_SAFETY_AUDIT.md). Do not assume the app owns the feedback loop, claim a specific PID algorithm, confuse an operating limit with a thermal cutoff, or rely on phone-side monitoring as an always-available protection.

Specify timer meaning explicitly: preheat is not automatically cooking time, and reaching target does not prove food was added. Prefer an explicit “Food added / start timer” action unless a confirmed program supports the desired sequence. Determine whether completion holds temperature, stops, or waits for another event. Show this behavior before starting.

Prefer a device-managed program and timer when semantics are confirmed. If the timer is app-local, label it as a reminder and do not promise automatic device shutdown while the phone is unavailable. Persist start/deadline information and reconcile it with device status after reopening. Schedule local notifications; receiving them must not require push servers. A bath-temperature display is not a food-core measurement or a food-safety guarantee.

## Meaning of offline

The app bundles every required UI asset, schema, and preset. It makes no outbound network requests during commissioning or cooking. Core Bluetooth works with Wi-Fi and cellular disabled; enable Bluetooth explicitly when testing airplane mode. The cooker may retain old Wi-Fi credentials, so block or disable its WAN access as well to prove it is not silently using an existing connection.

Initial app/dependency downloads and signing use Apple's ecosystem. Keep those installation-time dependencies distinct from appliance operation. For stronger long-term independence, retain source, build instructions, a known-working toolchain record, protocol fixtures, and the chosen signing/distribution renewal process. Test expired signing as an availability concern; it is unrelated to BLE protocol success. [Apple Personal Team limits](https://developer.apple.com/help/account/basics/about-your-developer-account)

## Acceptance tests

| Test | Required result |
|---|---|
| First launch, no Breville login, internet unavailable | User reaches pairing and manual controls without a server request. |
| Fresh local client, configured cooker | Local authorization succeeds without borrowing the official app's account token. |
| Never-configured/reset cooker | Same outcome; otherwise report a first-setup dependency explicitly. Run only after preserving baseline evidence. |
| Phone Wi-Fi/cellular off, cooker WAN unavailable | Start/status/setpoint/stop work with Bluetooth alone. |
| Cooker power cycle, saved local key | Reconnect, authenticate and synchronize without network. |
| Rejected key | Clear recoverable pairing state; no false “ready.” |
| Manual water-only start and setpoint change | Successful application replies and measured bath response. |
| Stop | Confirmed device state and circulation/heating outcome, including after reconnect. |
| Lost acknowledgement | State refresh resolves uncertainty before any command retry. |
| Phone locked, app backgrounded or terminated | Cooker behavior is characterized; app recovers live state and does not depend on UI timers. |
| Bluetooth off / out of range | Stale state is obvious; commands are not falsely marked successful. |
| App restart / phone restart during cook | Existing program recovered; no duplicate start. |
| Preheat, food-added and completion | Display and timer match confirmed semantics. |
| Existing low-water or other firmware fault | Fault surfaced; no automatic clearing or bypass. Avoid deliberately hazardous fault tests. |
| Power loss | No silent automatic restart; device state rediscovered. |
| Another app owns BLE connection | Useful connection error and recovery once it releases the cooker. |
| Installation/signing expiry | Known renewal process; never confused with cooker or cloud failure. |

Test against an independent bath thermometer during initial water-only validation. These are device-control correctness checks, not a replacement for established cooking guidance.

## Release gates

1. Diagnostic build inventories the real Turbo and exports evidence.
2. New local pairing and minimal status/control work with WAN blocked.
3. Stable codec fixtures and explicit request/error states pass.
4. Manual cooking UI passes lifecycle and timer tests on a real iPhone.
5. Distribution is chosen and documented, including signing renewal requirements.

Only then describe the app as a working offline Turbo controller. Leave Turbo recipe acceleration out of the compatibility claim until separately demonstrated.
