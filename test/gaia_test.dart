import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:n76_multi_aprs/radio/gaia.dart';

void main() {
  group('GAIA classic framing', () {
    test('encodes FF 01 00 LEN + command', () {
      final frame = GaiaCodec.encodeClassic(2, 4, const []);
      expect(
        frame,
        Uint8List.fromList([0xFF, 0x01, 0x00, 0x00, 0x00, 0x02, 0x00, 0x04]),
      );
    });

    test('encodes payload length, not command length', () {
      final frame = GaiaCodec.encodeClassic(2, 0x20, const [1, 2, 3]);
      expect(frame[3], 3);
      expect(frame.sublist(4), [0x00, 0x02, 0x00, 0x20, 1, 2, 3]);
    });

    test('decodes a frame split across chunks', () {
      final decoder = GaiaStreamDecoder();
      final frame = GaiaCodec.encodeClassic(2, 0x14, const [9, 8]);
      expect(decoder.add(frame.sublist(0, 5)), isEmpty);
      final messages = decoder.add(frame.sublist(5));
      expect(messages, hasLength(1));
      expect(messages.single.group, 2);
      expect(messages.single.opcode, RadioOpcode.getHtStatus);
      expect(messages.single.isResponse, isFalse);
      expect(messages.single.payload, [9, 8]);
    });

    test('decodes a reply and extracts status/data', () {
      final frame = GaiaCodec.encodeClassic(2, 0x8014, const [0, 1, 2]);
      final message = GaiaStreamDecoder().add(frame).single;
      expect(message.isResponse, isTrue);
      expect(message.opcode, RadioOpcode.getHtStatus);
      expect(message.status, 0);
      expect(message.data, [1, 2]);
      expect(message.ok, isTrue);
    });

    test('resynchronises after garbage', () {
      final decoder = GaiaStreamDecoder();
      final frame = GaiaCodec.encodeClassic(2, 0x04, const [0]);
      final messages = decoder.add([0x00, 0xAA, ...frame]);
      expect(messages, hasLength(1));
      expect(messages.single.opcode, RadioOpcode.getDevInfo);
    });
  });

  group('BLE GATT framing', () {
    test('no-payload command gets a trailing zero', () {
      final frame = GaiaCodec.encodeGatt(2, 0x14, const []);
      expect(frame, [0x00, 0x02, 0x00, 0x14, 0x00]);
    });

    test('parses raw reply and notification', () {
      final reply = GaiaCodec.parseRaw(
        Uint8List.fromList([0, 2, 0x80, 0x14, 0]),
      );
      expect(reply, isNotNull);
      expect(reply!.isResponse, isTrue);
      expect(reply.opcode, RadioOpcode.getHtStatus);

      final event = GaiaCodec.parseRaw(Uint8List.fromList([0, 2, 0, 9, 13, 0]));
      expect(event!.notification, RadioNotificationType.positionChange);
    });

    test('rejects unknown groups', () {
      expect(GaiaCodec.parseRaw([0x12, 0x34, 0x56, 0x78]), isNull);
    });
  });

  test('big-endian helpers handle signed 24-bit values', () {
    final data = Uint8List.fromList([0xFF, 0xFF, 0xFF]);
    expect(RadioBytes.u24(data, 0), 0xFFFFFF);
    expect(RadioBytes.i24(data, 0), -1);
    final positive = Uint8List.fromList([0x80, 0x00, 0x00]);
    expect(RadioBytes.i24(positive, 0), -0x800000);
  });
}
