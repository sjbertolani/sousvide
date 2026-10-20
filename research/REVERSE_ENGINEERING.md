# Reverse-engineering procedure

Objective: establish the smallest local protocol needed for a new iPhone client to pair, read status, set a fixed temperature, start, and stop the owner's Turbo. Each discovery should produce a reproducible artifact and an explicit statement of what it proves.

## 1. Investigation order

| Order | Route | Why / expected output |
|---|---|---|
| 1 | Advertisement and GATT discovery | Requires no Breville account. Establish actual identity, services, properties, and connection availability. |
| 2 | Existing implementation comparison | Candidate schema and command sequence, with uncertainties listed in the source audit. |
| 3 | Official Android app static analysis | Recover current Turbo transport, protobuf definitions, commissioning state machine, and firmware manifest references. Can often be done without running or signing in to the app. |
| 4 | Capture official app Bluetooth traffic | Resolve exact bytes, ordering, routing, state, and framing. iPhone first; spare Android if easier. |
| 5 | Small independent protocol probe | Confirm observations with minimal commands and captured replies. |
| 6 | Firmware/package analysis | Resolve firmware-side auth/transport details only if earlier routes leave a blocker. |

Static analysis and packet capture complement each other: names and call graphs explain bytes; captures establish which code path actually runs on this model. Emulator behavior alone does not establish real BLE operation.

The owner also supplied `~/software/rea`. Its Android/JADX and native-analysis workflows can organize these investigations and retain evidence. See [the local REA workflow and current prerequisites](REA_WORKFLOW.md).

## 2. Inventory without an account

Record the model printed on the cooker, firmware if known, whether it has ever been configured, whether it knows a Wi-Fi network, and which official app/version was last used. Keep the existing working configuration initially.

Close Breville+ and other Bluetooth clients. Scan from the included discovery tool or a BLE inspector. Look for both known service UUIDs, “Joule”, and “BSV600”; allow manual selection if advertising lacks those values. Inventory all services and characteristic properties on the selected device. Record the peripheral identifier returned on that platform; an iPhone/macOS UUID is not a usable Linux Bluetooth MAC address.

The included utility does not issue cooking or pairing commands. A later diagnostic app should expose a local JSON export containing service UUIDs, properties, notification timestamps, and application responses. Reads of device serial/version characteristics can be added deliberately after checking their definitions. Do not blindly read every characteristic or write guessed bytes.

**Deliverable:** `captures/<session>/gatt.json` plus a completed [device-session template](DEVICE_SESSION.md). This proves discovery, not authentication.

## 3. Download and decompile the official application

