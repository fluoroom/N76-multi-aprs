# Changelog

## 0.1.7 — 2026-12-30

Active sessions survive swiping the app away or **Close all apps**.

- The Flutter engine is now owned by the Android `Application` and shared with
  `MainActivity`, so removing the task no longer destroys the Dart controller,
  the radio link, the GPS stream or the beacon schedule.
- The foreground service no longer stops itself in `onTaskRemoved`, and the
  activity no longer stops the service when it finishes. The ongoing
  notification and partial wake lock stay up while the session is active.
- Reopen the app from the ongoing notification to check status; tap **STOP**
  in the app (or restart/disconnect from the app) when you want the radio
  configuration restored.
- Aggressive OEM battery managers can still kill background processes; disable
  battery optimisation for N76 Multi APRS if that happens.

## 0.1.6 — 2026-12-05

Fresh GPS fix for every beacon target.

- Before each channel/frequency beacon turn the app now asks the phone GPS for
  a current fix instead of reusing the position sent on the previous target.
  If the platform returns an unchanged cached sample, the app waits briefly for
  the live stream to advance; if no newer fix exists it repeats the last known
  position and logs that the beacon is not using a new fix.
- Configurable in **Settings → Position → New GPS fix for each target**
  (default **on**). Turning it off restores the previous behaviour of reusing
  the latest streamed fix for the whole cycle.
- Stop now aborts a beacon cleanly if it is still waiting for a fresh GPS fix.

## 0.1.5 — 2026-11-29

Per-target TX power override for VFO modes.

- Each target has a **HIGH / MID / LOW** power override (bolt menu on the
  Targets screen). Default **CHANNEL** leaves the radio's current VFO power
  untouched.
- The override is written to the radio's per-VFO power field when the target is
  loaded into VFO A/B, then read back and verified. It is deliberately **not**
  snapshotted or restored; the last forced level remains after Stop.
- Manual-frequency targets also carry the level in their hidden VFO slot record.
- Native modes do not load VFO targets, so they continue to use the saved
  channel's power; the UI explains this.
- Target serialization preserves the override across app restarts.

## 0.1.4 — 2026-11-29

Clarifies each mode's simultaneous receive capacity and corrects v0.1.3's
over-eager native+VFO behavior.

- **Radio native:** 1 RX. Beacons targets in order, then returns to target 1;
  only target 1 is monitored until the next cycle.
- **Single VFO:** 1 RX. VFO A returns to target 1 after the cycle.
- **Native + VFOs:** up to **3 simultaneous RX** (digital/APRS + VFO A + VFO B).
  It no longer parks the digital channel on target 1 or reselects VFO A after
  the cycle. The digital side follows each beacon; VFO A/B hold the configured
  extra monitors.
- **Dual VFO:** **2 simultaneous RX** (VFO A + VFO B). VFO A stays on target 1,
  VFO B cycles and stays selected.
- Mode picker, target list, Schedule and Order cards now state the RX capacity
  and return behavior so the target order can be chosen deliberately.

## 0.1.3 — 2026-11-29

Native monitoring and sequence clarity.

- **Radio native** now returns `autoShareLocCh` to the first target after every
  cycle and monitors only that channel until the next cycle. Previously it
  stayed on the last target.
- **Native + VFOs** also returns the APRS/digital side to target 1 after each
  cycle and reselects VFO A when two monitor VFOs are configured, so the VFO
  side does not stay on the second monitor.
- The mode description, target list, schedule card and Order card now state
  that only target 1 is monitored between cycles and that order matters.
- The first target is also selected at session start, before the first cycle.

## 0.1.2 — 2026-11-28

Protocol and lifecycle corrections from a second vendor-APK audit.

- `GET_DEV_INFO` now sends the required selector `[3]`.
- `DO_PROG_FUNC sendLocation` matches the vendor 16-bit encoding `[0, 19]`
  (was one byte).
