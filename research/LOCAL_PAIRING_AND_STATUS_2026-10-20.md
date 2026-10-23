# Local authorization and telemetry — October 20, 2026

Target: the owner's confirmed CSJ100-reported cooker, hardware JA, host firmware 175, ESP v3.1.3, API 13. It uses the legacy `700b…` GATT profile documented in the [discovery report](HARDWARE_DISCOVERY_2026-10-20.md).

## Experiments and outcomes

1. **Unauthenticated diagnostics:** limits, recent events, live feed and keepalives were acknowledged as GATT writes, but all stream reads were empty. This alone did not identify the cause.
2. **Identity recheck:** the previously successful identity request still returned the expected serial/firmware. This distinguished the status failure from a completely broken application transport.
3. **Local key exchange:** one `StartKeyExchangeRequest` (field 120) received `StartKeyExchangeReply` (121) with a nonempty key and result 0. Submitting that key with field 130 returned field 131 with result 0. No vendor account or bearer token was supplied by the probe.
4. **New connection using saved key:** after disconnecting, a new diagnostic connection submitted the saved key and received result 0, then obtained limits, a recent event, and thirteen live telemetry samples.

The owner described needing a button press when first linking the official app. Our key-exchange probe displayed a press-once prompt during its 60-second window. Whether a fresh physical press occurred in this session has not been independently confirmed; do not claim that the button requirement was isolated experimentally. The cooker had previously been configured through Breville+.

**Established:** a newly written local client can obtain a key, authenticate, reconnect with that saved key, and receive live telemetry from this already configured cooker without supplying cloud credentials. The before/after sequence strongly supports authentication as the reason this session's initial status requests were unanswered. It does not prove every public query on every firmware is gated identically.

**Not established:** first-time commissioning of a reset device, WAN-isolated operation, key persistence across cooker power loss, or cooking control. No start, stop, setpoint, error-clear, reset, or firmware commands were sent.

## Observed status

| Measurement | Device response |
|---|---|
| Bath sensor | 24.4778–24.4818 °C across thirteen samples |
| Heater PWM | 0 in all samples |
| Motor RPM | 0 in all samples |
| Live error-state enum | 0, mapped to `NO_ERROR` by the reference schema |
| Program-step field | Absent; do not substitute `UNKNOWN`, `IDLE`, or `ERROR` |
| Live sequence numbers | 790–802, advancing once per second |
| Reported maximum temperature | 97.88847 °C, limits result 0 |
| Recent event | type 2 (`STOP_PROGRAM` in reference schema), reason 4 (`TIPPED_OVER`), timestamp raw 0 |

These are device sensor readings, not independent thermometer measurements. The maximum is the value returned in this session, not a recommended cooking target.

## Red indicator and fault interpretation

The owner reported a blinking red indicator before the experiment. The recent-event reply records a tipped-over event, while live telemetry explicitly reports no current error. The event timestamp's meaning in this state is not independently established. Do not equate a historical stop reason with an ongoing fault, or infer from telemetry alone that the visible indicator has stopped blinking. No error-clear command was sent.

Auxiliary field 63 changed between implausibly large and small values; field 64 sometimes contained a nonfinite float bit pattern. Their exact meaning/reliability on firmware 175 is unverified. They are preserved as raw evidence, not used to diagnose a motor fault. The decoder now converts nonfinite numeric interpretations to null with `validity: non_finite`, retaining original bytes. The original status capture is preserved unchanged; a separate strict-JSON replay artifact contains the corrected representation.

## Implementation and validation

- `tools/pair_joule.py` exposes only exchange, cancel-exchange, and submit-key packets. It saves the key and sensitive exchange capture with mode 0600, never overwrites an existing file, and never prints the key. Its output includes confirmed authentication separately from key receipt.
- `tools/status_joule.py` exposes only limits, recent events, telemetry subscription and keepalive; optional saved-key submission authenticates the connection first. It refuses a key file associated with another peripheral identifier. Sensitive output captures use mode 0600.
- Six offline unit tests cover fixed diagnostic wire bytes, rejection of cooking/error-clear operations, missing-state presence, nonfinite float preservation, distinction between historical and current errors, and rejection of malformed protobuf messages. Tests ran successfully with `.venv/bin/python -m unittest discover -s tests -v`.
- Real hardware validation: key exchange, key submission, authentication on a second connection, and live status. No cloud-isolation or heating test ran.

The local plaintext key file is an intermediate research artifact. The intended iPhone application should put pairing material in the Keychain. All key files and raw captures stay under ignored `captures/`.

## Local evidence inventory

| Ignored capture | SHA-256 |
|---|---|
| `2026-10-20-status-01.json` | `efc96f5e05c458b0fcfedda1b2e7518f2eb3ba26e53ba195d28ec97ed87dd8ce` |
| `2026-10-20-pair-01.json` (sensitive key exchange) | `d914158e07dbb95648b0558c96a004f2a724442071a57bf25b33bac5bc46ebb1` |
| `2026-10-20-status-02.json` (original prototype output) | `c95224b3c303216f0840b3c9029aaa4ee14b94e7bfaf46b7869a43428aa64c35` |
| `2026-10-20-status-02-decoded.json` (strict-JSON replay) | `e129df9477d45f7b7595aeb756e1eb4ab3e63a3218c36c70d3e3d1fdbd5b3d47` |

The key file itself is deliberately omitted from this public-format evidence table. No external REA tool was needed for these Bluetooth operations.

## Next gate

Confirm that the cooker is upright in a water bath within its marked water limits and establish whether the red light persists. Only then proceed to an attended manual heating/control test. Repeat authorization/status with WAN blocked and across power cycles to establish those distinct independence claims.
