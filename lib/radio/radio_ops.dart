// Radio operations used by the beacon engine.  Every settings write re-reads
// the current block first, so unrelated user changes are preserved.

import 'package:flutter/foundation.dart';

import 'radio_client.dart';
import 'radio_models.dart';

enum Vfo {
  a(1),
  b(2);

  const Vfo(this.number);

  final int number;
}

/// The subset of radio operations the beacon engine needs.  Keeping this
/// abstract makes the sequencing testable without a physical radio.
abstract class BeaconRadioOps {
  bool get isConnected;

  Future<RadioSnapshot> captureSnapshot({bool restoreVfos = false});

  Future<void> disableAutoShare();

  Future<void> setBeaconChannelId(int? channelId);

  Future<void> setDualWatch(bool enabled, {Vfo selected});

  Future<void> selectVfo(Vfo vfo);

  Future<void> writeVfo(
    Vfo vfo, {
    int? channelId,
    int? frequencyHz,
    required bool dualWatch,
    Vfo? select,
    TxPower? txPower,
  });

  Future<void> writeFrequencyToVfo(
    Vfo vfo,
    int frequencyHz, {
    required bool dualWatch,
    Vfo? select,
    TxPower? txPower,
  });

  Future<void> sendPosition(RadioPosition position);

  Future<void> triggerBeacon();

  Future<void> restoreSnapshot(RadioSnapshot snapshot, {bool? restoreVfos});
}

class RadioOps implements BeaconRadioOps {
  RadioOps(this.client);

  final RadioClient client;

  @override
  bool get isConnected => client.isConnected;

  RadioSettings get settings {
    final value = client.settings;
    if (value == null) throw RadioException('Radio settings are not loaded');
    return value;
  }

  RadioBssSettings get bss {
    final value = client.bssSettings;
    if (value == null) throw RadioException('Beacon settings are not loaded');
    return value;
  }

  @override
  Future<RadioSnapshot> captureSnapshot({bool restoreVfos = false}) async {
    final freshSettings = await client.readSettingsStrict();
    final freshBss = await client.readBssStrict();
    if (freshSettings == null || freshBss == null) {
      throw RadioException('Could not read radio configuration for restore');
    }
    Uint8List? slotA;
    Uint8List? slotB;
    try {
      final channelA = await client.readChannelFresh(kVfoChannelIdA);
      if (channelA != null) slotA = channelA.toWritePayload();
    } catch (_) {
      // Not every firmware exposes keypad VFO slots.
    }
    try {
      final channelB = await client.readChannelFresh(kVfoChannelIdB);
      if (channelB != null) slotB = channelB.toWritePayload();
    } catch (_) {
      // Ignore.
    }
    return RadioSnapshot(
      settingsPayload: Uint8List.fromList(freshSettings.payload),
      bssPayload: Uint8List.fromList(freshBss.payload),
      autoShareLocCh: freshSettings.autoShareLocCh,
      channelA: freshSettings.channelA,
      channelB: freshSettings.channelB,
      doubleChannel: freshSettings.doubleChannel,
      locationShareIntervalSeconds: freshBss.locationShareInterval,
      dataMode: freshBss.dataMode,
      restoreVfos: restoreVfos,
      takenAt: DateTime.now(),
      vfoSlotA: slotA,
      vfoSlotB: slotB,
      radioId: client.connectedDevice?.id,
      radioName: client.connectedDevice?.name,
    );
  }

  /// Disables automatic location sharing by setting the radio's share
  /// interval to zero.  Data mode (the radio's APRS/digital mode) is left ON;
  /// those are separate settings.
  @override
  Future<void> disableAutoShare() async {
    final current = await client.readBssStrict();
    if (current == null) {
      throw RadioException('Could not read signaling settings');
    }
    if (current.locationShareInterval == 0 && current.dataMode) {
      debugPrint('Auto-share interval already 0; data mode is on');
      return;
    }
    await client.writeBss(
      RadioBssSettings(
        current.toWritePayload(dataMode: true, autoShareIntervalSeconds: 0),
      ),
    );
    final confirmed = await client.readBssStrict();
    if (confirmed == null ||
        confirmed.locationShareInterval != 0 ||
        !confirmed.dataMode ||
        confirmed.sendPosition != current.sendPosition) {
      throw RadioException(
        'Radio did not accept auto-share=OFF with data mode ON '
        '(interval=${confirmed?.locationShareInterval}, '
        'dataMode=${confirmed?.dataMode}, '
        'location=${confirmed?.sendPosition})',
      );
    }
    debugPrint('Auto-share interval set to 0; data mode kept ON');
  }