- Hidden VFO slots corrected to **252 = VFO1, 251 = VFO2** (was 253 for B).
  They are excluded from the channel picker; manual frequencies are gated to
  firmware 97+.
- `SET_POSITION` speed is sent in **km/h**, matching the vendor encoder (was
  knots).
- Settings/BSS write paths now require a fresh strict read and never patch a
  stale cache; BSS replies must be 46/50/52 bytes.
- `WRITE_RF_CH` is verified by re-reading the channel; failed writes abort the
  beacon instead of transmitting on the old frequency.
- Snapshots persist whether VFOs belong to the session; old snapshots default
  to not touching the VFOs on manual recovery.
- Stop waits for the actual in-flight cycle and reconnect work before restoring.
- Start is blocked while an unrestored snapshot exists; Discard is available.
- Stable release signing from GitHub Actions secrets (existing debug-signed
  installs must be uninstalled once).
- Android service starts before GPS/radio writes, reports real readiness, is
  non-sticky, and is stopped when the activity/engine is destroyed.
- RFCOMM connects are generation-cancellable; read-stream startup and write
  failures now tear the link down.
- iOS CI builds use the tag/run version too.

## 0.1.1 — 2026-11-28

Correction after vendor-APK inspection: data mode and automatic location
sharing are separate radio settings.

- **Data mode (APRS/digital mode) is no longer disabled.** The previous build
  cleared the vendor "Data mode" bit in the BSS block.
- Automatic location sharing is disabled by setting the radio's share interval
  to zero, exactly the "Automatically share location" setting.
- The app now preserves the whole BSS block length (52 bytes on current
  firmware) instead of truncating to 46, so trailing vendor state is kept.
- Data mode is ensured ON for the session and both data mode and the original
  share interval are restored on stop.
- Snapshots store the share interval and data mode; v0.1.0 snapshots are
  migrated from their saved raw BSS block.
- UI now shows **Data mode** and **Auto share** separately.

## 0.1.0 — 2026-11-28

Initial Android-first build.

- Sequential multi-channel APRS beacon engine using the radio-native
  `DO_PROG_FUNC sendLocation` trigger (no BT TNC).
- Four modes: Radio native, Native + VFOs, Single VFO, Dual VFO.
- Saved-channel and manual-frequency targets, manual channel-number entry.
- Phone GPS server via `SET_POSITION`; Radio GPS mode.
- Automatic share-location OFF at session start; manual triggers still work.
- Mode-aware configuration snapshot and restore, including crash recovery.
- Bluetooth Classic SPP transport for Android with RFCOMM channel fallback.
- BLE GATT transport for iOS and Android fallback.
- Foreground service + wake lock for screen-off beaconing.
- In-app command log with copy/share.
- GitHub Actions: tests, Android APK, unsigned iOS app, tag releases.

**Not yet validated on physical hardware.** See `questions.md` and
`docs/TESTING.md`.

Protocol and lifecycle corrections from a second vendor-APK audit.

- `GET_DEV_INFO` now sends the required selector `[3]`.
- `DO_PROG_FUNC sendLocation` matches the vendor 16-bit encoding `[0, 19]`
  (was one byte).
- Hidden VFO slots corrected to **252 = VFO1, 251 = VFO2** (was 253 for B).
  They are excluded from the channel picker; manual frequencies are gated to
  firmware 97+.
- `SET_POSITION` speed is sent in **km/h**, matching the vendor encoder (was
  knots).
- Settings/BSS write paths now require a fresh strict read and never patch a
  stale cache; BSS replies must be 46/50/52 bytes.
- `WRITE_RF_CH` is verified by re-reading the channel; failed writes abort the
  beacon instead of transmitting on the old frequency.
- Snapshots persist whether VFOs belong to the session; old snapshots default
  to not touching the VFOs on manual recovery.
- Stop waits for the actual in-flight cycle and reconnect work before restoring.
- Start is blocked while an unrestored snapshot exists; Discard is available.
- Stable release signing from GitHub Actions secrets (existing debug-signed
  installs must be uninstalled once).
