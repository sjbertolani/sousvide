# Source audit and reproducibility

Inspected October 18, 2026. Public repositories were downloaded read-only into temporary checkouts. These are the exact revisions used; online default branches can change.

| Repository | Revision | Examined files |
|---|---|---|
| [arcsur/joule-ble](https://github.com/arcsur/joule-ble/tree/06e5e811a472bf16e478c578fd248b79f0a5a5ba) | `06e5e811a472bf16e478c578fd248b79f0a5a5ba` | `README.md`, `pyproject.toml`, `docs/PROTOCOL.md`, `src/joule_ble/{client,const,models,parser}.py`, `src/joule_ble/proto/joule.proto`, `tests/test_client.py` |
| [acato/ha-joule](https://github.com/acato/ha-joule/tree/4c950a68d22b059be09fb681afa83339408da6d0) | `4c950a68d22b059be09fb681afa83339408da6d0` | `README.md`, `custom_components/joule_sous_vide/{const,joule_proto,coordinator,joule_ble}.py` |
| [jedwood/joule-remote](https://github.com/jedwood/joule-remote/tree/dfbdab5a072ad7a7e67cd12ffc499c943661f27a) | `dfbdab5a072ad7a7e67cd12ffc499c943661f27a` | `README.md`, `package.json`, `sw.js`, `src/joule-client.js`, `reference/protobuf/base.proto` |

## Specific findings in joule-ble

1. **Notification characteristic disagreement.** `docs/PROTOCOL.md` labels `…ff0b` as an app-feed notification. `const.py` labels that characteristic large-data-from-app. `client.py` actually subscribes to `UUID_BREVILLE_APPLIANCE_MESSAGE`, which is `…ff08`. Resolve using device characteristic properties and a successful official-app capture. Do not guess from prose.
2. **Envelope disagreement.** The protocol document's example has a uint32 handle and address fields 2 and 3. `joule.proto` has a fixed32 handle and address fields 5 and 6. Protobuf field numbers and wire types are wire compatibility requirements. The document is not an executable specification.
3. **Presence semantics differ across references.** The library schema marks envelope fields optional; the historical `base.proto` has required handle/address fields and a `oneof` payload. The independent HA encoder deliberately emits address fields, including empty values. Zero/default values omitted by a codec can differ from explicitly present zero/default fields. Reconstruct the actual Turbo schema or confirm representative messages against captures.
4. **Authentication documentation is unreliable across models.** The protocol guide says original Joules need no key exchange. HA implements button-authorized application key exchange on original Joules. This disagreement does not prove either statement holds for every firmware. Determine actual model/firmware behavior.
5. **Fragmentation claim exceeds inspected implementation.** The README describes automatic fragmentation/reassembly. `_send_message` writes the complete serialized payload once; `_max_payload_size` is computed but is not used there for application chunking. A BLE backend may support long writes, but that is not the same as a defined application framing protocol. `_try_parse_rx_buffer` attempts to decode all accumulated bytes and clears the buffer on parse success. A protobuf parser can accept a valid prefix at a field boundary before the logical message is complete, or merge concatenated protobuf messages. Establish message boundaries before porting this behavior.
6. **Mocked Turbo tests establish internal consistency only.** `test_client_connect_breville_profile`, notification tests, and cook tests use mock Bleak clients and manufactured protobuf replies. They do not demonstrate an actual Turbo accepting the bytes. No hardware test was run here.
7. **Authentication failure can be obscured.** Automatic authentication in connection setup catches/logs failures and proceeds. Immediate submit-key failure after key exchange is similarly caught before returning auth data. A production app should have explicit authenticated/unauthenticated states, not infer success from `connected` or from the existence of a received key.
8. **Routing defaults are hypotheses.** Constants include a fixed stream handle, a literal sender address, and a default recipient. These may be accepted for certain firmware; they are not established universal device identities. Obtain routing from the working session. Do not confuse a company identifier, BLE MAC address, iOS peripheral UUID, and protobuf endpoint address.
9. **Quickstart is not a commissioning specification.** It connects and starts cooking without an explicit fresh-pairing sequence. It should not be assumed to satisfy account-free first-time setup.
10. **Device limits require measurement.** The package defines 20–99 °C. These are library constants, not verified limits for this Turbo. Query supported limits where possible and constrain commands to the device's documented operating range.

All findings above refer to [this revision's files](https://github.com/arcsur/joule-ble/tree/06e5e811a472bf16e478c578fd248b79f0a5a5ba), not a claim about future fixes.

The [public issue](https://github.com/arcsur/joule-ble/issues/1) was also read via GitHub's API. It reports original-Joule pairing timeouts with earlier versions. It supplies neither a Turbo success trace nor a Turbo failure trace.

## Other implementation constraints

The HA constants use only the original service. Its richer real-device experience remains useful, but Linux/BlueZ-specific descriptor handling should not be copied directly into Core Bluetooth. iOS manages notification subscriptions through its own APIs.

The browser remote's `sw.js` caches shell assets and falls back to cache on fetch failure. This is evidence of an offline design attempt, not proof that Bluefy preserves and executes that shell indefinitely offline. Its control client still targets the original service.

## Reuse provenance

The HA repository includes an Apache-2.0 license. The Python library declares Apache-2.0 in metadata; verify the applicable license text, notices, and the origin of bundled schemas before incorporating material into a distributable app. The browser remote explicitly grants no license, and its protobuf references were extracted from an older vendor app. Protocol facts can inform a fresh implementation; do not assume every public code/schema artifact has the same redistribution rights.

No vendor binaries or unlicensed third-party code are copied into this project. New discovery code is written independently against Bleak's public API.

## Research limitations

No Breville APK/IPA was acquired or decompiled during this pass. No phone, cooker, HCI trace, pairing key, firmware binary, or radio capture was inspected. Targeted searches for Joule Turbo firmware dumps did not yield a verified, model-matched public dump in the material reviewed. This is a bounded search result, not proof that no dump exists. The advertised FreeRTOS-related UUIDs do not establish the exact processor, bootloader, or flash layout.
