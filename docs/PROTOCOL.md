# Protocol notes

This app speaks the Benshi/VR-N76 control protocol without using the radio's
Bluetooth TNC. The packet/APRS data path stays inside the radio; only control
commands are exchanged.

Primary reference: [HTCommander](https://github.com/Ylianst/HTCommander) by
Ylian Saint-Hilaire (Apache-2.0), especially `docs/blogs/radio-command-protocol.md`,
`radio.dart`, `gaia_protocol.dart` and `radio_models.dart`.

Everything below is implemented in:

- `lib/radio/gaia.dart` — framing and command ids
- `lib/radio/radio_models.dart` — payload layouts
- `lib/radio/radio_client.dart` — request/notification plumbing
- `lib/radio/radio_ops.dart` — VFO, beacon-channel and restore operations
- `lib/beacon/beacon_engine.dart` — mode sequencing

## 1. Transports

### Bluetooth Classic / RFCOMM (Android primary)

```
FF 01 00 LEN  GH GL CH CL  payload...
```

- `LEN` is the number of payload bytes after the 4-byte command header.
- Replies frame the same way and set bit 15 of the command word.
- The Android side uses the insecure RFCOMM socket first (the radio rejects
  authenticated sockets), then probes fixed channels 1..12 because the SDP
  record is unreliable. This is adapted from HTCommander's
  `BluetoothClassicPlugin.kt`.

### BLE GATT (iOS, Android fallback)

Service/characteristics:

| Role | UUID |
| --- | --- |
| Service | `00001100-d102-11e1-9b23-00025b00a5a5` |
| Command write | `00001101-d102-11e1-9b23-00025b00a5a5` |
| Alternate write | `00001103-d102-11e1-9b23-00025b00a5a5` |
| Reply indicate | `00001102-d102-11e1-9b23-00025b00a5a5` |

BLE writes the command bytes directly, one command per notification:

```
GH GL CH CL payload...
```

Commands without a payload get one trailing `0x00` byte, matching the
manufacturer web app. Replies are parsed as a complete notification; a GAIA
`FF 01` fallback is also accepted.

## 2. Commands used

| Decimal | Hex | Name | Use |
| ---: | ---: | --- | --- |
| 4 | 0x0004 | `GET_DEV_INFO` | model, firmware, channel count; request payload `[3]` |
| 5 | 0x0005 | `READ_STATUS` | battery percentage |
| 6 | 0x0006 | `REGISTER_NOTIFICATION` | status/position events |
| 10 | 0x000A | `READ_SETTINGS` | settings block |
| 11 | 0x000B | `WRITE_SETTINGS` | beacon channel, VFOs, dual-watch |
| 12 | 0x000C | `STORE_SETTINGS` | defined but not used by the app |
| 13 | 0x000D | `READ_RF_CH` | channel records (incl. slots 252/251) |
| 14 | 0x000E | `WRITE_RF_CH` | manual-frequency VFO slots |
| 20 | 0x0014 | `GET_HT_STATUS` | selected VFO, TX, current channel |
| 32 | 0x0020 | `SET_POSITION` | phone GPS fix |
| 33 | 0x0021 | `READ_BSS_SETTINGS` | signaling/data-mode block; request payload `[3]` |
| 34 | 0x0022 | `WRITE_BSS_SETTINGS` | turn auto share off/on |
| 66 | 0x0042 | `DO_PROG_FUNC` | `sendLocation` manual beacon (payload `[0, 19]`) |
| 76 | 0x004C | `GET_POSITION` | radio position (diagnostics) |

Replies use `command | 0x8000`; byte 4 is a status code (`0` = success).

## 3. Settings block (`READ/WRITE_SETTINGS`)

Read reply: bytes 5… are the settings payload. Write payload is the same bytes
with fields patched. This app preserves every other byte.

| Payload offset | Field | Encoding |
| ---: | --- | --- |
| 0 | channel A / B low nibbles | `(chA & 0x0F) << 4 \| (chB & 0x0F)` |
| 1 bits 7 | scan | |
| 1 bits 5–4 | `doubleChannel` | `0` single, `1` dual + VFO A selected, `2` dual + VFO B selected, `3` VFO C |
| 1 bits 3–0 | squelch | |
| 5 bits 4–0 | `autoShareLocCh` low 5 bits | 0 = CURRENT, else channel id + 1 |
| 6 bits 5–2 | positioning system | vendor menu value, read-only here |
| 9 | channel A high nibble / channel B high nibble | `(chA & 0xF0) \| ((chB >> 4) & 0x0F)` |
| 10 bits 1–0 | VFO A forced TX power | `0` HIGH, `1` MID, `2` LOW |
| 11 bits 7–6 | VFO B forced TX power | `0` HIGH, `1` MID, `2` LOW |
| 11 bits 2–0 | `autoShareLocCh` high 3 bits | |

Channel ids are 8-bit and zero-based on the wire, one-based on the radio
display. `autoShareLocCh = channelId + 1`; `0` means “CURRENT channel”.

Per-target TX power overrides patch the VFO A/B power fields only when the user
selects HIGH/MID/LOW; the default leaves them untouched. These fields are not
snapshotted or restored. Channel records encode High with bit `0x40` and Medium
with bit `0x02` of byte 13; Low is both bits clear.

## 4. BSS / signaling block (`READ/WRITE_BSS_SETTINGS`, 46/50/52 bytes)

| Offset | Field |
| ---: | --- |
| 0 | max forward times (high nibble), TTL (low nibble) |
| 1 bit 7 | `sendPosition` / vendor “Location” switch |
| 1 bit 6 | send ID info on PTT release |
| 1 bit 5 | send BSS user id on PTT release |
| 1 bit 4 | **dataMode** — vendor “Data mode” (APRS/digital mode) |
| 1 bit 3 | send power/voltage |
| 1 bit 2 | packet format |
| 1 bit 1 | allow position check |
| 2 high nibble | APRS SSID |
| 2 bit 3 | smart beacon |
| 3 | **automatic location-sharing interval × 10 s; 0 = OFF** |
| 4–7 | BSS user id (little-endian) |
| 8–19 | PTT-release ID info (12 bytes) |
| 20–37 | beacon comment (18 bytes) |
| 38–39 | APRS symbol (2 bytes) |
| 40–45 | APRS callsign (6 bytes) |

Current firmware uses 52 bytes for this block; vendor firmware gates 50 bytes
for versions >= 50 and 46 bytes below that. The app rejects shorter replies and
preserves the exact 46/50/52-byte length on write, because the bytes after the
callsign carry vendor state that must not be cleared.

During a session the app forces the **share interval** (byte 3) to 0 and
ensures **Data mode** (bit 4 of byte 1) is ON. It never changes the vendor
“Location” switch. At stop it restores the captured interval and Data-mode
value; if Data mode was OFF before the session it is returned to OFF. Callsign,
comment, symbol, path and packet settings stay untouched.

## 5. Position (`SET_POSITION`, 18 bytes)

| Offset | Field |
| ---: | --- |
| 0–2 | latitude, 24-bit signed, `degrees × 60 × 500` |
| 3–5 | longitude, 24-bit signed, same unit |
| 6–7 | altitude, metres, uint16 BE |
| 8–9 | speed, km/h, uint16 BE |
| 10–11 | heading, degrees, uint16 BE |
| 12–15 | Unix time, uint32 BE |
| 16–17 | accuracy, metres, uint16 BE |

The app converts geolocator's m/s to km/h (`× 3.6`, matching the vendor
`v4.b2` encoder) and heading to whole degrees. Negative coordinates are encoded as 24-bit two's complement.