- Android service starts before GPS/radio writes, reports real readiness, is
  non-sticky, and is stopped when the activity/engine is destroyed.
- RFCOMM connects are generation-cancellable; read-stream startup and write
  failures now tear the link down.
- iOS CI builds use the tag/run version too.

## 0.1.1 — 2026-11-28

Correction after vendor-APK inspection: data mode and automatic location
sharing are separate radio settings.

- **Data mode (APRS/digital mode) is no longer disabled.** The previous build
  cleared the vendor "Data mode" bit in the BSS block.
- Automatic location sharing is disabled by setting the radio's share interval
  to zero, exactly the "Automatically share location" setting.
- The app now preserves the whole BSS block length (52 bytes on current
  firmware) instead of truncating to 46, so trailing vendor state is kept.
- Data mode is ensured ON for the session and both data mode and the original
  share interval are restored on stop.
- Snapshots store the share interval and data mode; v0.1.0 snapshots are
  migrated from their saved raw BSS block.
- UI now shows **Data mode** and **Auto share** separately.

## 0.1.0 — 2026-11-28

Initial Android-first build.

- Sequential multi-channel APRS beacon engine using the radio-native
  `DO_PROG_FUNC sendLocation` trigger (no BT TNC).
- Four modes: Radio native, Native + VFOs, Single VFO, Dual VFO.
- Saved-channel and manual-frequency targets, manual channel-number entry.
- Phone GPS server via `SET_POSITION`; Radio GPS mode.
- Automatic share-location OFF at session start; manual triggers still work.
- Mode-aware configuration snapshot and restore, including crash recovery.
- Bluetooth Classic SPP transport for Android with RFCOMM channel fallback.
- BLE GATT transport for iOS and Android fallback.
- Foreground service + wake lock for screen-off beaconing.
- In-app command log with copy/share.
- GitHub Actions: tests, Android APK, unsigned iOS app, tag releases.

**Not yet validated on physical hardware.** See `questions.md` and
`docs/TESTING.md`.

Native monitoring and sequence clarity.

- **Radio native** now returns `autoShareLocCh` to the first target after every
  cycle and monitors only that channel until the next cycle. Previously it
  stayed on the last target.
- **Native + VFOs** also returns the APRS/digital side to target 1 after each
  cycle and reselects VFO A when two monitor VFOs are configured, so the VFO
  side does not stay on the second monitor.
- The mode description, target list, schedule card and Order card now state
  that only target 1 is monitored between cycles and that order matters.
- The first target is also selected at session start, before the first cycle.

## 0.1.2 — 2026-11-28

Protocol and lifecycle corrections from a second vendor-APK audit.

- `GET_DEV_INFO` now sends the required selector `[3]`.
- `DO_PROG_FUNC sendLocation` matches the vendor 16-bit encoding `[0, 19]`
  (was one byte).
- Hidden VFO slots corrected to **252 = VFO1, 251 = VFO2** (was 253 for B).
  They are excluded from the channel picker; manual frequencies are gated to
  firmware 97+.
- `SET_POSITION` speed is sent in **km/h**, matching the vendor encoder (was
  knots).
- Settings/BSS write paths now require a fresh strict read and never patch a
  stale cache; BSS replies must be 46/50/52 bytes.
- `WRITE_RF_CH` is verified by re-reading the channel; failed writes abort the
  beacon instead of transmitting on the old frequency.
- Snapshots persist whether VFOs belong to the session; old snapshots default
  to not touching the VFOs on manual recovery.
- Stop waits for the actual in-flight cycle and reconnect work before restoring.
- Start is blocked while an unrestored snapshot exists; Discard is available.
- Stable release signing from GitHub Actions secrets (existing debug-signed
  installs must be uninstalled once).
- Android service starts before GPS/radio writes, reports real readiness, is
  non-sticky, and is stopped when the activity/engine is destroyed.
