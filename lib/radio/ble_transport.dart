// BLE GATT transport used on Android (fallback) and iOS (primary).
//
// The radio exposes a vendor service with a write characteristic for commands
// and an indicate/notify characteristic for replies:
//
//   00001100-d102-11e1-9b23-00025b00a5a5  service
//   00001101-d102-11e1-9b23-00025b00a5a5  command write
//   00001103-d102-11e1-9b23-00025b00a5a5  alternate write
//   00001102-d102-11e1-9b23-00025b00a5a5  reply indicate

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import 'transport.dart';

class BleRadioTransport implements RadioTransport {
  static const String serviceUuid = '00001100-d102-11e1-9b23-00025b00a5a5';
  static const String writeUuid = '00001101-d102-11e1-9b23-00025b00a5a5';
  static const String altWriteUuid = '00001103-d102-11e1-9b23-00025b00a5a5';
  static const String indicateUuid = '00001102-d102-11e1-9b23-00025b00a5a5';

  static const String nordicServiceUuid =
      '6e400001-b5a3-f393-e0a9-e50e24dcca9e';
  static const String nordicWriteUuid = '6e400002-b5a3-f393-e0a9-e50e24dcca9e';
  static const String nordicNotifyUuid = '6e400003-b5a3-f393-e0a9-e50e24dcca9e';

  final _stateController = StreamController<TransportState>.broadcast();
  final _dataController = StreamController<Uint8List>.broadcast();

  TransportState _state = TransportState.disconnected;
  RadioDevice? _device;
  BluetoothDevice? _bleDevice;
  BluetoothCharacteristic? _tx;
  BluetoothCharacteristic? _altTx;
  StreamSubscription<List<int>>? _notifySubscription;
  StreamSubscription<BluetoothConnectionState>? _connectionSubscription;
  bool _intentionalDisconnect = false;

  @override
  RadioLink get link => RadioLink.ble;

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
    if (!await FlutterBluePlus.isSupported) {
      throw RadioTransportException('BLE is not supported on this device');
    }
    if (FlutterBluePlus.adapterStateNow != BluetoothAdapterState.on) {
      // Give the adapter a moment to report itself on (cold start).
      try {
        await FlutterBluePlus.adapterState
            .where((s) => s == BluetoothAdapterState.on)
            .first
            .timeout(const Duration(seconds: 4));
      } catch (_) {
        throw RadioTransportException('Bluetooth is turned off');
      }
    }

    final found = <String, RadioDevice>{};
    final subscription = FlutterBluePlus.onScanResults.listen((results) {
      for (final result in results) {
        final name = result.device.platformName.isNotEmpty
            ? result.device.platformName
            : result.advertisementData.advName;
        if (name.isEmpty) continue;
        final uuids = result.advertisementData.serviceUuids
            .map((guid) => guid.str.toLowerCase())
            .toList();
        final likely =
            looksLikeN76(name) ||
            uuids.contains(serviceUuid) ||
            uuids.contains(nordicServiceUuid);
        final id = result.device.remoteId.str;
        found[id] = RadioDevice(
          id: id,
          name: name,
          link: RadioLink.ble,
          rssi: result.rssi,
          likelyN76: likely,
        );
      }
    });

    try {
      await FlutterBluePlus.startScan(
        timeout: timeout,
        androidUsesFineLocation: false,
      );
      await Future<void>.delayed(timeout + const Duration(milliseconds: 400));
    } finally {
      await FlutterBluePlus.stopScan();
      await subscription.cancel();
    }