  /// Sets the radio's native APRS beacon channel.  `null` means CURRENT.
  @override
  Future<void> setBeaconChannelId(int? channelId) async {
    if (channelId != null && isVfoSlotId(channelId)) {
      throw RadioException(
        'Channel ${channelId + 1} is a hidden keypad VFO slot, not an APRS '
        'beacon channel',
      );
    }
    final current = await client.readSettingsStrict();
    if (current == null) {
      throw RadioException('Could not read radio settings');
    }
    final desired = channelId == null ? 0 : channelId + 1;
    if (current.autoShareLocCh == desired) return;
    await client.writeSettings(
      RadioSettings(current.toWritePayload(autoShareLocCh: desired)),
    );
    final confirmed = await client.readSettingsStrict();
    if (confirmed == null || confirmed.autoShareLocCh != desired) {
      throw RadioException(
        'Radio did not accept beacon channel ${channelId == null ? 'CURRENT' : channelId + 1}',
      );
    }
    debugPrint(
      'Beacon channel -> ${channelId == null ? 'CURRENT' : 'CH ${channelId + 1}'}',
    );
  }

  @override
  Future<void> setDualWatch(bool enabled, {Vfo selected = Vfo.a}) async {
    final current = await client.readSettingsStrict();
    if (current == null) {
      throw RadioException('Could not read radio settings');
    }
    final desired = enabled ? selected.number : 0;
    if (current.doubleChannel == desired) return;
    await client.writeSettings(
      RadioSettings(current.toWritePayload(doubleChannel: desired)),
    );
    final confirmed = await client.readSettingsStrict();
    if (confirmed == null || confirmed.doubleChannel != desired) {
      throw RadioException('Radio did not change dual-watch state');
    }
  }

  @override
  Future<void> selectVfo(Vfo vfo) async {
    final current = await client.readSettingsStrict();
    if (current == null) {
      throw RadioException('Could not read radio settings');
    }
    if (current.doubleChannel == 0) {
      await setDualWatch(true, selected: vfo);
      return;
    }
    if (current.doubleChannel == vfo.number) return;
    await client.writeSettings(
      RadioSettings(current.toWritePayload(doubleChannel: vfo.number)),
    );
    final confirmed = await client.readSettingsStrict();
    if (confirmed == null || confirmed.doubleChannel != vfo.number) {
      throw RadioException(
        'Radio did not select VFO ${vfo.name.toUpperCase()}',
      );
    }
  }

  /// Loads a saved channel or a manual frequency into VFO A or B.
  ///
  /// [dualWatch] must be false for single-VFO mode.  In dual-watch mode the
  /// radio only commits the channel of the selected VFO, so [select] defaults
  /// to the VFO being written.
  @override
  Future<void> writeVfo(
    Vfo vfo, {
    int? channelId,
    int? frequencyHz,
    required bool dualWatch,
    Vfo? select,
    TxPower? txPower,
  }) async {
    int targetChannel;
    if (channelId != null && isVfoSlotId(channelId)) {
      throw RadioException(
        'Channel ${channelId + 1} is a hidden keypad VFO slot, not a saved '
        'channel',
      );
    }
    if (frequencyHz != null) {
      final version = client.devInfo?.softwareVersion ?? 0;
      if (version != 0 && version < 97) {
        throw RadioException(
          'Manual-frequency VFOs require VR-N76 firmware 97 or newer',
        );
      }
      final slot = vfo == Vfo.a ? kVfoChannelIdA : kVfoChannelIdB;
      final existing = await client.getChannel(slot);
      final base =
          existing ??
          RadioChannel.frequency(channelId: slot, frequencyHz: frequencyHz);
      final updated = base.copyWith(
        channelId: slot,
        txFrequency: frequencyHz,
        rxFrequency: frequencyHz,
        txPower: txPower ?? TxPower.high,
        txDisabled: false,
        mute: false,
      );
      await client.writeChannel(updated);
      targetChannel = slot;
    } else if (channelId != null) {
      targetChannel = channelId;
    } else {
      throw ArgumentError('writeVfo needs a channelId or frequencyHz');
    }

    // Power forcing is opt-in per target.  A null override leaves the radio's
    // current per-VFO TX power untouched; forced values are deliberately not
    // snapshotted or restored.
    final selected = dualWatch ? (select ?? vfo).number : 0;
    var current = await client.readSettingsStrict();
    if (current == null) {
      throw RadioException('Could not read radio settings');
    }
    final payload = vfo == Vfo.a
        ? current.toWritePayload(
            channelA: targetChannel,
            doubleChannel: selected,
            vfoPowerA: txPower,
          )
        : current.toWritePayload(
            channelB: targetChannel,
            doubleChannel: selected,
            vfoPowerB: txPower,
          );
    await client.writeSettings(RadioSettings(payload));

    current = await client.readSettingsStrict();
    var committed =
        current != null &&
        (vfo == Vfo.a
            ? current.channelA == targetChannel
            : current.channelB == targetChannel);
    if (!committed && vfo == Vfo.b && dualWatch) {
      // Firmware can drop a VFO-B change while VFO A is focused. Select B in
      // the same write and try once more.
      current = await client.readSettingsStrict();
      if (current != null) {
        await client.writeSettings(
          RadioSettings(
            current.toWritePayload(
              channelB: targetChannel,
              doubleChannel: 2,
              vfoPowerB: txPower,
            ),
          ),
        );
        current = await client.readSettingsStrict();
        committed = current != null && current.channelB == targetChannel;
      }
    }
    if (!committed) {
      throw RadioException(
        'Radio did not commit VFO ${vfo.name.toUpperCase()} channel '
        '${targetChannel + 1}',
      );
    }
    if (txPower != null) {
      final actual = vfo == Vfo.a ? current?.vfoPowerA : current?.vfoPowerB;
      if (actual != txPower) {
        throw RadioException(
          'Radio did not accept TX power ${txPower.label} on VFO '
          '${vfo.name.toUpperCase()}',
        );
      }
    }
  }