- RFCOMM connects are generation-cancellable; read-stream startup and write
  failures now tear the link down.
- iOS CI builds use the tag/run version too.

## 0.1.1 — 2026-11-28

Correction after vendor-APK inspection: data mode and automatic location
sharing are separate radio settings.

- **Data mode (APRS/digital mode) is no longer disabled.** The previous build
  cleared the vendor "Data mode" bit in the BSS block.
- Automatic location sharing is disabled by setting the radio's share interval
  to zero, exactly the "Automatically share location" setting.
- The app now preserves the whole BSS block length (52 bytes on current
  firmware) instead of truncating to 46, so trailing vendor state is kept.
- Data mode is ensured ON for the session and both data mode and the original
  share interval are restored on stop.
- Snapshots store the share interval and data mode; v0.1.0 snapshots are
  migrated from their saved raw BSS block.
- UI now shows **Data mode** and **Auto share** separately.

## 0.1.0 — 2026-11-28

Initial Android-first build.

- Sequential multi-channel APRS beacon engine using the radio-native
  `DO_PROG_FUNC sendLocation` trigger (no BT TNC).
- Four modes: Radio native, Native + VFOs, Single VFO, Dual VFO.
- Saved-channel and manual-frequency targets, manual channel-number entry.
- Phone GPS server via `SET_POSITION`; Radio GPS mode.
- Automatic share-location OFF at session start; manual triggers still work.
- Mode-aware configuration snapshot and restore, including crash recovery.
- Bluetooth Classic SPP transport for Android with RFCOMM channel fallback.
- BLE GATT transport for iOS and Android fallback.
- Foreground service + wake lock for screen-off beaconing.
- In-app command log with copy/share.
- GitHub Actions: tests, Android APK, unsigned iOS app, tag releases.

**Not yet validated on physical hardware.** See `questions.md` and
`docs/TESTING.md`.

Protocol and lifecycle corrections from a second vendor-APK audit.

- `GET_DEV_INFO` now sends the required selector `[3]`.
- `DO_PROG_FUNC sendLocation` matches the vendor 16-bit encoding `[0, 19]`
  (was one byte).
- Hidden VFO slots corrected to **252 = VFO1, 251 = VFO2** (was 253 for B).
  They are excluded from the channel picker; manual frequencies are gated to
  firmware 97+.
- `SET_POSITION` speed is sent in **km/h**, matching the vendor encoder (was
  knots).
- Settings/BSS write paths now require a fresh strict read and never patch a
  stale cache; BSS replies must be 46/50/52 bytes.
- `WRITE_RF_CH` is verified by re-reading the channel; failed writes abort the
  beacon instead of transmitting on the old frequency.
- Snapshots persist whether VFOs belong to the session; old snapshots default
  to not touching the VFOs on manual recovery.
- Stop waits for the actual in-flight cycle and reconnect work before restoring.
- Start is blocked while an unrestored snapshot exists; Discard is available.
- Stable release signing from GitHub Actions secrets (existing debug-signed
  installs must be uninstalled once).
- Android service starts before GPS/radio writes, reports real readiness, is
  non-sticky, and is stopped when the activity/engine is destroyed.
- RFCOMM connects are generation-cancellable; read-stream startup and write
  failures now tear the link down.
- iOS CI builds use the tag/run version too.

## 0.1.1 — 2026-11-28

Correction after vendor-APK inspection: data mode and automatic location
sharing are separate radio settings.

- **Data mode (APRS/digital mode) is no longer disabled.** The previous build
  cleared the vendor "Data mode" bit in the BSS block.
- Automatic location sharing is disabled by setting the radio's share interval
  to zero, exactly the "Automatically share location" setting.
- The app now preserves the whole BSS block length (52 bytes on current
  firmware) instead of truncating to 46, so trailing vendor state is kept.
- Data mode is ensured ON for the session and both data mode and the original
  share interval are restored on stop.
- Snapshots store the share interval and data mode; v0.1.0 snapshots are
  migrated from their saved raw BSS block.
