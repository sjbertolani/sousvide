# Findings and feasibility

**As of October 18, 2026.** Scope: a custom iPhone controller for the owner's Breville Joule Turbo. Requirements: no Breville account, no app login, and no internet for pairing or ordinary cooking. Internet needed to obtain development tools or install software is a separate issue.

**October 20 hardware addendum:** [direct device discovery and an identity query now succeed](HARDWARE_DISCOVERY_2026-10-20.md). The owner's confirmed peripheral uses the legacy `700b…` profile and reports firmware `175`, hardware `JA`, API `13`. This updates the initial desk research below: the expected Turbo-specific profile is not the observed route on this device. Identity is readable without supplying credentials; cooking control and deliberate WAN isolation remain untested.

**Later October 20 results supersede the control uncertainty above:** [local pairing/status](LOCAL_PAIRING_AND_STATUS_2026-10-20.md) and [manual start/change/stop](MANUAL_CONTROL_2026-10-20.md) now succeed on this device, which Breville+ identifies as CSJ100. The owner confirmed a steady white indicator after the water-only tests. Power-cycle persistence, fresh commissioning, and deliberate WAN isolation remain unverified. The rest of this document preserves the original desk research.

## 1. Assessment

Direct Bluetooth Low Energy control is the best-supported investigation route. There is credible implementation work for the original Joule and a newer library explicitly targeting the Turbo's different GATT service. This makes a custom controller plausible. **Successful account-free commissioning and control of this owner's Turbo remain unverified.** No cooker or phone session was available to test during this research.

The first milestone should be authenticated local status, start, setpoint adjustment, and stop on the actual Turbo with all internet paths disabled. A polished interface comes after that milestone. A Bluetooth connection alone does not prove application authentication or cooking control.

