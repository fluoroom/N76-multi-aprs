// Sequential multi-beacon engine.
//
// A cycle visits every target once, in order, then waits for the configured
// interval.  Each mode uses a different radio-native mechanism; see the mode
// descriptions in beacon_models.dart.

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../radio/radio_client.dart';
import '../radio/radio_models.dart';
import '../radio/radio_ops.dart';
import 'beacon_models.dart';

/// Supplies the phone position for one beacon.
///
/// [fresh] is true when the job asks for a new GPS fix for every target; the
/// provider can then bypass its cached/streamed position.
typedef BeaconPositionProvider = Future<RadioPosition?> Function({
  required bool fresh,
});

class BeaconEngine {
  BeaconEngine({
    required this.ops,
    required this.onLog,
    this.onSnapshotChanged,
    this.positionProvider,
  });

  final BeaconRadioOps ops;
  final void Function(BeaconLogEntry entry) onLog;

  /// Called with a snapshot when a session starts, and with null after a
  /// successful restore.  The controller persists it for crash recovery.
  final void Function(RadioSnapshot? snapshot)? onSnapshotChanged;
  final BeaconPositionProvider? positionProvider;

  final ValueNotifier<BeaconStatus> status = ValueNotifier(
    const BeaconStatus(),
  );

  BeaconJob? _job;
  RadioSnapshot? _snapshot;
  Timer? _ticker;
  bool _running = false;
  bool _busy = false;
  bool _suspended = false;
  bool _noFixLogged = false;
  int _cycles = 0;
  DateTime? _lastPositionTimeUtc;
  Future<void>? _cycleFuture;

  BeaconJob? get job => _job;
  RadioSnapshot? get snapshot => _snapshot;
  bool get isRunning => _running;

  Future<void> start(BeaconJob job) async {
    if (_running) throw StateError('Beacon engine is already running');
    if (job.targets.isEmpty) throw StateError('No beacon targets configured');
    if (job.mode.requiresTwoTargets && job.targets.length < 2) {
      throw StateError('Dual VFO mode needs at least two targets');
    }
    if (job.mode.usesNativeBeaconChannel &&
        job.targets.any((target) => !target.isChannel)) {
      throw StateError(
        '${job.mode.label} can only beacon saved channels. '
        'Use a VFO mode for manual frequencies.',
      );
    }
    if (job.mode == BeaconMode.nativeVfo && job.monitorChannels.length > 2) {
      throw StateError('Native + VFOs supports at most two monitor channels');
    }

    _job = job;
    _running = true;
    _suspended = false;
    _noFixLogged = false;
    _cycles = 0;
    _lastPositionTimeUtc = null;
    _set(
      running: true,
      busy: false,
      phase: BeaconPhase.preparing,
      targetIndex: 0,
      targetCount: job.targets.length,
      message: 'Reading radio configuration...',
      clearError: true,
      clearNextCycle: true,
      cycles: 0,
    );

    try {
      _snapshot = await ops.captureSnapshot(
        restoreVfos: job.mode != BeaconMode.native,
      );
      onSnapshotChanged?.call(_snapshot);
      _log('Configuration snapshot: ${_snapshot!.describe()}');
      await _prepare(job);
    } catch (error) {
      _running = false;
      _log('Could not start: $error', isError: true);
      await _tryRestore(silent: true);
      _set(
        running: false,
        busy: false,
        phase: BeaconPhase.error,
        message: 'Start failed',
        lastError: '$error',
        clearNextCycle: true,
      );
      throw RadioException('$error');
    }

    final startAt = job.beaconOnStart
        ? DateTime.now()
        : DateTime.now().add(Duration(seconds: job.intervalSeconds));
    _set(
      phase: BeaconPhase.waiting,
      nextCycleAt: startAt,
      message: job.beaconOnStart
          ? 'Starting first cycle...'
          : 'Waiting for first cycle',
    );
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(seconds: 1), _onTick);

