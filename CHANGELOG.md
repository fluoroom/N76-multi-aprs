# Changelog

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