Breville describes accelerated Turbo cooking as proprietary algorithmic behavior. Basic constant-temperature cooking and reproducing Turbo recipes are different projects. Version one should implement manual constant-temperature control. It should not claim Turbo/Primetime equivalence until their program semantics and behavior are measured. [Breville product description](https://www.breville.com/en-us/product/bsv600)

## 2. Evidence and confidence

| Question | Evidence found | Assessment |
|---|---|---|
| Can Joule hardware work through local Bluetooth? | Independent implementations perform application key exchange and cooking control on original Joules. | Strong evidence for original Joule; insufficient to generalize to Turbo. |
| Is there Turbo-specific work? | `arcsur/joule-ble` includes a distinct Breville service profile, characteristic constants, protobuf definitions, and client code. | Strong evidence of an implementation attempt, weaker evidence of hardware success. |
| Does that remove all cloud dependencies for a fresh Turbo? | No verified fresh-device, internet-blocked Turbo trace was located in the reviewed material. | Open question; must test. |
| Is ordinary Wi-Fi likely a shortcut? | Older Joule documentation describes cloud-mediated Wi-Fi rather than a local control server. | Do not design around a LAN API without finding one on the Turbo. |
| Can a native iPhone app speak BLE? | Apple provides Core Bluetooth for this purpose. | Established platform capability. |
| Can a Safari website replace it directly? | WebKit's tracker and the existing remote document missing Web Bluetooth; special browser bridges exist. | Native app is the dependable target. |
| Does the phone have to stay awake to maintain temperature? | This should be a device program, but actual Turbo behavior must be verified across disconnection. | Required hardware acceptance test. |

Primary references: [original Joule integration](https://github.com/acato/ha-joule), [Turbo-aware library](https://github.com/arcsur/joule-ble), [Apple Core Bluetooth](https://developer.apple.com/documentation/corebluetooth), [WebKit Web Bluetooth tracker](https://bugs.webkit.org/show_bug.cgi?id=238049).

## 3. Existing projects: what can actually be reused?

### arcsur/joule-ble — highest-priority Turbo reference

The downloaded main revision is `06e5e811a472bf16e478c578fd248b79f0a5a5ba`; its package metadata says `0.1.0a19`. This differs from the indexed PyPI page, which showed `0.1.0a3`. Pin revisions rather than assuming search results describe the newest code.

Its Python client selects the Breville profile, writes messages, subscribes to replies, and implements protobuf requests for pairing and control. That is useful material for a Swift port. It is not an iOS dependency to embed directly.

Important concerns discovered by source inspection: the protocol guide disagrees with the actual constants over which characteristic emits Turbo replies; its example envelope disagrees with the schema; its original-model authentication claim conflicts with another implementation; and Turbo connection/control tests use mocked peripherals. See the [detailed audit](SOURCE_AUDIT.md). The open pairing issue concerns an **original** Joule and should not be misreported as a Turbo failure.

Sources: [pinned tree](https://github.com/arcsur/joule-ble/tree/06e5e811a472bf16e478c578fd248b79f0a5a5ba), [PyPI listing](https://pypi.org/project/joule-ble/), [issue 1](https://github.com/arcsur/joule-ble/issues/1).

### acato/ha-joule — useful independent protocol comparison

This Home Assistant integration reports hardware validation and physical-button key exchange with saved keys. Its inspected constants select the original `700b…` service. It contributes knowledge about envelope fields, acknowledgements, feed counters, and pairing. It does not establish support for the Turbo's `c6f2…` profile.

Home Assistant also adds a running host, a local user login, and a network connection from the phone. It therefore does not meet the requested standalone, account-free phone experience, even if its cooker connection is entirely local. [Repository](https://github.com/acato/ha-joule)

### jedwood/joule-remote — useful demonstration, unsuitable foundation without permission

This is an existing browser controller with pairing, manual controls, a simulator, and a cache-based offline shell. Its client hardcodes the original service. Its README explicitly grants no code license. It documents Bluefy as an iPhone workaround, but that does not prove Turbo support or dependable offline operation in that browser. Use its behavior as comparative evidence; obtain permission before copying its implementation. [Repository and license statement](https://github.com/jedwood/joule-remote)

### mitchcapper/JouleUWP — historical context

This documents the original Joule's protobuf architecture and older Android app assets, including `.proto` files. It predates the Turbo. Its mention of a `turbo` program parameter is **not** proof of support for the later Joule Turbo product. Treat old app archives as historical evidence, not the current Turbo application. [Protocol notes](https://github.com/mitchcapper/JouleUWP/blob/master/JOULE_PROTOCOL.md)

## 4. Candidate Turbo transport

These UUIDs come from the inspected Turbo-aware library. They are **candidates pending actual device discovery**, not a verified vendor specification.

| Purpose | Candidate UUID |
|---|---|
| Breville service | `c6f2d9e3-49e7-4125-9014-bfc6d669ff00` |
| Serial number | `c6f2d9e3-49e7-4125-9014-bfc6d669ff01` |
| Proximity state | `c6f2d9e3-49e7-4125-9014-bfc6d669ff05` |
| Endpoint index | `c6f2d9e3-49e7-4125-9014-bfc6d669ff07` |
| Appliance message / proposed notification input | `c6f2d9e3-49e7-4125-9014-bfc6d669ff08` |
| App message / proposed command output | `c6f2d9e3-49e7-4125-9014-bfc6d669ff09` |
| Large data from appliance | `c6f2d9e3-49e7-4125-9014-bfc6d669ff0a` |
| Large data from app | `c6f2d9e3-49e7-4125-9014-bfc6d669ff0b` |

Source: [pinned constants](https://github.com/arcsur/joule-ble/blob/06e5e811a472bf16e478c578fd248b79f0a5a5ba/src/joule_ble/const.py).

The original service is `700b4321-9836-4383-a2b2-31a9098d1473`, with writes on `…4322`, reads on `…4323`, and notification alerts on `…4325`. That alert-then-read behavior must not be blindly carried over to the Turbo. Discovery should inspect all services, including any transport/proximity endpoints, rather than matching only the product name. A community report describes a Turbo advertising as `BSV6001165`, so a “Joule”-only name filter can miss it. [Original constants](https://github.com/acato/ha-joule/blob/4c950a68d22b059be09fb681afa83339408da6d0/custom_components/joule_sous_vide/const.py), [owner report](https://community.home-assistant.io/t/chefsteps-joule-and-home-assistant/34370?page=2)

The candidate payload is a protobuf `StreamMessage`. The inspected schema uses fixed32 field 1 for the handle, field 5 for sender bytes, and field 6 for recipient bytes. Candidate commands include key exchange, submit key, identify, begin feed, start program, update program, and stop. Missing fields, wrong wire types, wrong routing, or an extra outer transport wrapper can all produce silence. Determine the actual wire sequence from app analysis and capture before assuming raw protobuf goes directly to the command characteristic. [Pinned schema](https://github.com/arcsur/joule-ble/blob/06e5e811a472bf16e478c578fd248b79f0a5a5ba/src/joule_ble/proto/joule.proto)

## 5. Pairing without an account: the make-or-break question

Local device authentication does not inherently require a user account. A physical button can authorize exchange of a device key which is then stored only on the phone. This pattern works in original-Joule implementations. The Turbo library implements corresponding requests, but the actual Turbo commissioning/proximity sequence remains to be established.

Test these states separately: already configured cooker with no saved custom-app key; custom-app key saved and cooker power-cycled; and never-configured or factory-reset cooker. A previously configured device working offline does not prove fresh setup is account-free. Do not reset the owner's working device merely to gather an initial inventory; record its current state first and use a reset or spare unit only when needed for that final commissioning test.

Breville's Bluetooth-only support article applies to **ChefSteps Joule**, still involves the official app/account, and is not evidence that Turbo setup is account-free. Likewise, broad claims that a cloud shutdown made every Joule unusable are not a sound basis for this project. [Official Bluetooth-only article](https://support.chefsteps.com/hc/en-us/articles/36606559991319-Pairing-ChefSteps-Joule-to-the-Breville-app-using-Bluetooth-only)

## 6. Implementation alternatives

| Approach | Meets the desired experience? | Decision |
|---|---|---|
| Native SwiftUI + Core Bluetooth | Direct local link; app can have zero login and zero network requests. | Recommended. |
| Flutter/React Native + native BLE | Potentially, with platform permissions and lifecycle work. | Viable if Android becomes a real requirement; adds dependencies today. |
| Safari/PWA alone | No dependable built-in Web Bluetooth route on the target platform. | Do not make this the baseline. |
| Bluefy or a BLE browser bridge | Potentially quick experiment; separate app and caching/background behavior to validate. | Prototype only; existing remote targets original Joule. |
| Local Raspberry Pi/ESP32 bridge + web UI | Can avoid internet, but requires another powered device and a LAN. | Fallback if direct iPhone control proves impractical. |
| Reimplement Breville cloud service | Adds server, TLS, provisioning and maintenance questions. | Poor fit for phone-to-cooker autonomy. |
| Replace firmware | Could expose local controls, but risks losing calibrated device behavior and recovery. | Last resort; unnecessary if BLE commands work. |

The native app needs Bluetooth permission. It does not need an email, user profile, cloud token, cooker Wi-Fi credentials, analytics service, or remote recipe server by design. See [implementation requirements](IOS_SPEC.md).

## 7. iPhone installation is a separate dependency

The finished app can operate without a Breville login or runtime internet. Installing a self-built native iPhone app through ordinary Xcode provisioning requires an Apple Account. Apple's free Personal Team profiles expire after seven days and require rebuilding/reinstallation. That is inconvenient for a kitchen appliance. A paid developer account and an appropriate distribution method reduce that friction but do not create perpetual, signing-independent installation. TestFlight is also a temporary distribution route, not an archival solution. Choose distribution explicitly; do not promise an indefinitely working sideloaded app. [Apple account and Personal Team limits](https://developer.apple.com/help/account/basics/about-your-developer-account)

## 8. Effort and decision gates

These are planning estimates, not measured delivery promises:

| Milestone | Optimistic effort once hardware is available | Gate |
|---|---|---|
| Inventory and protocol comparison | Half a day to two days | Confirm actual services and firmware. |
| Account-free pairing and manual control proof | Two to five days if existing protocol mostly matches | Get successful replies and actual temperature/stop confirmation while offline. |
| Usable native app | About one to two additional weeks | Reconnect, persistence, error handling, timer behavior, installation. |
| Reliability across firmware and phone lifecycle | Several more days or longer | Locked phone, dropped radio, power interruption, expired/rejected key. |
| New transport/authentication discovery or Turbo algorithm reproduction | Potentially weeks; unbounded until evidence exists | Reassess from app/capture evidence. |

The next action is to inventory the actual Turbo and determine whether its local pairing sequence accepts a new client without a vendor-issued credential. If yes, the rest is conventional application engineering with careful lifecycle testing. If no, app decompilation and Bluetooth captures identify the precise dependency; firmware analysis is the fallback. The accompanying procedure defines those experiments without requiring an account simply to start investigating.
