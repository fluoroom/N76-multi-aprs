// Application controller: owns the radio link, beacon engine, GPS feed and
// persisted configuration.  The UI listens to this ChangeNotifier.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

import '../beacon/beacon_engine.dart';
import '../beacon/beacon_models.dart';
import '../radio/ble_transport.dart';
import '../radio/classic_transport.dart';
import '../radio/radio_client.dart';
import '../radio/radio_models.dart';
import '../radio/radio_ops.dart';
import '../radio/transport.dart';
import '../services/config_store.dart';
import '../services/foreground_service.dart';
import '../services/location_service.dart';
import '../services/permissions_service.dart';
import 'app_config.dart';

class AppLogEntry {
  AppLogEntry(
    this.message, {
    this.detail,
    this.isError = false,
    this.source = 'App',
    DateTime? time,
  }) : time = time ?? DateTime.now();

  final String message;
  final String? detail;
  final bool isError;
  final String source;
  final DateTime time;
}

class AppController extends ChangeNotifier {
  AppController({
    ConfigStore? store,
    LocationService? location,
    PermissionsService? permissions,
    ForegroundService? foreground,
  }) : store = store ?? ConfigStore(),
       location = location ?? LocationService(),
       permissions = permissions ?? PermissionsService(),
       foreground = foreground ?? ForegroundService();

  final ConfigStore store;
  final LocationService location;
  final PermissionsService permissions;
  final ForegroundService foreground;

  AppConfig config = const AppConfig();
  RadioTransport? _transport;
  RadioClient? radio;
  BeaconEngine? engine;
  RadioOps? _ops;
  RadioSnapshot? pendingSnapshot;

  List<RadioDevice> devices = [];
  List<RadioChannel> channels = [];
  List<AppLogEntry> logs = [];
  RadioLink preferredLink = RadioLink.classic;

  bool initialized = false;
  bool scanning = false;
  bool connecting = false;
  bool busyStarting = false;
  bool busyStopping = false;
  bool showConnectionPage = false;
  String? connectionError;
  double channelProgress = 0;
  String channelProgressLabel = '';

  RadioDevice? lastDevice;
  bool _reconnecting = false;
  Timer? _reconnectTimer;
  DateTime? _lastPositionSentAt;
  DateTime? _lastForegroundUpdate;
  StreamSubscription<RadioLogEntry>? _radioLogSubscription;
  StreamSubscription<TransportState>? _transportStateSubscription;
  bool _disposed = false;
  bool _userDisconnected = false;
  bool _refreshingChannels = false;
  int _sessionGeneration = 0;

  bool get isConnected => radio?.isConnected ?? false;
  bool get radioReady => isConnected && !connecting;
  bool get isBeaconing => engine?.isRunning ?? false;

  /// True while a beacon session is starting, running or stopping.
  bool get sessionBusy => isBeaconing || busyStarting || busyStopping;
  BeaconStatus get beaconStatus => engine?.status.value ?? const BeaconStatus();
  RadioDevice? get connectedDevice => radio?.connectedDevice;
  RadioDevInfo? get devInfo => radio?.devInfo;
  RadioBattery? get battery => radio?.battery;
  RadioHtStatus? get htStatus => radio?.htStatus;
  RadioSettings? get settings => radio?.settings;
  RadioBssSettings? get bss => radio?.bssSettings;
  RadioOps? get ops => _ops;
  Position? get lastFix => location.lastPosition.value;