- UI now shows **Data mode** and **Auto share** separately.

## 0.1.0 — 2026-11-28

Initial Android-first build.

- Sequential multi-channel APRS beacon engine using the radio-native
  `DO_PROG_FUNC sendLocation` trigger (no BT TNC).
- Four modes: Radio native, Native + VFOs, Single VFO, Dual VFO.
- Saved-channel and manual-frequency targets, manual channel-number entry.
- Phone GPS server via `SET_POSITION`; Radio GPS mode.
- Automatic share-location OFF at session start; manual triggers still work.
- Mode-aware configuration snapshot and restore, including crash recovery.
- Bluetooth Classic SPP transport for Android with RFCOMM channel fallback.
- BLE GATT transport for iOS and Android fallback.
- Foreground service + wake lock for screen-off beaconing.
- In-app command log with copy/share.
- GitHub Actions: tests, Android APK, unsigned iOS app, tag releases.

**Not yet validated on physical hardware.** See `questions.md` and
`docs/TESTING.md`.

Clarifies each mode's simultaneous receive capacity and corrects v0.1.3's
over-eager native+VFO behavior.

- **Radio native:** 1 RX. Beacons targets in order, then returns to target 1;
  only target 1 is monitored until the next cycle.
- **Single VFO:** 1 RX. VFO A returns to target 1 after the cycle.
- **Native + VFOs:** up to **3 simultaneous RX** (digital/APRS + VFO A + VFO B).
  It no longer parks the digital channel on target 1 or reselects VFO A after
  the cycle. The digital side follows each beacon; VFO A/B hold the configured
  extra monitors.
- **Dual VFO:** **2 simultaneous RX** (VFO A + VFO B). VFO A stays on target 1,
  VFO B cycles and stays selected.
- Mode picker, target list, Schedule and Order cards now state the RX capacity
  and return behavior so the target order can be chosen deliberately.

## 0.1.3 — 2026-11-29

Native monitoring and sequence clarity.

- **Radio native** now returns `autoShareLocCh` to the first target after every
  cycle and monitors only that channel until the next cycle. Previously it
  stayed on the last target.
- **Native + VFOs** also returns the APRS/digital side to target 1 after each
  cycle and reselects VFO A when two monitor VFOs are configured, so the VFO
  side does not stay on the second monitor.
- The mode description, target list, schedule card and Order card now state
  that only target 1 is monitored between cycles and that order matters.
- The first target is also selected at session start, before the first cycle.

## 0.1.2 — 2026-11-28

Protocol and lifecycle corrections from a second vendor-APK audit.

- `GET_DEV_INFO` now sends the required selector `[3]`.
- `DO_PROG_FUNC sendLocation` matches the vendor 16-bit encoding `[0, 19]`
  (was one byte).
- Hidden VFO slots corrected to **252 = VFO1, 251 = VFO2** (was 253 for B).
  They are excluded from the channel picker; manual frequencies are gated to
  firmware 97+.
- `SET_POSITION` speed is sent in **km/h**, matching the vendor encoder (was
  knots).
- Settings/BSS write paths now require a fresh strict read and never patch a
  stale cache; BSS replies must be 46/50/52 bytes.
- `WRITE_RF_CH` is verified by re-reading the channel; failed writes abort the
  beacon instead of transmitting on the old frequency.
- Snapshots persist whether VFOs belong to the session; old snapshots default
  to not touching the VFOs on manual recovery.
- Stop waits for the actual in-flight cycle and reconnect work before restoring.
- Start is blocked while an unrestored snapshot exists; Discard is available.
- Stable release signing from GitHub Actions secrets (existing debug-signed
  installs must be uninstalled once).
- Android service starts before GPS/radio writes, reports real readiness, is
  non-sticky, and is stopped when the activity/engine is destroyed.
- RFCOMM connects are generation-cancellable; read-stream startup and write
  failures now tear the link down.