    if (job.beaconOnStart) {
      unawaited(runCycleNow());
    }
  }

  /// Temporarily stop starting new cycles while the radio link is being
  /// rebuilt.  The current command queue is already serialized by RadioClient.
  void suspend() {
    _suspended = true;
  }

  void resume() {
    _suspended = false;
  }

  void _onTick(Timer timer) {
    if (!_running || _suspended) return;
    final next = status.value.nextCycleAt;
    if (next == null) return;
    final now = DateTime.now();
    if (!_busy && !now.isBefore(next)) {
      unawaited(runCycleNow());
    } else {
      // Refresh listeners for the countdown.
      status.value = status.value.copyWith(nextCycleAt: next);
    }
  }

  Future<void> runCycleNow() {
    if (!_running || _suspended || _busy || _job == null) {
      return Future<void>.value();
    }
    final existing = _cycleFuture;
    if (existing != null) return existing;
    final future = _runCycle().catchError((Object error, StackTrace stack) {
      _log('Cycle failed: $error', isError: true);
    });
    _cycleFuture = future;
    future.whenComplete(() {
      if (identical(_cycleFuture, future)) _cycleFuture = null;
    });
    return future;
  }

  Future<void> _runCycle() async {
    final job = _job;
    if (job == null) return;
    _busy = true;
    _set(
      busy: true,
      phase: BeaconPhase.switching,
      message: 'Starting beacon cycle',
      clearError: true,
    );
    var failures = 0;
    try {
      for (var i = 0; i < job.targets.length; i++) {
        if (!_running) break;
        final target = job.targets[i];
        _set(
          targetIndex: i,
          targetCount: job.targets.length,
          phase: BeaconPhase.switching,
          message: 'Target ${i + 1}/${job.targets.length}: ${target.label}',
        );
        try {
          await _beaconOne(job, target, i);
        } catch (error) {
          failures++;
          _log('Beacon ${target.label} failed: $error', isError: true);
          _set(lastError: '$error');
          // A disconnect should stop the cycle instead of hammering a dead
          // link with the remaining targets.
          if (!ops.isConnected) break;
        }
      }

      if (_running) {
        try {
          if (job.mode == BeaconMode.native) {
            // Native mode has only the APRS receiver, so leaving the last
            // target selected would monitor the last channel between cycles.
            _set(
              phase: BeaconPhase.switching,
              message:
                  'Monitoring first target ${job.targets.first.shortLabel}',
            );
            await ops.setBeaconChannelId(job.targets.first.channelId);
            _log(
              'Monitoring first target ${job.targets.first.shortLabel} '
              'until the next cycle',
            );
          } else if (job.mode == BeaconMode.singleVfo &&
              job.targets.isNotEmpty) {
            _set(
              phase: BeaconPhase.switching,
              message: 'Returning VFO A to ${job.targets.first.shortLabel}',
            );
            await _loadTargetToVfo(Vfo.a, job.targets.first, dualWatch: false);
          } else if (job.mode == BeaconMode.dualVfo) {
            await ops.selectVfo(Vfo.b);
          }
        } catch (error) {
          failures++;
          _log('Could not finish the cycle: $error', isError: true);
        }
      }

      _cycles++;
      final next = DateTime.now().add(Duration(seconds: job.intervalSeconds));
      _set(
        busy: false,
        phase: BeaconPhase.waiting,
        targetIndex: 0,
        cycles: _cycles,
        nextCycleAt: next,
        message: failures == 0
            ? job.mode == BeaconMode.native
                  ? 'Cycle complete; monitoring ${job.targets.first.shortLabel}'
                  : 'Cycle complete (${job.targets.length} beacons)'
            : 'Cycle finished with $failures failure(s)',
        clearError: failures == 0,
      );
    } finally {
      _busy = false;
    }
  }

  Future<void> _beaconOne(BeaconJob job, BeaconTarget target, int index) async {
    _log('Beacon $index/${job.targets.length}: ${target.label}');
    switch (job.mode) {
      case BeaconMode.native:
      case BeaconMode.nativeVfo:
        if (!target.isChannel) {
          throw RadioException('Native modes only support saved channels');
        }
        _set(
          phase: BeaconPhase.switching,
          message: 'Beacon channel ${target.shortLabel}',
        );
        await ops.setBeaconChannelId(target.channelId);
        if (!await _settle(job.settleMs)) return;
        if (!await _sendFreshPosition(job, target)) return;
        _set(
          phase: BeaconPhase.transmitting,
          message: 'Transmitting ${target.shortLabel}',
        );
        await ops.triggerBeacon();
        await _hold(job.txMs);
        break;
      case BeaconMode.singleVfo:
        _set(
          phase: BeaconPhase.switching,
          message: 'VFO A -> ${target.shortLabel}',
        );
        await _loadTargetToVfo(Vfo.a, target, dualWatch: false);
        if (!await _settle(job.settleMs)) return;
        if (!await _sendFreshPosition(job, target)) return;
        _set(
          phase: BeaconPhase.transmitting,
          message: 'Transmitting ${target.shortLabel}',
        );
        await ops.triggerBeacon();
        await _hold(job.txMs);
        break;
      case BeaconMode.dualVfo:
        final vfo = index == 0 ? Vfo.a : Vfo.b;
        _set(
          phase: BeaconPhase.switching,
          message: 'VFO ${vfo.name.toUpperCase()} -> ${target.shortLabel}',
        );
        await _loadTargetToVfo(vfo, target, dualWatch: true, select: vfo);
        if (!await _settle(job.settleMs)) return;
        if (!await _sendFreshPosition(job, target)) return;
        _set(
          phase: BeaconPhase.transmitting,
          message: 'Transmitting ${target.shortLabel}',
        );
        await ops.triggerBeacon();
        await _hold(job.txMs);
        break;
    }
  }

  Future<void> _prepare(BeaconJob job) async {
    _set(message: 'Disabling automatic location sharing');
    await ops.disableAutoShare();

    switch (job.mode) {
      case BeaconMode.native:
        // Leave the operator's VFOs exactly as they are, but start the session
        // already monitoring the first target.
        await ops.setBeaconChannelId(job.targets.first.channelId);
        break;
      case BeaconMode.nativeVfo:
        final monitors = job.monitorChannels;
        if (monitors.isEmpty) {
          _log('Native + VFOs: no monitor channels; leaving VFOs untouched');
        } else if (monitors.length == 1) {
          await _loadTargetToVfo(Vfo.a, monitors.first, dualWatch: false);
        } else {
          await _loadTargetToVfo(
            Vfo.a,
            monitors[0],
            dualWatch: true,
            select: Vfo.a,
          );
          await _loadTargetToVfo(
            Vfo.b,
            monitors[1],
            dualWatch: true,
            select: Vfo.b,
          );
          await ops.selectVfo(Vfo.a);
        }
        // The digital/APRS side follows the beacon sequence; the selected
        // VFOs above remain the simultaneous extra monitors.
        break;
      case BeaconMode.singleVfo:
        await ops.setBeaconChannelId(null);
        await _loadTargetToVfo(Vfo.a, job.targets.first, dualWatch: false);
        break;
      case BeaconMode.dualVfo:
        await ops.setBeaconChannelId(null);
        await _loadTargetToVfo(
          Vfo.a,
          job.targets[0],
          dualWatch: true,
          select: Vfo.a,
        );
        await _loadTargetToVfo(
          Vfo.b,
          job.targets[1],
          dualWatch: true,
          select: Vfo.b,
        );
        break;
    }
  }

  Future<void> _loadTargetToVfo(
    Vfo vfo,
    BeaconTarget target, {
    required bool dualWatch,
    Vfo? select,
  }) async {
    if (target.isChannel) {
      await ops.writeVfo(
        vfo,
        channelId: target.channelId,
        dualWatch: dualWatch,
        select: select,
        txPower: target.txPower,
      );
    } else {
      await ops.writeFrequencyToVfo(
        vfo,
        target.frequencyHz ?? 0,
        dualWatch: dualWatch,
        select: select,
        txPower: target.txPower,
      );
    }
  }

  /// Returns false when the engine was stopped while waiting for the fix.
  Future<bool> _sendFreshPosition(BeaconJob job, BeaconTarget target) async {
    if (!job.usePhoneGps) return true;
    final provider = positionProvider;
    if (provider == null) return true;

    if (job.freshFixPerTarget) {
      _set(
        phase: BeaconPhase.switching,
        message: 'Getting a new GPS fix for ${target.shortLabel}...',
      );
    }
    RadioPosition? position;
    try {
      position = await provider(fresh: job.freshFixPerTarget);
    } catch (error) {
      _log('Could not get a phone GPS fix: $error', isError: true);
      return _running;
    }
    if (!_running) return false;
    if (position == null) {
      if (!_noFixLogged) {
        _noFixLogged = true;
        _log(
          'No phone GPS fix yet; the radio will use its last known position',
          isError: true,
        );
      }
      return true;
    }

    _noFixLogged = false;
    final previous = _lastPositionTimeUtc;
    if (job.freshFixPerTarget &&
        previous != null &&
        !position.timeUtc.isAfter(previous)) {
      _log(
        'GPS returned no newer fix for ${target.shortLabel}; '
        'this beacon repeats the previous position',
        isError: true,
      );
    }
    _lastPositionTimeUtc = position.timeUtc;
    await ops.sendPosition(position);
    return _running;
  }

  Future<bool> _settle(int milliseconds) async {
    _set(phase: BeaconPhase.switching, message: 'Settling channel...');
    return _hold(milliseconds);
  }

  /// Waits while the engine is running. Returns false when stop() was called.
  Future<bool> _hold(int milliseconds) async {
    final end = DateTime.now().add(Duration(milliseconds: milliseconds));
    while (_running) {
      final remaining = end.difference(DateTime.now());
      if (remaining <= Duration.zero) return true;
      await Future<void>.delayed(
        remaining > const Duration(milliseconds: 200)
            ? const Duration(milliseconds: 200)
            : remaining,
      );
    }
    return false;
  }

  Future<void> stop() async {
    if (!_running && !_busy && _snapshot == null) {
      _set(
        running: false,
        busy: false,
        phase: BeaconPhase.stopped,
        message: 'Stopped',
        clearNextCycle: true,
      );
      return;
    }
    _running = false;
    _suspended = false;
    _ticker?.cancel();
    _ticker = null;

    // Wait for the actual cycle rather than a fixed deadline.  This prevents a
    // late per-target write from landing after the restore.
    final cycle = _cycleFuture;
    if (cycle != null) {
      try {
        await cycle.timeout(const Duration(seconds: 30));
      } on TimeoutException {
        _log('Cycle did not stop within 30 s; restoring anyway', isError: true);
      }
    }

    _set(
      phase: BeaconPhase.restoring,
      busy: true,
      message: 'Restoring radio configuration...',
    );
    final restore = _job?.restoreOnStop ?? true;
    final hadSnapshot = _snapshot != null;
    final restored = !restore || !hadSnapshot
        ? true
        : await _tryRestore(silent: false, enabled: true);
    _busy = false;
    final failedRestore = restore && hadSnapshot && !restored;
    _set(
      running: false,
      busy: false,
      phase: failedRestore ? BeaconPhase.error : BeaconPhase.stopped,
      message: failedRestore
          ? 'Stopped; restore failed (see log)'
          : !restore
          ? 'Stopped; radio configuration left as-is'
          : hadSnapshot
          ? 'Stopped; radio configuration restored'
          : 'Stopped',
      clearNextCycle: true,
      lastError: failedRestore ? 'Restore failed' : null,
      clearError: !failedRestore,
    );
  }

  Future<bool> _tryRestore({required bool silent, bool enabled = true}) async {
    final snapshot = _snapshot;
    if (snapshot == null || !enabled) {
      if (snapshot != null && !enabled) {
        _log('Restore disabled; snapshot kept for manual restore');
      }
      return false;
    }
    try {
      await ops.restoreSnapshot(
        snapshot,
        restoreVfos: _job?.mode != BeaconMode.native,
      );
      _snapshot = null;
      onSnapshotChanged?.call(null);
      _log('Radio configuration restored');
      return true;
    } catch (error) {
      _log('Restore failed: $error', isError: true);
      if (!silent) {
        _set(lastError: '$error');
      }
      return false;
    }
  }

  /// Re-applies mode setup after the radio reconnects or was power-cycled.
  Future<void> reapplyPreparation() async {
    final job = _job;
    if (!_running || job == null) return;
    _log('Re-applying ${job.mode.label} setup after reconnect');
    await _prepare(job);
  }

  /// Restores a snapshot kept from a previous session (or after a failed stop).
  Future<void> restoreSnapshot(RadioSnapshot snapshot) async {
    await ops.restoreSnapshot(snapshot);
    if (_snapshot == snapshot) _snapshot = null;
    onSnapshotChanged?.call(null);
    _log('Radio configuration restored from saved snapshot');
  }

  void _set({
    bool? running,
    bool? busy,
    BeaconPhase? phase,
    int? targetIndex,
    int? targetCount,
    DateTime? nextCycleAt,
    bool clearNextCycle = false,
    String? message,
    String? lastError,
    bool clearError = false,
    int? cycles,
  }) {
    status.value = status.value.copyWith(
      running: running,
      busy: busy,
      phase: phase,
      targetIndex: targetIndex,
      targetCount: targetCount,
      nextCycleAt: nextCycleAt,
      clearNextCycle: clearNextCycle,
      message: message,
      lastError: lastError,
      clearError: clearError,
      cycles: cycles,
    );
  }

  void _log(String message, {bool isError = false}) {
    onLog(BeaconLogEntry(message, isError: isError));
  }

  void dispose() {
    _ticker?.cancel();
    _ticker = null;
    _running = false;
    status.dispose();
  }
}
