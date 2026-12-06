// Phone GPS feed for the radio's SET_POSITION command.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

import '../radio/radio_models.dart';

class LocationService {
  final ValueNotifier<Position?> lastPosition = ValueNotifier(null);
  final ValueNotifier<String?> lastError = ValueNotifier(null);

  StreamSubscription<Position>? _subscription;

  /// Position handed to the previous beacon target.  Used so a fresh-fix
  /// session does not repeat the same sample for two targets in a row.
  Position? _lastBeaconFix;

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
        permission == LocationPermission.deniedForever ||
        permission == LocationPermission.unableToDetermine) {
      lastError.value =
          'Location permission denied. Enable it in system settings.';
      return false;
    }
    return true;
  }

  /// Returns the last fix only when it is recent enough to describe the
  /// current position.  A stale fix must never be transmitted as current.
  Position? freshFix({Duration maxAge = const Duration(seconds: 90)}) {
    final position = lastPosition.value;
    if (position == null) return null;
    final age = DateTime.now().difference(position.timestamp.toLocal());
    if (age.isNegative || age > maxAge) return null;
    return position;
  }

  /// Returns the position to push before a beacon.
  ///
  /// With [fresh] the platform is asked for a new fix and the sample used for
  /// the previous target is not returned again when a newer one is available.
  /// With [fresh] false the latest streamed fix is reused, which is the
  /// behaviour before per-target fixes were added.
  Future<Position?> beaconFix({required bool fresh}) async {
    if (!fresh) {
      final cached = freshFix();
      if (cached != null) _lastBeaconFix = cached;
      return cached;
    }

    final previous = _lastBeaconFix;
    final requested = await _requestCurrentFix();
    final cached = lastPosition.value;

    // Prefer the newest sample that is newer than the previous target's fix.
    // The stream may have advanced while the single-shot request was running.
    Position? selected;
    if (_isNewerThan(requested, previous)) selected = requested;
    if (_isNewerThan(cached, previous) && _isNewerThan(cached, selected)) {
      selected = cached;
    }

    // Some Android devices answer getCurrentPosition() with the stream's last
    // cached sample.  Wait briefly for the stream to advance so two
    // consecutive targets do not transmit the same position.
    selected ??= await _waitForFixNewerThan(
      previous,
      const Duration(seconds: 3),
    );
    // If GPS cannot produce anything newer, a repeated fix is still better
    // than no position at all; the engine logs the repeat.  Respect the same
    // staleness limit as the cached-fix path.
    selected ??= requested ?? freshFix();

    if (selected != null) {
      if (_isNewerThan(selected, cached)) lastPosition.value = selected;
      _lastBeaconFix = selected;
      lastError.value = null;
    }
    return selected;
  }

  Future<Position?> _requestCurrentFix() async {
    try {
      return await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.best,
          timeLimit: Duration(seconds: 8),
        ),
      );
    } catch (_) {
      // The stream fallback in beaconFix() decides whether this is fatal for
      // the beacon; do not surface a transient single-shot error in the UI.
      return null;
    }
  }

  static bool _isNewerThan(Position? candidate, Position? reference) {
    if (candidate == null) return false;
    if (reference == null) return true;
    return candidate.timestamp.isAfter(reference.timestamp);
  }

  Future<Position?> _waitForFixNewerThan(
    Position? reference,
    Duration timeout,
  ) {
    final cached = lastPosition.value;
    if (_isNewerThan(cached, reference)) return Future.value(cached);

    final completer = Completer<Position?>();
    Timer? timer;
    late VoidCallback listener;
    void finish(Position? value) {
      if (completer.isCompleted) return;
      lastPosition.removeListener(listener);
      timer?.cancel();
      completer.complete(value);
    }

    listener = () {
      final value = lastPosition.value;
      if (_isNewerThan(value, reference)) finish(value);
    };
    lastPosition.addListener(listener);
    timer = Timer(timeout, () => finish(null));
    return completer.future;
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
      lastError.value = null;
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
    _lastBeaconFix = null;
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
    // The vendor app sends speed in km/h in SET_POSITION (v4.b2.g), not knots.
    final speedKmh = position.speed.isFinite && position.speed > 0
        ? (position.speed * 3.6).round()
        : 0;
    return RadioPosition(
      latitude: position.latitude,
      longitude: position.longitude,
      altitudeMetres: position.altitude.isFinite
          ? position.altitude.round()
          : 0,
      speedKmh: speedKmh,
      headingDegrees: position.heading.isFinite
          ? position.heading.round() % 360
          : 0,
      accuracyMetres: position.accuracy.isFinite
          ? position.accuracy.round()
          : 0,
      timeUtc: position.timestamp.toUtc(),
    );
  }

  Future<void> dispose() async {
    await stop();
    lastPosition.dispose();
    lastError.dispose();
  }
}