  @override
  Future<void> writeFrequencyToVfo(
    Vfo vfo,
    int frequencyHz, {
    required bool dualWatch,
    Vfo? select,
    TxPower? txPower,
  }) {
    return writeVfo(
      vfo,
      frequencyHz: frequencyHz,
      dualWatch: dualWatch,
      select: select,
      txPower: txPower,
    );
  }

  @override
  Future<void> sendPosition(RadioPosition position) =>
      client.sendPosition(position);

  @override
  Future<void> triggerBeacon() => client.triggerNativeBeacon();

  /// Restores the fields this app changes, without clobbering APRS data the
  /// user edited in the radio meanwhile.
  @override
  Future<void> restoreSnapshot(
    RadioSnapshot snapshot, {
    bool? restoreVfos,
  }) async {
    final restoreVfoFields = restoreVfos ?? snapshot.restoreVfos;
    var current = await client.readSettingsStrict();
    final currentBss = await client.readBssStrict();
    if (current == null || currentBss == null) {
      throw RadioException('Could not read radio state for restore');
    }

    // Native mode never touches the operator's VFOs, so it must not put stale
    // snapshot values back over channels the operator changed during a session.
    // The firmware only commits the channel of the selected VFO.  Stage A and
    // B individually (selecting each in the same write) before the final write
    // puts the original VFO selection back.
    if (restoreVfoFields && current.channelB != snapshot.channelB) {
      await client.writeSettings(
        RadioSettings(
          current.toWritePayload(channelB: snapshot.channelB, doubleChannel: 2),
        ),
      );
      current = await client.readSettingsStrict() ?? current;
    }
    if (restoreVfoFields && current.channelA != snapshot.channelA) {
      await client.writeSettings(
        RadioSettings(
          current.toWritePayload(channelA: snapshot.channelA, doubleChannel: 1),
        ),
      );
      current = await client.readSettingsStrict() ?? current;
    }

    // Restore the hidden keypad memories before the final settings write
    // selects them, otherwise firmware that loads a VFO on selection can keep
    // showing the session frequency until the next reselect/power cycle.
    if (restoreVfoFields &&
        snapshot.vfoSlotA != null &&
        snapshot.vfoSlotA!.length >= 25) {
      await client.writeChannel(RadioChannel(snapshot.vfoSlotA!));
    }
    if (restoreVfoFields &&
        snapshot.vfoSlotB != null &&
        snapshot.vfoSlotB!.length >= 25) {
      await client.writeChannel(RadioChannel(snapshot.vfoSlotB!));
    }

    final restored = current.toWritePayload(
      channelA: restoreVfoFields ? snapshot.channelA : null,
      channelB: restoreVfoFields ? snapshot.channelB : null,
      doubleChannel: restoreVfoFields ? snapshot.doubleChannel : null,
      autoShareLocCh: snapshot.autoShareLocCh,
    );
    await client.writeSettings(RadioSettings(restored));
    await client.readSettingsStrict();

    if (currentBss.locationShareInterval !=
            snapshot.locationShareIntervalSeconds ||
        currentBss.dataMode != snapshot.dataMode) {
      await client.writeBss(
        RadioBssSettings(
          currentBss.toWritePayload(
            dataMode: snapshot.dataMode,
            autoShareIntervalSeconds: snapshot.locationShareIntervalSeconds,
          ),
        ),
      );
      await client.readBssStrict();
    }

    final confirmedSettings = await client.readSettingsStrict();
    final confirmedBss = await client.readBssStrict();
    if (confirmedSettings == null ||
        confirmedSettings.autoShareLocCh != snapshot.autoShareLocCh ||
        (restoreVfoFields &&
            (confirmedSettings.channelA != snapshot.channelA ||
                confirmedSettings.channelB != snapshot.channelB ||
                confirmedSettings.doubleChannel != snapshot.doubleChannel))) {
      throw RadioException(
        'Radio configuration restore was only partially accepted',
      );
    }
    if (confirmedBss == null ||
        confirmedBss.locationShareInterval !=
            snapshot.locationShareIntervalSeconds ||
        confirmedBss.dataMode != snapshot.dataMode) {
      throw RadioException('Radio signaling settings did not restore');
    }
  }
}
