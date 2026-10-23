# Saved-key persistence after power loss — October 20, 2026

The owner unplugged and reconnected the confirmed CSJ100-reported cooker after the successful water-only control tests. The client then connected using the existing local key file. No new pairing exchange, button request, cloud token, or cooking command was sent.

## Observations

- Saved-key submission returned application result **0** (success).
- Limits, recent events and live-feed requests returned successfully.
- Thirteen telemetry samples arrived, with device uptime advancing from **16,277 to 28,277 milliseconds**. This reset from earlier uptime values corroborates the owner's reported power cycle.
- Bath sensor: **27.9999–28.0071 °C**.
- Heater PWM: **0** in all samples; motor RPM: **0** in all samples.
- Live error enum: **NO_ERROR** throughout.
- Recent-event reply: event type **0**, reason **NO_REASON**, timestamp **0**.

**Established:** the saved local key remains usable after this cooker power cycle, without repeating physical-button authorization. This also demonstrated status reconnection after power loss.

**Still unverified:** persistence after factory reset or firmware update, fresh-device commissioning, and operation without cooker WAN access. The router/internet state was not changed during this experiment, so this is not yet a fully offline restart test. No heating/control test was performed after this restart.

Raw capture: ignored `captures/2026-10-20-power-cycle-status-01.json`, SHA-256 `1dd350a9d661395cfffa4457fec904f7350eae5a2d89e9bd45eae4030ffdb6c4`. It contains the authentication request and is retained locally with owner-only permissions.
