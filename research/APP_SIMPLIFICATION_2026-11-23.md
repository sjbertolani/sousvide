# Simplified controls and Start availability — November 23, 2026

The owner reported that the installed app appeared to connect but Start never enabled, numeric keyboards would not dismiss, and the timer-start options were confusing. No phone-side trace was captured from that failing session, so the exact device state and original trigger remain unverified.

## Changes

- Replaced numeric text fields with a temperature wheel and separate hours/minutes wheels. The UI no longer opens a keyboard. Start and Stop stay at the bottom while the page scrolls.
- Removed the timer toggle, timer-start selection, food-added step, confirmation dialog and separate timer actions. Timer semantics are fixed: begin after acknowledged heating/program readback, include warmup, alert at expiry and keep holding until Stop. Start on a running program applies the target and restarts the timer.
- Start availability depends on connection, authentication and active operations rather than freshness of a cached display sample. A tap obtains a new feed sample, validates its temperature/fault/concurrency fields, and sends a start only for verified idle outputs. An active program receives an update. Missing/stale data and live faults still prevent heating commands. Failure messages are visible beside the buttons.
- Status synchronization now exits its transient phase on failure, preventing a failed refresh from leaving the controls permanently locked. Historical-event failures do not prevent ordinary control.
- The foreground status timer runs in common run-loop modes so scrolling does not suspend it. Freshness uses current wall time rather than the previous display-clock tick.
- Background Bluetooth events drive keepalives; restoration no longer loses restored connections to the normal launch path. The central manager is created during background app launch, and foreground return refreshes/reconnects without replaying a heating command. A finite iOS background task allows pending command confirmation to finish where permitted. No Stop is sent just because the app is backgrounded.

These changes address identified code paths, not a proven reconstruction of the owner's failed session. iOS can still suspend/terminate the app; Bluetooth background mode does not guarantee unlimited execution or restoration after a force-quit. Local timer alerts are separately scheduled with iOS. The existing cooker firmware receives normal program commands and remains responsible for temperature regulation; its safety audit is still pending.

## Verification

- All **21 Swift tests** passed. Five new cases check verified-idle start, updating an already active program after a potentially lost reply, zero-output holding state, rejection of stale/incomplete status, and live device faults.
- Both the signed arm64 iPhone build and x86_64 simulator build succeeded with Xcode 26.3. Strict code-signature verification passed for the device build.
- The app was installed and launched in an iPhone 17 / iOS 26.3 simulator. A screenshot confirmed the wheel controls, absent keyboard and persistent action bar. Simulator Bluetooth is unavailable, so this does not validate cooker communication.
- The physical-phone installation retry failed specifically with `kAMDMobileImageMounterDeviceLocked`: the paired phone is locked and connected over the local network. Unlock/connection assistance was requested. This build has **not** yet replaced the app on the physical phone.
- No heating command or new physical cooker test was performed. Phone-side Start/Stop, a confirmed timer and background/reconnection tests remain to be run after installation.

The screenshot is kept in ignored `captures/ios-simple-controls-2026-11-23.png`. No account email, hardware identifier, pairing key or authenticated packet data is included here.
