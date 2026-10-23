# Bluetooth operation with a router block — October 20, 2026

The owner reported blocking the Joule in the router. With that rule reportedly active, our local client authenticated with the existing key, read status, and completed the same brief water-only manual-control experiment used previously.

## Isolation provenance

The router rule was configured by the owner, not by this client. No router configuration, enforcement log, or packet capture was inspected independently. The precise rule scope (WAN-only versus broader network pause) is unknown. Describe this as successful operation **under the owner-reported router block**, rather than packet-level proof that every possible cloud path was unavailable.

Our diagnostic programs issue Bluetooth GATT operations and do not call Breville's cloud API. They used only the locally exchanged device key, not an official-app bearer token or account password. The cooker's existing Wi-Fi configuration was retained. This test was performed without a new cooker power cycle after applying the block, so previously established network/session state was not deliberately eliminated.

## Status experiment

- Saved-key submission: application result **0**, on a new Bluetooth connection.
- Limits, recent events, and live feed: successful application replies.
- Thirteen live samples at approximately **28.13 °C**.
- All samples reported `NO_ERROR`, motor RPM **0**, heater PWM **0**.
- Recent-event reply: `NO_EVENT` / `NO_REASON`.

## Control experiment

The water-bath setup had already been confirmed by the owner. Before heating, the script again required fresh no-error, zero-output telemetry and a bath below 29 °C. An idle stop returned the previously observed `INVALID_STATE` result; fresh zero-output telemetry satisfied the narrowly defined idle preflight.

The client then:

1. Started a manual program at **30 °C**, receiving success.
2. Observed reported motor and heater activity.
3. Lowered the target to **29 °C**, receiving success.
4. Read the program back and confirmed the target was **29 °C**.
5. Stopped the cooker, receiving success and fresh telemetry showing motor RPM **0** and heater PWM **0**.

Nineteen telemetry samples were recorded across the full control session; bath sensor readings went from approximately **28.13 °C to 29.25 °C**. All decoded live error fields were `NO_ERROR`. The final temperature is not evidence of a calibrated overshoot tolerance or a steady-state control characteristic; this was a short changing-setpoint experiment. No error-clear command was sent.

## Conclusion and remaining gates

Saved-key authentication, status, start, setpoint update/readback, and stop all succeeded while the owner-reported block was active. The cooker was confirmed stopped at the end.

Next: restart the cooker while keeping the block active, then repeat saved-key authentication and status. This tests startup dependence separately from an already-running device. First-time/reset commissioning, independent isolation verification, long unattended operation, and the native iPhone app remain unverified.

## Follow-up: restart with the block still active

The owner then unplugged/reconnected the cooker while retaining the router block. The local status client successfully authenticated using the same saved key, without another key exchange or button request, and received twelve live samples. Device uptime advanced from **19,266 to 30,266 milliseconds**, corroborating a new boot. Bath sensor readings were **29.3677–29.3770 °C**, all error-state fields were `NO_ERROR`, and all heater PWM and motor RPM readings were **0**. Limits, recent-event and live-feed replies succeeded. No heating, control, reset or error-clear command was sent in this follow-up.

This establishes saved-key authentication and live status after a restart under the owner-reported block, in addition to the earlier start/change/stop test under that block. The actual router enforcement remains owner-reported, and cooking commands were not repeated after this last restart. First-time commissioning without prior Breville setup is still a separate unresolved requirement. Further repeated power cycles are not needed before starting native-app implementation.

## Evidence

Raw authenticated traces remain local under ignored `captures/`, with owner-only permissions:

| Artifact | SHA-256 |
|---|---|
| `2026-10-20-wan-blocked-status-01.json` | `fc6682a8705245a82519f6b24129fa4e22cc4db13c485701859c21bb1e6bd38e` |
| `2026-10-20-wan-blocked-control-01.json` | `7c9677401f10b6bc4b562054aebf39ba1c67ae9c67a8677faa036e999f420983` |
| `2026-10-20-wan-blocked-restart-status-01.json` | `2b30a5ae1970ec0ea73aa84de980bbb8314967aa56140c4c442fda39ee5d3869` |
