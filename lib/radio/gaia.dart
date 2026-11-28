// GAIA-style command framing used by the VR-N76 / Benshi radio family.
//
// The protocol is documented in the HTCommander project
// (https://github.com/Ylianst/HTCommander, Apache-2.0).  Two transports are
// used:
//
//   * Bluetooth Classic / RFCOMM: FF 01 CS LEN <cmd...>
//   * BLE GATT:                  <cmd...>  (one command per notification)
//
// A command is four big-endian bytes followed by an optional payload:
//
//   group_hi group_lo cmd_hi cmd_lo payload...
//
// Replies set bit 15 of the command word (cmd_hi & 0x80).

import 'dart:typed_data';

const int kRadioGroupBasic = 0x0002;
const int kRadioGroupExtended = 0x000A;

/// Radio commands implemented by the VR-N76 / Benshi control protocol.
enum RadioOpcode {
  getDevInfo(0x0004, 'GET_DEV_INFO'),
  readStatus(0x0005, 'READ_STATUS'),
  registerNotification(0x0006, 'REGISTER_NOTIFICATION'),
  cancelNotification(0x0007, 'CANCEL_NOTIFICATION'),
  getNotification(0x0008, 'GET_NOTIFICATION'),
  eventNotification(0x0009, 'EVENT_NOTIFICATION'),
  readSettings(0x000A, 'READ_SETTINGS'),
  writeSettings(0x000B, 'WRITE_SETTINGS'),
  storeSettings(0x000C, 'STORE_SETTINGS'),
  readChannel(0x000D, 'READ_RF_CH'),
  writeChannel(0x000E, 'WRITE_RF_CH'),
  getHtStatus(0x0014, 'GET_HT_STATUS'),
  setPosition(0x0020, 'SET_POSITION'),
  readBssSettings(0x0021, 'READ_BSS_SETTINGS'),
  writeBssSettings(0x0022, 'WRITE_BSS_SETTINGS'),
  readFreqRange(0x0027, 'READ_FREQ_RANGE'),
  doProgFunc(0x0042, 'DO_PROG_FUNC'),
  setTime(0x0046, 'SET_TIME'),
  setAprsPath(0x0047, 'SET_APRS_PATH'),
  getAprsPath(0x0048, 'GET_APRS_PATH'),
  getPosition(0x004C, 'GET_POSITION');

  const RadioOpcode(this.code, this.label);

  final int code;
  final String label;

  static RadioOpcode? fromCode(int code) {
    for (final op in values) {
      if (op.code == code) return op;
    }
    return null;
  }
}

/// Notification types carried by [RadioOpcode.eventNotification].
enum RadioNotificationType {
  htStatusChanged(1, 'htStatusChanged'),
  dataRxd(2, 'dataRxd'),
  newInquiryData(3, 'newInquiryData'),
  restoreFactorySettings(4, 'restoreFactorySettings'),
  htChChanged(5, 'htChChanged'),
  htSettingsChanged(6, 'htSettingsChanged'),
  ringingStopped(7, 'ringingStopped'),
  radioStatusChanged(8, 'radioStatusChanged'),
  userAction(9, 'userAction'),
  systemEvent(10, 'systemEvent'),
  bssSettingsChanged(11, 'bssSettingsChanged'),
  dataTxd(12, 'dataTxd'),
  positionChange(13, 'positionChange'),
  freqModeStatusChanged(14, 'freqModeStatusChanged');

  const RadioNotificationType(this.code, this.label);

  final int code;
  final String label;

  static RadioNotificationType? fromCode(int code) {
    for (final value in values) {
      if (value.code == code) return value;
    }
    return null;
  }
}

/// A complete, un-framed radio command.
class RadioMessage {
  RadioMessage({
    required this.group,
    required this.opcode,
    required this.isResponse,
    required this.raw,
    required this.notification,
  });

  final int group;
  final RadioOpcode? opcode;
  final bool isResponse;

