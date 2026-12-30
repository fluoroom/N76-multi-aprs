# Hardware validation plan

The app compiles, unit tests pass, and the four sequencing strategies are
covered by fake-radio tests. Nothing has been tried on a physical N76 yet.
Please run these tests in order and send back the in-app log (Log → Share) for
any step that differs.

## 0. Prerequisites

- Radio firmware version: `__________`
- Android version / phone: `__________`
- Radio APRS data already configured: callsign, SSID, symbol, comment, path.
- A second receiver or SDR on the target frequency is useful but optional.
- Make sure the radio is **not** connected to the vendor app while testing.

## 1. Pairing and link

1. Pair the N76 in Android Settings → Bluetooth.
2. App → Bluetooth icon → **Classic** → Scan → Connect.

**Expected:** model `VR-N76`, firmware shown, channel table loads, battery
percentage appears.

**If Classic fails:** note the error, switch to **BLE**, scan and connect. Record
which transport worked. This decides the default for future builds.

Log lines to look for:

```
Bluetooth link established
Radio: VR-N76 firmware ...
Settings read: A=… B=… dual=… beacon=…
Loaded N configured channel records
```

## 2. Auto-share interval OFF, Data mode still ON

1. On the radio, note **Settings → Signaling / APRS → Data mode** and
   **Automatically share location** before starting.
2. Start a session with one target, interval 60 s.
3. Watch the radio for at least 3–4 minutes.

**Expected:** Data mode remains **ON**, the automatic share interval becomes
**0 / OFF**, and the radio does not auto-beacon on its own timer. Only the
app-triggered beacons appear.

**If Data mode turns off:** stop and report. 0.1.7 must never clear that bit.
**If the radio still auto-beacons:** report whether the share interval visibly
changed and whether beacons correlate with the app's cycle.

## 3. One native beacon

1. Connect, stay on any channel.
2. Radio screen → choose a known APRS channel.
3. Tap **Send one native beacon now** in the app.

**Expected:** the radio transmits once on the selected APRS channel; a nearby
receiver/APRS-IS shows a position packet with the phone coordinates.

If nothing transmits, check the log for:

```
Sent native APRS beacon trigger (DO_PROG_FUNC sendLocation)
```

and whether the radio's PTT/TX indicator moved.

## 3b. Manual-frequency VFO slots

1. Mode: **Single VFO**; add a manual frequency target (not a saved channel).
2. Start, let one beacon run, then stop.
3. On the radio, confirm the VFO returns to its previous frequency and the
   hidden keypad memories (252 = VFO1, 251 = VFO2) were not left on the test
   frequency.

**Expected:** restore writes the captured 251/252 records before reselecting
the original VFO. If the radio rejects the manual-frequency write, the log
shows `Radio did not confirm channel ...` and no beacon is sent on a stale
frequency.

## 4. Native multi-beacon

1. Add three saved APRS channels as targets.
2. Mode: **Radio native**, interval 60 s, start.
3. Let two full cycles run.

**Expected:** each cycle sends three beacons, one per channel, and the radio's
beacon-channel setting advances in the log:

```
Beacon channel -> CH 12
…
Beacon channel -> CH 15
```

The operator's VFO/voice channel must not be changed by the app.

## 5. Single VFO

1. Mode: **Single VFO**.
2. Targets: two saved channels + one manual frequency (e.g. `144.390`).
3. Start, let one cycle finish.

**Expected:** VFO A moves to each target, transmits, then returns to the first
target. The radio ends on the main channel. Log:

```
VFO A -> CH 12
…
Returning VFO A to CH 12
```

## 6. Dual VFO

1. Mode: **Dual VFO**.
2. Targets: two saved channels + one manual frequency.
3. Start.

**Expected:** VFO A = target 1, VFO B = target 2, then VFO B is retuned to the
third target. VFO B is selected at the end; VFO A keeps target 1. Dual-watch is
on.

## 7. Native + VFOs

1. Mode: **Native + VFOs**.
2. Targets: any saved channels.
3. Monitor channels: one target first, then two targets.

**Expected with one monitor:** VFO A holds the monitor channel and dual-watch is
off. With two: VFO A+B and dual-watch on. Up to three receivers are active at
once (digital/APRS + VFO A + VFO B). The digital channel follows each beacon and
is not forced back to target 1; the VFOs stay on their configured monitors.

## 7b. Per-target TX power

1. Targets → bolt menu on target 1 → **LOW**.
2. Mode: **Single VFO**; start and trigger one beacon.
3. Check the radio's TX power indication/output and, if visible on the radio,
   VFO A's TX-power setting.
4. Repeat with **MID** and **HIGH**.

**Expected:** the radio accepts the requested level; LOW/MID are visibly
different from HIGH. Stop leaves the last forced level in place (by design).
If the app reports `Radio did not accept TX power ...`, record the exact level
and radio firmware.

## 8. Restore

1. Before starting, write down:
   - beacon channel (`CURRENT` or CH n),
   - VFO A/B channel numbers,
   - dual-watch state,
   - Data mode state,
   - automatic share interval.
2. Start a session, let one cycle run.
3. Tap **STOP**.

**Expected:** the four values above return to the recorded state. The log shows
`Radio configuration restored`. APRS callsign/comment/icon are unchanged.

If the app is killed instead of stopped, reconnect and use the home banner
**Restore now**.

## 9. Phone GPS accuracy

1. Put the phone outdoors with a clear sky view.
2. Compare the APRS position on aprs.fi or the radio screen with the phone.
3. Walk/drive a short distance, with **New GPS fix for each target** on
   (Settings → Position, default).
4. Use at least two targets in one cycle and check the timestamps on the two
   APRS packets.

**Expected:** coordinates within a few tens of metres; each target in a cycle
gets its own GPS acquisition, so speed, heading and packet time advance from
target to target rather than repeating the first target's position. If the
app logs `GPS returned no newer fix`, the phone could not produce a new
sample before that beacon; record how often it happens and whether the phone
was stationary.

## 10. Background / screen off

1. Start a 60 s session with two targets.
2. Turn the screen off and leave the phone alone for 10–15 minutes.
3. Check the APRS-IS track or a local receiver.
4. Reopen the app, then press the recents **Close all apps** button (or swipe
   the N76 Multi APRS card away) and leave the phone alone for another 10–15
   minutes.

**Expected:** beacons continue at the configured interval in both cases. The
ongoing notification stays visible after **Close all apps**, and tapping it
reopens the running session with its log and status intact. **STOP** in the app
still ends the session and restores the radio configuration.

If it stops, disable battery optimization for N76 Multi APRS and repeat. Record
the phone vendor/model — OEM task killers are the usual cause.

## 11. Failure handling

- Turn the radio off mid-session, wait 30 s, turn it on.

**Expected:** the app logs the disconnect and retries every 5 s. After the radio
reconnects, the next cycle continues; Data mode is kept ON and the share
interval is set to 0 again.

- Walk out of Bluetooth range and back.

**Expected:** same reconnect behavior.

## 12. What to send back

For each failure:

1. Phone model + Android version.
2. Radio model + firmware.
3. Mode + target list + interval.
4. The in-app log (Log → Share), especially the `TX`/`RX` hex lines if verbose
   logging was on.
5. What the radio screen showed (channel, Data mode, share interval, VFO A/B,
   TX LED).

Open issues and assumptions are tracked in [`../questions.md`](../questions.md).
