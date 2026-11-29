// Decoders/encoders for the VR-N76 radio data structures.
//
// Layouts are taken from the HTCommander protocol documentation
// (https://github.com/Ylianst/HTCommander, Apache-2.0) and validated against
// the field offsets used by that project.

import 'dart:convert';
import 'dart:typed_data';

import 'gaia.dart';

/// Vendor keypad-VFO slots: channel 252 is VFO1, channel 251 is VFO2.
const int kVfoChannelIdA = 252;
const int kVfoChannelIdB = 251;
const int kMaxRadioChannels = 256;

bool isVfoSlotId(int channelId) =>
    channelId == kVfoChannelIdA || channelId == kVfoChannelIdB;

/// Transmit power override for a VFO / channel record.
///
/// Vendor channel records encode High with bit 0x40, Medium with bit 0x02 and
/// Low with neither. The VFO power setting in the settings block uses
/// 0=High, 1=Medium, 2=Low.
enum TxPower {
  high(0, 'HIGH'),
  medium(1, 'MID'),
  low(2, 'LOW');

  const TxPower(this.code, this.label);

  final int code;
  final String label;

  static TxPower? fromCode(int code) =>
      code >= 0 && code < TxPower.values.length ? TxPower.values[code] : null;
}

/// Device information returned by GET_DEV_INFO.
class RadioDevInfo {
  RadioDevInfo(this.payload);

  final Uint8List payload;

  factory RadioDevInfo.fromMessage(RadioMessage message) =>
      RadioDevInfo(Uint8List.fromList(message.data));

  int get vendorId => RadioBytes.u8(payload, 0);
  int get productId => RadioBytes.u16(payload, 1);
  int get hardwareVersion => RadioBytes.u8(payload, 3);
  int get softwareVersion => RadioBytes.u16(payload, 4);
  int get channelCount => RadioBytes.u8(payload, 8);
  bool get supportsVfo => (RadioBytes.u8(payload, 7) & 0x02) != 0;

  String get modelName {
    switch (productId) {
      case 0x0001:
        return 'VR-N7500';
      case 0x0002:
        return 'VR-N76';
      case 0x0003:
        return 'SA-888S';
      case 0x0004:
        return 'HG-UV98';
      case 0x0005:
        return 'HAM-AIO';
      case 0x0302:
        return 'Zastone D9000-APP';
      case 0x1002:
        return 'Benshi AP-2';
      default:
        return 'Radio 0x${productId.toRadixString(16).padLeft(4, '0')}';
    }
  }

  String get firmwareLabel {
    final major = (softwareVersion >> 8) & 0xFF;
    final minor = (softwareVersion >> 4) & 0x0F;
    final patch = softwareVersion & 0x0F;
    return '$major.$minor.$patch';
  }
}

/// Radio settings block.  We preserve the complete payload so that writes only
/// patch the fields this app owns.
class RadioSettings {
  RadioSettings(this.payload);

  final Uint8List payload;

  factory RadioSettings.fromMessage(RadioMessage message) =>
      RadioSettings(Uint8List.fromList(message.data));

  bool get _valid => payload.length >= 17;

  int get channelA {
    if (!_valid) return 0;
    return (payload[0] >> 4) | (payload[9] & 0xF0);
  }

  int get channelB {
    if (!_valid) return 0;
    return (payload[0] & 0x0F) | ((payload[9] & 0x0F) << 4);
  }

  /// 0 = single channel, 1 = VFO A selected, 2 = VFO B selected.
  int get doubleChannel => _valid ? (payload[1] & 0x30) >> 4 : 0;

  bool get scan => _valid && (payload[1] & 0x80) != 0;

  /// The radio's APRS beacon channel: 0 = current channel, otherwise
  /// channel id + 1.
  int get autoShareLocCh {
    if (!_valid) return 0;
    return (payload[5] & 0x1F) | ((payload[11] & 0x07) << 5);
  }