  /// Command bytes including the four-byte header, without GAIA framing.
  final Uint8List raw;

  /// Set for unsolicited EVENT_NOTIFICATION messages.
  final RadioNotificationType? notification;

  factory RadioMessage.parse(Uint8List raw) {
    if (raw.length < 4) {
      throw const FormatException('Radio command is shorter than 4 bytes');
    }
    final group = (raw[0] << 8) | raw[1];
    final commandWord = (raw[2] << 8) | raw[3];
    final isResponse = (commandWord & 0x8000) != 0;
    final code = commandWord & 0x7FFF;
    final opcode = RadioOpcode.fromCode(code);
    RadioNotificationType? notification;
    if (opcode == RadioOpcode.eventNotification && raw.length > 4) {
      notification = RadioNotificationType.fromCode(raw[4]);
    }
    return RadioMessage(
      group: group,
      opcode: opcode,
      isResponse: isResponse,
      raw: raw,
      notification: notification,
    );
  }

  int get code => opcode?.code ?? ((raw[2] & 0x7F) << 8) | raw[3];

  /// Payload bytes after the four-byte command header.
  Uint8List get payload =>
      raw.length <= 4 ? Uint8List(0) : Uint8List.sublistView(raw, 4);

  /// Status byte of a reply. -1 when the radio sent no status byte.
  int get status => raw.length > 4 ? raw[4] : -1;

  bool get ok => status == 0;

  /// Data bytes after the reply status byte.
  Uint8List get data =>
      raw.length <= 5 ? Uint8List(0) : Uint8List.sublistView(raw, 5);

  @override
  String toString() {
    final name =
        opcode?.label ?? 'CMD_0x${code.toRadixString(16).padLeft(4, '0')}';
    final kind = isResponse ? 'reply' : 'command';
    return '$name $kind (${raw.length} bytes)';
  }
}

/// Builds and decodes radio frames.
class GaiaCodec {
  GaiaCodec._();

  /// Wraps a command in GAIA serial framing for Bluetooth Classic / RFCOMM.
  static Uint8List encodeClassic(int group, int opcode, List<int> payload) {
    if (payload.length > 255) {
      throw ArgumentError('Radio command payload is too long');
    }
    final frame = Uint8List(8 + payload.length);
    frame[0] = 0xFF;
    frame[1] = 0x01;
    frame[2] = 0x00; // no checksum
    frame[3] = payload.length;
    frame[4] = (group >> 8) & 0xFF;
    frame[5] = group & 0xFF;
    frame[6] = (opcode >> 8) & 0xFF;
    frame[7] = opcode & 0xFF;
    frame.setRange(8, frame.length, payload);
    return frame;
  }

  /// Builds a raw GATT command for BLE.  Firmware expects a trailing zero when
  /// there is no payload.
  static Uint8List encodeGatt(int group, int opcode, List<int> payload) {
    final withPadding = payload.isEmpty ? const <int>[0] : payload;
    final frame = Uint8List(4 + withPadding.length);
    frame[0] = (group >> 8) & 0xFF;
    frame[1] = group & 0xFF;
    frame[2] = (opcode >> 8) & 0xFF;
    frame[3] = opcode & 0xFF;
    frame.setRange(4, frame.length, withPadding);
    return frame;
  }

  /// Parses a raw (unframed) command, as delivered by BLE notifications.
  static RadioMessage? parseRaw(List<int> bytes) {
    if (bytes.length < 4) return null;
    final group = (bytes[0] << 8) | bytes[1];
    if (group != kRadioGroupBasic && group != kRadioGroupExtended) {
      return null;
    }
    return RadioMessage.parse(Uint8List.fromList(bytes));
  }
}

/// Incremental decoder for the GAIA serial framing used on RFCOMM.
class GaiaStreamDecoder {
  final List<int> _buffer = <int>[];

