// High-level command client: framing, request serialization, notifications and
// cached radio state.

import 'dart:async';

import 'package:flutter/foundation.dart';

import 'gaia.dart';
import 'radio_models.dart';
import 'transport.dart';

class RadioException implements Exception {
  RadioException(this.message);

  final String message;

  @override
  String toString() => message;
}

enum RadioLogLevel { debug, info, warning, error }

class RadioLogEntry {
  RadioLogEntry({
    required this.message,
    this.detail,
    this.level = RadioLogLevel.info,
    DateTime? time,
  }) : time = time ?? DateTime.now();

  final DateTime time;
  final String message;
  final String? detail;
  final RadioLogLevel level;

  bool get isError =>
      level == RadioLogLevel.error || level == RadioLogLevel.warning;

  Map<String, dynamic> toJson() => {
    'time': time.toIso8601String(),
    'message': message,
    'detail': detail,
    'level': level.name,
  };
}

class RadioClient {
  RadioClient(this.transport) {
    _stateSubscription = transport.stateStream.listen(_onTransportState);
    _dataSubscription = transport.dataStream.listen(_onData);
  }

  final RadioTransport transport;

  final GaiaStreamDecoder _decoder = GaiaStreamDecoder();
  final StreamController<RadioMessage> _notifications =
      StreamController<RadioMessage>.broadcast();
  final StreamController<RadioLogEntry> _logs =
      StreamController<RadioLogEntry>.broadcast();
  final Map<RadioOpcode, Completer<RadioMessage>> _pending = {};
  final ValueNotifier<TransportState> connectionState = ValueNotifier(
    TransportState.disconnected,
  );

  StreamSubscription<TransportState>? _stateSubscription;
  StreamSubscription<Uint8List>? _dataSubscription;
  Future<void> _tail = Future<void>.value();
  bool _disposed = false;

  RadioDevInfo? devInfo;
  RadioSettings? settings;
  RadioBssSettings? bssSettings;
  RadioHtStatus? htStatus;
  RadioBattery? battery;
  RadioPosition? lastRadioPosition;
  List<RadioChannel?> channels = const [];
  DateTime? lastTxAt;
  bool verboseLogging = true;

  Stream<RadioMessage> get notifications => _notifications.stream;
  Stream<RadioLogEntry> get logs => _logs.stream;
  bool get isConnected => connectionState.value == TransportState.connected;

  RadioDevice? get connectedDevice {
    final dev = transport.device;
    if (dev == null) return null;
    return dev;
  }

  Future<void> connect(
    RadioDevice device, {
    void Function(int done, int total)? channelProgress,
  }) async {
    _log('Connecting to ${device.name} (${device.link.name})');
    _decoder.clear();
    for (final pending in _pending.values) {
      if (!pending.isCompleted) {
        pending.completeError(RadioException('Radio link was reset'));
      }
    }
    _pending.clear();
    await transport.connect(device);
    connectionState.value = TransportState.connected;
    _log('Bluetooth link established');

    final info = await _requestWithRetry(
      RadioOpcode.getDevInfo,
      payload: const [3],
      retries: 3,
      timeout: const Duration(seconds: 2),
    );
    if (info == null || !info.ok) {
      await transport.disconnect();
      connectionState.value = TransportState.disconnected;
      throw RadioException(
        'Radio did not answer GET_DEV_INFO. Is this a VR-N76/N75-family radio?',
      );
    }
    devInfo = RadioDevInfo.fromMessage(info);
    _log('Radio: ${devInfo!.modelName} firmware ${devInfo!.firmwareLabel}');

    final loadedSettings = await readSettingsStrict();
    final loadedBss = await readBssStrict();
    if (loadedSettings == null || loadedBss == null) {
      await transport.disconnect();
      connectionState.value = TransportState.disconnected;
      throw RadioException(
        'Radio connected but did not return a complete settings/'
        'signaling block',
      );
    }
    await refreshHtStatus();
    await refreshBattery();

    await _registerCoreNotifications();
    await loadChannels(onProgress: channelProgress);
  }

  Future<void> disconnect() async {
    await transport.disconnect();
    connectionState.value = TransportState.disconnected;
  }

  int? get expectedBssLength {
    final version = devInfo?.softwareVersion ?? 0;
    if (version == 0) return null;
    if (version >= 136) return 52;
    if (version >= 50) return 50;
    return 46;
  }

  bool _isValidBssLength(int length) {
    // Never accept a truncated 12/30-byte block.  The firmware writes 46, 50
    // or 52 bytes depending on its version; a block shorter than the version's
    // expected size is a truncated BLE/RFCOMM read, not a valid old format.
    if (length != 46 && length != 50 && length != 52) return false;
    final expected = expectedBssLength;
    return expected == null || length >= expected;
  }

