// Bluetooth Classic (RFCOMM/SPP) transport.  Android only; iOS uses BLE.
//
// The native side is implemented in android/app/src/main/kotlin/.../
// BluetoothClassicPlugin.kt.  Commands are GAIA-framed on this link.

import 'dart:async';

import 'package:flutter/services.dart';

import 'transport.dart';

class ClassicRadioTransport implements RadioTransport {
  ClassicRadioTransport() {
    _eventSubscription = _events.receiveBroadcastStream().listen(
      _onEvent,
      onError: (Object error) {
        _fail(error.toString());
      },
    );
  }

  static const MethodChannel _methods = MethodChannel('n76/classic');
  static const EventChannel _events = EventChannel('n76/classic/events');

  final _stateController = StreamController<TransportState>.broadcast();
  final _dataController = StreamController<Uint8List>.broadcast();
  final Map<String, RadioDevice> _scanResults = {};

  StreamSubscription<dynamic>? _eventSubscription;
  TransportState _state = TransportState.disconnected;
  RadioDevice? _device;
  Completer<void>? _connectCompleter;

  @override
  RadioLink get link => RadioLink.classic;

  @override
  TransportState get state => _state;

  @override
  RadioDevice? get device => _device;

  @override
  Stream<TransportState> get stateStream => _stateController.stream;

  @override
  Stream<Uint8List> get dataStream => _dataController.stream;

  @override
  Future<List<RadioDevice>> scan({
    Duration timeout = const Duration(seconds: 8),
  }) async {
    _scanResults.clear();

    // Bonded devices are the most reliable place to find the radio; the N76
    // must be paired in Android settings before RFCOMM connects.
    try {
      final bonded = await _methods.invokeMethod<List<dynamic>>(
        'bondedDevices',
      );
      for (final entry in bonded ?? const []) {
        if (entry is Map) _addScanDevice(Map<String, dynamic>.from(entry));
      }
    } on PlatformException catch (error) {
      throw RadioTransportException(error.message ?? error.code);
    }

    try {
      await _methods.invokeMethod<void>('startDiscovery');
    } on PlatformException catch (error) {
      throw RadioTransportException(error.message ?? error.code);
    }

    await Future<void>.delayed(timeout);
    try {
      await _methods.invokeMethod<void>('stopDiscovery');
    } catch (_) {
      // Discovery may already have finished.
    }

    final devices = _scanResults.values.toList()
      ..sort((a, b) {
        if (a.paired != b.paired) return a.paired ? -1 : 1;
        if (a.likelyN76 != b.likelyN76) return a.likelyN76 ? -1 : 1;
        return b.rssi.compareTo(a.rssi);
      });
    return devices;
  }

  void _addScanDevice(Map<String, dynamic> map) {
    final id = map['id'] as String? ?? '';
    final name = map['name'] as String? ?? '';
    if (id.isEmpty) return;
    final paired = map['paired'] as bool? ?? false;
    final rssi = (map['rssi'] as num?)?.toInt() ?? 0;
    _scanResults[id] = RadioDevice(
      id: id,
      name: name.isEmpty ? id : name,
      link: RadioLink.classic,
      rssi: rssi,
      paired: paired,
      likelyN76: looksLikeN76(name),
    );
  }

  @override
  Future<void> stopScan() async {
    try {
      await _methods.invokeMethod<void>('stopDiscovery');
    } catch (_) {
      // Ignore.
    }
  }

  @override
  Future<void> connect(RadioDevice device) async {
    if (_state == TransportState.connected) {
      await disconnect();
    }
    _device = device;
    _setState(TransportState.connecting);
    _connectCompleter = Completer<void>();
    try {
      final ok = await _methods
          .invokeMethod<bool>('connect', {'address': device.id})
          .timeout(
            const Duration(seconds: 30),
            onTimeout: () => throw RadioTransportException(
              'Timed out opening the radio serial link',
            ),
          );
      if (ok != true) {
        throw RadioTransportException('Radio refused the Bluetooth connection');
      }
      // The native plugin emits "connected" once the socket and reader are up.
      await _connectCompleter!.future.timeout(
        const Duration(seconds: 8),
        onTimeout: () {
          throw RadioTransportException(
            'Timed out opening the radio serial link',
          );
        },
      );
      _setState(TransportState.connected);
    } catch (error) {
      _connectCompleter = null;
      _setState(TransportState.disconnected);
      _device = null;
      if (error is RadioTransportException) rethrow;
      if (error is PlatformException) {
        throw RadioTransportException(error.message ?? error.code);
      }
      throw RadioTransportException('Bluetooth connection failed: $error');
    } finally {
      _connectCompleter = null;
    }
  }

  @override
  Future<void> disconnect() async {
    _setState(TransportState.disconnecting);
    try {
      await _methods
          .invokeMethod<void>('disconnect')
          .timeout(const Duration(seconds: 3));
    } catch (_) {
      // Ignore.
    }
    _device = null;
    _setState(TransportState.disconnected);
  }

  @override
  Future<void> send(Uint8List frame) async {
    if (_state != TransportState.connected) {
      throw RadioTransportException('Bluetooth radio is not connected');
    }
    try {
      await _methods
          .invokeMethod<void>('write', {'bytes': frame})
          .timeout(const Duration(seconds: 6));
    } on TimeoutException {
      throw RadioTransportException('RFCOMM write timed out');
    } on PlatformException catch (error) {
      throw RadioTransportException(error.message ?? error.code);
    }
  }

  /// Opens a system pairing request for a discovered device.
  Future<void> pair(RadioDevice device) async {
    await _methods.invokeMethod<void>('pair', {'address': device.id});
  }

  void _onEvent(dynamic event) {
    if (event is! Map) return;
    final map = Map<String, dynamic>.from(event);
    switch (map['type']) {
      case 'state':
        final name = map['state'] as String? ?? 'disconnected';
        switch (name) {
          case 'connected':
            _setState(TransportState.connected);
            final completer = _connectCompleter;
            if (completer != null && !completer.isCompleted) {
              completer.complete();
            }
          case 'connecting':
            _setState(TransportState.connecting);
          case 'disconnecting':
            _setState(TransportState.disconnecting);
          case 'disconnected':
            _setState(TransportState.disconnected);
          case 'error':
            _fail(map['message'] as String? ?? 'Bluetooth error');
        }
      case 'data':
        final bytes = map['bytes'];
        if (bytes is Uint8List) {
          if (!_dataController.isClosed) _dataController.add(bytes);
        } else if (bytes is List) {
          if (!_dataController.isClosed) {
            _dataController.add(Uint8List.fromList(bytes.cast<int>()));
          }
        }

      case 'device':
        final device = map['device'];
        if (device is Map) {
          _addScanDevice(Map<String, dynamic>.from(device));
        }
      case 'error':
        _fail(map['message'] as String? ?? 'Bluetooth error');
    }
  }

  void _fail(String message) {
    final completer = _connectCompleter;
    if (completer != null && !completer.isCompleted) {
      completer.completeError(RadioTransportException(message));
    }
    _setState(TransportState.disconnected);
  }

  void _setState(TransportState next) {
    _state = next;
    if (!_stateController.isClosed) _stateController.add(next);
  }

  @override
  Future<void> dispose() async {
    await disconnect();
    await _eventSubscription?.cancel();
    await _stateController.close();
    await _dataController.close();
  }
}