  int? get beaconChannelId =>
      autoShareLocCh == 0 ? null : (autoShareLocCh - 1) & 0xFF;

  /// 0-15; the vendor setting behind the "positioning system" menu.
  int get positioningSystem => _valid ? (payload[6] & 0x3C) >> 2 : 0;

  /// Per-VFO forced TX power (vendor settings fields).
  TxPower? get vfoPowerA =>
      payload.length > 10 ? TxPower.fromCode(payload[10] & 0x03) : null;
  TxPower? get vfoPowerB =>
      payload.length > 11 ? TxPower.fromCode((payload[11] >> 6) & 0x03) : null;

  /// Returns a write payload with only the requested fields changed.
  Uint8List toWritePayload({
    int? channelA,
    int? channelB,
    int? doubleChannel,
    int? autoShareLocCh,
    bool? scan,
    TxPower? vfoPowerA,
    TxPower? vfoPowerB,
  }) {
    final out = Uint8List.fromList(payload);
    if (out.length < 17) {
      throw StateError('Radio settings block is too short to write');
    }
    final chanA = channelA ?? this.channelA;
    final chanB = channelB ?? this.channelB;
    if (channelA != null || channelB != null) {
      if (chanA < 0 || chanA > 0xFF || chanB < 0 || chanB > 0xFF) {
        throw RangeError('Channel id out of range');
      }
      out[0] = ((chanA & 0x0F) << 4) | (chanB & 0x0F);
      out[9] = (chanA & 0xF0) | ((chanB >> 4) & 0x0F);
    }
    if (doubleChannel != null) {
      if (doubleChannel < 0 || doubleChannel > 3) {
        throw RangeError.range(doubleChannel, 0, 3, 'doubleChannel');
      }
      out[1] = (out[1] & 0xCF) | ((doubleChannel & 0x03) << 4);
    }
    if (autoShareLocCh != null) {
      if (autoShareLocCh < 0 || autoShareLocCh > 0xFF) {
        throw RangeError.range(autoShareLocCh, 0, 0xFF, 'autoShareLocCh');
      }
      out[5] = (out[5] & 0xE0) | (autoShareLocCh & 0x1F);
      out[11] = (out[11] & 0xF8) | ((autoShareLocCh >> 5) & 0x07);
    }
    if (scan != null) {
      out[1] = scan ? (out[1] | 0x80) : (out[1] & 0x7F);
    }
    if (vfoPowerA != null) {
      out[10] = (out[10] & ~0x03) | (vfoPowerA.code & 0x03);
    }
    if (vfoPowerB != null) {
      out[11] = (out[11] & 0x3F) | ((vfoPowerB.code & 0x03) << 6);
    }
    return out;
  }

  String describe() {
    final beacon = beaconChannelId == null
        ? 'current'
        : 'channel ${beaconChannelId! + 1}';
    return 'A=${channelA + 1} B=${channelB + 1} '
        'dual=$doubleChannel beacon=$beacon';
  }
}

/// Beacon / signaling settings block.
///
/// Newer firmware uses 52 bytes; older firmware used 46.  The block length is
/// preserved on write because the trailing bytes carry radio-side state that
/// this app must not clear.
class RadioBssSettings {
  RadioBssSettings(Uint8List source) : payload = _normalize(source);

  final Uint8List payload;

  factory RadioBssSettings.fromMessage(RadioMessage message) =>
      RadioBssSettings(Uint8List.fromList(message.data));

  static Uint8List _normalize(Uint8List source) {
    // Keep the exact wire length: firmware answers with 46/50/52 bytes,
    // current firmware with 52.  Only pad a wholly empty read so field access
    // is safe in tests and diagnostics.
    final out = Uint8List(source.length >= 4 ? source.length : 46);
    out.setRange(0, source.length, source);
    return out;
  }

