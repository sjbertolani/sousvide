# First Bluetooth discovery — October 20, 2026

The owner powered on the cooker for direct Bluetooth inspection. A scan and GATT inventory completed successfully from this Mac using the project's discovery utility. No application commands, characteristic-value reads, key exchanges, or cooking/settings changes were sent. The inventory connection was closed on completion.

## Observed

- One candidate matched the discovery filter: `Joule[REDACTED]`.
- Received signal strength: −41 dBm in the first scan, −43 dBm in the inventory scan.
- Advertised and discovered service: `700b4321-9836-4383-a2b2-31a9098d1473`.
- The returned inventory did not contain the proposed Breville `c6f2…` service.

| Characteristic UUID | Handle | Observed properties |
|---|---|---|
| `700b4322-9836-4383-a2b2-31a9098d1473` | 41 | Write |
| `700b4323-9836-4383-a2b2-31a9098d1473` | 43 | Read |
| `700b4325-9836-4383-a2b2-31a9098d1473` | 45 | Notify, Read |

The notification characteristic has a Client Characteristic Configuration Descriptor (`0x2902`) at handle 47. Handle values are specific to this inventory and must not be assumed for other devices/firmware.

## Interpretation and remaining questions

This peripheral exposes the legacy Joule profile used by existing original-Joule implementations. That makes those implementations directly relevant candidates for the next diagnostic step. **The profile and name do not establish the printed hardware model**, nor prove that this is the owner's intended cooker rather than another nearby unit. Confirm the printed model and that this is the only nearby Joule before interpreting it as a Turbo result.

No firmware version, application authentication, status telemetry, or cooking behavior has been established. The next protocol experiment should be a narrowly scoped identity/status query using this observed profile; heating and pairing are separate steps. A Bluetooth connection itself does not establish authentication or account-free control.

## Execution notes and evidence

The sandboxed attempt reported Bluetooth unsupported; the same authorized scan succeeded with adapter access outside the sandbox. This was a host-access limitation, not a cooker failure. No Bluetooth system configuration was changed.

Toolchain: Python 3.11.5, Bleak 3.0.2, PyObjC core 12.2.2. Dependencies are installed in the project's `.venv`.

Raw results remain in ignored `captures/` because they include peripheral identifiers and manufacturer data:

| Artifact | SHA-256 |
|---|---|
| `captures/2026-10-20-advertisements-01.json` | `5fa395001fc7aef6d9c9b22a4fd221c83f6b93e89fa503701d06542dd5fc7520` |
| `captures/2026-10-20-gatt-01.json` | `c9cabe5e1858fa4ab7c0f22b07df32dc9f76b4916e5e39c92f6b2bd09bb35cf7` |

First advertisement capture completed at 2026-10-20 14:19:04 PDT. The inventory file's timestamp marks the end of its scan at 14:19:20 PDT; the GATT inventory followed within that invocation. No REA analysis was involved.

## Follow-up: confirmed device and successful identity request

The owner confirmed this is the only nearby Joule and supplied the printed radio identifiers: FCC `2AC7Z-ESPWROOM32`, IC `21098-ESPWROOM32`. Espressif's [module label document](https://www.espressif.com/sites/default/files/pcn_downloads/Packaging%20Changes%20to%20Espressif%20Modules.pdf) lists these identifiers for its radio module. They identify the module, not the appliance's marketing model.

At 14:22:48 PDT, `tools/identify_joule.py` connected to that peripheral, subscribed to `…4325`, read an initially empty `…4323`, then sent exactly one `IdentifyCirculatorRequest` (protobuf field 152) on `…4322` using a write with response. The request included a fixed32 handle and explicitly present empty sender/recipient fields. No pairing, cloud login, temperature, program, or settings operation was sent.

The device acknowledged the write, emitted the four-byte notification `00010203`, and returned an `IdentifyCirculatorReply` (field 153) when `…4323` was read. Its response echoed the request handle. The initial read occurred about 0.554 seconds after subscription setup and the response read at 0.616 seconds. These timings are diagnostic observations, not general latency guarantees.

| Returned field | Value |
|---|---|
| Name | Joule[REDACTED] |
| Firmware / application firmware | `175` |
| Hardware revision | `JA` |
| ESP firmware | `v3.1.3` |
| Bootloader | `v3.1.3` |
| API version | `13` |
| Hardware options | `65537` (meaning not hardware-verified) |
| Build date raw value | `119` (encoding not established) |
| Unknown field 15 | bytes `303142`, ASCII `01B` (meaning unknown) |

The reply also contains a serial number, retained only in the private capture. It did not include the historical schema's model-number field 11. The full marketed model remains unconfirmed; do not relabel it as an original Joule merely from its service UUID.

**Established:** a real, successful application-level exchange over the observed legacy BLE profile, without supplying a Breville account, bearer token, or pairing key to the probe. This is stronger evidence than a connection or write acknowledgement alone. It confirms the alert-then-read path and this identify-envelope shape on this firmware.

**Still unproven:** authenticated control, temperature telemetry, manual start/stop, first-time commissioning, and operation with the cooker's WAN unavailable. A public identity query working without a key does not prove that cooking commands require no authorization. Neither the phone nor cooker was deliberately isolated from the internet during this experiment.

Artifact: `captures/2026-10-20-identify-01.json`; SHA-256 `94ef8647126cf1504931883868395f40dfe04a0069be9b875b07a77d61b0bbf3`. The probe's outgoing bytes were checked against an explicit fixed wire fixture before execution. The decoder is a limited diagnostic protobuf parser, not a complete protocol implementation.

## Breville+ details supplied by the owner

The owner transcribed the Breville+ device page: model **`CSJ100`**, host firmware **`175`**, and ESP firmware **`v3.1.3`**. The supplied serial and both firmware versions exactly match the direct BLE identity reply. This independently ties the app's device record to the peripheral queried above. The complete transcription, including serial, is retained in ignored `captures/2026-10-20-owner-app-details.json`.

Preserve `CSJ100` exactly as reported; do not silently normalize it to `CS10001`. Breville's [public product support catalog](https://www.breville.com/en-us/support/categories/immersion-circulators) lists the Turbo as `BSV600`, and original Joule variants under other codes. Targeted public searches did not establish how the app's `CSJ100` identifier maps to those retail codes. The working implementation target is now **owner-reported CSJ100, hardware JA, host 175, ESP v3.1.3, API 13, legacy GATT service**. The retail-model mapping does not block further protocol work.
