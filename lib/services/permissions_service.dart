// Runtime permission requests, with Android/iOS-specific sets.

import 'package:flutter/foundation.dart';
import 'package:permission_handler/permission_handler.dart';

class PermissionResult {
  PermissionResult(this.granted, this.message);

  final bool granted;
  final String message;
}

class PermissionsService {
  Future<PermissionResult> ensureRunPermissions() async {
    if (kIsWeb) {
      return PermissionResult(
        false,
        'This app needs a native Android or iOS build for Bluetooth access.',
      );
    }

    final permissions = <Permission>[];
    if (defaultTargetPlatform == TargetPlatform.android) {
      permissions.addAll([
        Permission.bluetoothScan,
        Permission.bluetoothConnect,
        Permission.locationWhenInUse,
        Permission.notification,
      ]);
    } else if (defaultTargetPlatform == TargetPlatform.iOS) {
      permissions.addAll([
        Permission.bluetooth,
        Permission.locationWhenInUse,
        Permission.notification,
      ]);
    }

    final results = await permissions.request();
    final denied = <String>[];
    for (final entry in results.entries) {
      if (!entry.value.isGranted) {
        denied.add(entry.key.toString().split('.').last);
      }
    }
    if (denied.isEmpty) return PermissionResult(true, 'Permissions granted');
    return PermissionResult(false, 'Missing permissions: ${denied.join(', ')}');
  }

  Future<PermissionResult> ensureLocationPermission() async {
    final status = await Permission.locationWhenInUse.request();
    if (status.isGranted) return PermissionResult(true, 'Location granted');
    return PermissionResult(
      false,
      'Location permission is required to feed the radio GPS',
    );
  }
}