    final devices = found.values.toList()
      ..sort((a, b) {
        if (a.likelyN76 != b.likelyN76) return a.likelyN76 ? -1 : 1;
        return b.rssi.compareTo(a.rssi);
      });
    return devices;
  }

  @override
  Future<void> stopScan() async {
    await FlutterBluePlus.stopScan();
  }

  @override
  Future<void> connect(RadioDevice device) async {
    if (_state == TransportState.connected) {
      await disconnect();
    } else {
      // A previous attempt or link may have left a GATT subscription and a
      // characteristic pointing at another device.  Clear them before the new
      // connection so a stale listener cannot mark the new link disconnected.
      await _notifySubscription?.cancel();
      _notifySubscription = null;
      await _connectionSubscription?.cancel();
      _connectionSubscription = null;
      try {
        await _bleDevice?.disconnect();
      } catch (_) {
        // Ignore stale device teardown.
      }
    }
    _bleDevice = null;
    _tx = null;
    _altTx = null;
    _device = device;
    _setState(TransportState.connecting);
    _intentionalDisconnect = false;

    try {
      final ble = BluetoothDevice.fromId(device.id);
      _bleDevice = ble;
      _connectionSubscription = ble.connectionState.listen((value) {
        if (value == BluetoothConnectionState.disconnected &&
            !_intentionalDisconnect) {
          _setState(TransportState.disconnected);
        }
      });

      await ble.connect(
        license: License.nonprofit,
        timeout: const Duration(seconds: 20),
      );
      final services = await ble.discoverServices(timeout: 15);

      BluetoothCharacteristic? tx;
      BluetoothCharacteristic? altTx;
      BluetoothCharacteristic? rx;
      for (final service in services) {
        final su = service.uuid.toString().toLowerCase();
        final isVendor = su == serviceUuid;
        final isNordic = su == nordicServiceUuid;
        if (!isVendor && !isNordic) continue;
        for (final characteristic in service.characteristics) {
          final cu = characteristic.uuid.toString().toLowerCase();
          if (isVendor) {
            if (cu == writeUuid) tx = characteristic;
            if (cu == altWriteUuid) altTx = characteristic;
            if (cu == indicateUuid) rx = characteristic;
          } else {
            if (cu == nordicWriteUuid) tx ??= characteristic;
            if (cu == nordicNotifyUuid) rx ??= characteristic;
          }
        }
        if (isVendor && tx != null && rx != null) break;
      }

      // Fall back to any usable characteristic if the firmware exposes a
      // slightly different layout.
      if (tx == null || rx == null) {
        for (final service in services) {
          for (final characteristic in service.characteristics) {
            if (tx == null &&
                (characteristic.properties.write ||
                    characteristic.properties.writeWithoutResponse)) {
              tx = characteristic;
            }
            if (rx == null &&
                (characteristic.properties.notify ||
                    characteristic.properties.indicate)) {
              rx = characteristic;
            }
            if (tx != null && rx != null) break;
          }
          if (tx != null && rx != null) break;
        }
      }

      if (tx == null) {
        throw RadioTransportException(
          'Radio has no writable BLE characteristic',
        );
      }
      _tx = tx;
      _altTx = altTx;

      if (rx != null) {
        _notifySubscription = rx.onValueReceived.listen((value) {
          if (value.isNotEmpty && !_dataController.isClosed) {
            _dataController.add(Uint8List.fromList(value));
          }
        });
        await rx.setNotifyValue(true, timeout: 10);
      }

      _setState(TransportState.connected);
    } catch (error) {
      _setState(TransportState.disconnected);
      await _notifySubscription?.cancel();
      _notifySubscription = null;
      await _connectionSubscription?.cancel();
      _connectionSubscription = null;
      try {
        await _bleDevice?.disconnect();
      } catch (_) {
        // Best effort cleanup.
      }
      _bleDevice = null;
      _tx = null;
      _altTx = null;
      if (error is RadioTransportException) rethrow;
      throw RadioTransportException('BLE connection failed: $error');
    }
  }

  @override
  Future<void> disconnect() async {
    _intentionalDisconnect = true;
    _setState(TransportState.disconnecting);
    await _notifySubscription?.cancel();
    _notifySubscription = null;
    await _connectionSubscription?.cancel();
    _connectionSubscription = null;
    try {
      await _bleDevice?.disconnect();
    } catch (_) {
      // Ignore: the radio may already be gone.
    }
    _bleDevice = null;
    _tx = null;
    _altTx = null;
    _device = null;
    _setState(TransportState.disconnected);
  }

  @override
  Future<void> send(Uint8List frame) async {
    final tx = _tx;
    if (tx == null) {
      throw RadioTransportException('BLE radio is not connected');
    }
    Object? lastError;
    for (final characteristic in [tx, ?_altTx]) {
      try {
        await characteristic.write(
          frame,
          withoutResponse: characteristic.properties.writeWithoutResponse,
          timeout: 8,
        );
        return;
      } catch (error) {
        lastError = error;
        // Retry with a response if the no-response write was rejected.
        try {
          await characteristic.write(frame, withoutResponse: false, timeout: 8);
          return;
        } catch (error2) {
          lastError = error2;
        }
      }
    }
    throw RadioTransportException('BLE write failed: $lastError');
  }

  void _setState(TransportState next) {
    if (_state == next) return;
    _state = next;
    if (!_stateController.isClosed) _stateController.add(next);
  }

  @override
  Future<void> dispose() async {
    await disconnect();
    await _stateController.close();
    await _dataController.close();
  }
}
