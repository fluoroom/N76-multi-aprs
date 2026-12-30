# Questions for the radio owner

**v0.1.7 is built and published:** https://github.com/fluoroom/N76-multi-aprs/releases/tag/v0.1.7
(Android APK + unsigned iOS app).

**Correction in 0.1.2:** Data mode (the radio's APRS/digital mode) and automatic
location sharing are separate. The app now leaves Data mode ON and disables only
the "Automatically share location" interval (sets it to 0). The previous build
cleared the vendor Data-mode bit; that is fixed. Please re-test with 0.1.2.

Quick answers can be typed next to each item, or just reply in chat with the
numbers. The app currently uses the **default/assumption** line when nothing is
answered. Critical items are marked **P0** — these decide whether the core
beacon trick works.

The four setup questions already answered:

- App/package: **N76 Multi APRS** / `com.fluoroom.n76multiaprs`
- Android link: **Classic SPP first, BLE fallback**
- Default interval: **60 seconds**
- GPS source: **phone GPS**

---

## P0 — core behavior that must be confirmed on the radio

### Q1. Does a manual `sendLocation` trigger transmit with auto-share OFF and Data mode ON?

The app sets the radio's automatic location-sharing interval to **0**, keeps
**Data mode ON**, then sends `DO_PROG_FUNC` with the vendor 16-bit effect
`[0, 19]` (`sendLocation`).

- Test: with the interval at 0 and Data mode ON, tap **Send one native beacon now**.
- **Assumption:** the radio transmits one position beacon. This is the entire
  premise. If it does not, note whether the vendor app sends one byte (`[19]`)
  instead; the two references disagree and we can add a fallback.

Answer: `__________` (yes/no + what the radio did)

### Q2. Is the “digital mode channel” the `autoShareLocCh` setting?

The protocol exposes an 8-bit “auto share location channel” field:
`0 = CURRENT`, otherwise `channel id + 1`. The app treats this as the radio's
APRS/digital-mode channel selector. This is separate from the Data mode
enable bit, which 0.1.2 no longer touches.

- Test: change the beacon channel in the radio menu and compare the app's
  **Beacon channel** value on the Radio screen.
- **Assumption:** they are the same setting; channel numbers are 1-based in the
  UI and 0-based on the wire.

Answer: `__________`

### Q3. Does changing `autoShareLocCh` retune the APRS receiver and still let the operator use a VFO?

- Test: start a native-mode session on an APRS channel, then use the radio's VFO
  for voice. Does APRS still decode/transmit while the VFO is active?
- **Assumption:** the digital/APRS channel is monitored independently of the
  selected VFO, and switching it does not disturb voice monitoring.

Answer: `__________`

### Q4. Does `WRITE_SETTINGS` persist immediately, and does it wear NVRAM?

The app writes the settings block once per target switch. At 60 s and five
targets that is frequent.

- Test: change a setting via the app, power-cycle the radio, see whether it
  stuck. Also check whether the radio's own menu reflects the change
  immediately.
- **Assumption:** writes apply immediately and may auto-commit to flash. The app
  does **not** send `STORE_SETTINGS`.
- If the radio only commits on `STORE_SETTINGS` (command 12), tell me and I will
  add a persistence/restore strategy that minimizes writes.

Answer: `__________`

### Q5. Do hidden VFO slots 252 (VFO1) and 251 (VFO2) work for manual frequencies?

- Test: use **Single VFO** and **Dual VFO** with a manual frequency, then
  inspect what channel / frequency the radio shows.
- **Vendor-confirmed:** 252 = VFO1, 251 = VFO2; firmware 97+ reserves both.
  0.1.2 excludes them from the target picker and snapshots/restores both.

Answer: `__________`

### Q6. What exactly enables dual-watch?

The settings field `doubleChannel` is documented as:
`0 = single`, `1 = dual + VFO A selected`, `2 = dual + VFO B selected`.

- Test: in **Dual VFO** mode, does the radio actually dual-watch after the app
  starts? Does the selected VFO follow the app's sequence?
- **Assumption:** writing `1` or `2` turns dual-watch on; writing `0` turns it
  off. No separate toggle command is needed.

Answer: `__________`

---

## P1 — interpretation / UX

### Q7. Did I get “Native + VFOs” right?

Implemented as up to **3 simultaneous RX**: the digital/APRS channel follows
the beacon targets while VFO A (and optionally B) monitor up to two extra
channels. One monitor = no dual-watch; two monitors = dual-watch A+B. The
digital side is deliberately not parked on target 1 in this mode.

- Is that what you meant by “monitor rx two or three channels at once”?
- Should the monitor channels be the first two beacon targets by default, or a
  separate list? (Currently the UI has a separate monitor picker.)

Answer: `__________`

### Q8. After a native-mode cycle, should the beacon channel stay on the last target or return to CURRENT/your voice channel?

**Answered:** in **Radio native**, return to the **first target** and monitor only
that channel until the next cycle. **Native + VFOs** is different: it is a
simultaneous 3-RX mode (digital/APRS + VFO A + VFO B), so the digital side is
not forced back to target 1. **Single VFO** returns VFO A to target 1; **Dual
VFO** leaves VFO A on target 1 and VFO B selected.

- Stop-time restore still puts back the original radio setting.
- The UI now marks target 1 as “monitored between cycles” so the order is clear.

Answer: `__________`

### Q9. Is the 60 s interval “start to start” or “end of cycle + 60 s”?

- **Current behavior:** wait 60 s after the previous cycle finishes. A cycle
  with five targets can take ~25 s, so beacons are ~85 s apart.
- If you want fixed start-to-start timing, it is a small scheduler change.

Answer: `__________`

### Q10. What TX hold and channel settle times work reliably?

- Defaults: **1500 ms settle**, **3500 ms TX hold**.
- If the radio needs longer after a channel change, or finishes APRS TX quickly,
  give rough numbers. Settings are editable in the app.

Answer: `__________`

### Q11. Does the radio need a “GPS source = phone/app” setting, or is pushing `SET_POSITION` enough?

The app registers `positionChange` and sends `SET_POSITION`; it does not change
the radio's positioning-system field.

- Does the vendor app also flip a radio setting?
- With share OFF, does the radio use the last app-provided position for the
  manual beacon?

Answer: `__________`

### Q12. What is the actual channel table size and are names ASCII or GBK?

- **Current behavior:** uses `GET_DEV_INFO.channelCount`; if it reports 0, probes
  all 256 and stops after eight consecutive failures.
- Channel names are decoded as UTF-8 with Latin-1 fallback; GBK names may look
  wrong (ids/frequencies are unaffected).

Answer: `__________`

### Q13. Is the channel-B commit quirk real on your firmware?

The reference project notes that a VFO B channel change is dropped unless B is
selected in the same settings write. The app selects B and retries once.

- Did Dual VFO mode ever put the wrong channel in B?

Answer: `__________`

### Q14. Background survival

- Phone model / Android version: `__________`
- Did beacons continue with the screen off for 10+ minutes? `__________`
- Did beacons continue after pressing **Close all apps** (swiping the task
  away)? `__________`
- Did you need to disable battery optimization? `__________`

---

## P2 — release details (not blocking the first APK)

### Q15. Release signing

The CI APK is release-mode but signed with the Android **debug** key. For a
proper update path I need either:

- a keystore + passwords supplied as GitHub Actions secrets, or
- permission to keep debug signing for personal sideloading.

Answer: `__________`

### Q16. Android minimum version

- **Current:** Android 8.0 (API 26). Fine?

Answer: `__________`

### Q17. App icon / name

- Current icon is the default Flutter icon unless I replace it; name is
  “N76 Multi APRS”.
- Want a specific icon, callsign, or color?

Answer: `__________`

### Q18. iOS

- Bundle id: `com.fluoroom.n76multiaprs`.
- CI produces an unsigned app; you need your Apple team to sign it. Is that
  enough, or do you want a TestFlight/App Store setup?

Answer: `__________`

### Q19. Does the per-VFO TX power setting encode HIGH=0, MID=1, LOW=2?

- Test: set a target’s bolt menu to LOW/MID/HIGH, use Single VFO, and watch the
  radio’s TX power.
- **Assumption:** vendor settings fields `vfo1_tx_powerX` / `vfo2_tx_powerX`
  use 0/1/2 for HIGH/MID/LOW. The app verifies the read-back and aborts if the
  radio reports a different value. Overrides are not restored on Stop.
- Native modes ignore the override and use the saved channel’s power.

Answer: `__________`

---

## P0 smoke test (copy/paste when reporting)

```
Radio model/firmware:
Android version/phone:
Link used (Classic/BLE):
Mode:
Targets:
Interval:
Q1 manual trigger, share interval 0, data mode ON:
Q2 beacon channel mapping:
Q3 APRS receive while on VFO:
Q4 writes persist / NVRAM:
Q5 slots 252/251:
Q6 dual-watch:
TX power override HIGH/MID/LOW:
Anything unexpected:
```