- iOS CI builds use the tag/run version too.

## 0.1.1 — 2026-11-28

Correction after vendor-APK inspection: data mode and automatic location
sharing are separate radio settings.

- **Data mode (APRS/digital mode) is no longer disabled.** The previous build
  cleared the vendor "Data mode" bit in the BSS block.
- Automatic location sharing is disabled by setting the radio's share interval
  to zero, exactly the "Automatically share location" setting.
- The app now preserves the whole BSS block length (52 bytes on current
  firmware) instead of truncating to 46, so trailing vendor state is kept.
- Data mode is ensured ON for the session and both data mode and the original
  share interval are restored on stop.
- Snapshots store the share interval and data mode; v0.1.0 snapshots are
  migrated from their saved raw BSS block.
- UI now shows **Data mode** and **Auto share** separately.

## 0.1.0 — 2026-11-28

Initial Android-first build.

- Sequential multi-channel APRS beacon engine using the radio-native
  `DO_PROG_FUNC sendLocation` trigger (no BT TNC).
- Four modes: Radio native, Native + VFOs, Single VFO, Dual VFO.
- Saved-channel and manual-frequency targets, manual channel-number entry.
- Phone GPS server via `SET_POSITION`; Radio GPS mode.
- Automatic share-location OFF at session start; manual triggers still work.
- Mode-aware configuration snapshot and restore, including crash recovery.
- Bluetooth Classic SPP transport for Android with RFCOMM channel fallback.
- BLE GATT transport for iOS and Android fallback.
- Foreground service + wake lock for screen-off beaconing.
- In-app command log with copy/share.
- GitHub Actions: tests, Android APK, unsigned iOS app, tag releases.

**Not yet validated on physical hardware.** See `questions.md` and
`docs/TESTING.md`.

Protocol and lifecycle corrections from a second vendor-APK audit.

- `GET_DEV_INFO` now sends the required selector `[3]`.
- `DO_PROG_FUNC sendLocation` matches the vendor 16-bit encoding `[0, 19]`
  (was one byte).
- Hidden VFO slots corrected to **252 = VFO1, 251 = VFO2** (was 253 for B).
  They are excluded from the channel picker; manual frequencies are gated to
  firmware 97+.
- `SET_POSITION` speed is sent in **km/h**, matching the vendor encoder (was
  knots).
- Settings/BSS write paths now require a fresh strict read and never patch a
  stale cache; BSS replies must be 46/50/52 bytes.
- `WRITE_RF_CH` is verified by re-reading the channel; failed writes abort the
  beacon instead of transmitting on the old frequency.
- Snapshots persist whether VFOs belong to the session; old snapshots default
  to not touching the VFOs on manual recovery.
- Stop waits for the actual in-flight cycle and reconnect work before restoring.
- Start is blocked while an unrestored snapshot exists; Discard is available.
- Stable release signing from GitHub Actions secrets (existing debug-signed
  installs must be uninstalled once).
- Android service starts before GPS/radio writes, reports real readiness, is
  non-sticky, and is stopped when the activity/engine is destroyed.
- RFCOMM connects are generation-cancellable; read-stream startup and write
  failures now tear the link down.
- iOS CI builds use the tag/run version too.

## 0.1.1 — 2026-11-28

Correction after vendor-APK inspection: data mode and automatic location
sharing are separate radio settings.

- **Data mode (APRS/digital mode) is no longer disabled.** The previous build
  cleared the vendor "Data mode" bit in the BSS block.
- Automatic location sharing is disabled by setting the radio's share interval
  to zero, exactly the "Automatically share location" setting.
- The app now preserves the whole BSS block length (52 bytes on current
  firmware) instead of truncating to 46, so trailing vendor state is kept.
- Data mode is ensured ON for the session and both data mode and the original
  share interval are restored on stop.
- Snapshots store the share interval and data mode; v0.1.0 snapshots are
  migrated from their saved raw BSS block.
