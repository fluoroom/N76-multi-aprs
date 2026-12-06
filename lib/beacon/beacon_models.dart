// Beacon configuration and runtime state.

import 'dart:convert';

import '../radio/radio_models.dart';

enum BeaconMode {
  native(
    'Radio native',
    'Beacons every target in order, then returns the radio to the first target '
        'and monitors only that channel until the next cycle. VFOs are left '
        'untouched, so order the targets by what you want to monitor.',
  ),
  nativeVfo(
    'Native + VFOs',
    'Up to three simultaneous receivers: the digital/APRS channel plus VFO A '
        'and VFO B. The digital channel follows each beacon; the VFOs hold the '
        'extra monitor channels you choose.',
  ),
  singleVfo(
    'Single VFO',
    'APRS channel = CURRENT. VFO A is switched to each beacon target and '
        'returns to the first target after the cycle, so target 1 is what you '
        'monitor between sequences.',
  ),
  dualVfo(
    'Dual VFO',
    'APRS channel = CURRENT. Two simultaneous receivers: VFO A and VFO B. '
        'VFO A stays on target 1 while VFO B cycles and remains selected at '
        'the end of the cycle.',
  );

  const BeaconMode(this.label, this.description);

  final String label;
  final String description;

  bool get supportsManualFrequency =>
      this == BeaconMode.singleVfo || this == BeaconMode.dualVfo;

  bool get usesNativeBeaconChannel =>
      this == BeaconMode.native || this == BeaconMode.nativeVfo;

  bool get requiresTwoTargets => this == BeaconMode.dualVfo;

  /// Number of receivers the mode can monitor at the same time.
  int get simultaneousReceivers => switch (this) {
    BeaconMode.native => 1,
    BeaconMode.nativeVfo => 3,
    BeaconMode.singleVfo => 1,
    BeaconMode.dualVfo => 2,
  };

  /// Short capacity/return summary shown next to the mode picker.
  String get receiveSummary => switch (this) {
    BeaconMode.native => '1 RX · returns to target 1 between cycles',
    BeaconMode.nativeVfo => '3 RX · digital + VFO A + VFO B',
    BeaconMode.singleVfo => '1 RX · VFO A returns to target 1',
    BeaconMode.dualVfo => '2 RX · VFO A + VFO B; B selected',
  };

  /// Modes that park on target 1 between beacon sequences.
  bool get returnsToFirstTarget =>
      this == BeaconMode.native || this == BeaconMode.singleVfo;
}

enum TargetKind { channel, frequency }

class BeaconTarget {
  BeaconTarget.channel({
    required this.channelId,
    required this.channelName,
    this.frequencyHz,
    this.txPower,
  }) : kind = TargetKind.channel;

  BeaconTarget.frequency({required int hz, String? name, this.txPower})
    : kind = TargetKind.frequency,
      channelId = null,
      channelName = name ?? '',
      frequencyHz = hz;

  final TargetKind kind;

  /// Zero-based protocol channel id for saved channels.
  final int? channelId;
  final String channelName;
  final int? frequencyHz;

  /// Optional forced TX power when this target is loaded into a VFO.
  /// Null keeps the saved channel's power (High for a manual frequency).
  final TxPower? txPower;

  bool get isChannel => kind == TargetKind.channel;

  String get txPowerLabel => txPower?.label ?? (isChannel ? 'CHANNEL' : 'HIGH');

  BeaconTarget withTxPower(TxPower? value) => isChannel
      ? BeaconTarget.channel(
          channelId: channelId!,
          channelName: channelName,
          frequencyHz: frequencyHz,
          txPower: value,
        )
      : BeaconTarget.frequency(
          hz: frequencyHz ?? 0,
          name: channelName,
          txPower: value,
        );

  String get label {
    if (kind == TargetKind.channel) {
      final number = channelId == null ? '?' : '${channelId! + 1}';
      final name = channelName.trim();
      return name.isEmpty ? 'CH $number' : 'CH $number · $name';
    }
    final hz = frequencyHz ?? 0;
    return '${(hz / 1000000).toStringAsFixed(4)} MHz';
  }

  String get shortLabel =>
      kind == TargetKind.channel ? 'CH ${(channelId ?? 0) + 1}' : label;

  String? get autoShareChannelError {
    if (kind == TargetKind.frequency) {
      return 'Manual frequencies need Single VFO or Dual VFO mode';
    }
    if (channelId == null || channelId! < 0 || channelId! > 254) {
      return 'Invalid channel number';
    }
    if (isVfoSlotId(channelId!)) {
      return 'Channels $kVfoChannelIdB and $kVfoChannelIdA are the hidden '
          'keypad VFO slots, not beacon channels';
    }
    return null;
  }