  List<RadioMessage> add(List<int> chunk) {
    if (chunk.isNotEmpty) _buffer.addAll(chunk);
    final messages = <RadioMessage>[];
    var offset = 0;
    while (_buffer.length - offset >= 8) {
      if (_buffer[offset] != 0xFF || _buffer[offset + 1] != 0x01) {
        offset++;
        continue;
      }
      final hasChecksum = _buffer[offset + 2] & 0x01;
      final payloadLength = _buffer[offset + 3];
      final total = payloadLength + 8 + hasChecksum;
      if (total > 1024) {
        offset++;
        continue;
      }
      if (_buffer.length - offset < total) break;
      final raw = Uint8List.fromList(
        _buffer.sublist(offset + 4, offset + 4 + 4 + payloadLength),
      );
      messages.add(RadioMessage.parse(raw));
      offset += total;
    }
    if (offset > 0) _buffer.removeRange(0, offset);
    // Never let a noisy link grow the buffer without bound.
    if (_buffer.length > 4096) _buffer.clear();
    return messages;
  }

  void clear() => _buffer.clear();
}

/// Big-endian field helpers.  Out-of-range reads return zero so malformed
/// replies degrade into diagnostics instead of crashes.
class RadioBytes {
  RadioBytes._();

  static int u8(List<int> data, int offset) =>
      offset >= 0 && offset < data.length ? data[offset] & 0xFF : 0;

  static int u16(List<int> data, int offset) =>
      (u8(data, offset) << 8) | u8(data, offset + 1);

  static int u24(List<int> data, int offset) =>
      (u8(data, offset) << 16) |
      (u8(data, offset + 1) << 8) |
      u8(data, offset + 2);

  static int i24(List<int> data, int offset) {
    var value = u24(data, offset);
    if ((value & 0x00800000) != 0) value -= 0x01000000;
    return value;
  }

  static int u32(List<int> data, int offset) =>
      (u8(data, offset) << 24) |
      (u8(data, offset + 1) << 16) |
      (u8(data, offset + 2) << 8) |
      u8(data, offset + 3);

  static int i32(List<int> data, int offset) {
    var value = u32(data, offset);
    if ((value & 0x80000000) != 0) value -= 0x100000000;
    return value;
  }

  static void setU16(Uint8List data, int offset, int value) {
    data[offset] = (value >> 8) & 0xFF;
    data[offset + 1] = value & 0xFF;
  }

  static void setU24(Uint8List data, int offset, int value) {
    data[offset] = (value >> 16) & 0xFF;
    data[offset + 1] = (value >> 8) & 0xFF;
    data[offset + 2] = value & 0xFF;
  }

  static void setU32(Uint8List data, int offset, int value) {
    data[offset] = (value >> 24) & 0xFF;
    data[offset + 1] = (value >> 16) & 0xFF;
    data[offset + 2] = (value >> 8) & 0xFF;
    data[offset + 3] = value & 0xFF;
  }

  static void setIntLE(Uint8List data, int offset, int value) {
    data[offset] = value & 0xFF;
    data[offset + 1] = (value >> 8) & 0xFF;
    data[offset + 2] = (value >> 16) & 0xFF;
    data[offset + 3] = (value >> 24) & 0xFF;
  }

  static int intLE(List<int> data, int offset) {
    if (offset + 3 >= data.length) return 0;
    return (data[offset] & 0xFF) |
        ((data[offset + 1] & 0xFF) << 8) |
        ((data[offset + 2] & 0xFF) << 16) |
        ((data[offset + 3] & 0xFF) << 24);
  }

  static String hex(List<int> bytes, {int max = 64}) {
    final take = bytes.length < max ? bytes.length : max;
    final out = StringBuffer();
    for (var i = 0; i < take; i++) {
      if (i > 0) out.write(' ');
      out.write(bytes[i].toRadixString(16).padLeft(2, '0').toUpperCase());
    }
    if (bytes.length > max) out.write(' ...');
    return out.toString();
  }
}