The current official Android package is **`com.breville.cookingapp`**, verified against [Breville's Google Play listing](https://play.google.com/store/apps/details?id=com.breville.cookingapp). The older ChefSteps app is a secondary historical reference; it is not the primary source for Turbo behavior.

### Acquisition

Prefer a copy installed through Google Play on an owned test Android device. Use `adb shell pm path com.breville.cookingapp` to list every installed APK path, then `adb pull` each returned path into a private analysis directory. Modern installations can have a base APK and multiple splits. Preserve them all, record package version/versionCode, calculate SHA-256 hashes, and inspect signing-certificate metadata with Android's `apksigner verify --print-certs`.

If no Android is available, static analysis can use a legitimately obtained vendor-distributed APK or a provenance-checked archive. A mirror's filename alone does not establish authenticity. Do not execute a downloaded mirror binary on the owner's main phone. Direct Google Play acquisition may require a Google account, but that is a research-tool acquisition dependency, not a proposed cooker-runtime requirement.

The iOS App Store binary is often a less convenient starting point because acquisition, encryption, and native code complicate analysis. Analyze Android first even though the delivered app will run on iPhone. Record platform differences rather than assume their implementations are identical.

References: [ADB package-manager/file-copy tools](https://developer.android.com/tools/adb), [JADX decompiler](https://github.com/skylot/jadx).

### Static analysis

Use JADX for DEX code and APKTool for resources/smali when needed. Extract APK ZIP contents to examine bundled assets and native libraries. Search code and assets for:

```text
c6f2d9e3   700b4321   8a7f1168
startKeyExchange   submitKey   proximity   endpoint
StreamMessage   CirculatorProgram   startProgram   stopCirculator
beginLiveFeed   feedId   sequenceNumber
BluetoothGatt   writeCharacteristic   setCharacteristicNotification
proto   descriptor   protobuf   serializeBinary   toByteArray
firmware   manifest   dfu   ota   .bin   .hex
```

Do not assume the current app is still organized like the old Cordova app. Check for native Java/Kotlin, embedded JavaScript, React Native bundles, native `.so` libraries, Flutter assets, or other frameworks before choosing further tools. Obfuscation may hide class names while UUID literals, protobuf field numbers, and API call sites remain useful.

Trace from the **Turbo device branch**, not from a generic “Joule” class:

1. Service discovery → selected command and notification characteristics.
2. Notification subscription → any endpoint selection, proximity handshake, or transport setup.
3. First pairing → button request, key generation/receipt, persistence, and success criteria.
4. Returning pairing → stored key use, key expiry/rejection, cloud-token fallback.
5. Program creation → field presence, units, timer semantics, routing, and request replies.
6. Serializer → outer length/header/checksum/encryption, fragmentation and acknowledgement rules.
7. Firmware updater → model-matched manifest and image source; downloading an update is distinct from applying it.

If protobuf is generated, recover descriptor data or generated serialization code rather than inventing field numbers. If messages have an outer wrapper, strip it before using `protoc --decode_raw`. A successful raw decode only establishes a syntactically plausible protobuf, not the correct top-level type or semantics.

**Deliverable:** a private artifact inventory with hashes, exact class/function references, an updated schema, and a sequence diagram tied to observed call paths. Decompilation was **not performed** in the initial research pass.

## 4. Intercept Bluetooth traffic

### iPhone → Mac, preferred for the actual target

Apple supplies PacketLogger in Additional Tools for Xcode and publishes Bluetooth logging profiles. Install the matching current Apple profile, connect the iPhone to the Mac, and attempt an iOS trace in PacketLogger. Apple demonstrated this workflow at WWDC; present OS/profile combinations need verification. If live capture is unavailable, inspect whether the current diagnostic profile produces usable Bluetooth logs through sysdiagnose. Do not mistake the Mac's own Bluetooth trace for a recording of the iPhone's link.

Sources: [Apple Bluetooth tools](https://developer.apple.com/bluetooth/), [logging profiles](https://developer.apple.com/feedback-assistant/profiles-and-logs/?name=bluetooth), [Apple's live-capture demonstration](https://developer.apple.com/videos/play/wwdc2019/901/).

This captures endpoint stack traffic and avoids relying on an external radio's ability to follow encryption. Availability of application payloads must still be checked. If the app encrypts its own payload inside GATT, HCI visibility does not remove that application encryption.

### Spare Android → HCI snoop, fallback

Use an owned test phone. Enable Developer Options and full Bluetooth HCI snoop logging, restart Bluetooth, then reproduce a short sequence in the official app. Obtain an `adb bugreport` and check it for the BTSnoop log. Paths and completeness vary by device; some reports expose only a filtered/in-memory log. AOSP documents `btsnooz.py` extraction when suitable bugreport text contains the trace. Prefer full HCI data when present; confirm the capture includes actual ATT writes and notifications before proceeding.

Open the log in Wireshark; filter for ATT (`btatt`), associate handles with the GATT inventory, and export payloads plus timestamps and direction. HCI logging is at the endpoint rather than an over-the-air receiver; BLE link encryption is handled by the controller, but app-level encrypted bytes remain encrypted. [AOSP debugging procedure](https://source.android.com/docs/core/connect/bluetooth/verifying_debugging)

An official-app control capture may require its existing logged-in session. Do not quietly create an account to obtain a reference trace. Static analysis and our own local protocol probe can proceed without one; if account-dependent reference behavior becomes necessary, that is an explicit experiment dependency.

### Radio sniffer, second fallback

A Nordic-supported dongle/DK with nRF Sniffer and Wireshark can capture on-air BLE. It is useful for link timing or when endpoint logging fails. It is not a guaranteed “decrypt everything” tool: modern LE Secure Connections can require keys unavailable from passive capture. Prefer endpoint capture or application instrumentation when payload visibility is the problem. [Nordic setup/hardware](https://www.nordicsemi.com/Products/Development-tools/nRF-Sniffer-for-Bluetooth-LE), [encryption requirements](https://academy.nordicsemi.com/courses/bluetooth-low-energy-fundamentals/lessons/lesson-6-bluetooth-le-sniffer/topic/blefund-lesson-6-exercise-3/)

### Controlled capture matrix

Use a water-only bath for control experiments and record each UI action's timestamp. Separate one action from the next so packets can be attributed reliably.

| Session | Change one variable | Question resolved |
|---|---|---|
| A | Connect/status only | Which characteristics and setup messages are required? |
| B | New local pairing and physical button press | What authorizes a new client, and does it require cloud material? |
| C | Reconnect using saved key | Which state survives phone/cooker restart? |
| D | Manual start, then stop | Minimal accepted command shape and acknowledgement. |
| E | Two nearby target temperatures | Units, float representation, and field mapping. |
| F | Timer absent versus present | Timer origin, completion, hold/stop behavior. |
| G | Food-added confirmation | Separate preheat/wait/cook transitions. |
| H | Wi-Fi and cellular disabled, Bluetooth enabled | Any runtime cloud dependency? |
| I | Cooker WAN blocked and power-cycled | Independence from cached cloud sessions? |
| J | Lock phone / disconnect / relaunch | Device program autonomy and state recovery. |

For every exchange, record GATT operation type, characteristic, bytes, payload length, ordering, reply result, and observed device behavior. A successful GATT write is not a successful cooking command. Keep pairing secrets out of ordinary exported diagnostics.

## 5. Internet interception and instrumentation

An HTTP/TLS proxy can help identify firmware manifests, downloaded recipe programs, and account-versus-device responsibilities. It does not capture BLE. If the app pins certificates, installing a proxy CA may be insufficient. Static code inspection or instrumentation of the owned test app's serialization/GATT call boundary is often more productive than spending days on HTTPS interception. Frida is an option on a suitable test device; it is not required for the final app. [mitmproxy](https://github.com/mitmproxy/mitmproxy), [Frida](https://github.com/frida/frida)

Capture the bytes immediately before characteristic writes and immediately after notification callbacks when possible. This can reveal an app-level envelope without involving cloud TLS. Distinguish a cloud bearer token from a local paired-device key. If a fresh Turbo really requires a vendor-signed credential, document how and when it is required instead of claiming that replay of an existing authenticated session solves first-time setup.

## 6. Firmware dump and analysis

No verified model-matched Turbo dump was located in the initial search. The least disruptive next source is the official app's update mechanism: bundled images, cached downloaded files, manifest URLs, image headers, and checksums. Identify which firmware belongs to which processor and hardware revision before analysis. Historical original-Joule TFTP/DFU notes do not prove the Turbo supports the same update path.

For an obtained image: hash it, preserve the original, identify container/compression/architecture, inspect strings and UUID tables, then use Ghidra where appropriate. Look for GATT registration, receive dispatch, protobuf decoding, proximity/auth state transitions, and program-execution ownership. Encrypted or signed update packages can limit analysis; an update package may also be a delta rather than a complete image. [Ghidra](https://github.com/NationalSecurityAgency/ghidra)

If software acquisition fails, inspect **model-matched** regulatory/internal photos before considering a physical dump. Establish actual chip markings and debug interfaces rather than inferring them from a similarly named oven or original Joule. A physical read via exposed UART/SWD/JTAG/SPI may require opening a sealed mains appliance and may be blocked by read protection. That is a separate hardware undertaking with recovery and waterproofing implications. Firmware replacement is not part of this research deliverable and should not be necessary if the existing BLE command path works.

**Deliverable:** image provenance, hash, model compatibility, confirmed architecture, and specific functions/structures explaining the unresolved protocol question. Do not flash an image merely to obtain protocol information.

## 7. Turn observations into an independent client

First reproduce identify/status. Then authorize locally and prove stop before testing heat. Implement one verified program shape; avoid command fuzzing and retry ladders that might start duplicate programs. On a command timeout, refresh state before retrying a mutating operation.

Use recorded wire fixtures for the codec and state machine. Validate packet boundaries, required field presence, error replies, feed/sequence concurrency, stale notifications, invalid keys, and disconnect during a request. Port only the confirmed subset to Swift. Preserve the cooker's existing control loop and fault handling.

The final proof has two independent parts: **first-time commissioning without an account** and **ordinary cooking without internet**. Both must pass; a cached official session or a previously provisioned cooker proves only a narrower claim.
