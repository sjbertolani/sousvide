# Control and safety audit — planned

Requested by the owner October 20, 2026: eventually decompile the official application to identify supervisory behavior, especially temperature-threshold shutdowns, and establish how the cooker regulates temperature using its own feedback.

This is a required investigation for the replacement app. It has not yet been performed. Target the actual CSJ100-reported device, hardware JA, host 175, ESP v3.1.3; do not substitute a Turbo-specific app branch simply because the original research began with a Turbo product link.

## Separate the mechanisms

| Mechanism | Question | Evidence needed |
|---|---|---|
| Temperature regulation | Where are sensor readings converted into heater output? What algorithm, filtering, output limits and hysteresis are used? | Firmware/call-path evidence and a recorded steady-temperature water-bath run. Do not label it PID without evidence. |
| App supervision | Does the app issue stop/update commands when a sensor exceeds an absolute or relative threshold? | Decompiled conditionals and their callers, selected device branch, and matching traffic where reproducible. |
| Firmware protection | Which temperature, water-level, tilt, motor or sensor conditions inhibit heat or latch a fault? | Firmware-side enforcement and documented behavior; enum names in an app/schema are insufficient. |
| Independent hardware protection | Is there a thermal fuse, cutoff or other protection independent of software? | Model-matched hardware/service documentation or circuit evidence. App decompilation cannot establish this. |
| Program/timer policy | What happens after preheat, food-added, timeout, phone loss, power loss and reconnection? | App/firmware program semantics and bounded runtime observations. |

The expected design is a local feedback loop that modulates heater output to maintain a requested setpoint. That is an engineering inference, not a confirmed implementation detail. It does not imply that the target itself deliberately oscillates. Small measured temperature variation and heater duty changes should be characterized separately from intentionally changing setpoints in accelerated cooking programs.

## Current evidence and limits

We can send a setpoint, receive device-reported bath/heater/board temperatures and heater PWM, update the target, and stop. The short water-only runs showed heating and circulation. They did not establish steady-state regulation, overshoot limits, PID behavior, or automatic over-temperature shutdown.

The device-reported maximum near 97.89 °C is a returned operating-limit value; it is not evidence of an emergency cutoff temperature. The prototype's 31 °C monitoring guard belongs to our short test script, not the cooker firmware. A phone-side stop guard cannot provide guaranteed protection when Bluetooth is disconnected or the app is suspended.

## App decompilation checklist

Acquire the genuine Breville+ APK/splits, record version and hashes, then use the [REA workflow](REA_WORKFLOW.md) and [reverse-engineering procedure](REVERSE_ENGINEERING.md). Trace the CSJ100/legacy device path for:

- Absolute temperature limits versus permitted overshoot above setpoint; durations, debounce, filtering and hysteresis.
- Which sensor drives each check: bath, heater, upper/lower board, or another source.
- Nonfinite, missing, stale or implausible readings; unit conversions; sensor disagreement.
- Any stop, update-program, clear-error or automatic-retry action triggered by those conditions.
- Timer/hold behavior and remote-disconnect policies, including any heartbeat/watchdog interaction.
- UI-only validation or warning messages versus commands actually transmitted and device-enforced constraints.

For every claimed rule, record artifact identity, class/method, condition, threshold source, action, and evidence type. Distinguish observations, source-derived conclusions, and hypotheses. App code can reveal a supervisory rule; its absence from the app does not prove there is no firmware rule.

## Firmware follow-up and runtime validation

If enforcement cannot be resolved from app code, inspect a model/revision-matched firmware image and follow sensor-to-output and fault-to-stop paths. Preserve the existing firmware and its calibration. No replacement firmware or physical dump is required merely to continue normal BLE development.

Characterize regulation using an attended water-only run at an ordinary low setpoint, an independent thermometer, and timestamped bath/heater/PWM logs. Measure approach, overshoot, settling and steady-state variation. A bounded disconnect test can establish whether the cooker continues regulating without the client. Retain the confirmed stop path and manual ability to remove power.

Validate the app's fault-handling branches with recorded/simulated inputs first. Do not deliberately overheat the physical cooker, defeat sensors, run it dry, or force a firmware fault to discover a threshold. Any later hardware fault-injection work would be a separate explicitly designed experiment.

## Replacement-app acceptance

The implementation must preserve the normal firmware program interface, surface device faults and stale status, avoid automatic fault clearing/restarts, and reproduce any confirmed required app-side supervision. Mark device autonomy, safe limits and failure behavior as unresolved until supported by evidence. An app or firmware audit is not a blanket guarantee of hardware safety.
