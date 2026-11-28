// Keeps the Dart engine and the Bluetooth link alive while the screen is off.
// Android only; iOS uses the bluetooth-central background mode.

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class ForegroundService {
  static const MethodChannel _channel = MethodChannel('n76/service');

  bool _active = false;
  bool _locationActive = false;

  Future<bool> start({
    String text = 'Multi-beacon running',
    bool location = false,
  }) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return true;
    try {
      await _channel.invokeMethod<void>('start', {
        'text': text,
        'location': location,
      });
      // Confirm that the service actually reached foreground state instead of
      // trusting startForegroundService's enqueue-only result.
      for (var attempt = 0; attempt < 25; attempt++) {
        await Future<void>.delayed(const Duration(milliseconds: 200));
        if (await _channel.invokeMethod<bool>('isRunning') == true) {
          _active = true;
          _locationActive = location;
          return true;
        }
      }
      _active = false;
      return false;
    } catch (error) {
      debugPrint('Foreground service start failed: $error');
      _active = false;
      return false;
    }
  }

  Future<void> update(String text) async {
    if (!_active) return;
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _channel.invokeMethod<void>('update', {
        'text': text,
        'location': _locationActive,
      });
    } catch (_) {
      // The service may have been killed by the OS.
    }
  }

  Future<void> stop() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _channel.invokeMethod<void>('stop');
    } catch (_) {
      // Ignore.
    }
    _active = false;
    _locationActive = false;
  }
}