The firmware only transmits native position beacons while the
`positionChange` notification is registered, so the client registers it on every
connection.

## 6. Channel record (`READ/WRITE_RF_CH`, 25 bytes)

| Offset | Field |
| ---: | --- |
| 0 | channel id |
| 1–4 | TX frequency, low 30 bits Hz, top 2 bits modulation |
| 5–8 | RX frequency, same encoding |
| 9–10 | TX sub-audio |
| 11–12 | RX sub-audio |
| 13 | scan / max power / talk-around / wide / pre-de-emphasis / sign / med power / TX disable |
| 14 | fixed freq / fixed BW / fixed power / mute |
| 15–24 | name, 10 bytes (ASCII-safe; the radio may use GBK) |

Modulation enum: `0` FM, `1` AM, `2` DMR, `3` reserved.

Channel ids **252** and **251** are the hidden keypad VFO slots: vendor code
labels 252 “VFO1” and 251 “VFO2” (`s4.s1`, `v4.a2`). Firmware 97+ reserves
both. They are excluded from the normal channel picker and snapshotted/restored
for manual-frequency targets.

## 7. Native beacon trigger

`DO_PROG_FUNC` with payload `[0, 19]` (`PFEffectType.sendLocation`, big-endian
16-bit effect) is the same
effect as a radio button assigned to “Send Location”. With automatic sharing
off, this is still accepted and transmits one position beacon.