  /// Vendor "Data mode" switch.  This is the APRS/digital-mode enable bit and
  /// must stay untouched by auto-share handling.
  bool get dataMode => (payload[1] & 0x10) != 0;

  bool get smartBeacon => (payload[2] & 0x08) != 0;

  /// The signaling screen's "Location" switch (PTT-release send position).
  bool get sendPosition => (payload[1] & 0x80) != 0;
  bool get allowPositionCheck => (payload[1] & 0x02) != 0;
  int get aprsSsid => (payload[2] & 0xF0) >> 4;

  /// Radio-side automatic location-sharing interval in seconds.
  ///
  /// 0 means "Automatically share location" is OFF.  This is the setting the
  /// app changes, independently of [dataMode].
  int get locationShareInterval => payload.length > 3 ? payload[3] * 10 : 0;

  String get beaconMessage => _decodeText(payload, 20, 18);
  String get aprsCallsign => _decodeText(payload, 40, 6);
  String get aprsSymbol => _decodeText(payload, 38, 2);

  Uint8List toWritePayload({
    bool? dataMode,
    int? autoShareIntervalSeconds,
    bool? smartBeacon,
  }) {
    final out = Uint8List.fromList(payload);
    if (dataMode != null) {
      out[1] = dataMode ? (out[1] | 0x10) : (out[1] & ~0x10);
    }
    if (autoShareIntervalSeconds != null) {
      final units = (autoShareIntervalSeconds / 10).round().clamp(0, 255);
      out[3] = units;
    }
    if (smartBeacon != null) {
      out[2] = smartBeacon ? (out[2] | 0x08) : (out[2] & ~0x08);
    }
    return out;
  }

  String describe() {
    final flags = <String>[
      dataMode ? 'data=ON' : 'data=OFF',
      locationShareInterval == 0
          ? 'share=OFF'
          : 'share=${locationShareInterval}s',
      if (smartBeacon) 'smart=true',
    ];
    return '${flags.join(' ')} call=${aprsCallsign.trim()} '
        'location=${sendPosition ? 'ON' : 'OFF'}';
  }
}

String _decodeText(Uint8List data, int offset, int length) {
  if (offset >= data.length) return '';
  final end = (offset + length).clamp(0, data.length);
  final slice = data.sublist(offset, end);
  var stop = slice.indexOf(0);
  if (stop < 0) stop = slice.length;
  if (stop == 0) return '';
  final bytes = slice.sublist(0, stop);
  try {
    final decoded = utf8.decode(bytes);
    if (!decoded.contains('\uFFFD')) return decoded;
  } on FormatException {
    // Fall through to Latin-1 for legacy/GBK channel names.
  }
  return latin1.decode(bytes);
}

/// A 25-byte radio channel record.
class RadioChannel {
  RadioChannel(this.payload);

  final Uint8List payload;

  factory RadioChannel.fromMessage(RadioMessage message) =>
      RadioChannel(Uint8List.fromList(message.data));

  factory RadioChannel.frequency({
    required int channelId,
    required int frequencyHz,
    String name = '',
    bool wide = false,
    TxPower txPower = TxPower.high,
  }) {
    final channel = RadioChannel(Uint8List(25));
    return channel.copyWith(
      channelId: channelId,
      txFrequency: frequencyHz,
      rxFrequency: frequencyHz,
      name: name,
      bandwidthWide: wide,
      txPower: txPower,
    );
  }

  bool get _valid => payload.length >= 25;

