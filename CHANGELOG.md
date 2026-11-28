# Changelog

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
