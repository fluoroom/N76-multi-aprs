// Phone GPS feed for the radio's SET_POSITION command.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

import '../radio/radio_models.dart';

class LocationService {
  final ValueNotifier<Position?> lastPosition = ValueNotifier(null);
  final ValueNotifier<String?> lastError = ValueNotifier(null);

  StreamSubscription<Position>? _subscription;

  Future<bool> ensurePermission({bool request = true}) async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      lastError.value = 'Location services are turned off';
      return false;
    }
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied && request) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      lastError.value =
          'Location permission denied. Enable it in system settings.';
      return false;
    }
    return true;
  }

  Future<Position?> currentPosition() async {
    try {
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.best,
          timeLimit: Duration(seconds: 12),
        ),
      );
      lastPosition.value = position;
      return position;
    } catch (error) {
      // Fall back to the last known fix; stale is better than nothing.
      final last = await Geolocator.getLastKnownPosition();
      if (last != null) lastPosition.value = last;
      if (last == null) lastError.value = 'No GPS fix: $error';
      return last;
    }
  }

  Future<void> start() async {
    await stop();
    final settings = defaultTargetPlatform == TargetPlatform.iOS
        ? AppleSettings(
            accuracy: LocationAccuracy.best,
            distanceFilter: 0,
            allowBackgroundLocationUpdates: true,
            showBackgroundLocationIndicator: true,
            pauseLocationUpdatesAutomatically: false,
            activityType: ActivityType.otherNavigation,
          )
        : AndroidSettings(
            accuracy: LocationAccuracy.best,
            distanceFilter: 0,
            intervalDuration: const Duration(seconds: 2),
            forceLocationManager: false,
          );
    _subscription = Geolocator.getPositionStream(locationSettings: settings)
        .listen(
          (position) {
            lastPosition.value = position;
            lastError.value = null;
          },
          onError: (Object error) {
            lastError.value = 'GPS stream error: $error';
          },
        );
  }

  Future<void> stop() async {
    await _subscription?.cancel();
    _subscription = null;
  }

  static RadioPosition toRadioPosition(Position position) {
    final speedKnots = position.speed.isFinite && position.speed > 0
        ? (position.speed * 1.943844).round()
        : 0;
    return RadioPosition(
      latitude: position.latitude,
      longitude: position.longitude,
      altitudeMetres: position.altitude.isFinite
          ? position.altitude.round()
          : 0,
      speedKnots: speedKnots,
      headingDegrees: position.heading.isFinite
          ? position.heading.round() % 360
          : 0,
      accuracyMetres: position.accuracy.isFinite
          ? position.accuracy.round()
          : 0,
      timeUtc: position.timestamp.toUtc(),
    );
  }

  void dispose() {
    stop();
    lastPosition.dispose();
    lastError.dispose();
  }
}