  int get channelId => RadioBytes.u8(payload, 0);
  int get txFrequency => RadioBytes.u32(payload, 1) & 0x3FFFFFFF;
  int get rxFrequency => RadioBytes.u32(payload, 5) & 0x3FFFFFFF;
  int get txModulation => RadioBytes.u8(payload, 1) >> 6;
  int get rxModulation => RadioBytes.u8(payload, 5) >> 6;
  int get txSubAudio => RadioBytes.u16(payload, 9);
  int get rxSubAudio => RadioBytes.u16(payload, 11);
  bool get scan => (RadioBytes.u8(payload, 13) & 0x80) != 0;
  bool get txAtMaxPower => (RadioBytes.u8(payload, 13) & 0x40) != 0;
  bool get txAtMedPower => (RadioBytes.u8(payload, 13) & 0x02) != 0;
  TxPower get txPower => txAtMaxPower
      ? TxPower.high
      : txAtMedPower
      ? TxPower.medium
      : TxPower.low;
  bool get wideBand => (RadioBytes.u8(payload, 13) & 0x10) != 0;
  bool get txDisabled => (RadioBytes.u8(payload, 13) & 0x01) != 0;
  bool get mute => (RadioBytes.u8(payload, 14) & 0x10) != 0;
  bool get isConfigured => rxFrequency > 0;
  String get name => _decodeText(payload, 15, 10);

  String get frequencyLabel {
    if (rxFrequency == 0) return '—';
    return '${(rxFrequency / 1000000).toStringAsFixed(4)} MHz';
  }

  String get displayName =>
      name.trim().isEmpty ? frequencyLabel : '${name.trim()} · $frequencyLabel';

  RadioChannel copyWith({
    int? channelId,
    int? txFrequency,
    int? rxFrequency,
    String? name,
    bool? bandwidthWide,
    bool? txAtMaxPower,
    TxPower? txPower,
    bool? mute,
    bool? txDisabled,
  }) {
    final out = Uint8List.fromList(payload);
    if (out.length < 25) {
      throw StateError('Channel record is too short');
    }
    final id = channelId ?? this.channelId;
    out[0] = id & 0xFF;
    if (txFrequency != null || channelId != null) {
      final tx = txFrequency ?? this.txFrequency;
      RadioBytes.setU32(out, 1, tx & 0x3FFFFFFF);
      out[1] = (out[1] & 0x3F) | ((txModulation & 0x03) << 6);
    }
    if (rxFrequency != null) {
      RadioBytes.setU32(out, 5, rxFrequency & 0x3FFFFFFF);
      out[5] = (out[5] & 0x3F) | ((rxModulation & 0x03) << 6);
    }
    if (bandwidthWide != null) {
      out[13] = bandwidthWide ? (out[13] | 0x10) : (out[13] & ~0x10);
    }
    if (txAtMaxPower != null) {
      out[13] = txAtMaxPower ? (out[13] | 0x40) : (out[13] & ~0x40);
    }
    if (txPower != null) {
      out[13] = out[13] & ~0x42;
      switch (txPower) {
        case TxPower.high:
          out[13] |= 0x40;
          break;
        case TxPower.medium:
          out[13] |= 0x02;
          break;
        case TxPower.low:
          break;
      }
    }
    if (mute != null) {
      out[14] = mute ? (out[14] | 0x10) : (out[14] & ~0x10);
    }
    if (txDisabled != null) {
      out[13] = txDisabled ? (out[13] | 0x01) : (out[13] & ~0x01);
    }
    if (name != null) {
      final encoded = _encodeAsciiPadded(name, 10);
      out.setRange(15, 25, encoded);
    }
    return RadioChannel(out);
  }

  Uint8List toWritePayload() {
    if (!_valid) throw StateError('Channel record is too short to write');
    return Uint8List.fromList(payload);
  }
}

Uint8List _encodeAsciiPadded(String value, int length) {
  final out = Uint8List(length);
  var i = 0;
  for (final rune in value.runes) {
    if (i >= length) break;
    out[i++] = rune <= 0x7F ? rune : 0x3F; // '?'
  }
  return out;
}

/// An 18-byte APRS position report for SET_POSITION.
class RadioPosition {
  RadioPosition({
    required this.latitude,
    required this.longitude,
    this.altitudeMetres = 0,
    this.speedKmh = 0,
    this.headingDegrees = 0,
    this.accuracyMetres = 0,
    DateTime? timeUtc,
  }) : timeUtc = (timeUtc ?? DateTime.now()).toUtc();