  Future<RadioSettings?> refreshSettings() async {
    final fresh = await readSettingsStrict();
    return fresh ?? settings;
  }

  /// Reads a fresh settings block. Returns null rather than the previous cache
  /// when the radio does not answer; write paths must not patch stale data.
  Future<RadioSettings?> readSettingsStrict() async {
    final reply = await request(RadioOpcode.readSettings, retries: 1);
    if (reply == null || !reply.ok) {
      _log('No fresh settings reply', level: RadioLogLevel.warning);
      return null;
    }
    if (reply.data.length < 22) {
      _log(
        'Ignoring short settings reply (${reply.data.length} bytes)',
        level: RadioLogLevel.warning,
      );
      return null;
    }
    settings = RadioSettings.fromMessage(reply);
    _log('Settings read: ${settings!.describe()}', level: RadioLogLevel.debug);
    return settings;
  }

  Future<RadioBssSettings?> refreshBss() async {
    final fresh = await readBssStrict();
    return fresh ?? bssSettings;
  }

  /// Reads a fresh signaling/BSS block. Returns null on a timeout or a length
  /// that does not match the firmware's expected 46/50/52-byte block.
  Future<RadioBssSettings?> readBssStrict() async {
    // Vendor c0.n() selects the APRS/BSS block with payload 3.
    final reply = await request(
      RadioOpcode.readBssSettings,
      payload: const [3],
      retries: 1,
    );
    if (reply == null || !reply.ok) {
      _log('No fresh signaling reply', level: RadioLogLevel.warning);
      return null;
    }
    if (!_isValidBssLength(reply.data.length)) {
      _log(
        'Ignoring signaling reply with unexpected length ${reply.data.length} '
        '(expected ${expectedBssLength ?? '46/50/52'})',
        level: RadioLogLevel.warning,
      );
      return null;
    }
    bssSettings = RadioBssSettings.fromMessage(reply);
    _log(
      'Beacon settings: ${bssSettings!.describe()}',
      level: RadioLogLevel.debug,
    );
    return bssSettings;
  }

  Future<RadioHtStatus?> refreshHtStatus() async {
    final reply = await request(RadioOpcode.getHtStatus);
    if (reply == null || !reply.ok) return htStatus;
    htStatus = RadioHtStatus.fromMessage(reply);
    if (htStatus!.isInTx) lastTxAt = DateTime.now();
    return htStatus;
  }

  Future<RadioBattery?> refreshBattery() async {
    final reply = await request(
      RadioOpcode.readStatus,
      payload: const [0, 4],
      timeout: const Duration(seconds: 1),
    );
    if (reply == null || !reply.ok) return battery;
    battery = RadioBattery.fromMessage(reply);
    return battery;
  }

  Future<void> _registerCoreNotifications() async {
    for (final type in [
      RadioNotificationType.htStatusChanged,
      RadioNotificationType.positionChange,
      RadioNotificationType.htChChanged,
      RadioNotificationType.bssSettingsChanged,
      RadioNotificationType.dataTxd,
    ]) {
      await sendOnly(
        RadioOpcode.registerNotification,
        payload: [0, 0, 0, type.code],
      );
    }
    _log('Registered status and position notifications');
  }

  Future<void> loadChannels({
    void Function(int done, int total)? onProgress,
  }) async {
    final info = devInfo;
    if (info == null) return;
    var count = info.channelCount;
    if (count == 0) {
      // Some firmware reports zero for a full 256-channel table.
      count = kMaxRadioChannels;
      _log(
        'Radio reported 0 channels; probing the full 256-channel table',
        level: RadioLogLevel.warning,
      );
    }
    final loaded = List<RadioChannel?>.filled(count, null);
    var consecutiveFailures = 0;
    for (var id = 0; id < count; id++) {
      if (!isConnected) break;
      if (isVfoSlotId(id)) {
        onProgress?.call(id + 1, count);
        continue;
      }
      final reply = await request(
        RadioOpcode.readChannel,
        payload: [id],
        timeout: const Duration(milliseconds: 900),
        retries: 0,
      );
      if (reply != null && reply.ok && reply.data.length >= 25) {
        loaded[id] = RadioChannel.fromMessage(reply);
        consecutiveFailures = 0;
      } else {
        consecutiveFailures++;
        if (consecutiveFailures >= 8) {
          _log(
            'Stopped reading channels after $id: radio stopped answering',
            level: RadioLogLevel.warning,
          );
          break;
        }
      }
      onProgress?.call(id + 1, count);
    }
    channels = loaded;
    final found = loaded.whereType<RadioChannel>().length;
    _log('Loaded $found configured channel records (table size $count)');
  }

