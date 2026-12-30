# N76 Multi APRS

Android-first Flutter app that turns a **VGC VR-N76** (and close Benshi-family
siblings) into a **sequential multi-channel APRS beacon controller**. It also
feeds the phone's GPS to the radio as the position source.

It does **not** use the radio's Bluetooth TNC and it does **not** build or edit
APRS packets. Callsign, comment, symbol, route and messaging remain configured
in the radio. This app only triggers the radio's own APRS engine and moves the
radio between the channels you choose.

> **Status:** protocol implementation and unit tests are complete; on-radio
> validation is still required. See [`questions.md`](questions.md) and
> [`docs/TESTING.md`](docs/TESTING.md) for the exact assumptions that need a
> hardware check before relying on this for unattended beaconing.

## What a cycle does

Every *interval* (default **60 s**, configurable) the app visits the target list
in order:

1. Select the target channel/frequency using the mode below.
2. Wait for the radio to settle.
3. Push a fresh phone GPS fix with `SET_POSITION` (optional; by default a
   new fix is requested for every target, so the channels in one cycle do
   not repeat the same position).
4. Trigger the radio-native APRS position beacon (`DO_PROG_FUNC sendLocation`).
5. Hold for the APRS transmission, then move to the next target.

The app disables **automatic location sharing** by setting the radio's share
interval to **0**. The radio's **Data mode (APRS/digital mode) stays ON**; those
are separate settings. Manual `sendLocation` triggers still work. That is the
core of every mode.

## The four modes

| Mode | APRS channel | Beacon targets | VFO use |
| --- | --- | --- | --- |
| **Radio native** | `autoShareLocCh` is switched to each target | Saved channels only | Returns to target 1 after each cycle; only target 1 is monitored between cycles. VFOs are untouched |
| **Native + VFOs** | Same as native, switched per target | Saved channels only | Up to **3 simultaneous RX**: digital/APRS + VFO A + VFO B. The digital side follows each beacon; VFOs hold the extra monitors. One monitor ⇒ dual-watch stays off |
| **Single VFO** | `CURRENT` (`autoShareLocCh = 0`) | Saved channels **and** manual frequencies | **1 RX**: VFO A is switched for each beacon, then returns to target 1 between cycles |
| **Dual VFO** | `CURRENT` | Saved channels **and** manual frequencies | **2 simultaneous RX**: VFO A + VFO B, dual-watch on. A stays on target 1, B takes targets 2…n and stays selected |

Dual VFO requires at least two targets. Native modes cannot beacon a manual
frequency because the radio's beacon-channel setting only accepts a channel
number; use Single/Dual VFO for those.

### Per-target TX power override

Each target can force **HIGH**, **MID** or **LOW** transmit power when it is
loaded into a VFO. Open **Targets**, tap the bolt menu on a target, and choose a
level. The default is **CHANNEL** = leave the radio's current VFO power alone.
The override is applied to the radio's per-VFO power field at load time; it is
**not snapshotted or restored**, so the last forced level remains after Stop.
Native modes do not load targets into a VFO and therefore use the radio's saved
channel power. If the radio refuses the requested level, the session stops with
a clear error instead of transmitting at an unexpected power.

## Phone GPS server

- Requests location permission and keeps a foreground GPS stream while a
  session runs.
- Sends `SET_POSITION` (lat/lon, altitude, speed, heading, UTC, accuracy) before
  every beacon and at most every ~10 s while running.
- **New fix for each target** (default on): before each channel/frequency turn
  the app asks the GPS for a current fix and will not reuse the sample sent on
  the previous target. Turn it off in **Settings → Position** to reuse the
  latest streamed fix for the whole cycle.
- Registers the radio's `positionChange` notification, which the firmware
  requires before it will transmit position beacons.
- GPS source can be switched to **Radio GPS**: the app then only triggers
  beacons and lets the radio use its own fix.

## Configuration restore

Before changing anything, the app snapshots:

- beacon channel (`autoShareLocCh`),
- VFO A / VFO B channel ids and dual-watch selection,
- automatic location-sharing interval and Data mode (BSS),
- hidden VFO slots 252 (VFO1) / 251 (VFO2) if they are used for manual frequencies.

On **Stop** it restores only those fields, leaving APRS data and unrelated
settings alone. Data mode is enabled for the session and restored to its
previous state afterwards; the auto-share interval is restored to its captured
value. An option disables restore. Snapshots survive a crash and can be
restored from the home banner or the radio screen after reconnecting.

## Requirements

- VGC VR-N76 / Vero VR-N76. The same protocol is used by VR-N75, VR-N7500,
  BTech UV-Pro, Radioddity GA-5WB and similar Benshi radios, but only the N76
  path is the target of this build.
