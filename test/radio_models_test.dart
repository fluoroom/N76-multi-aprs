import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:n76_multi_aprs/beacon/beacon_models.dart';
import 'package:n76_multi_aprs/radio/gaia.dart';
import 'package:n76_multi_aprs/radio/radio_models.dart';

RadioMessage messageWithData(List<int> data, {int opcode = 9, int status = 0}) {
  return RadioMessage.parse(
    Uint8List.fromList([0, 2, 0, opcode, status, ...data]),
  );
}

void main() {
  group('RadioSettings', () {
    test('splits channel ids and beacon channel across bytes', () {
      final payload = Uint8List(25);
      payload[0] = 0x82; // channel A low nibble 8, channel B low nibble 2
      payload[9] = 0xC8; // channel A high nibble C, channel B high nibble 8
      payload[1] = 0x20; // VFO B selected
      payload[5] = 0x1F; // beacon channel low 5 bits
      payload[11] = 0x07; // beacon channel high 3 bits
      final settings = RadioSettings(payload);

      expect(settings.channelA, 200);
      expect(settings.channelB, 130);
      expect(settings.doubleChannel, 2);
      expect(settings.autoShareLocCh, 255);
      expect(settings.beaconChannelId, 254);
    });

    test('patches only requested fields', () {
      final payload = Uint8List(25);
      payload[2] = 0xAA;
      payload[10] = 0x55;
      final settings = RadioSettings(payload);
      final patched = settings.toWritePayload(
        channelA: 10,
        channelB: 200,
        doubleChannel: 1,
        autoShareLocCh: 12,
      );

      final reparsed = RadioSettings(patched);
      expect(reparsed.channelA, 10);
      expect(reparsed.channelB, 200);
      expect(reparsed.doubleChannel, 1);
      expect(reparsed.autoShareLocCh, 12);
      expect(patched[2], 0xAA);
      expect(patched[10], 0x55);
    });

    test('CURRENT beacon channel maps to zero', () {
      final settings = RadioSettings(Uint8List(25));
      expect(settings.autoShareLocCh, 0);
      expect(settings.beaconChannelId, isNull);
    });
  });

  group('RadioBssSettings', () {
    test('disables auto-share but preserves data mode and length', () {
      final payload = Uint8List(52);
      payload[1] = 0x80 | 0x10 | 0x02;
      payload[2] = 0x38;
      payload[3] = 6; // 60 seconds
      payload[51] = 0x5A; // trailing vendor state must survive
      payload.setRange(20, 30, 'MY BEACON!'.codeUnits);
      payload.setRange(40, 46, 'N0CALL'.codeUnits);
      final bss = RadioBssSettings(payload);

      expect(bss.dataMode, isTrue);
      expect(bss.sendPosition, isTrue);
      expect(bss.smartBeacon, isTrue);
      expect(bss.locationShareInterval, 60);
      expect(bss.beaconMessage, 'MY BEACON!');

      final off = RadioBssSettings(
        bss.toWritePayload(autoShareIntervalSeconds: 0),
      );
      expect(off.locationShareInterval, 0);
      expect(off.dataMode, isTrue, reason: 'data mode is a separate setting');
      expect(off.sendPosition, isTrue);
      expect(off.allowPositionCheck, isTrue);
      expect(off.beaconMessage, 'MY BEACON!');
      expect(off.aprsCallsign, 'N0CALL');
      expect(off.payload, hasLength(52));
      expect(off.payload[51], 0x5A);
    });

    test('can restore data mode and interval without shifting bytes', () {
      final payload = Uint8List(46);
      payload[1] = 0x80; // data mode off, location on
      payload[3] = 0;
      final bss = RadioBssSettings(payload);
      final restored = RadioBssSettings(
        bss.toWritePayload(dataMode: true, autoShareIntervalSeconds: 300),
      );
      expect(restored.dataMode, isTrue);
      expect(restored.sendPosition, isTrue);
      expect(restored.locationShareInterval, 300);
      expect(restored.payload, hasLength(46));
      expect(restored.payload[3], 30);
    });
  });

  group('BeaconTarget', () {
    test('channel number and channel-table target deduplicate', () {
      final byNumber = BeaconTarget.channel(channelId: 4, channelName: '');
      final byTable = BeaconTarget.channel(
        channelId: 4,
        channelName: 'APRS',
        frequencyHz: 144390000,
      );
      expect(byNumber, byTable);
      expect(byNumber.hashCode, byTable.hashCode);
      expect(
        byNumber == BeaconTarget.channel(channelId: 5, channelName: ''),
        isFalse,
      );
      expect(
        BeaconTarget.frequency(hz: 144390000) ==
            BeaconTarget.frequency(hz: 144390000),
        isTrue,
      );
    });

    test('TX power override round-trips without changing identity', () {
      final target = BeaconTarget.channel(
        channelId: 4,
        channelName: 'APRS',
        txPower: TxPower.low,
      );
      final decoded = BeaconTarget.fromJson(target.toJson());
      expect(decoded.txPower, TxPower.low);
      expect(decoded.txPowerLabel, 'LOW');
      expect(decoded, target);
      expect(target.withTxPower(null).txPower, isNull);
    });
  });

  group('RadioPosition', () {
    test('round-trips negative coordinates and fields', () {
      final position = RadioPosition(
        latitude: -34.6037,
        longitude: -58.3816,
        altitudeMetres: 25,
        speedKmh: 12,
        headingDegrees: 90,
        accuracyMetres: 8,
        timeUtc: DateTime.utc(2026, 11, 28, 3, 0, 0),
      );
      final message = messageWithData(position.toPayload(), opcode: 13);
      final decoded = RadioPosition.fromMessage(message);

      expect(decoded.latitude, closeTo(position.latitude, 0.0001));
      expect(decoded.longitude, closeTo(position.longitude, 0.0001));
      expect(decoded.altitudeMetres, 25);
      expect(decoded.speedKmh, 12);
      expect(decoded.headingDegrees, 90);
      expect(decoded.accuracyMetres, 8);
      expect(decoded.timeUtc, position.timeUtc);
    });
  });

  group('TX power', () {
    test('channel bits map High/Medium/Low', () {
      final high = Uint8List(25)..[13] = 0x40;
      final medium = Uint8List(25)..[13] = 0x02;
      final low = Uint8List(25)..[13] = 0;
      expect(RadioChannel(high).txPower, TxPower.high);
      expect(RadioChannel(medium).txPower, TxPower.medium);
      expect(RadioChannel(low).txPower, TxPower.low);
      expect(
        RadioChannel(low).copyWith(txPower: TxPower.high).txPower,
        TxPower.high,
      );
      expect(
        RadioChannel(high).copyWith(txPower: TxPower.medium).txPower,
        TxPower.medium,
      );
    });

    test('settings block encodes VFO A and VFO B power', () {
      final settings = RadioSettings(Uint8List(22));
      final payload = settings.toWritePayload(
        vfoPowerA: TxPower.low,
        vfoPowerB: TxPower.high,
      );
      final decoded = RadioSettings(payload);
      expect(decoded.vfoPowerA, TxPower.low);
      expect(decoded.vfoPowerB, TxPower.high);
    });
  });

  group('RadioChannel', () {
    test('round-trips a manual frequency slot', () {
      final channel = RadioChannel.frequency(
        channelId: kVfoChannelIdA,
        frequencyHz: 145390000,
        name: 'APRS',
      );
      final parsed = RadioChannel(channel.toWritePayload());
      expect(parsed.channelId, kVfoChannelIdA);
      expect(parsed.txFrequency, 145390000);
      expect(parsed.rxFrequency, 145390000);
      expect(parsed.name, 'APRS');
      expect(parsed.txAtMaxPower, isTrue);
      expect(parsed.isConfigured, isTrue);
    });

    test('parses modulation from the top frequency bits', () {
      final payload = Uint8List(25);
      payload[1] = 0x40; // AM TX
      RadioBytes.setU32(payload, 1, 0x40000000 | 144390000);
      payload[5] = 0x80; // DMR RX (unused, but exercise the mask)
      RadioBytes.setU32(payload, 5, 0x80000000 | 144390000);
      final channel = RadioChannel(payload);
      expect(channel.txModulation, 1);
      expect(channel.rxModulation, 2);
      expect(channel.txFrequency, 144390000);
      expect(channel.rxFrequency, 144390000);
    });
  });

  test('vendor keypad VFO slots are 252/VFO1 and 251/VFO2', () {
    expect(kVfoChannelIdA, 252);
    expect(kVfoChannelIdB, 251);
    expect(isVfoSlotId(251), isTrue);
    expect(isVfoSlotId(252), isTrue);
    expect(isVfoSlotId(250), isFalse);
  });

  group('RadioSnapshot', () {
    test('JSON round-trip', () {
      final snapshot = RadioSnapshot(
        settingsPayload: Uint8List.fromList([1, 2, 3]),
        bssPayload: Uint8List.fromList([4, 5]),
        autoShareLocCh: 7,
        channelA: 2,
        channelB: 3,
        doubleChannel: 1,
        locationShareIntervalSeconds: 0,
        dataMode: true,
        restoreVfos: true,
        takenAt: DateTime.utc(2026, 1, 2, 3, 4, 5),
        vfoSlotA: Uint8List.fromList(List.filled(25, 9)),
        radioId: 'AA:BB',
        radioName: 'N76',
      );
      final decoded = RadioSnapshot.fromJson(snapshot.toJson());
      expect(decoded.settingsPayload, [1, 2, 3]);
      expect(decoded.bssPayload, [4, 5]);
      expect(decoded.autoShareLocCh, 7);
      expect(decoded.doubleChannel, 1);
      expect(decoded.locationShareIntervalSeconds, 0);
      expect(decoded.dataMode, isTrue);
      expect(decoded.restoreVfos, isTrue);
      expect(decoded.takenAt, snapshot.takenAt);
      expect(decoded.vfoSlotA, hasLength(25));
      expect(decoded.radioId, 'AA:BB');
    });

    test('migrates a v0.1.0 snapshot from its saved raw BSS block', () {
      final bss = Uint8List(46);
      bss[1] = 0x10; // data mode on
      bss[3] = 30; // 300 s auto-share
      final decoded = RadioSnapshot.fromJson({
        'settings': base64Encode(Uint8List(25)),
        'bss': base64Encode(bss),
        'autoShareLocCh': 0,
        'channelA': 0,
        'channelB': 0,
        'doubleChannel': 0,
        'shouldShareLocation': false, // old, incorrect semantic
        'takenAt': '2026-01-01T00:00:00.000Z',
      });
      expect(decoded.dataMode, isTrue);
      expect(decoded.restoreVfos, isFalse);
      expect(decoded.locationShareIntervalSeconds, 300);
    });
  });

  test('RadioHtStatus decodes TX and selected VFO', () {
    final payload = Uint8List(8);
    payload[0] = 0x40 | 0x08; // TX + VFO B
    payload[1] = 0x78; // channel high nibble 7, GPS lock
    payload[3] = 0x0C; // channel upper bits 3
    payload[3] |= 0x08; // gps flag is in byte 1, keep this as channel bits
    final status = RadioHtStatus.fromMessage(messageWithData(payload));
    expect(status.isInTx, isTrue);
    expect(status.doubleChannel, 2);
    expect(status.gpsLocked, isTrue);
    expect(status.currentChannelId, (3 << 4) | 7);
  });
}