- UI now shows **Data mode** and **Auto share** separately.

## 0.1.0 — 2026-11-28

Initial Android-first build.

- Sequential multi-channel APRS beacon engine using the radio-native
  `DO_PROG_FUNC sendLocation` trigger (no BT TNC).
- Four modes: Radio native, Native + VFOs, Single VFO, Dual VFO.
- Saved-channel and manual-frequency targets, manual channel-number entry.
- Phone GPS server via `SET_POSITION`; Radio GPS mode.
- Automatic share-location OFF at session start; manual triggers still work.
- Mode-aware configuration snapshot and restore, including crash recovery.
- Bluetooth Classic SPP transport for Android with RFCOMM channel fallback.
- BLE GATT transport for iOS and Android fallback.
- Foreground service + wake lock for screen-off beaconing.
- In-app command log with copy/share.
- GitHub Actions: tests, Android APK, unsigned iOS app, tag releases.

**Not yet validated on physical hardware.** See `questions.md` and
`docs/TESTING.md`.

Native monitoring and sequence clarity.

- **Radio native** now returns `autoShareLocCh` to the first target after every
  cycle and monitors only that channel until the next cycle. Previously it
  stayed on the last target.
- **Native + VFOs** also returns the APRS/digital side to target 1 after each
  cycle and reselects VFO A when two monitor VFOs are configured, so the VFO
  side does not stay on the second monitor.
- The mode description, target list, schedule card and Order card now state
  that only target 1 is monitored between cycles and that order matters.
- The first target is also selected at session start, before the first cycle.

## 0.1.2 — 2026-11-28

Protocol and lifecycle corrections from a second vendor-APK audit.

- `GET_DEV_INFO` now sends the required selector `[3]`.
- `DO_PROG_FUNC sendLocation` matches the vendor 16-bit encoding `[0, 19]`
  (was one byte).
- Hidden VFO slots corrected to **252 = VFO1, 251 = VFO2** (was 253 for B).
  They are excluded from the channel picker; manual frequencies are gated to
  firmware 97+.
- `SET_POSITION` speed is sent in **km/h**, matching the vendor encoder (was
  knots).
- Settings/BSS write paths now require a fresh strict read and never patch a
  stale cache; BSS replies must be 46/50/52 bytes.
- `WRITE_RF_CH` is verified by re-reading the channel; failed writes abort the
  beacon instead of transmitting on the old frequency.
- Snapshots persist whether VFOs belong to the session; old snapshots default
  to not touching the VFOs on manual recovery.
- Stop waits for the actual in-flight cycle and reconnect work before restoring.
- Start is blocked while an unrestored snapshot exists; Discard is available.
- Stable release signing from GitHub Actions secrets (existing debug-signed
  installs must be uninstalled once).
- Android service starts before GPS/radio writes, reports real readiness, is
  non-sticky, and is stopped when the activity/engine is destroyed.
- RFCOMM connects are generation-cancellable; read-stream startup and write
  failures now tear the link down.
- iOS CI builds use the tag/run version too.

## 0.1.1 — 2026-11-28

Correction after vendor-APK inspection: data mode and automatic location
sharing are separate radio settings.

- **Data mode (APRS/digital mode) is no longer disabled.** The previous build
  cleared the vendor "Data mode" bit in the BSS block.
- Automatic location sharing is disabled by setting the radio's share interval
  to zero, exactly the "Automatically share location" setting.
- The app now preserves the whole BSS block length (52 bytes on current
  firmware) instead of truncating to 46, so trailing vendor state is kept.
- Data mode is ensured ON for the session and both data mode and the original
  share interval are restored on stop.
- Snapshots store the share interval and data mode; v0.1.0 snapshots are
  migrated from their saved raw BSS block.
- UI now shows **Data mode** and **Auto share** separately.

## 0.1.0 — 2026-11-28

Initial Android-first build.

- Sequential multi-channel APRS beacon engine using the radio-native
  `DO_PROG_FUNC sendLocation` trigger (no BT TNC).