The beacon frequency comes from `autoShareLocCh`:

- native / native+VFOS: app sets it to `targetChannelId + 1` before the trigger.
- single / dual VFO: app sets it to `0` (CURRENT) and switches the selected VFO
  instead.

## 8. Notifications

Registered with `[0,0,0,type]`:

| Type | Name | Use |
| ---: | --- | --- |
| 1 | `htStatusChanged` | TX/RX flags, selected VFO, current channel |
| 5 | `htChChanged` | channel changed |
| 11 | `bssSettingsChanged` | beacon settings changed |
| 12 | `dataTxd` | radio reports APRS/data TX |
| 13 | `positionChange` | radio position + prerequisite for beacon TX |

## 9. Mode sequences

### Native

1. Snapshot settings/BSS.
2. Auto-share interval = 0, Data mode = ON.
3. Set `autoShareLocCh` to target 1 before the first cycle.
4. For each target: `WRITE_SETTINGS(autoShareLocCh = id+1)` → settle → optional
   `SET_POSITION` → `DO_PROG_FUNC(0, 19)` → hold.
5. After the last target, set `autoShareLocCh` back to target 1. Only that
   APRS channel is monitored until the next cycle.
6. Do not touch VFOs.

### Native + VFOs

Beacons through `autoShareLocCh` like native, but this is a simultaneous 3-RX
mode. At start, configure the extra receivers:

- one monitor: VFO A = monitor, `doubleChannel = 0`.
- two monitors: VFO A = monitor 1, VFO B = monitor 2, `doubleChannel = 1`
  (dual-watch, A selected).

`autoShareLocCh` moves for each beacon and is **not** forced back to target 1:
this is a simultaneous 3-RX mode (digital/APRS + VFO A + VFO B). The VFOs are
configured once at start, with VFO A selected for two monitors. The digital
channel remains on the last beaconed target until the next cycle. The radio
monitors the digital/APRS channel independently of the selected VFO.

### Single VFO

1. `autoShareLocCh = 0`.
2. VFO A = first target, `doubleChannel = 0`.
3. For each target: write VFO A, settle, position, trigger, hold.
4. Reload VFO A = first target so the main channel is monitored again.

### Dual VFO

1. `autoShareLocCh = 0`.
2. VFO A = target 1 and VFO B = target 2, `doubleChannel = 2` (dual-watch,
   B selected).
3. For target 1: write VFO A with `doubleChannel = 1`, trigger.
4. For target 2: write VFO B with `doubleChannel = 2`, trigger.
5. Targets 3…n: write VFO B (still selected), trigger.
6. Finish with VFO B selected; VFO A keeps monitoring target 1. Next cycle
   starts by selecting VFO A again.

## 10. Restore

The app does **not** write a raw saved block back wholesale. It re-reads the
current settings and BSS, then patches only the fields it owns:

- `autoShareLocCh`, `channelA`, `channelB`, `doubleChannel`;
- the automatic location-sharing interval and Data mode;
- slots 252/251 when they were overwritten for manual frequencies.

This avoids clobbering APRS data edited in the radio during a session. In
**native** mode the app never touches the VFOs, so it restores only the beacon
channel, Data mode and share interval; restoring stale VFO values would undo
channels the operator changed while the session was running.

## 11. Risks and open points

1. **NVRAM wear.** `WRITE_SETTINGS` and `WRITE_BSS_SETTINGS` may commit to flash. A 60 s interval with
   several targets writes the settings block repeatedly. The app does not send
   `STORE_SETTINGS`; if the firmware auto-commits, wear is a long-term concern.
   Confirm behavior before unattended use.
2. **No ACK on some writes.** `WRITE_SETTINGS` is sometimes not answered. The
   client waits 1.3 s and re-reads to verify committed values.
3. **VFO B commit quirk.** The firmware can drop a VFO B write while VFO A is
   selected. The app selects B in the same write and retries once.
4. **Manual frequency slot ids.** 252/251 are vendor-confirmed, but confirm the
   firmware gate (97+) on hardware.
5. **TX timing.** A fixed settle/hold is used because `dataTxd` behavior is not
   confirmed for native beacons. Tune in Settings.
6. **`autoShareLocCh` side effects.** Changing it may retune the APRS receiver;
   confirm it still transmits while the operator uses a VFO for voice.
7. **Channel table size.** A reported count of 0 is treated as 256 and probing
   stops after eight consecutive failures.
8. **GBK names.** ASCII channel names decode cleanly; legacy GBK names may show
   mojibake. This never affects channel ids or frequencies.
