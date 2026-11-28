// Transport abstraction for the VR-N76 radio control link.

import 'dart:async';
import 'dart:typed_data';

enum RadioLink { classic, ble }

enum TransportState { disconnected, connecting, connected, disconnecting }

class RadioDevice {
  RadioDevice({
    required this.id,
    required this.name,
    required this.link,
    this.rssi = 0,
    this.paired = false,
    this.likelyN76 = false,
  });

  final String id;
  final String name;
  final RadioLink link;
  final int rssi;
  final bool paired;
  final bool likelyN76;

  String get key => '${link.name}:$id';

  RadioDevice copyWith({int? rssi, bool? paired, bool? likelyN76}) =>
      RadioDevice(
        id: id,
        name: name,
        link: link,
        rssi: rssi ?? this.rssi,
        paired: paired ?? this.paired,
        likelyN76: likelyN76 ?? this.likelyN76,
      );

  @override
  String toString() => 'RadioDevice($name, $id, ${link.name})';
}

class RadioTransportException implements Exception {
  RadioTransportException(this.message);

  final String message;

  @override
  String toString() => message;
}

abstract class RadioTransport {
  RadioLink get link;

  TransportState get state;

  RadioDevice? get device;

  Stream<TransportState> get stateStream;

  Stream<Uint8List> get dataStream;

  /// Scans for nearby radios. Bonded devices are included first on Android.
  Future<List<RadioDevice>> scan({
    Duration timeout = const Duration(seconds: 8),
  });

  Future<void> stopScan();

  Future<void> connect(RadioDevice device);

  Future<void> disconnect();

  Future<void> send(Uint8List frame);

  /// Releases platform streams/sockets.  Safe to call after disconnect().
  Future<void> dispose();
}

bool looksLikeN76(String name) {
  final upper = name.toUpperCase();
  return const [
    'VR-N76',
    'VR-N75',
    'VR-N7500',
    'VR-N7600',
    'N76',
    'UV-PRO',
    'UV-50PRO',
    'GA-5WB',
    'DB50-B',
  ].any(upper.contains);
}