  final double latitude;
  final double longitude;
  final int altitudeMetres;
  final int speedKmh;
  final int headingDegrees;
  final int accuracyMetres;
  final DateTime timeUtc;

  factory RadioPosition.fromMessage(RadioMessage message) {
    final data = message.data;
    return RadioPosition(
      latitude: RadioBytes.i24(data, 0) / 60.0 / 500.0,
      longitude: RadioBytes.i24(data, 3) / 60.0 / 500.0,
      altitudeMetres: RadioBytes.u16(data, 6),
      speedKmh: RadioBytes.u16(data, 8),
      headingDegrees: RadioBytes.u16(data, 10),
      timeUtc: DateTime.fromMillisecondsSinceEpoch(
        RadioBytes.u32(data, 12) * 1000,
        isUtc: true,
      ),
      accuracyMetres: RadioBytes.u16(data, 16),
    );
  }

  Uint8List toPayload() {
    final out = Uint8List(18);
    final latRaw = (latitude * 60.0 * 500.0).round() & 0xFFFFFF;
    final lonRaw = (longitude * 60.0 * 500.0).round() & 0xFFFFFF;
    RadioBytes.setU24(out, 0, latRaw);
    RadioBytes.setU24(out, 3, lonRaw);
    RadioBytes.setU16(out, 6, altitudeMetres.clamp(0, 0xFFFF));
    RadioBytes.setU16(out, 8, speedKmh.clamp(0, 0xFFFF));
    RadioBytes.setU16(out, 10, headingDegrees.clamp(0, 0xFFFF));
    RadioBytes.setU32(
      out,
      12,
      (timeUtc.millisecondsSinceEpoch ~/ 1000) & 0xFFFFFFFF,
    );
    RadioBytes.setU16(out, 16, accuracyMetres.clamp(0, 0xFFFF));
    return out;
  }

  String get shortLabel =>
      '${latitude.toStringAsFixed(5)}, ${longitude.toStringAsFixed(5)}';
}

/// Live HT status, including the selected VFO and TX state.
class RadioHtStatus {
  RadioHtStatus(this.payload);

  final Uint8List payload;

  factory RadioHtStatus.fromMessage(RadioMessage message) =>
      RadioHtStatus(Uint8List.fromList(message.data));

  bool get isInTx => (RadioBytes.u8(payload, 0) & 0x40) != 0;
  bool get isReceiving => (RadioBytes.u8(payload, 0) & 0x10) != 0;
  bool get isScanning => (RadioBytes.u8(payload, 0) & 0x02) != 0;
  bool get gpsLocked => (RadioBytes.u8(payload, 1) & 0x08) != 0;

  /// 0 = single, 1 = VFO A selected, 2 = VFO B selected.
  int get doubleChannel => (RadioBytes.u8(payload, 0) & 0x0C) >> 2;

  int get currentChannelId =>
      (((RadioBytes.u8(payload, 3) & 0x3C) >> 2) << 4) |
      (RadioBytes.u8(payload, 1) >> 4);

  int get rssi => RadioBytes.u8(payload, 2) >> 4;
}

/// Battery percentage reply (READ_STATUS type 4).
class RadioBattery {
  RadioBattery(this.percent);

  final int percent;

  factory RadioBattery.fromMessage(RadioMessage message) {
    final data = message.data;
    return RadioBattery(data.length > 2 ? data[2] : 0);
  }
}

/// Everything needed to put the radio back the way we found it.
class RadioSnapshot {
  RadioSnapshot({
    required this.settingsPayload,
    required this.bssPayload,
    required this.autoShareLocCh,
    required this.channelA,
    required this.channelB,
    required this.doubleChannel,
    required this.locationShareIntervalSeconds,
    required this.dataMode,
    required this.takenAt,
    this.restoreVfos = false,
    this.vfoSlotA,
    this.vfoSlotB,
    this.radioId,
    this.radioName,
  });

