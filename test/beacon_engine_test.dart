import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:n76_multi_aprs/beacon/beacon_engine.dart';
import 'package:n76_multi_aprs/beacon/beacon_models.dart';
import 'package:n76_multi_aprs/radio/radio_models.dart';
import 'package:n76_multi_aprs/radio/radio_ops.dart';

class FakeRadioOps implements BeaconRadioOps {
  final List<String> calls = [];
  final List<RadioPosition> positions = [];
  int triggers = 0;
  RadioSnapshot? restored;
  int autoShareInterval = 300;
  bool dataMode = true;
  bool connected = true;

  @override
  bool get isConnected => connected;

  @override
  Future<RadioSnapshot> captureSnapshot({bool restoreVfos = false}) async {
    calls.add('snapshot');
    return RadioSnapshot(
      settingsPayload: Uint8List(25),
      bssPayload: Uint8List(46),
      autoShareLocCh: 0,
      channelA: 3,
      channelB: 4,
      doubleChannel: 0,
      locationShareIntervalSeconds: 300,
      dataMode: true,
      restoreVfos: restoreVfos,
      takenAt: DateTime.utc(2026, 1, 1),
    );
  }

  @override
  Future<void> disableAutoShare() async {
    calls.add('auto-share-off');
    autoShareInterval = 0;
    dataMode = true;
  }

  @override
  Future<void> setBeaconChannelId(int? channelId) async {
    calls.add('beacon:${channelId ?? -1}');
  }

  @override
  Future<void> setDualWatch(bool enabled, {Vfo selected = Vfo.a}) async {
    calls.add('dual:$enabled:${selected.name}');
  }

  @override
  Future<void> selectVfo(Vfo vfo) async {
    calls.add('select:${vfo.name}');
  }

  @override
  Future<void> writeVfo(
    Vfo vfo, {
    int? channelId,
    int? frequencyHz,
    required bool dualWatch,
    Vfo? select,
    TxPower? txPower,
  }) async {
    calls.add(
      'vfo:${vfo.name}:${channelId ?? 'f$frequencyHz'}:'
      'dual=$dualWatch:sel=${select?.name ?? '-'}:'
      'tx=${txPower?.label ?? '-'}',
    );
  }

  @override
  Future<void> writeFrequencyToVfo(
    Vfo vfo,
    int frequencyHz, {
    required bool dualWatch,
    Vfo? select,
    TxPower? txPower,
  }) async {
    calls.add(
      'vfofreq:${vfo.name}:$frequencyHz:dual=$dualWatch:'
      'sel=${select?.name ?? '-'}:tx=${txPower?.label ?? '-'}',
    );
  }

  @override
  Future<void> sendPosition(RadioPosition position) async {
    calls.add('position');
    positions.add(position);
  }

  @override
  Future<void> triggerBeacon() async {
    calls.add('trigger');
    triggers++;
  }

  @override
  Future<void> restoreSnapshot(
    RadioSnapshot snapshot, {
    bool? restoreVfos,
  }) async {
    calls.add('restore:vfos=$restoreVfos');
    restored = snapshot;
  }
}

BeaconTarget channel(int id) =>
    BeaconTarget.channel(channelId: id, channelName: 'CH ${id + 1}');

BeaconJob job({
  required BeaconMode mode,
  required List<BeaconTarget> targets,
  List<BeaconTarget> monitors = const [],
  bool usePhoneGps = false,
  bool freshFixPerTarget = false,
}) {
  return BeaconJob(
    mode: mode,
    targets: targets,
    monitorChannels: monitors,
    intervalSeconds: 3600,
    settleMs: 1,
    txMs: 1,
    beaconOnStart: false,
    usePhoneGps: usePhoneGps,
    freshFixPerTarget: freshFixPerTarget,
    restoreOnStop: true,
  );
}

List<String> only(FakeRadioOps ops, String prefix) =>
    ops.calls.where((call) => call.startsWith(prefix)).toList();

