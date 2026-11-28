// Runtime permission requests, with Android/iOS-specific sets.

import 'package:flutter/foundation.dart';
import 'package:permission_handler/permission_handler.dart';

class PermissionResult {
  PermissionResult(this.granted, this.message);

  final bool granted;
  final String message;
}

class PermissionsService {
  Future<PermissionResult> ensureRunPermissions({
    bool requireLocation = true,
  }) async {
    if (kIsWeb) {
      return PermissionResult(
        false,
        'This app needs a native Android or iOS build for Bluetooth access.',
      );
    }

    final required = <Permission>[];
    if (defaultTargetPlatform == TargetPlatform.android) {
      required.addAll([Permission.bluetoothScan, Permission.bluetoothConnect]);
      if (requireLocation) required.add(Permission.locationWhenInUse);
    } else if (defaultTargetPlatform == TargetPlatform.iOS) {
      required.add(Permission.bluetooth);
      if (requireLocation) required.add(Permission.locationWhenInUse);
    }

    // Notifications are useful for the foreground service but never block a
    // radio session; Android still shows the FGS in the task manager.
    final results = await [...required, Permission.notification].request();
    final denied = <String>[];
    for (final permission in required) {
      final status = results[permission] ?? await permission.status;
      if (!status.isGranted) {
        denied.add(permission.toString().split('.').last);
      }
    }
    if (denied.isEmpty) {
      final notificationsDenied =
          !(results[Permission.notification]?.isGranted ??
              (await Permission.notification.status).isGranted);
      return PermissionResult(
        true,
        notificationsDenied
            ? 'Permissions granted (notifications off)'
            : 'Permissions granted',
      );
    }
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
