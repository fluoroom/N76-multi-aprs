// Persistent user configuration.

import '../beacon/beacon_models.dart';

class AppConfig {
  const AppConfig({
    this.mode = BeaconMode.native,
    this.targets = const [],
    this.monitorChannels = const [],
    this.intervalSeconds = 60,
    this.settleMs = 1500,
    this.txMs = 3500,
    this.beaconOnStart = true,
    this.usePhoneGps = true,
    this.freshFixPerTarget = true,
    this.restoreOnStop = true,
    this.autoConnect = true,
    this.verboseLogging = true,
    this.showAllDevices = false,
    this.lastRadioId,
    this.lastRadioName,
    this.lastRadioLink,
  });

  final BeaconMode mode;
  final List<BeaconTarget> targets;
  final List<BeaconTarget> monitorChannels;
  final int intervalSeconds;
  final int settleMs;
  final int txMs;
  final bool beaconOnStart;
  final bool usePhoneGps;
  final bool freshFixPerTarget;
  final bool restoreOnStop;
  final bool autoConnect;
  final bool verboseLogging;
  final bool showAllDevices;
  final String? lastRadioId;
  final String? lastRadioName;
  final String? lastRadioLink;

  BeaconJob toJob() => BeaconJob(
    mode: mode,
    targets: List.unmodifiable(targets),
    monitorChannels: List.unmodifiable(monitorChannels),
    intervalSeconds: intervalSeconds,
    settleMs: settleMs,
    txMs: txMs,
    beaconOnStart: beaconOnStart,
    usePhoneGps: usePhoneGps,
    freshFixPerTarget: freshFixPerTarget,
    restoreOnStop: restoreOnStop,
  );

  AppConfig copyWith({
    BeaconMode? mode,
    List<BeaconTarget>? targets,
    List<BeaconTarget>? monitorChannels,
    int? intervalSeconds,
    int? settleMs,
    int? txMs,
    bool? beaconOnStart,
    bool? usePhoneGps,
    bool? freshFixPerTarget,
    bool? restoreOnStop,
    bool? autoConnect,
    bool? verboseLogging,
    bool? showAllDevices,
    String? lastRadioId,
    String? lastRadioName,
    String? lastRadioLink,
    bool clearLastRadio = false,
  }) {
    return AppConfig(
      mode: mode ?? this.mode,
      targets: targets ?? this.targets,
      monitorChannels: monitorChannels ?? this.monitorChannels,
      intervalSeconds: intervalSeconds ?? this.intervalSeconds,
      settleMs: settleMs ?? this.settleMs,
      txMs: txMs ?? this.txMs,
      beaconOnStart: beaconOnStart ?? this.beaconOnStart,
      usePhoneGps: usePhoneGps ?? this.usePhoneGps,
      freshFixPerTarget: freshFixPerTarget ?? this.freshFixPerTarget,
      restoreOnStop: restoreOnStop ?? this.restoreOnStop,
      autoConnect: autoConnect ?? this.autoConnect,
      verboseLogging: verboseLogging ?? this.verboseLogging,
      showAllDevices: showAllDevices ?? this.showAllDevices,
      lastRadioId: clearLastRadio ? null : (lastRadioId ?? this.lastRadioId),
      lastRadioName: clearLastRadio
          ? null
          : (lastRadioName ?? this.lastRadioName),
      lastRadioLink: clearLastRadio
          ? null
          : (lastRadioLink ?? this.lastRadioLink),
    );
  }

  Map<String, dynamic> toJson() => {
    'mode': mode.name,
    'targets': targets.map((target) => target.toJson()).toList(),
    'monitorChannels': monitorChannels
        .map((target) => target.toJson())
        .toList(),
    'intervalSeconds': intervalSeconds,
    'settleMs': settleMs,
    'txMs': txMs,
    'beaconOnStart': beaconOnStart,
    'usePhoneGps': usePhoneGps,
    'freshFixPerTarget': freshFixPerTarget,
    'restoreOnStop': restoreOnStop,
    'autoConnect': autoConnect,
    'verboseLogging': verboseLogging,
    'showAllDevices': showAllDevices,
    'lastRadioId': lastRadioId,
    'lastRadioName': lastRadioName,
    'lastRadioLink': lastRadioLink,
  };

  factory AppConfig.fromJson(Map<String, dynamic> json) {
    final modeName = json['mode'] as String? ?? BeaconMode.native.name;
    final mode = BeaconMode.values.firstWhere(
      (value) => value.name == modeName,
      orElse: () => BeaconMode.native,
    );
    List<BeaconTarget> targets(dynamic value) {
      if (value is! List) return const [];
      return value
          .whereType<Map>()
          .map(
            (entry) => BeaconTarget.fromJson(Map<String, dynamic>.from(entry)),
          )
          .toList();
    }

    return AppConfig(
      mode: mode,
      targets: targets(json['targets']),
      monitorChannels: targets(json['monitorChannels']),
      intervalSeconds: json['intervalSeconds'] as int? ?? 60,
      settleMs: json['settleMs'] as int? ?? 1500,
      txMs: json['txMs'] as int? ?? 3500,
      beaconOnStart: json['beaconOnStart'] as bool? ?? true,
      usePhoneGps: json['usePhoneGps'] as bool? ?? true,
      freshFixPerTarget: json['freshFixPerTarget'] as bool? ?? true,
      restoreOnStop: json['restoreOnStop'] as bool? ?? true,
      autoConnect: json['autoConnect'] as bool? ?? true,
      verboseLogging: json['verboseLogging'] as bool? ?? true,
      showAllDevices: json['showAllDevices'] as bool? ?? false,
      lastRadioId: json['lastRadioId'] as String?,
      lastRadioName: json['lastRadioName'] as String?,
      lastRadioLink: json['lastRadioLink'] as String?,
    );
  }

  String get intervalLabel {
    if (intervalSeconds % 3600 == 0) {
      return '${intervalSeconds ~/ 3600} h';
    }
    if (intervalSeconds % 60 == 0) {
      return '${intervalSeconds ~/ 60} min';
    }
    return '$intervalSeconds s';
  }
}