  final Uint8List settingsPayload;
  final Uint8List bssPayload;
  final int autoShareLocCh;
  final int channelA;
  final int channelB;
  final int doubleChannel;

  /// Radio auto-share interval at snapshot time. 0 = OFF.
  final int locationShareIntervalSeconds;

  /// Data-mode (APRS/digital mode) state at snapshot time.
  final bool dataMode;

  /// Whether the captured VFO A/B selection belongs to this app's session.
  /// Native mode leaves the operator's VFOs alone, so recovery must not
  /// restore stale VFO values for those snapshots.
  final bool restoreVfos;
  final DateTime takenAt;
  final Uint8List? vfoSlotA;
  final Uint8List? vfoSlotB;
  final String? radioId;
  final String? radioName;

  Map<String, dynamic> toJson() => {
    'settings': base64Encode(settingsPayload),
    'bss': base64Encode(bssPayload),
    'autoShareLocCh': autoShareLocCh,
    'channelA': channelA,
    'channelB': channelB,
    'doubleChannel': doubleChannel,
    'locationShareIntervalSeconds': locationShareIntervalSeconds,
    'dataMode': dataMode,
    'restoreVfos': restoreVfos,
    'takenAt': takenAt.toIso8601String(),
    'vfoA': vfoSlotA == null ? null : base64Encode(vfoSlotA!),
    'vfoB': vfoSlotB == null ? null : base64Encode(vfoSlotB!),
    'radioId': radioId,
    'radioName': radioName,
  };

  factory RadioSnapshot.fromJson(Map<String, dynamic> json) {
    Uint8List? bytes(dynamic value) =>
        value is String && value.isNotEmpty ? base64Decode(value) : null;
    final bss = bytes(json['bss']) ?? Uint8List(0);
    // v0.1.0 snapshots stored `shouldShareLocation` (which was actually the
    // data-mode bit) and no explicit interval.  Derive the real values from
    // the saved raw block; the interval byte is still there.
    final interval =
        json['locationShareIntervalSeconds'] as int? ??
        (bss.length > 3 ? bss[3] * 10 : 0);
    final dataMode =
        json['dataMode'] as bool? ??
        (bss.length > 1 ? (bss[1] & 0x10) != 0 : true);
    return RadioSnapshot(
      settingsPayload: bytes(json['settings']) ?? Uint8List(0),
      bssPayload: bss,
      autoShareLocCh: json['autoShareLocCh'] as int? ?? 0,
      channelA: json['channelA'] as int? ?? 0,
      channelB: json['channelB'] as int? ?? 0,
      doubleChannel: json['doubleChannel'] as int? ?? 0,
      locationShareIntervalSeconds: interval,
      dataMode: dataMode,
      // Old snapshots did not record the mode; default to not touching VFOs.
      restoreVfos: json['restoreVfos'] as bool? ?? false,
      takenAt:
          DateTime.tryParse(json['takenAt'] as String? ?? '') ?? DateTime.now(),
      vfoSlotA: bytes(json['vfoA']),
      vfoSlotB: bytes(json['vfoB']),
      radioId: json['radioId'] as String?,
      radioName: json['radioName'] as String?,
    );
  }

  String describe() {
    final beacon = autoShareLocCh == 0 ? 'current' : 'channel $autoShareLocCh';
    final share = locationShareIntervalSeconds == 0
        ? 'off'
        : '${locationShareIntervalSeconds}s';
    return 'A=${channelA + 1} B=${channelB + 1} dual=$doubleChannel '
        'beacon=$beacon data=${dataMode ? 'on' : 'off'} share=$share '
        '${restoreVfos ? 'vfos=restore' : 'vfos=keep'}';
  }
}