- Four modes: Radio native, Native + VFOs, Single VFO, Dual VFO.
- Saved-channel and manual-frequency targets, manual channel-number entry.
- Phone GPS server via `SET_POSITION`; Radio GPS mode.
- Automatic share-location OFF at session start; manual triggers still work.
- Mode-aware configuration snapshot and restore, including crash recovery.
- Bluetooth Classic SPP transport for Android with RFCOMM channel fallback.
- BLE GATT transport for iOS and Android fallback.
- Foreground service + wake lock for screen-off beaconing.
- In-app command log with copy/share.
- GitHub Actions: tests, Android APK, unsigned iOS app, tag releases.

**Not yet validated on physical hardware.** See `questions.md` and
`docs/TESTING.md`.

Protocol and lifecycle corrections from a second vendor-APK audit.

- `GET_DEV_INFO` now sends the required selector `[3]`.
- `DO_PROG_FUNC sendLocation` matches the vendor 16-bit encoding `[0, 19]`
  (was one byte).
- Hidden VFO slots corrected to **252 = VFO1, 251 = VFO2** (was 253 for B).
  They are excluded from the channel picker; manual frequencies are gated to
  firmware 97+.
- `SET_POSITION` speed is sent in **km/h**, matching the vendor encoder (was
  knots).
- Settings/BSS write paths now require a fresh strict read and never patch a
  stale cache; BSS replies must be 46/50/52 bytes.
- `WRITE_RF_CH` is verified by re-reading the channel; failed writes abort the
  beacon instead of transmitting on the old frequency.
- Snapshots persist whether VFOs belong to the session; old snapshots default
  to not touching the VFOs on manual recovery.
- Stop waits for the actual in-flight cycle and reconnect work before restoring.
- Start is blocked while an unrestored snapshot exists; Discard is available.
- Stable release signing from GitHub Actions secrets (existing debug-signed
  installs must be uninstalled once).
- Android service starts before GPS/radio writes, reports real readiness, is
  non-sticky, and is stopped when the activity/engine is destroyed.
- RFCOMM connects are generation-cancellable; read-stream startup and write
  failures now tear the link down.
- iOS CI builds use the tag/run version too.

## 0.1.1 — 2026-11-28

Correction after vendor-APK inspection: data mode and automatic location
sharing are separate radio settings.

- **Data mode (APRS/digital mode) is no longer disabled.** The previous build
  cleared the vendor "Data mode" bit in the BSS block.
- Automatic location sharing is disabled by setting the radio's share interval
  to zero, exactly the "Automatically share location" setting.
- The app now preserves the whole BSS block length (52 bytes on current
  firmware) instead of truncating to 46, so trailing vendor state is kept.
- Data mode is ensured ON for the session and both data mode and the original
  share interval are restored on stop.
- Snapshots store the share interval and data mode; v0.1.0 snapshots are
  migrated from their saved raw BSS block.
- UI now shows **Data mode** and **Auto share** separately.

## 0.1.0 — 2026-11-28

Initial Android-first build.

- Sequential multi-channel APRS beacon engine using the radio-native
  `DO_PROG_FUNC sendLocation` trigger (no BT TNC).
- Four modes: Radio native, Native + VFOs, Single VFO, Dual VFO.
- Saved-channel and manual-frequency targets, manual channel-number entry.
- Phone GPS server via `SET_POSITION`; Radio GPS mode.
- Automatic share-location OFF at session start; manual triggers still work.
- Mode-aware configuration snapshot and restore, including crash recovery.
- Bluetooth Classic SPP transport for Android with RFCOMM channel fallback.
- BLE GATT transport for iOS and Android fallback.
- Foreground service + wake lock for screen-off beaconing.
- In-app command log with copy/share.
- GitHub Actions: tests, Android APK, unsigned iOS app, tag releases.

**Not yet validated on physical hardware.** See `questions.md` and
`docs/TESTING.md`.