  Future<void> readChannel(int channelId) async {
    final reply = await request(RadioOpcode.readChannel, payload: [channelId]);
    if (reply == null || !reply.ok || reply.data.length < 25) return;
    if (channelId < channels.length) {
      final copy = List<RadioChannel?>.from(channels);
      copy[channelId] = RadioChannel.fromMessage(reply);
      channels = copy;
    }
  }

  Future<RadioChannel?> getChannel(int channelId) async {
    if (channelId >= 0 && channelId < channels.length) {
      final cached = channels[channelId];
      if (cached != null) return cached;
    }
    final reply = await request(
      RadioOpcode.readChannel,
      payload: [channelId],
      retries: 0,
    );
    if (reply == null || !reply.ok || reply.data.length < 25) return null;
    return RadioChannel.fromMessage(reply);
  }

  Future<RadioMessage?> request(
    RadioOpcode opcode, {
    List<int>? payload,
    Duration timeout = const Duration(milliseconds: 1800),
    int retries = 1,
  }) {
    return _locked(() async {
      if (!isConnected) {
        throw RadioException('Radio is not connected');
      }
      RadioMessage? last;
      for (var attempt = 0; attempt <= retries; attempt++) {
        final completer = Completer<RadioMessage>();
        _pending[opcode] = completer;
        try {
          await _send(opcode, payload);
          last = await completer.future.timeout(timeout);
          return last;
        } on TimeoutException {
          _log(
            'No reply to ${opcode.label} (attempt ${attempt + 1})',
            level: RadioLogLevel.warning,
          );
        } finally {
          _pending.remove(opcode);
        }
      }
      return last;
    });
  }

  Future<void> sendOnly(
    RadioOpcode opcode, {
    List<int>? payload,
    Duration settle = const Duration(milliseconds: 70),
  }) {
    return _locked(() async {
      if (!isConnected) throw RadioException('Radio is not connected');
      await _send(opcode, payload);
      if (settle > Duration.zero) await Future<void>.delayed(settle);
    });
  }

  Future<void> writeSettings(RadioSettings settingsToWrite) async {
    await request(
      RadioOpcode.writeSettings,
      payload: settingsToWrite.payload,
      timeout: const Duration(milliseconds: 1300),
      retries: 0,
    );
    await Future<void>.delayed(const Duration(milliseconds: 150));
    final confirmed = await readSettingsStrict();
    if (confirmed == null) {
      throw RadioException('Radio did not confirm the settings write');
    }
  }

  Future<void> writeBss(RadioBssSettings bss) async {
    await request(
      RadioOpcode.writeBssSettings,
      payload: bss.payload,
      timeout: const Duration(milliseconds: 1300),
      retries: 0,
    );
    await Future<void>.delayed(const Duration(milliseconds: 150));
    final confirmed = await readBssStrict();
    if (confirmed == null) {
      throw RadioException('Radio did not confirm the signaling write');
    }
  }

  Future<RadioChannel?> readChannelFresh(int channelId) async {
    final reply = await request(
      RadioOpcode.readChannel,
      payload: [channelId],
      retries: 1,
    );
    if (reply == null || !reply.ok || reply.data.length < 25) {
      return null;
    }
    final channel = RadioChannel.fromMessage(reply);
    if (channel.channelId != channelId) {
      _log(
        'Ignoring channel reply for id ${channel.channelId}, '
        'expected $channelId',
        level: RadioLogLevel.warning,
      );
      return null;
    }
    if (channelId >= 0 && channelId < channels.length) {
      final copy = List<RadioChannel?>.from(channels);
      copy[channelId] = channel;
      channels = copy;
    }
    return channel;
  }

  Future<void> writeChannel(RadioChannel channel) async {
    Object? lastError;
    for (var attempt = 0; attempt < 2; attempt++) {
      final reply = await request(
        RadioOpcode.writeChannel,
        payload: channel.toWritePayload(),
        timeout: const Duration(milliseconds: 1500),
        retries: 0,
      );
      if (reply == null || !reply.ok) {
        lastError = 'WRITE_RF_CH status ${reply?.status}';
        continue;
      }
      final verified = await readChannelFresh(channel.channelId);
      if (verified != null &&
          verified.txFrequency == channel.txFrequency &&
          verified.rxFrequency == channel.rxFrequency) {
        return;
      }
      lastError = 'channel read-back did not match';
    }
    throw RadioException(
      'Radio did not confirm channel ${channel.channelId + 1}: $lastError',
    );
  }

  Future<void> sendPosition(RadioPosition position) async {
    await sendOnly(
      RadioOpcode.setPosition,
      payload: position.toPayload(),
      settle: const Duration(milliseconds: 100),
    );
  }

  Future<void> triggerNativeBeacon() async {
    // The vendor app sends the effect as a big-endian 16-bit value:
    // [0x00, 0x13] for PFEffectType.sendLocation (19).
    await sendOnly(
      RadioOpcode.doProgFunc,
      payload: const [0, 19],
      settle: const Duration(milliseconds: 80),
    );
    _log('Sent native APRS beacon trigger (DO_PROG_FUNC sendLocation)');
  }

