# Manual Bluetooth control proven — October 20, 2026

The owner confirmed the cooker was upright in a water bath within its marked water limits. It was still blinking red. The [locally obtained key](LOCAL_PAIRING_AND_STATUS_2026-10-20.md) was reused; no Breville account, bearer token, or cloud API was supplied by our client.

## Result

**Manual start, setpoint change, program readback, and stop succeeded on the actual cooker.** Two brief 30 °C water-only programs ran, each followed by a successful stop reply and fresh zero-output telemetry. The owner then reported a **steady white light, not blinking**. No explicit error-clear or reset command was sent.

This proves the core manual-control protocol on this already configured device. It does not yet prove a complete cooking cycle, temperature calibration, fully offline operation, fresh commissioning, or iPhone lifecycle behavior.

## Status and idle-stop preflight

A fresh authenticated status session after the owner stood the cooker upright reported approximately 21.7 °C, `NO_ERROR`, zero motor RPM, and zero heater PWM. The historical `TIPPED_OVER` event remained present. Program-step was absent while idle; this absence must not be decoded as an error or an explicit idle enum.

The first control invocation attempted a stop while idle. The device returned `StopCirculatorReply` with result **8**, mapped to `CS_ERROR_INVALID_STATE` by the reference schema. The script aborted without sending a start request.

The test was then refined to allow **only this specific result** during idle preflight, provided both prior and subsequent fresh telemetry confirm `NO_ERROR`, zero outputs, and a valid bath temperature. This recognizes a stop command that was parsed but could not apply to an idle state; it is not reported as a successful stop. Other rejections and timeouts still abort. The final stop after a start must return success and be followed by zero-output telemetry.

## Successful hardware sessions

| Experiment | Start / change | Observed response | End state |
|---|---|---|---|
| First bounded run | Manual target 30 °C, observed for roughly 12 seconds after start acknowledgement | Start result 0; bath sensor approximately 21.14 → 24.12 °C; motor activity up to 2129 RPM; heater PWM up to 100 | Stop result 0; fresh motor RPM 0 and heater PWM 0 |
| Setpoint run | Start at 30 °C; lower target to 29 °C after roughly four seconds; continue brief observation | Start and update results 0; program description reports exactly 29 °C; bath sensor approximately 24.53 → 27.51 °C; motor activity up to 2104 RPM | Stop result 0; fresh motor RPM 0 and heater PWM 0 |

All decoded live error fields during these runs were `NO_ERROR`. Program-step was `PRE_HEAT` during activity and absent after stopping. Temperature rise is evidence of device-reported heating, not an independent calibration measurement. Neither short run reached a demonstrated steady target; no food was involved.

## Wire behavior established

All requests used the observed legacy write characteristic `700b4322-9836-4383-a2b2-31a9098d1473`, with response alerts on `…4325` and protobuf reads on `…4323`.

| Operation | Request / reply field | Proven payload details |
|---|---|---|
| Submit saved local key | 130 / 131 | Received success on new connections |
| Begin cook-data feed | 70 / 71 | `feedType=COOK_DATA (1)`; live samples follow |
| Start manual program | 50 / 51 | Nested `setPoint=30.0` float32; explicitly present `programType=MANUAL (0)`; current feed ID and sequence |
| Update setpoint | 52 / 53 | `setPoint=29.0` in field 2; `updateProgramType=REGULAR (1)` in field 4 |
| Describe current program | 95 / 96 | Current feed ID in request; returned program contains setpoint 29.0; result is field 3, not field 1 |
| Stop program | 60 / 61 | Current feed ID and sequence; success while active; result 8 observed while idle |

Envelope: fixed32 request handle field 1, explicitly present empty address fields 5 and 6. Command replies were matched to the echoed handle and expected reply field. Keepalives were sent during monitoring. No start command was automatically retried.

## Test implementation and verification

`tools/control_test_joule.py` is a bounded research experiment, not a general controller. It fixes the target at 30 °C and optionally tests a decrease to 29 °C. It requires a confirmed water-bath flag, known idle telemetry, a finite starting temperature below 29 °C, and a saved key bound to the selected peripheral. If a start is attempted, the code attempts a final stop on success, rejection, timeout, or monitoring failure. Failure to verify stopping is reported explicitly; Bluetooth loss cannot be made safe merely by a `finally` block.

Twelve offline tests pass. They cover fixed packets, exclusions for reset/error-clear, preflight gating, the narrow idle `INVALID_STATE` handling, decoder edge cases, and a simulated lost start reply that must still reach stop cleanup. Hardware evidence separately establishes the successful start/change/stop sequence.

No cooker power cycle or WAN isolation was performed. Authorization and control used Bluetooth locally, but the cooker's existing Wi-Fi provisioning was left intact. The remaining independence tests are saved-key persistence after power loss and status/control with cooker WAN access blocked. The future iPhone app should store keys in the Keychain and implement the confirmed manual-control subset.

## Evidence

Raw captures include the local authentication request and remain in ignored `captures/` with owner-only permissions. The device key is not included in this report or committed to Git.

| Local artifact | SHA-256 |
|---|---|
| `2026-10-20-status-03.json` | `53d0acf591aabc41cfce64fddcd9d34ff8ffa09676963026d2facd974470287a` |
| `2026-10-20-control-01.json` (idle abort, no start) | `73ab6c9e6b53370887b8b505ac8d480d7837fb09cecb0d95788b7e5a798b17e5` |
| `2026-10-20-control-02.json` (start/stop) | `2428b9b2ff788567f9ae2d9476988b45ad41e9bfb12972ce61fe09225e872af1` |
| `2026-10-20-control-03.json` (start/change/readback/stop) | `dd9cc591695e35de9966da97f8bc9d29c64270d6db9367522a279cbac5946fa3` |