void main() {
  test('mode receive capacities match the monitoring model', () {
    expect(BeaconMode.native.simultaneousReceivers, 1);
    expect(BeaconMode.singleVfo.simultaneousReceivers, 1);
    expect(BeaconMode.nativeVfo.simultaneousReceivers, 3);
    expect(BeaconMode.dualVfo.simultaneousReceivers, 2);
    expect(BeaconMode.native.returnsToFirstTarget, isTrue);
    expect(BeaconMode.singleVfo.returnsToFirstTarget, isTrue);
    expect(BeaconMode.nativeVfo.returnsToFirstTarget, isFalse);
    expect(BeaconMode.dualVfo.returnsToFirstTarget, isFalse);
  });

  test('native mode switches the radio beacon channel per target', () async {
    final ops = FakeRadioOps();
    final engine = BeaconEngine(ops: ops, onLog: (_) {});
    await engine.start(
      job(mode: BeaconMode.native, targets: [channel(4), channel(12)]),
    );
    await engine.runCycleNow();

    // First readied at start, then each target in order, then back to the
    // first target for monitoring until the next cycle.
    expect(only(ops, 'beacon:'), [
      'beacon:4',
      'beacon:4',
      'beacon:12',
      'beacon:4',
    ]);
    expect(ops.triggers, 2);
    expect(only(ops, 'vfo:'), isEmpty);
    expect(ops.autoShareInterval, 0);
    expect(ops.dataMode, isTrue);

    await engine.stop();
    expect(ops.calls.any((call) => call.startsWith('restore')), isTrue);
    expect(ops.restored, isNotNull);
    engine.dispose();
  });

  test('native + VFOs configures monitor VFOs once', () async {
    final ops = FakeRadioOps();
    final engine = BeaconEngine(ops: ops, onLog: (_) {});
    await engine.start(
      job(
        mode: BeaconMode.nativeVfo,
        targets: [channel(4), channel(12)],
        monitors: [channel(1), channel(2)],
      ),
    );
    expect(ops.calls, contains('vfo:a:1:dual=true:sel=a:tx=-'));
    expect(ops.calls, contains('vfo:b:2:dual=true:sel=b:tx=-'));
    expect(ops.calls, contains('select:a'));

    await engine.runCycleNow();
    // Native + VFOs is a simultaneous 3-RX mode: the digital channel follows
    // the beacon sequence and VFO A/B hold the extra monitors. It does not
    // park the digital channel on target 1.
    expect(only(ops, 'beacon:'), ['beacon:4', 'beacon:12']);
    expect(only(ops, 'select:'), ['select:a']);
    expect(ops.triggers, 2);
    await engine.stop();
    engine.dispose();
  });

  test(
    'VFO modes pass a target TX power override into the VFO write',
    () async {
      final ops = FakeRadioOps();
      final engine = BeaconEngine(ops: ops, onLog: (_) {});
      final target = BeaconTarget.channel(
        channelId: 4,
        channelName: 'APRS',
        txPower: TxPower.low,
      );
      await engine.start(job(mode: BeaconMode.singleVfo, targets: [target]));
      expect(ops.calls, contains('vfo:a:4:dual=false:sel=-:tx=LOW'));
      await engine.stop();
      engine.dispose();
    },
  );

  test('native + VFOs keeps dual-watch off with one monitor', () async {
    final ops = FakeRadioOps();
    final engine = BeaconEngine(ops: ops, onLog: (_) {});
    await engine.start(
      job(
        mode: BeaconMode.nativeVfo,
        targets: [channel(4)],
        monitors: [channel(1)],
      ),
    );
    expect(ops.calls, contains('vfo:a:1:dual=false:sel=-:tx=-'));
    expect(ops.calls.where((c) => c.startsWith('vfo:b')), isEmpty);
    await engine.stop();
    engine.dispose();
  });

  test(
    'single VFO loads each target and returns to the main channel',
    () async {
      final ops = FakeRadioOps();
      final frequency = BeaconTarget.frequency(hz: 145390000);
      final engine = BeaconEngine(ops: ops, onLog: (_) {});
      await engine.start(
        job(
          mode: BeaconMode.singleVfo,
          targets: [channel(4), channel(12), frequency],
        ),
      );
      expect(ops.calls, contains('beacon:-1'));
      await engine.runCycleNow();

      expect(only(ops, 'vfo:a:'), [
        'vfo:a:4:dual=false:sel=-:tx=-',
        'vfo:a:4:dual=false:sel=-:tx=-',
        'vfo:a:12:dual=false:sel=-:tx=-',
        'vfo:a:4:dual=false:sel=-:tx=-',
      ]);
      expect(only(ops, 'vfofreq:a:'), [
        'vfofreq:a:145390000:dual=false:sel=-:tx=-',
      ]);
      expect(ops.triggers, 3);
      await engine.stop();
      engine.dispose();
    },
  );

  test('dual VFO puts the third target in VFO B and stays selected', () async {
    final ops = FakeRadioOps();
    final frequency = BeaconTarget.frequency(hz: 145390000);
    final engine = BeaconEngine(ops: ops, onLog: (_) {});
    await engine.start(
      job(
        mode: BeaconMode.dualVfo,
        targets: [channel(4), channel(12), frequency],
      ),
    );
    await engine.runCycleNow();

    expect(only(ops, 'vfo:'), [
      'vfo:a:4:dual=true:sel=a:tx=-',
      'vfo:b:12:dual=true:sel=b:tx=-',
      'vfo:a:4:dual=true:sel=a:tx=-',
      'vfo:b:12:dual=true:sel=b:tx=-',
    ]);
    expect(only(ops, 'vfofreq:'), ['vfofreq:b:145390000:dual=true:sel=b:tx=-']);
    expect(ops.triggers, 3);
    expect(ops.calls.last, 'select:b');

    await engine.stop();
    engine.dispose();
  });

  test('fresh fix mode gets a new position for every target', () async {
    final ops = FakeRadioOps();
    final freshFlags = <bool>[];
    final engine = BeaconEngine(
      ops: ops,
      onLog: (_) {},
      positionProvider: ({required bool fresh}) async {
        freshFlags.add(fresh);
        final index = freshFlags.length;
        return RadioPosition(
          latitude: 40.0 + index,
          longitude: -3.0 - index,
          timeUtc: DateTime.utc(2026, 1, 1, 0, 0, index),
        );
      },
    );
    await engine.start(
      job(
        mode: BeaconMode.native,
        targets: [channel(4), channel(12), channel(20)],
        usePhoneGps: true,
        freshFixPerTarget: true,
      ),
    );
    await engine.runCycleNow();

    expect(freshFlags, [true, true, true]);
    expect(ops.positions, hasLength(3));
    expect(ops.positions.map((position) => position.latitude).toList(), [
      41.0,
      42.0,
      43.0,
    ]);
    // Every target gets its own sample, never a copy of the previous one.
    expect(
      ops.positions.map((position) => position.timeUtc).toSet(),
      hasLength(3),
    );
    await engine.stop();
    engine.dispose();
  });

  test('cached fix mode reuses the latest streamed position', () async {
    final ops = FakeRadioOps();
    final freshFlags = <bool>[];
    final fix = RadioPosition(
      latitude: 40.0,
      longitude: -3.0,
      timeUtc: DateTime.utc(2026, 1, 1),
    );
    final engine = BeaconEngine(
      ops: ops,
      onLog: (_) {},
      positionProvider: ({required bool fresh}) async {
        freshFlags.add(fresh);
        return fix;
      },
    );
    await engine.start(
      job(
        mode: BeaconMode.native,
        targets: [channel(4), channel(12)],
        usePhoneGps: true,
      ),
    );
    await engine.runCycleNow();

    expect(freshFlags, [false, false]);
    expect(ops.positions, hasLength(2));
    expect(ops.positions.every((position) => identical(position, fix)), isTrue);
    await engine.stop();
    engine.dispose();
  });

  test('stop during a slow fresh fix does not trigger the beacon', () async {
    final ops = FakeRadioOps();
    final fix = Completer<RadioPosition?>();
    final providerStarted = Completer<void>();
    final engine = BeaconEngine(
      ops: ops,
      onLog: (_) {},
      positionProvider: ({required bool fresh}) {
        providerStarted.complete();
        return fix.future;
      },
    );
    await engine.start(
      job(
        mode: BeaconMode.native,
        targets: [channel(4)],
        usePhoneGps: true,
        freshFixPerTarget: true,
      ),
    );
    final cycle = engine.runCycleNow();
    await providerStarted.future;
    final stopping = engine.stop();
    fix.complete(
      RadioPosition(
        latitude: 40.0,
        longitude: -3.0,
        timeUtc: DateTime.utc(2026, 1, 1),
      ),
    );
    await cycle;
    await stopping;

    expect(ops.triggers, 0);
    expect(ops.positions, isEmpty);
    engine.dispose();
  });

  test('stop restores the snapshot captured at start', () async {
    final ops = FakeRadioOps();
    final engine = BeaconEngine(ops: ops, onLog: (_) {});
    await engine.start(job(mode: BeaconMode.native, targets: [channel(4)]));
    await engine.stop();
    expect(ops.calls, contains('restore:vfos=false'));
    expect(ops.restored, isNotNull);
    expect(ops.restored!.channelA, 3);
    expect(ops.restored!.channelB, 4);
    expect(ops.restored!.locationShareIntervalSeconds, 300);
    expect(ops.restored!.dataMode, isTrue);
    engine.dispose();
  });

  test('rejects empty and invalid jobs', () async {
    final ops = FakeRadioOps();
    final engine = BeaconEngine(ops: ops, onLog: (_) {});
    await expectLater(
      engine.start(job(mode: BeaconMode.native, targets: const [])),
      throwsA(isA<StateError>()),
    );
    await expectLater(
      engine.start(
        job(
          mode: BeaconMode.native,
          targets: [BeaconTarget.frequency(hz: 145390000)],
        ),
      ),
      throwsA(isA<StateError>()),
    );
    await expectLater(
      engine.start(job(mode: BeaconMode.dualVfo, targets: [channel(1)])),
      throwsA(isA<StateError>()),
    );
    engine.dispose();
  });
}