- Android 8.0 (API 26) or newer. Bluetooth Classic SPP is the primary Android
  link; BLE GATT is available as a fallback.
- iOS build is provided (BLE only). An unsigned `Runner.app` is produced by CI;
  signing requires your Apple account.
- A valid amateur radio licence to transmit.

## Install

### Android

Download the APK from the
[latest release](https://github.com/fluoroom/N76-multi-aprs/releases/tag/v0.1.7)
or from **Actions → Build → Artifacts**, then:

```bash
# If coming from debug-signed v0.1.0/v0.1.1, uninstall once.
adb uninstall com.fluoroom.n76multiaprs
adb install n76-multi-aprs-v0.1.7.apk
```

Tagged builds now use a persistent release key; see [docs/SIGNING.md](docs/SIGNING.md)
and back up the keystore.

The CI APK is release-built and signed with the persistent release key (or the
debug key only if the signing secrets are unavailable).

### iOS

The CI artifact is unsigned. On a Mac with Xcode:

```bash
flutter pub get
flutter build ios --release
```

Then sign/run from Xcode. The iOS target only supports the BLE link.

## First run

1. Pair the radio in **Android Settings → Bluetooth** (needed for Classic SPP).
2. Open the app → Bluetooth icon → **Classic** → **Scan for radios** → Connect.
3. Wait for the channel table to load.
4. **Edit targets** → choose saved channels in order (and/or add manual
   frequencies for VFO modes).
5. Pick a mode on the home screen.
6. Set the interval (default 60 s) in Settings.
7. Tap the big **START** circle. The first cycle can run immediately or after
   one interval.

While a session runs, a foreground notification and a partial wake lock keep
the Bluetooth link and GPS alive with the screen off. Swiping the app away from
recents or pressing **Close all apps** does not stop an active session: the
notification stays in the shade and the beacon schedule continues. Open the app
from the notification and tap **STOP** to end the session and restore the radio
configuration.

## Build locally

```bash
flutter --version        # 3.50.1 stable used for this project
flutter pub get
flutter analyze --no-fatal-infos
flutter test
flutter build apk --release
```

Android SDK requirements: compileSdk 36, NDK 28.2.13676358, Java 17+.
`android/app/build.gradle.kts` pins these.

iOS:

```bash
flutter pub get
flutter build ios --release --no-codesign
```

`ios/Podfile` enables the permission_handler compile-time macros for Bluetooth,
location and notifications.

## CI

`.github/workflows/build.yml`:

- **test** — `flutter analyze` + `flutter test` on `v*` tags and pull requests.
- **android** — release APK on `v*` tags and manual dispatch.
- **ios** — unsigned `Runner.app` zip on `v*` tags and manual dispatch.
- **release** — attaches both artifacts to the GitHub Release for the tag.

Pushing a `v*` tag runs the workflow once; pushing the matching `main` commit
does not start a second run.

```bash
git tag v0.1.7
git push origin v0.1.7
```

## Protocol

The radio speaks a GAIA-style command protocol:

- Bluetooth Classic: `FF 01 00 LEN <group> <command> <payload>`
- BLE GATT: raw `<group> <command> <payload>`, one command per notification

Relevant commands: `READ/WRITE_SETTINGS`, `READ/WRITE_RF_CH`, `SET_POSITION`,
`READ/WRITE_BSS_SETTINGS`, `DO_PROG_FUNC`, `GET_DEV_INFO`, `GET_HT_STATUS`,
`REGISTER_NOTIFICATION`.

Full details and every bitfield used by this app are in
[`docs/PROTOCOL.md`](docs/PROTOCOL.md). The protocol was documented by the
[HTCommander](https://github.com/Ylianst/HTCommander) project (Apache-2.0);
field layouts and the Android RFCOMM fallback sequence are adapted from it.

## Known limitations

- Tested against the protocol documentation, **not yet against a physical
  radio**. `questions.md` lists the behaviour that needs confirmation.
- Radio writes may persist to NVRAM. The app writes settings once per target
  switch; see the flash-wear note in `docs/PROTOCOL.md`.
- A session needs the app process alive. The foreground service and wake lock
  are designed for screen-off operation and for surviving task removal /
  **Close all apps**, but aggressive OEM battery managers can still kill it;
  disable battery optimisation for this app.
- No APRS packet editing, messaging, TNC, or map.
- iOS background BLE is best-effort; iOS may suspend the app after long periods.
- `flutter_blue_plus` is used under its nonprofit/personal license. Commercial
  distribution needs a commercial licence from the plugin author.

## License

Apache License 2.0. See [`LICENSE`](LICENSE) and [`NOTICE`](NOTICE).
