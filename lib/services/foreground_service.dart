// Keeps the Dart engine and the Bluetooth link alive while the screen is off.
// Android only; iOS uses the bluetooth-central background mode.

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class ForegroundService {
  static const MethodChannel _channel = MethodChannel('n76/service');

  bool _active = false;

  Future<void> start({String text = 'Multi-beacon running'}) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _channel.invokeMethod<void>('start', {'text': text});
      _active = true;
    } on PlatformException catch (error) {
      debugPrint('Foreground service start failed: $error');
    }
  }

  Future<void> update(String text) async {
    if (!_active) return;
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _channel.invokeMethod<void>('update', {'text': text});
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
  }
}
