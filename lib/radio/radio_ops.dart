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

  Future<RadioSnapshot> captureSnapshot();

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
  });

  Future<void> writeFrequencyToVfo(
    Vfo vfo,
    int frequencyHz, {
    required bool dualWatch,
    Vfo? select,
  });

  Future<void> sendPosition(RadioPosition position);

  Future<void> triggerBeacon();

  Future<void> restoreSnapshot(
    RadioSnapshot snapshot, {
    bool restoreVfos = true,
  });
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
  Future<RadioSnapshot> captureSnapshot() async {
    final freshSettings = await client.refreshSettings();
    final freshBss = await client.refreshBss();
    if (freshSettings == null || freshBss == null) {
      throw RadioException('Could not read radio configuration for restore');
    }
    Uint8List? slotA;
    Uint8List? slotB;
    try {
      final channelA = await client.getChannel(kVfoChannelIdA);
      if (channelA != null && channelA.rxFrequency > 0) {
        slotA = channelA.toWritePayload();
      }
    } catch (_) {
      // Not every firmware exposes keypad VFO slots.
    }
    try {
      final channelB = await client.getChannel(kVfoChannelIdB);
      if (channelB != null && channelB.rxFrequency > 0) {
        slotB = channelB.toWritePayload();
      }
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
    final current = await client.refreshBss();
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
    final confirmed = await client.refreshBss();
    if (confirmed == null ||
        confirmed.locationShareInterval != 0 ||
        !confirmed.dataMode) {
      throw RadioException(
        'Radio did not accept auto-share=OFF with data mode ON '
        '(interval=${confirmed?.locationShareInterval}, '
        'dataMode=${confirmed?.dataMode})',
      );
    }
    debugPrint('Auto-share interval set to 0; data mode kept ON');
  }

  /// Sets the radio's native APRS beacon channel.  `null` means CURRENT.
  @override
  Future<void> setBeaconChannelId(int? channelId) async {
    final current = await client.refreshSettings();
    if (current == null) {
      throw RadioException('Could not read radio settings');
    }
    final desired = channelId == null ? 0 : channelId + 1;
    if (current.autoShareLocCh == desired) return;
    await client.writeSettings(
      RadioSettings(current.toWritePayload(autoShareLocCh: desired)),
    );
    final confirmed = await client.refreshSettings();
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
    final current = await client.refreshSettings();
    if (current == null) {
      throw RadioException('Could not read radio settings');
    }
    final desired = enabled ? selected.number : 0;
    if (current.doubleChannel == desired) return;
    await client.writeSettings(
      RadioSettings(current.toWritePayload(doubleChannel: desired)),
    );
    final confirmed = await client.refreshSettings();
    if (confirmed == null || confirmed.doubleChannel != desired) {
      throw RadioException('Radio did not change dual-watch state');
    }
  }

  @override
  Future<void> selectVfo(Vfo vfo) async {
    final current = await client.refreshSettings();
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
    await client.refreshSettings();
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
  }) async {
    int targetChannel;
    if (frequencyHz != null) {
      final slot = vfo == Vfo.a ? kVfoChannelIdA : kVfoChannelIdB;
      final existing = await client.getChannel(slot);
      final base =
          existing ??
          RadioChannel.frequency(channelId: slot, frequencyHz: frequencyHz);
      final updated = base.copyWith(
        channelId: slot,
        txFrequency: frequencyHz,
        rxFrequency: frequencyHz,
        txAtMaxPower: true,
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

    final selected = dualWatch ? (select ?? vfo).number : 0;
    var current = await client.refreshSettings();
    if (current == null) {
      throw RadioException('Could not read radio settings');
    }
    final payload = vfo == Vfo.a
        ? current.toWritePayload(
            channelA: targetChannel,
            doubleChannel: selected,
          )
        : current.toWritePayload(
            channelB: targetChannel,
            doubleChannel: selected,
          );
    await client.writeSettings(RadioSettings(payload));

    current = await client.refreshSettings();
    var committed =
        current != null &&
        (vfo == Vfo.a
            ? current.channelA == targetChannel
            : current.channelB == targetChannel);
    if (!committed && vfo == Vfo.b && dualWatch) {
      // Firmware can drop a VFO-B change while VFO A is focused. Select B in
      // the same write and try once more.
      current = await client.refreshSettings();
      if (current != null) {
        await client.writeSettings(
          RadioSettings(
            current.toWritePayload(channelB: targetChannel, doubleChannel: 2),
          ),
        );
        current = await client.refreshSettings();
        committed = current != null && current.channelB == targetChannel;
      }
    }
    if (!committed) {
      throw RadioException(
        'Radio did not commit VFO ${vfo.name.toUpperCase()} channel '
        '${targetChannel + 1}',
      );
    }
  }

  @override
  Future<void> writeFrequencyToVfo(
    Vfo vfo,
    int frequencyHz, {
    required bool dualWatch,
    Vfo? select,
  }) {
    return writeVfo(
      vfo,
      frequencyHz: frequencyHz,
      dualWatch: dualWatch,
      select: select,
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
    bool restoreVfos = true,
  }) async {
    var current = await client.refreshSettings();
    final currentBss = await client.refreshBss();
    if (current == null || currentBss == null) {
      throw RadioException('Could not read radio state for restore');
    }

    // Native mode never touches the operator's VFOs, so it must not put stale
    // snapshot values back over channels the operator changed during a session.
    // The firmware only commits the channel of the selected VFO.  Stage A and
    // B individually (selecting each in the same write) before the final write
    // puts the original VFO selection back.
    if (restoreVfos && current.channelB != snapshot.channelB) {
      await client.writeSettings(
        RadioSettings(
          current.toWritePayload(channelB: snapshot.channelB, doubleChannel: 2),
        ),
      );
      current = await client.refreshSettings() ?? current;
    }
    if (restoreVfos && current.channelA != snapshot.channelA) {
      await client.writeSettings(
        RadioSettings(
          current.toWritePayload(channelA: snapshot.channelA, doubleChannel: 1),
        ),
      );
      current = await client.refreshSettings() ?? current;
    }

    final restored = current.toWritePayload(
      channelA: restoreVfos ? snapshot.channelA : null,
      channelB: restoreVfos ? snapshot.channelB : null,
      doubleChannel: restoreVfos ? snapshot.doubleChannel : null,
      autoShareLocCh: snapshot.autoShareLocCh,
    );
    await client.writeSettings(RadioSettings(restored));
    await client.refreshSettings();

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
      await client.refreshBss();
    }

    if (restoreVfos &&
        snapshot.vfoSlotA != null &&
        snapshot.vfoSlotA!.length >= 25) {
      try {
        await client.writeChannel(RadioChannel(snapshot.vfoSlotA!));
      } catch (error) {
        debugPrint('Could not restore VFO slot A: $error');
      }
    }
    if (restoreVfos &&
        snapshot.vfoSlotB != null &&
        snapshot.vfoSlotB!.length >= 25) {
      try {
        await client.writeChannel(RadioChannel(snapshot.vfoSlotB!));
      } catch (error) {
        debugPrint('Could not restore VFO slot B: $error');
      }
    }

    final confirmedSettings = await client.refreshSettings();
    final confirmedBss = await client.refreshBss();
    if (confirmedSettings == null ||
        confirmedSettings.autoShareLocCh != snapshot.autoShareLocCh ||
        (restoreVfos &&
            (confirmedSettings.channelA != snapshot.channelA ||
                confirmedSettings.channelB != snapshot.channelB ||
                confirmedSettings.doubleChannel != snapshot.doubleChannel))) {
      throw RadioException(
        'Radio configuration restore was only partially accepted',
      );
    }
    if (confirmedBss != null &&
        (confirmedBss.locationShareInterval !=
                snapshot.locationShareIntervalSeconds ||
            confirmedBss.dataMode != snapshot.dataMode)) {
      throw RadioException('Radio signaling settings did not restore');
    }
  }
}