  Future<void> init() async {
    try {
      config = await store.loadConfig();
      preferredLink = defaultTargetPlatform == TargetPlatform.iOS
          ? RadioLink.ble
          : radioLinkFromString(config.lastRadioLink);
      pendingSnapshot = await store.loadSnapshot();
      location.lastPosition.addListener(_onLocationChanged);
      location.lastPosition.addListener(_onLocationUi);
      location.lastError.addListener(_onLocationUi);
      initialized = true;
      if (!_disposed) notifyListeners();

      unawaited(_startLocationIfPermitted());
      if (config.autoConnect && config.lastRadioId != null) {
        unawaited(_tryAutoConnect());
      }
    } catch (error) {
      initialized = true;
      _log('Initialization failed: $error', isError: true, source: 'App');
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> _startLocationIfPermitted() async {
    if (!config.usePhoneGps) return;
    final granted = await location.ensurePermission(request: false);
    if (!granted) return;
    // Only fetch a fix for the home screen here.  The continuous stream starts
    // with a beacon session and stops when the session ends, to avoid running
    // GPS (and its battery cost) whenever the app is merely open.
    await location.currentPosition();
    if (!_disposed) notifyListeners();
  }

  Future<void> _tryAutoConnect() async {
    final id = config.lastRadioId;
    if (id == null) return;
    final device = RadioDevice(
      id: id,
      name: config.lastRadioName ?? 'Saved radio',
      link: preferredLink,
      paired: preferredLink == RadioLink.classic,
      likelyN76: true,
    );
    try {
      await connect(device, auto: true);
    } catch (error) {
      _log('Auto-connect failed: $error', isError: true, source: 'Bluetooth');
    }
  }

  void setPreferredLink(RadioLink link) {
    if (defaultTargetPlatform == TargetPlatform.iOS) link = RadioLink.ble;
    if (preferredLink == link) return;
    preferredLink = link;
    notifyListeners();
  }

  Future<void> scan() async {
    if (scanning || connecting || sessionBusy) return;
    scanning = true;
    connectionError = null;
    notifyListeners();
    try {
      final permission = await permissions.ensureRunPermissions();
      if (!permission.granted) {
        connectionError = permission.message;
        return;
      }
      final transport = await _ensureTransport(preferredLink);
      final found = await transport.scan(timeout: const Duration(seconds: 8));
      devices = found
          .where(
            (device) =>
                config.showAllDevices ||
                device.likelyN76 ||
                device.paired ||
                preferredLink == RadioLink.ble,
          )
          .toList();
      if (devices.isEmpty && !config.showAllDevices) {
        devices = found;
      }
    } catch (error) {
      connectionError = '$error';
      _log('$error', isError: true, source: 'Bluetooth');
    } finally {
      scanning = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<RadioTransport> _ensureTransport(RadioLink link) async {
    if (_transport != null && _transport!.link == link) return _transport!;
    final old = _transport;
    _transport = null;
    await _transportStateSubscription?.cancel();
    _transportStateSubscription = null;
    // Await the old EventChannel cancel before listening on the new transport;
    // otherwise a delayed onCancel can clear the new native event sink.
    await old?.dispose();
    _transport = link == RadioLink.ble
        ? BleRadioTransport()
        : ClassicRadioTransport();
    _transportStateSubscription = _transport!.stateStream.listen(
      _onTransportState,
    );
    return _transport!;
  }

  Future<void> connect(RadioDevice device, {bool auto = false}) async {
    if (connecting) return;
    if (sessionBusy) {
      throw RadioException('Stop the beacon engine before switching radios');
    }
    connecting = true;
    connectionError = null;
    channels = [];
    channelProgress = 0;
    channelProgressLabel = '';
    _userDisconnected = false;
    if (!_disposed) notifyListeners();

    try {
      if (!auto) {
        final permission = await permissions.ensureRunPermissions(
          requireLocation: false,
        );
        if (!permission.granted) {
          throw RadioException(permission.message);
        }
      }
      _radioLogSubscription?.cancel();
      await radio?.dispose();
      final transport = await _ensureTransport(device.link);
      final client = RadioClient(transport);
      radio = client;
      _ops = RadioOps(client);
      client.verboseLogging = config.verboseLogging;
      _radioLogSubscription = client.logs.listen(_onRadioLog);
      channelProgress = 0;
      channelProgressLabel = 'Opening radio...';
      notifyListeners();

      await client.connect(
        device,
        channelProgress: (done, total) {
          if (_disposed) return;
          channelProgress = total == 0 ? 0 : done / total;
          channelProgressLabel = 'Reading channels $done/$total';
          notifyListeners();
        },
      );

      channels = client.channels.whereType<RadioChannel>().toList();
      lastDevice = device;
      preferredLink = device.link;
      config = config.copyWith(
        lastRadioId: device.id,
        lastRadioName: device.name,
        lastRadioLink: device.link.name,
      );
      await store.saveConfig(config);
      _log(
        'Connected to ${devInfo?.modelName ?? device.name} '
        '(${channels.length} configured channels)',
        source: 'Radio',
      );
      if (pendingSnapshot != null) {
        _log(
          'A saved radio snapshot is available for restore',
          source: 'Recovery',
        );
      }
      notifyListeners();
    } catch (error) {
      connectionError = '$error';
      channels = [];
      channelProgress = 0;
      _log('Connection failed: $error', isError: true, source: 'Radio');
      await radio?.dispose();
      radio = null;
      _ops = null;
      rethrow;
    } finally {
      connecting = false;
      channelProgressLabel = '';
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> disconnect() async {
    if (busyStarting || busyStopping || connecting) return;
    _userDisconnected = true;
    _sessionGeneration++;
    _cancelReconnect();
    if (isBeaconing) {
      await stopBeaconing();
    }
    await radio?.dispose();
    radio = null;
    _ops = null;
    final transport = _transport;
    _transport = null;
    await _transportStateSubscription?.cancel();
    _transportStateSubscription = null;
    await transport?.dispose();
    lastDevice = null;
    channels = [];
    channelProgress = 0;
    channelProgressLabel = '';
    if (!_disposed) notifyListeners();
  }

  Future<void> pairDevice(RadioDevice device) async {
    final transport = _transport;
    if (transport is ClassicRadioTransport) {
      try {
        await transport.pair(device);
        _log(
          'Pairing requested for ${device.name}; confirm the Android dialog',
          source: 'Bluetooth',
        );
      } catch (error) {
        _log('Pairing failed: $error', isError: true, source: 'Bluetooth');
      }
    }
  }

  Future<void> refreshChannels() async {
    if (_refreshingChannels || connecting || sessionBusy) return;
    final client = radio;
    if (client == null || !client.isConnected) return;
    _refreshingChannels = true;
    channelProgress = 0;
    channelProgressLabel = 'Refreshing channels...';
    notifyListeners();
    try {
      await client.loadChannels(
        onProgress: (done, total) {
          if (_disposed) return;
          channelProgress = total == 0 ? 0 : done / total;
          channelProgressLabel = 'Reading channels $done/$total';
          notifyListeners();
        },
      );
      channels = client.channels.whereType<RadioChannel>().toList();
      _log('Refreshed ${channels.length} configured channels', source: 'Radio');
    } catch (error) {
      _log('Channel refresh failed: $error', isError: true, source: 'Radio');
    } finally {
      _refreshingChannels = false;
      channelProgressLabel = '';
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> refreshStatus() async {
    final client = radio;
    if (client == null || !client.isConnected) return;
    try {
      await client.refreshSettings();
      await client.refreshBss();
      await client.refreshHtStatus();
      await client.refreshBattery();
    } catch (error) {
      _log('Status refresh failed: $error', isError: true, source: 'Radio');
    } finally {
      if (!_disposed) notifyListeners();
    }
  }

  Future<String?> startBeaconing() async {
    if (_reconnecting) return 'Wait for the radio reconnect to finish';
    if (sessionBusy) return null;
    if (pendingSnapshot != null) {
      return 'A saved radio snapshot is pending. Restore or discard it first.';
    }
    if (connecting) return 'Wait for the radio connection to finish';
    if (!isConnected || radio == null || _ops == null) {
      return 'Connect to the radio first';
    }
    final validation = _validateJob();
    if (validation != null) return validation;

    busyStarting = true;
    final generation = ++_sessionGeneration;
    notifyListeners();
    try {
      final permission = await permissions.ensureRunPermissions(
        requireLocation: config.usePhoneGps,
      );
      if (!permission.granted) return permission.message;
      if (!_startStillValid(generation)) return 'Start cancelled';

      // Start the foreground service before GPS and radio writes so a
      // background restriction cannot leave a half-configured radio behind.
      final foregroundStarted = await foreground.start(
        text: 'Preparing radio...',
        location: config.usePhoneGps,
      );
      if (!foregroundStarted) {
        throw RadioException('Could not start the foreground service');
      }
      if (!_startStillValid(generation)) {
        await foreground.stop();
        await location.stop();
        return 'Start cancelled';
      }

      if (config.usePhoneGps) {
        final granted = await location.ensurePermission();
        if (!granted) {
          throw RadioException(
            location.lastError.value ??
                'Location permission is required for phone GPS',
          );
        }
        await location.currentPosition();
        if (!_startStillValid(generation)) {
          await foreground.stop();
          await location.stop();
          return 'Start cancelled';
        }
        await location.start();
        if (!_startStillValid(generation)) {
          await foreground.stop();
          await location.stop();
          return 'Start cancelled';
        }
      }

      final beaconEngine = BeaconEngine(
        ops: _ops!,
        onLog: (entry) =>
            _log(entry.message, isError: entry.isError, source: 'Beacon'),
        onSnapshotChanged: (snapshot) {
          pendingSnapshot = snapshot;
          unawaited(store.saveSnapshot(snapshot));
        },
        positionProvider: ({required bool fresh}) async {
          final fix = await location.beaconFix(fresh: fresh);
          if (fix == null) return null;
          return LocationService.toRadioPosition(fix);
        },
      );
      engine = beaconEngine;
      beaconEngine.status.addListener(_onBeaconStatus);

      await beaconEngine.start(config.toJob());
      if (!_startStillValid(generation)) {
        await beaconEngine.stop();
        beaconEngine.status.removeListener(_onBeaconStatus);
        if (identical(engine, beaconEngine)) engine = null;
        await foreground.stop();
        await location.stop();
        return 'Start cancelled';
      }
      _log('Multi-beacon started (${config.mode.label})', source: 'Beacon');
      return null;
    } catch (error) {
      await foreground.stop();
      await engine?.stop();
      engine?.status.removeListener(_onBeaconStatus);
      engine = null;
      await location.stop();
      _log('Start failed: $error', isError: true, source: 'Beacon');
      return '$error';
    } finally {
      busyStarting = false;
      if (!_disposed) notifyListeners();
    }
  }

  bool _startStillValid(int generation) =>
      !_disposed && generation == _sessionGeneration;

  String? _validateJob() {
    if (config.targets.isEmpty) return 'Add at least one beacon target';
    if (config.mode.requiresTwoTargets && config.targets.length < 2) {
      return 'Dual VFO mode needs at least two targets';
    }
    if (config.mode.usesNativeBeaconChannel) {
      for (final target in config.targets) {
        final error = target.autoShareChannelError;
        if (error != null) return error;
      }
    }
    if (config.mode == BeaconMode.nativeVfo &&
        config.monitorChannels.length > 2) {
      return 'Native + VFOs supports at most two monitor channels';
    }
    if (config.targets.length > 32) {
      return 'At most 32 targets per session';
    }
    if (config.intervalSeconds < 15) {
      return 'Interval must be at least 15 seconds';
    }
    return null;
  }

  Future<void> stopBeaconing() async {
    if (busyStopping) return;
    if (busyStarting) {
      // Let the start pipeline unwind at its next await and run its cleanup.
      _sessionGeneration++;
      _log('Cancelling beacon start', source: 'Session');
      return;
    }
    _sessionGeneration++;
    busyStopping = true;
    notifyListeners();
    // Do not restore underneath a reconnect that is still writing radio state.
    final reconnectDeadline = DateTime.now().add(const Duration(seconds: 30));
    while (_reconnecting && DateTime.now().isBefore(reconnectDeadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    try {
      final beaconEngine = engine;
      if (beaconEngine != null) {
        await beaconEngine.stop();
        beaconEngine.status.removeListener(_onBeaconStatus);
        engine = null;
      }
      _log(
        pendingSnapshot == null
            ? 'Multi-beacon stopped'
            : 'Multi-beacon stopped; snapshot kept for manual restore',
        source: 'Beacon',
      );
    } catch (error) {
      _log('Stop failed: $error', isError: true, source: 'Beacon');
    } finally {
      _reconnecting = false;
      _cancelReconnect();
      await foreground.stop();
      await location.stop();
      busyStopping = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> runCycleNow() async {
    await engine?.runCycleNow();
    if (!_disposed) notifyListeners();
  }

  Future<void> discardPendingSnapshot() async {
    if (pendingSnapshot == null) return;
    pendingSnapshot = null;
    await store.saveSnapshot(null);
    _log('Discarded saved radio snapshot', source: 'Recovery');
    if (!_disposed) notifyListeners();
  }

  Future<String?> restorePendingSnapshot() async {
    if (sessionBusy || connecting) {
      return 'Wait for the radio to be ready before restoring';
    }
    final snapshot = pendingSnapshot;
    if (snapshot == null) return 'No saved snapshot to restore';
    if (!isConnected || _ops == null) return 'Connect to the radio first';
    final currentRadio = radio?.connectedDevice;
    if (snapshot.radioId != null &&
        currentRadio?.id != null &&
        snapshot.radioId != currentRadio!.id) {
      return 'That snapshot belongs to ${snapshot.radioName ?? snapshot.radioId}, '
          'not ${currentRadio.name}. Connect the original radio or discard it.';
    }
    try {
      await _ops!.restoreSnapshot(snapshot);
      pendingSnapshot = null;
      await store.saveSnapshot(null);
      _log('Restored radio configuration from snapshot', source: 'Recovery');
      if (!_disposed) notifyListeners();
      return null;
    } catch (error) {
      _log(
        'Snapshot restore failed: $error',
        isError: true,
        source: 'Recovery',
      );
      return '$error';
    }
  }

  Future<String?> testBeacon() async {
    if (sessionBusy || connecting) return 'Wait for the radio to be ready';
    if (!isConnected || _ops == null) return 'Connect to the radio first';
    final permission = await permissions.ensureRunPermissions(
      requireLocation: config.usePhoneGps,
    );
    if (!permission.granted) {
      _log(permission.message, isError: true);
      return permission.message;
    }
    try {
      final fix = location.freshFix();
      if (config.usePhoneGps && fix != null) {
        await _ops!.sendPosition(LocationService.toRadioPosition(fix));
      }
      await _ops!.triggerBeacon();
      _log('Manual native beacon trigger sent', source: 'Beacon');
      return null;
    } catch (error) {
      _log('Manual beacon failed: $error', isError: true, source: 'Beacon');
      return '$error';
    }
  }

  void _onBeaconStatus() {
    if (_disposed) return;
    final status = beaconStatus;
    final now = DateTime.now();
    if (_lastForegroundUpdate == null ||
        now.difference(_lastForegroundUpdate!) > const Duration(seconds: 5)) {
      _lastForegroundUpdate = now;
      final countdown = status.secondsToNext;
      final text = status.busy
          ? status.message
          : countdown == null
          ? status.message
          : '${status.running ? 'Beaconing' : 'Idle'} · next in ${countdown}s';
      unawaited(foreground.update(text));
    }
    notifyListeners();
  }

  void _onRadioLog(RadioLogEntry entry) {
    _log(
      entry.message,
      detail: entry.detail,
      isError: entry.isError,
      source: 'Radio',
    );
  }

  void _onTransportState(TransportState state) {
    if (_disposed) return;
    if (state == TransportState.disconnected &&
        isBeaconing &&
        config.autoConnect &&
        !_userDisconnected &&
        lastDevice != null) {
      _scheduleReconnect();
    }
    notifyListeners();
  }

  void _scheduleReconnect() {
    if (!config.autoConnect) return;
    if (_reconnecting || _reconnectTimer != null) return;
    _reconnectTimer = Timer.periodic(const Duration(seconds: 5), (timer) async {
      if (!isBeaconing || lastDevice == null || _userDisconnected) {
        _cancelReconnect();
        return;
      }
      if (!config.autoConnect) {
        // Do not strand a suspended engine just because the user turned the
        // reconnect preference off mid-dropout.
        engine?.resume();
        _cancelReconnect();
        return;
      }
      if (isConnected) {
        engine?.resume();
        return;
      }
      if (_reconnecting || connecting) return;
      final client = radio;
      final beaconEngine = engine;
      if (client == null || beaconEngine == null) {
        _cancelReconnect();
        return;
      }
      final generation = _sessionGeneration;
      _reconnecting = true;
      // Prevent the scheduler from starting a cycle while RadioClient is still
      // reopening the socket and re-reading the radio state.
      beaconEngine.suspend();
      try {
        _log('Trying to reconnect to the radio...', source: 'Radio');
        await client.connect(lastDevice!);
        if (_disposed ||
            generation != _sessionGeneration ||
            _userDisconnected ||
            !isBeaconing ||
            !identical(engine, beaconEngine)) {
          return;
        }
        channels = client.channels.whereType<RadioChannel>().toList();
        await _ops?.disableAutoShare();
        if (_disposed || generation != _sessionGeneration || !isBeaconing) {
          return;
        }
        await beaconEngine.reapplyPreparation();
        _log('Radio reconnected', source: 'Radio');
        notifyListeners();
      } catch (error) {
        _log('Reconnect failed: $error', isError: true, source: 'Radio');
      } finally {
        _reconnecting = false;
        // Resume once the GATT/RFCOMM link is actually up, even if one of the
        // follow-up configuration writes failed; otherwise the engine would
        // stay silently suspended forever.
        if (client.isConnected && identical(engine, beaconEngine)) {
          beaconEngine.resume();
        }
      }
    });
  }

  void _cancelReconnect() {
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _reconnecting = false;
  }

  void _onLocationUi() {
    if (!_disposed) notifyListeners();
  }

  void _onLocationChanged() {
    if (_disposed || !isBeaconing || !config.usePhoneGps || !isConnected) {
      return;
    }
    final fix = location.freshFix();
    if (fix == null) return;
    final now = DateTime.now();
    if (_lastPositionSentAt != null &&
        now.difference(_lastPositionSentAt!) < const Duration(seconds: 10)) {
      return;
    }
    _lastPositionSentAt = now;
    unawaited(
      _ops?.sendPosition(LocationService.toRadioPosition(fix)) ??
          Future.value(),
    );
    notifyListeners();
  }

  void setMode(BeaconMode mode) {
    if (sessionBusy) return;
    config = config.copyWith(mode: mode);
    unawaited(store.saveConfig(config));
    notifyListeners();
  }

  void setTargets(List<BeaconTarget> targets) {
    if (sessionBusy) return;
    final monitors = config.monitorChannels
        .where((monitor) => targets.contains(monitor))
        .toList();
    config = config.copyWith(
      targets: List.unmodifiable(targets),
      monitorChannels: List.unmodifiable(monitors),
    );
    unawaited(store.saveConfig(config));
    notifyListeners();
  }

  void setTargetTxPower(int index, TxPower? power) {
    if (index < 0 || index >= config.targets.length) return;
    final next = [...config.targets];
    next[index] = next[index].withTxPower(power);
    setTargets(next);
  }

  void addTarget(BeaconTarget target) {
    if (config.targets.contains(target)) return;
    setTargets([...config.targets, target]);
  }

  void removeTargetAt(int index) {
    if (index < 0 || index >= config.targets.length) return;
    final next = [...config.targets]..removeAt(index);
    setTargets(next);
  }

  void moveTarget(int from, int to) {
    if (from < 0 || from >= config.targets.length) return;
    final next = [...config.targets];
    final target = next.removeAt(from);
    final clamped = to.clamp(0, next.length);
    next.insert(clamped, target);
    setTargets(next);
  }

  void setMonitorChannels(List<BeaconTarget> monitors) {
    if (sessionBusy) return;
    config = config.copyWith(
      monitorChannels: List.unmodifiable(monitors.take(2).toList()),
    );
    unawaited(store.saveConfig(config));
    notifyListeners();
  }

  void updateConfig(AppConfig value) {
    config = value;
    unawaited(store.saveConfig(config));
    notifyListeners();
  }

  Future<void> setShowAllDevices(bool value) async {
    config = config.copyWith(showAllDevices: value);
    await store.saveConfig(config);
    notifyListeners();
  }

  void clearLogs() {
    logs = [];
    notifyListeners();
  }

  void _log(
    String message, {
    String? detail,
    bool isError = false,
    String source = 'App',
    bool level = false,
  }) {
    if (_disposed) return;
    logs.add(
      AppLogEntry(
        message,
        detail: detail,
        isError: isError || level,
        source: source,
      ),
    );
    if (logs.length > 1200) {
      logs.removeRange(0, logs.length - 1200);
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _sessionGeneration++;
    _cancelReconnect();
    location.lastPosition.removeListener(_onLocationChanged);
    location.lastPosition.removeListener(_onLocationUi);
    location.lastError.removeListener(_onLocationUi);
    _radioLogSubscription?.cancel();
    _transportStateSubscription?.cancel();
    engine?.status.removeListener(_onBeaconStatus);
    // Restore the radio before tearing the link down, then release the GPS.
    unawaited(_disposeAsync());
    super.dispose();
  }

  Future<void> _disposeAsync() async {
    try {
      await engine?.stop();
    } catch (_) {
      // Best effort during process teardown.
    }
    await foreground.stop();
    await radio?.dispose();
    final transport = _transport;
    _transport = null;
    await _transportStateSubscription?.cancel();
    await transport?.dispose();
    await location.dispose();
  }
}

RadioLink radioLinkFromString(String? value) {
  if (value == 'ble') return RadioLink.ble;
  return RadioLink.classic;
}