  Map<String, dynamic> toJson() => {
    'kind': kind.name,
    'channelId': channelId,
    'channelName': channelName,
    'frequencyHz': frequencyHz,
    'txPower': txPower?.name,
  };

  static TxPower? _txPowerFromJson(Object? raw) {
    if (raw is! String) return null;
    for (final value in TxPower.values) {
      if (value.name == raw) return value;
    }
    return null;
  }

  factory BeaconTarget.fromJson(Map<String, dynamic> json) {
    final kind = TargetKind.values.firstWhere(
      (value) => value.name == json['kind'],
      orElse: () => TargetKind.channel,
    );
    if (kind == TargetKind.frequency) {
      return BeaconTarget.frequency(
        hz: json['frequencyHz'] as int? ?? 0,
        name: json['channelName'] as String?,
        txPower: _txPowerFromJson(json['txPower']),
      );
    }
    return BeaconTarget.channel(
      channelId: json['channelId'] as int? ?? 0,
      channelName: json['channelName'] as String? ?? '',
      frequencyHz: json['frequencyHz'] as int?,
      txPower: _txPowerFromJson(json['txPower']),
    );
  }

  String encode() => jsonEncode(toJson());

  static BeaconTarget decode(String value) =>
      BeaconTarget.fromJson(jsonDecode(value) as Map<String, dynamic>);

  @override
  bool operator ==(Object other) {
    if (other is! BeaconTarget || other.kind != kind) return false;
    // Channel targets are uniquely identified by channel id.  A channel
    // added by number (no frequency) must deduplicate against the same
    // channel loaded from the radio table (with a frequency).
    if (kind == TargetKind.channel) return other.channelId == channelId;
    return other.frequencyHz == frequencyHz;
  }

  @override
  int get hashCode => kind == TargetKind.channel
      ? Object.hash(kind, channelId)
      : Object.hash(kind, frequencyHz);
}

class BeaconJob {
  BeaconJob({
    required this.mode,
    required this.targets,
    required this.monitorChannels,
    required this.intervalSeconds,
    required this.settleMs,
    required this.txMs,
    required this.beaconOnStart,
    required this.usePhoneGps,
    required this.freshFixPerTarget,
    required this.restoreOnStop,
  });

  final BeaconMode mode;
  final List<BeaconTarget> targets;

  /// Extra monitor channels for [BeaconMode.nativeVfo], max two.
  final List<BeaconTarget> monitorChannels;
  final int intervalSeconds;
  final int settleMs;
  final int txMs;
  final bool beaconOnStart;
  final bool usePhoneGps;

  /// Ask the phone GPS for a new fix before every target instead of reusing
  /// the latest streamed sample for the whole cycle.
  final bool freshFixPerTarget;
  final bool restoreOnStop;
}

enum BeaconPhase {
  idle,
  preparing,
  waiting,
  switching,
  transmitting,
  restoring,
  stopped,
  error,
}

class BeaconStatus {
  const BeaconStatus({
    this.running = false,
    this.busy = false,
    this.phase = BeaconPhase.idle,
    this.targetIndex = 0,
    this.targetCount = 0,
    this.nextCycleAt,
    this.message = 'Idle',
    this.lastError,
    this.cycles = 0,
  });

  final bool running;
  final bool busy;
  final BeaconPhase phase;
  final int targetIndex;
  final int targetCount;
  final DateTime? nextCycleAt;
  final String message;
  final String? lastError;
  final int cycles;

  BeaconStatus copyWith({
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
    return BeaconStatus(
      running: running ?? this.running,
      busy: busy ?? this.busy,
      phase: phase ?? this.phase,
      targetIndex: targetIndex ?? this.targetIndex,
      targetCount: targetCount ?? this.targetCount,
      nextCycleAt: clearNextCycle ? null : (nextCycleAt ?? this.nextCycleAt),
      message: message ?? this.message,
      lastError: clearError ? null : (lastError ?? this.lastError),
      cycles: cycles ?? this.cycles,
    );
  }

  int? get secondsToNext {
    final at = nextCycleAt;
    if (at == null) return null;
    final seconds = at.difference(DateTime.now()).inSeconds;
    return seconds < 0 ? 0 : seconds;
  }
}

class BeaconLogEntry {
  BeaconLogEntry(this.message, {this.isError = false, DateTime? time})
    : time = time ?? DateTime.now();

  final String message;
  final bool isError;
  final DateTime time;
}
