# Device session evidence template

Copy this template for each hardware session. Avoid placing serial numbers, keys, or private raw captures in a public repository.

## Identity and setup

- Session date/time and timezone:
- Printed model / region / electrical variant:
- Firmware / hardware revision (and how obtained):
- Previously commissioned? If yes, app/version and whether Wi-Fi is configured:
- Phone model / iOS version:
- Mac or Android capture host / OS / tool versions:
- Custom client revision:
- Cooker WAN access prevented by:
- Phone internet access prevented by:
- Bluetooth explicitly enabled:
- Other BLE clients closed:
- Factory reset performed? Reason / baseline evidence preserved:

## Inventory

- Advertisement name and service UUIDs:
- Platform peripheral identifier (private):
- Manufacturer data (private):
- GATT service/characteristic inventory file:
- Characteristic properties supporting proposed command/notification path:
- Unexpected services, transport wrappers, or proximity endpoints:

## Experiments

| Experiment | Timestamp | Capture/packet reference | Reply and actual observed behavior | Result / unresolved question |
|---|---|---|---|---|
| New local authorization | | | | |
| Saved-key reconnect | | | | |
| Identify/status | | | | |
| Water-only start | | | | |
| Target update | | | | |
| Stop | | | | |
| Phone lock/disconnect | | | | |
| Cooker power cycle | | | | |
| Fresh/reset commissioning offline | | | | |

## Protocol facts established

- Command/notification UUIDs:
- Write type and maximum proven payload:
- Message framing and fragmentation:
- Pairing sequence and success indication:
- Key persistence/revocation behavior:
- Request/reply correlation:
- Address derivation:
- Feed/sequence requirements:
- Temperature units and supported limits:
- Timer start/completion/hold semantics:
- Errors and disconnect behavior:

## Artifact inventory

Record path, SHA-256, tool version, origin, and whether sensitive for every APK, trace, decoded packet file, schema, or firmware image. Preserve original raw captures separately from redacted examples. State exactly which claims this session proves and which remain hypotheses.