  Future<void> storeSettings() async {
    await sendOnly(RadioOpcode.storeSettings, settle: Duration.zero);
  }

  Future<T> _locked<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    _tail = _tail.then((_) async {
      try {
        completer.complete(await action());
      } catch (error, stack) {
        completer.completeError(error, stack);
      }
    });
    return completer.future;
  }

  Future<void> _send(RadioOpcode opcode, List<int>? payload) async {
    final data = payload ?? const <int>[];
    final frame = transport.link == RadioLink.ble
        ? GaiaCodec.encodeGatt(kRadioGroupBasic, opcode.code, data)
        : GaiaCodec.encodeClassic(kRadioGroupBasic, opcode.code, data);
    if (verboseLogging) {
      _log(
        'TX ${opcode.label}${data.isEmpty ? '' : ' [${data.length}]'}',
        detail: RadioBytes.hex(frame),
        level: RadioLogLevel.debug,
      );
    }
    await transport.send(frame);
  }

  void _onTransportState(TransportState state) {
    connectionState.value = state;
    if (state == TransportState.disconnected) {
      final error = RadioException('Radio disconnected');
      for (final completer in _pending.values) {
        if (!completer.isCompleted) completer.completeError(error);
      }
      _pending.clear();
    }
  }

  void _onData(Uint8List data) {
    if (data.isEmpty) return;
    if (transport.link == RadioLink.ble) {
      final direct = GaiaCodec.parseRaw(data);
      if (direct != null) {
        _handle(direct);
        return;
      }
      // Some firmware still uses GAIA framing over BLE.
      for (final message in _decoder.add(data)) {
        _handle(message);
      }
      return;
    }
    for (final message in _decoder.add(data)) {
      _handle(message);
    }
  }

  void _handle(RadioMessage message) {
    if (verboseLogging) {
      _log(
        'RX ${message.opcode?.label ?? '0x${message.code.toRadixString(16)}'}'
        '${message.isResponse ? ' reply' : ''}',
        detail: RadioBytes.hex(message.raw),
        level: RadioLogLevel.debug,
      );
    }

    if (message.isResponse) {
      final completer = _pending[message.opcode];
      if (completer != null && !completer.isCompleted) {
        completer.complete(message);
      }
      return;
    }

    if (message.opcode == RadioOpcode.eventNotification) {
      _handleNotification(message);
      if (!_notifications.isClosed) _notifications.add(message);
      return;
    }

    _log(
      'Unsolicited command 0x${message.code.toRadixString(16)}',
      level: RadioLogLevel.debug,
    );
  }

  void _handleNotification(RadioMessage message) {
    final type = message.notification;
    switch (type) {
      case RadioNotificationType.htStatusChanged:
        htStatus = RadioHtStatus.fromMessage(message);
        if (htStatus!.isInTx) {
          lastTxAt = DateTime.now();
          _log('Radio is transmitting', level: RadioLogLevel.debug);
        }
        break;
      case RadioNotificationType.positionChange:
        final position = RadioPosition.fromMessage(message);
        lastRadioPosition = position;
        _log(
          'Radio GPS position ${position.shortLabel}',
          level: RadioLogLevel.debug,
        );
        break;
      case RadioNotificationType.dataTxd:
        lastTxAt = DateTime.now();
        _log('Radio reported data transmission complete');
        break;
      case RadioNotificationType.htChChanged:
        _log('Radio channel changed', level: RadioLogLevel.debug);
        break;
      case RadioNotificationType.bssSettingsChanged:
        _log('Radio beacon settings changed', level: RadioLogLevel.debug);
        break;
      default:
        _log(
          'Notification ${type?.label ?? 'unknown'}',
          level: RadioLogLevel.debug,
        );
        break;
    }
  }

  Future<RadioMessage?> _requestWithRetry(
    RadioOpcode opcode, {
    List<int>? payload,
    int retries = 1,
    Duration timeout = const Duration(milliseconds: 1800),
  }) async {
    for (var attempt = 0; attempt <= retries; attempt++) {
      final reply = await request(
        opcode,
        payload: payload,
        timeout: timeout,
        retries: 0,
      );
      if (reply != null) return reply;
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
    return null;
  }

  void _log(
    String message, {
    String? detail,
    RadioLogLevel level = RadioLogLevel.info,
  }) {
    if (_logs.isClosed) return;
    _logs.add(RadioLogEntry(message: message, detail: detail, level: level));
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await _stateSubscription?.cancel();
    await _dataSubscription?.cancel();
    await _notifications.close();
    await _logs.close();
    connectionState.dispose();
    await transport.disconnect();
  }
}
