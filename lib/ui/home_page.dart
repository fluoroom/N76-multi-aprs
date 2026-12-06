import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';

import '../app/app_controller.dart';
import '../app/theme.dart';
import '../beacon/beacon_models.dart';
import '../ui/logs_page.dart';
import '../ui/radio_page.dart';
import '../ui/settings_page.dart';
import '../ui/targets_page.dart';
import '../ui/widgets.dart';

class HomePage extends StatelessWidget {
  const HomePage({super.key, required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final status = controller.beaconStatus;
        return Scaffold(
          appBar: AppBar(
            titleSpacing: 18,
            title: Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [kAccent, Color(0xFF1B8F86)],
                    ),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(
                    Icons.settings_input_antenna,
                    color: kBackground,
                    size: 19,
                  ),
                ),
                const SizedBox(width: 9),
                const Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'N76 MULTI APRS',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 18),
                    ),
                    Text(
                      'BEACON SEQUENCER',
                      style: TextStyle(
                        fontSize: 8.5,
                        letterSpacing: 2.2,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF6F8793),
                      ),
                    ),
                  ],
                ),
              ],
            ),
            actions: [
              IconButton(
                tooltip: 'Radio',
                onPressed: () => _openRadio(context),
                icon: Icon(
                  controller.isConnected
                      ? Icons.bluetooth_connected
                      : Icons.bluetooth,
                  color: controller.isConnected
                      ? kAccent
                      : const Color(0xFF8A9BA5),
                ),
              ),
              IconButton(
                tooltip: 'Logs',
                onPressed: () => _openLogs(context),
                icon: const Icon(Icons.article_outlined),
              ),
              IconButton(
                tooltip: 'Settings',
                onPressed: () => _openSettings(context),
                icon: const Icon(Icons.tune),
              ),
              const SizedBox(width: 6),
            ],
          ),
          body: !controller.initialized
              ? const Center(child: CircularProgressIndicator())
              : ListView(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
                  children: [
                    _HeroCard(
                      controller: controller,
                      onConnect: () => _openRadio(context),
                    ),
                    if (controller.pendingSnapshot != null) ...[
                      const SizedBox(height: 12),
                      _SnapshotBanner(
                        controller: controller,
                        onRestore: () => _restoreSnapshot(context),
                      ),
                    ],
                    if (controller.connectionError != null) ...[
                      const SizedBox(height: 12),
                      _ErrorBanner(message: controller.connectionError!),
                    ],
                    const SizedBox(height: 14),
                    _ModeCard(
                      controller: controller,
                      onEditTargets: () => _openTargets(context),
                    ),
                    const SizedBox(height: 14),
                    _TargetsCard(
                      controller: controller,
                      onEdit: () => _openTargets(context),
                    ),
                    const SizedBox(height: 14),
                    _ScheduleCard(
                      controller: controller,
                      status: status,
                      onEdit: () => _openSettings(context),
                    ),
                    const SizedBox(height: 14),
                    _GpsCard(controller: controller),
                    const SizedBox(height: 18),
                    _StartPanel(
                      controller: controller,
                      status: status,
                      onStart: () => _start(context),
                      onStop: () => _stop(context),
                      onTest: () => _test(context),
                      onConnect: () => _openRadio(context),
                    ),
                    const SizedBox(height: 16),
                    _LogPreview(
                      controller: controller,
                      onOpen: () => _openLogs(context),
                    ),
                  ],
                ),
        );
      },
    );
  }

  Future<void> _openRadio(BuildContext context) => Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => RadioPage(controller: controller)),
  );

  Future<void> _openTargets(BuildContext context) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => TargetsPage(controller: controller),
    ),
  );

  Future<void> _openSettings(BuildContext context) => Navigator.of(context)
      .push(
        MaterialPageRoute<void>(
          builder: (_) => SettingsPage(controller: controller),
        ),
      );

  Future<void> _openLogs(BuildContext context) => Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => LogsPage(controller: controller)),
  );

  Future<void> _start(BuildContext context) async {
    final error = await controller.startBeaconing();
    if (!context.mounted) return;
    if (error != null) showErrorSnack(context, error);
  }

  Future<void> _stop(BuildContext context) async {
    await controller.stopBeaconing();
    if (!context.mounted) return;
    showInfoSnack(context, 'Multi-beacon stopped');
  }

  Future<void> _test(BuildContext context) async {
    final error = await controller.testBeacon();
    if (!context.mounted) return;
    if (error == null) {
      showInfoSnack(context, 'Native beacon trigger sent');
    } else {
      showErrorSnack(context, error);
    }
  }

  Future<void> _restoreSnapshot(BuildContext context) async {
    final error = await controller.restorePendingSnapshot();
    if (!context.mounted) return;
    if (error == null) {
      showInfoSnack(context, 'Radio configuration restored');
    } else {
      showErrorSnack(context, error);
    }
  }
}

class _HeroCard extends StatelessWidget {
  const _HeroCard({required this.controller, required this.onConnect});

  final AppController controller;
  final VoidCallback onConnect;

  @override
  Widget build(BuildContext context) {
    final connected = controller.isConnected;
    final device = controller.connectedDevice;
    final info = controller.devInfo;
    final battery = controller.battery?.percent;
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(26),
        border: Border.all(
          color: connected
              ? kAccent.withValues(alpha: 0.32)
              : const Color(0x18FFFFFF),
        ),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: connected
              ? const [Color(0xFF0C2B2B), Color(0xFF101C22)]
              : const [Color(0xFF111C23), Color(0xFF0B1319)],
        ),
      ),
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _PulseDot(active: connected),
              const SizedBox(width: 8),
              StatusPill(
                label: connected ? 'RADIO LINK UP' : 'RADIO OFFLINE',
                color: connected ? kAccent : const Color(0xFF93A2AA),
                icon: connected
                    ? Icons.bluetooth_connected
                    : Icons.bluetooth_disabled,
                compact: true,
              ),
              const Spacer(),
              if (connected && battery != null)
                StatusPill(
                  label: '$battery%',
                  color: battery > 25 ? kAccent : kAmber,
                  icon: Icons.battery_std,
                  compact: true,
                ),
            ],
          ),
          const SizedBox(height: 16),
          Text(
            connected
                ? (info?.modelName ?? device?.name ?? 'Radio')
                : 'No radio connected',
            style: const TextStyle(
              fontSize: 26,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.7,
              height: 1.05,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            connected
                ? '${device?.name ?? ''}  ·  firmware ${info?.firmwareLabel ?? '?'}'
                : 'Pair the VR-N76 once in Android Bluetooth settings, then connect here.',
            style: const TextStyle(
              color: Color(0xFF9AB0BA),
              fontSize: 12.5,
              height: 1.4,
            ),
          ),
          if (connected) ...[
            const SizedBox(height: 14),
            Wrap(
              spacing: 18,
              runSpacing: 10,
              children: [
                MiniStat(
                  label: 'CHANNELS',
                  value: '${controller.channels.length}',
                  icon: Icons.memory,
                ),
                MiniStat(
                  label: 'CURRENT CH',
                  value: controller.htStatus == null
                      ? '—'
                      : 'CH ${controller.htStatus!.currentChannelId + 1}',
                  icon: Icons.radio,
                ),
                MiniStat(
                  label: 'DATA MODE',
                  value: (controller.bss?.dataMode ?? false) ? 'ON' : 'OFF',
                  icon: Icons.settings_input_antenna,
                  color: (controller.bss?.dataMode ?? false) ? kAccent : kAmber,
                ),
                MiniStat(
                  label: 'AUTO SHARE',
                  value: controller.bss == null
                      ? '—'
                      : controller.bss!.locationShareInterval == 0
                      ? 'OFF'
                      : '${controller.bss!.locationShareInterval}s',
                  icon: Icons.share_location,
                  color: (controller.bss?.locationShareInterval ?? 1) == 0
                      ? kAccent
                      : kAmber,
                ),
              ],
            ),
          ] else ...[
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: onConnect,
              icon: const Icon(Icons.bluetooth_searching),
              label: const Text('Connect radio'),
            ),
          ],
        ],
      ),
    );
  }
}

class _PulseDot extends StatelessWidget {
  const _PulseDot({required this.active});

  final bool active;

  @override
  Widget build(BuildContext context) {
    final color = active ? kAccent : const Color(0xFF67777F);
    return Container(
      width: 9,
      height: 9,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: color,
        boxShadow: active
            ? [BoxShadow(color: color.withValues(alpha: 0.55), blurRadius: 9)]
            : null,
      ),
    );
  }
}

class _ModeCard extends StatelessWidget {
  const _ModeCard({required this.controller, required this.onEditTargets});

  final AppController controller;
  final VoidCallback onEditTargets;

  @override
  Widget build(BuildContext context) {
    final mode = controller.config.mode;
    final warning =
        mode.usesNativeBeaconChannel &&
        controller.config.targets.any((target) => !target.isChannel);
    return SectionCard(
      title: 'Sequencing mode',
      subtitle: 'How the app moves the radio between beacon channels.',
      trailing: StatusPill(
        label: mode == BeaconMode.native
            ? 'NATIVE'
            : mode == BeaconMode.nativeVfo
            ? 'NATIVE + VFO'
            : mode == BeaconMode.singleVfo
            ? '1 VFO'
            : '2 VFO',
        color: kAmber,
        compact: true,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              color: kSurfaceHigh,
              borderRadius: BorderRadius.circular(14),
            ),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<BeaconMode>(
                value: mode,
                isExpanded: true,
                borderRadius: BorderRadius.circular(16),
                dropdownColor: kSurfaceHigh,
                items: BeaconMode.values
                    .map(
                      (value) => DropdownMenuItem(
                        value: value,
                        child: Text(
                          value.label,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    )
                    .toList(),
                onChanged: controller.sessionBusy
                    ? null
                    : (value) {
                        if (value != null) controller.setMode(value);
                      },
              ),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            mode.description,
            style: const TextStyle(
              color: Color(0xFF98AAB4),
              fontSize: 12,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 7),
          Text(
            mode.receiveSummary,
            style: const TextStyle(
              color: kAccent,
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
          if (warning) ...[
            const SizedBox(height: 10),
            const Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.warning_amber, size: 16, color: kAmber),
                SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Native modes only beacon saved channels. Switch to a VFO '
                    'mode to use manual frequencies.',
                    style: TextStyle(
                      color: kAmber,
                      fontSize: 11.5,
                      height: 1.35,
                    ),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 6),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: controller.sessionBusy ? null : onEditTargets,
              icon: const Icon(Icons.tune, size: 18),
              label: const Text('Edit targets'),
            ),
          ),
        ],
      ),
    );
  }
}

class _TargetsCard extends StatelessWidget {
  const _TargetsCard({required this.controller, required this.onEdit});

  final AppController controller;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final targets = controller.config.targets;
    return SectionCard(
      title: 'Beacon targets',
      subtitle: targets.isEmpty
          ? 'Add the channels or frequencies to visit in order.'
          : '${targets.length} target${targets.length == 1 ? '' : 's'} · one beacon each per cycle',
      trailing: TextButton(onPressed: onEdit, child: const Text('Add')),
      child: Column(
        children: [
          if (targets.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 22),
              decoration: BoxDecoration(
                color: kSurfaceHigh,
                borderRadius: BorderRadius.circular(16),
              ),
              child: const Column(
                children: [
                  Icon(Icons.playlist_add, color: Color(0xFF6C818C), size: 28),
                  SizedBox(height: 8),
                  Text(
                    'No targets yet',
                    style: TextStyle(
                      color: Color(0xFF93A5AE),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            )
          else
            ...List.generate(targets.length, (index) {
              final target = targets[index];
              final active =
                  controller.beaconStatus.busy &&
                  controller.beaconStatus.targetIndex == index;
              return _TargetTile(
                index: index,
                target: target,
                active: active,
                controller: controller,
                onEdit: onEdit,
              );
            }),
          if (targets.isNotEmpty) ...[
            const SizedBox(height: 10),
            _MonitorNote(mode: controller.config.mode),
          ],
          if (controller.config.mode == BeaconMode.nativeVfo) ...[
            const SizedBox(height: 10),
            _MonitorSummary(controller: controller, onEdit: onEdit),
          ],
        ],
      ),
    );
  }
}

class _MonitorNote extends StatelessWidget {
  const _MonitorNote({required this.mode});

  final BeaconMode mode;

  @override
  Widget build(BuildContext context) {
    final warning = mode.returnsToFirstTarget;
    final color = warning ? kAmber : kAccent;
    final text = switch (mode) {
      BeaconMode.native =>
        'Only target 1 (top) is monitored between cycles. Order matters: put '
            'the channel you want to hear first.',
      BeaconMode.singleVfo =>
        'One receiver: VFO A returns to target 1 after each cycle. Order '
            'matters for what you hear while waiting.',
      BeaconMode.nativeVfo =>
        'Three simultaneous receivers: digital/APRS + VFO A + VFO B. The '
            'digital side follows the beacon sequence; the VFOs stay on the '
            'monitor channels you choose below.',
      BeaconMode.dualVfo =>
        'Two simultaneous receivers: VFO A stays on target 1 while VFO B '
            'cycles. VFO B is selected between cycles.',
    };
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            warning ? Icons.visibility_outlined : Icons.groups_outlined,
            size: 16,
            color: color,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 11.5,
                color: warning
                    ? const Color(0xFFD9C79A)
                    : const Color(0xFF9FD8D0),
                height: 1.35,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TargetTile extends StatelessWidget {
  const _TargetTile({
    required this.index,
    required this.target,
    required this.active,
    required this.controller,
    required this.onEdit,
  });

  final int index;
  final BeaconTarget target;
  final bool active;
  final AppController controller;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final mode = controller.config.mode;
    final native = mode.usesNativeBeaconChannel;
    final monitorTag = index == 0
        ? switch (mode) {
            BeaconMode.native ||
            BeaconMode.singleVfo => ' · monitored between cycles',
            BeaconMode.dualVfo => ' · VFO A monitor',
            BeaconMode.nativeVfo => '',
          }
        : '';
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(10, 8, 4, 8),
      decoration: BoxDecoration(
        color: active ? kAccent.withValues(alpha: 0.10) : kSurfaceHigh,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(
          color: active ? kAccent.withValues(alpha: 0.4) : Colors.transparent,
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 28,
            height: 28,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: active ? kAccent : const Color(0xFF22323C),
              borderRadius: BorderRadius.circular(9),
            ),
            child: Text(
              '${index + 1}',
              style: TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 12,
                color: active ? kBackground : const Color(0xFFB7C6CE),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  target.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  target.isChannel
                      ? native
                            ? 'Native beacon channel ${target.channelName.isEmpty ? '' : '· ${target.channelName}'}$monitorTag'
                            : 'Saved channel$monitorTag'
                      : 'Manual frequency',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xFF81949E),
                    fontSize: 10.5,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: 'Move up',
            onPressed: index == 0 || controller.sessionBusy
                ? null
                : () => controller.moveTarget(index, index - 1),
            icon: const Icon(Icons.keyboard_arrow_up, size: 19),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: 'Remove',
            onPressed: controller.sessionBusy
                ? null
                : () => controller.removeTargetAt(index),
            icon: const Icon(Icons.close, size: 18),
          ),
        ],
      ),
    );
  }
}

class _MonitorSummary extends StatelessWidget {
  const _MonitorSummary({required this.controller, required this.onEdit});

  final AppController controller;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final monitors = controller.config.monitorChannels;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: kSurfaceHigh,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          const Icon(Icons.visibility_outlined, size: 16, color: kAmber),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              monitors.isEmpty
                  ? 'No extra VFO monitors'
                  : 'VFO ${monitors.length == 1 ? 'A' : 'A+B'}: ${monitors.map((e) => e.shortLabel).join(', ')}',
              style: const TextStyle(fontSize: 11.5, color: Color(0xFFA9BAC3)),
            ),
          ),
          TextButton(onPressed: onEdit, child: const Text('Set')),
        ],
      ),
    );
  }
}

class _ScheduleCard extends StatelessWidget {
  const _ScheduleCard({
    required this.controller,
    required this.status,
    required this.onEdit,
  });

  final AppController controller;
  final BeaconStatus status;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final seconds = status.secondsToNext;
    return SectionCard(
      title: 'Schedule',
      subtitle: switch (controller.config.mode) {
        BeaconMode.native =>
          'Each cycle beacons every target once, then returns to target 1 '
              'for monitoring.',
        BeaconMode.singleVfo =>
          'Each cycle beacons every target once; VFO A returns to target 1.',
        BeaconMode.nativeVfo =>
          'Digital/APRS follows each beacon while VFO A/B keep their monitors.',
        BeaconMode.dualVfo =>
          'VFO A stays on target 1; VFO B cycles and stays selected.',
      },
      trailing: StatusPill(
        label: controller.isBeaconing ? 'ARMED' : 'IDLE',
        color: controller.isBeaconing ? kAccent : const Color(0xFF7C8C95),
        compact: true,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: _ScheduleStat(
                  label: 'INTERVAL',
                  value: controller.config.intervalLabel,
                  icon: Icons.timer_outlined,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _ScheduleStat(
                  label: 'NEXT CYCLE',
                  value: controller.isBeaconing
                      ? seconds == null
                            ? '—'
                            : '${seconds}s'
                      : '—',
                  icon: Icons.hourglass_bottom,
                ),
              ),
              IconButton(
                onPressed: onEdit,
                icon: const Icon(Icons.edit_outlined, size: 19),
              ),
            ],
          ),
          if (controller.isBeaconing && status.busy) ...[
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: status.targetCount == 0
                    ? null
                    : (status.targetIndex + 1) / status.targetCount,
                minHeight: 5,
                backgroundColor: kSurfaceHigh,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ScheduleStat extends StatelessWidget {
  const _ScheduleStat({
    required this.label,
    required this.value,
    required this.icon,
  });

  final String label;
  final String value;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: kSurfaceHigh,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Icon(icon, size: 17, color: kAccent),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: const TextStyle(
                  fontSize: 9,
                  letterSpacing: 1.1,
                  color: Color(0xFF778B96),
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                value,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _GpsCard extends StatelessWidget {
  const _GpsCard({required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final fix = controller.lastFix;
    final age = fix == null
        ? null
        : DateTime.now().difference(fix.timestamp.toLocal());
    final stale = age == null || age.inSeconds > 30;
    return SectionCard(
      title: 'Position source',
      subtitle: !controller.config.usePhoneGps
          ? 'Phone GPS is off; the radio uses its own position.'
          : controller.config.freshFixPerTarget
          ? 'A new phone GPS fix is acquired for every beacon target.'
          : 'The latest phone GPS fix is reused across the cycle.',
      trailing: Switch(
        value: controller.config.usePhoneGps,
        onChanged: controller.sessionBusy
            ? null
            : (value) {
                controller.updateConfig(
                  controller.config.copyWith(usePhoneGps: value),
                );
              },
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              StatusPill(
                label: stale ? 'NO FRESH FIX' : 'GPS LOCK',
                color: stale ? kAmber : kAccent,
                icon: stale ? Icons.gps_off : Icons.gps_fixed,
                compact: true,
              ),
              const Spacer(),
              if (age != null)
                Text(
                  '${age.inSeconds}s ago',
                  style: const TextStyle(
                    color: Color(0xFF7E929D),
                    fontSize: 11,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            fix == null
                ? 'Waiting for a phone GPS fix…'
                : '${fix.latitude.toStringAsFixed(6)}, ${fix.longitude.toStringAsFixed(6)}',
            style: TextStyle(
              fontFamily: 'monospace',
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              color: fix == null ? const Color(0xFF788B95) : Colors.white,
            ),
          ),
          if (fix != null) ...[
            const SizedBox(height: 5),
            Text(
              '±${fix.accuracy.toStringAsFixed(0)} m  ·  alt ${fix.altitude.toStringAsFixed(0)} m  ·  '
              '${(fix.speed * 1.943844).toStringAsFixed(1)} kn',
              style: const TextStyle(color: Color(0xFF8498A2), fontSize: 10.5),
            ),
          ],
          if (controller.location.lastError.value != null) ...[
            const SizedBox(height: 8),
            Text(
              controller.location.lastError.value!,
              style: const TextStyle(color: kAmber, fontSize: 11),
            ),
          ],
        ],
      ),
    );
  }
}

class _StartPanel extends StatelessWidget {
  const _StartPanel({
    required this.controller,
    required this.status,
    required this.onStart,
    required this.onStop,
    required this.onTest,
    required this.onConnect,
  });

  final AppController controller;
  final BeaconStatus status;
  final VoidCallback onStart;
  final VoidCallback onStop;
  final VoidCallback onTest;
  final VoidCallback onConnect;

  @override
  Widget build(BuildContext context) {
    final running = controller.isBeaconing;
    final ready = controller.radioReady;
    final busy = controller.busyStarting || controller.busyStopping;
    final seconds = status.secondsToNext;
    final progress =
        running && seconds != null && controller.config.intervalSeconds > 0
        ? (1 - seconds / controller.config.intervalSeconds).clamp(0.0, 1.0)
        : 0.0;

    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(26),
        gradient: LinearGradient(
          colors: running
              ? const [Color(0xFF2A1214), Color(0xFF181013)]
              : const [Color(0xFF0C2C2A), Color(0xFF0B181D)],
        ),
        border: Border.all(
          color: running
              ? kDanger.withValues(alpha: 0.35)
              : kAccent.withValues(alpha: 0.3),
        ),
      ),
      padding: const EdgeInsets.all(18),
      child: Column(
        children: [
          SizedBox(
            width: 118,
            height: 118,
            child: Stack(
              alignment: Alignment.center,
              children: [
                SizedBox(
                  width: 118,
                  height: 118,
                  child: CircularProgressIndicator(
                    value: running ? progress : 0,
                    strokeWidth: 5,
                    backgroundColor: const Color(0xFF1C2A31),
                    color: running ? kDanger : kAccent,
                  ),
                ),
                InkWell(
                  customBorder: const CircleBorder(),
                  onTap: busy
                      ? null
                      : running
                      ? onStop
                      : ready
                      ? onStart
                      : onConnect,
                  child: Container(
                    width: 96,
                    height: 96,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(
                        colors: running
                            ? const [Color(0xFF70262A), Color(0xFF42171A)]
                            : const [kAccent, Color(0xFF169B8E)],
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: (running ? kDanger : kAccent).withValues(
                            alpha: 0.25,
                          ),
                          blurRadius: 22,
                          spreadRadius: 2,
                        ),
                      ],
                    ),
                    child: busy
                        ? const Padding(
                            padding: EdgeInsets.all(32),
                            child: CircularProgressIndicator(
                              strokeWidth: 3,
                              color: kBackground,
                            ),
                          )
                        : Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                running
                                    ? Icons.stop_rounded
                                    : ready
                                    ? Icons.play_arrow_rounded
                                    : Icons.bluetooth_searching,
                                color: kBackground,
                                size: 34,
                              ),
                              Text(
                                running
                                    ? 'STOP'
                                    : ready
                                    ? 'START'
                                    : 'LINK',
                                style: const TextStyle(
                                  color: kBackground,
                                  fontWeight: FontWeight.w900,
                                  fontSize: 11,
                                  letterSpacing: 1.4,
                                ),
                              ),
                            ],
                          ),
                  ),
                ),
              ],
            ),
          ),
          if (controller.busyStarting) ...[
            const SizedBox(height: 8),
            TextButton(onPressed: onStop, child: const Text('Cancel start')),
          ],
          const SizedBox(height: 14),
          Text(
            status.message,
            textAlign: TextAlign.center,
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
          ),
          const SizedBox(height: 3),
          Text(
            running
                ? '${status.cycles} cycle${status.cycles == 1 ? '' : 's'} completed'
                : ready
                ? 'Ready · ${controller.config.targets.length} target${controller.config.targets.length == 1 ? '' : 's'}'
                : 'Connect the radio to begin',
            style: const TextStyle(color: Color(0xFF8498A2), fontSize: 11),
          ),
          if (status.lastError != null) ...[
            const SizedBox(height: 8),
            Text(
              status.lastError!,
              textAlign: TextAlign.center,
              style: const TextStyle(color: kAmber, fontSize: 11),
            ),
          ],
          if (ready && !running && !busy) ...[
            const SizedBox(height: 10),
            TextButton.icon(
              onPressed: onTest,
              icon: const Icon(Icons.send, size: 16),
              label: const Text('Send one native beacon now'),
            ),
          ],
        ],
      ),
    );
  }
}

class _LogPreview extends StatelessWidget {
  const _LogPreview({required this.controller, required this.onOpen});

  final AppController controller;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final entries = controller.logs.reversed.take(4).toList();
    return SectionCard(
      title: 'Recent activity',
      subtitle: 'Command-level detail lives in the log.',
      trailing: TextButton(onPressed: onOpen, child: const Text('All')),
      child: entries.isEmpty
          ? const Text(
              'Nothing yet. Connect a radio to start the log.',
              style: TextStyle(color: Color(0xFF7E929D), fontSize: 12),
            )
          : Column(
              children: [
                for (final entry in entries)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          DateFormat('HH:mm:ss').format(entry.time),
                          style: const TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 10.5,
                            color: Color(0xFF6D818C),
                          ),
                        ),
                        const SizedBox(width: 9),
                        Text(
                          entry.source.toUpperCase(),
                          style: TextStyle(
                            fontSize: 9,
                            letterSpacing: 0.7,
                            fontWeight: FontWeight.w700,
                            color: entry.isError ? kAmber : kAccent,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            entry.message,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: entry.isError
                                  ? const Color(0xFFE8B96A)
                                  : const Color(0xFFB6C6CE),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
    );
  }
}

class _SnapshotBanner extends StatelessWidget {
  const _SnapshotBanner({required this.controller, required this.onRestore});

  final AppController controller;
  final VoidCallback onRestore;

  @override
  Widget build(BuildContext context) {
    final snapshot = controller.pendingSnapshot!;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: kAmber.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: kAmber.withValues(alpha: 0.35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.restore, color: kAmber, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Saved radio snapshot',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5),
                ),
                const SizedBox(height: 2),
                Text(
                  'From ${DateFormat('MMM d, HH:mm').format(snapshot.takenAt)}. '
                  'Restore the pre-session channel, VFO, data-mode and auto-share settings.',
                  style: const TextStyle(
                    color: Color(0xFFC7B184),
                    fontSize: 11,
                    height: 1.35,
                  ),
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextButton(
                        onPressed: controller.sessionBusy
                            ? null
                            : () => controller.discardPendingSnapshot(),
                        child: const Text('Discard'),
                      ),
                      TextButton(
                        onPressed:
                            controller.radioReady && !controller.sessionBusy
                            ? onRestore
                            : null,
                        child: const Text('Restore now'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: kDanger.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: kDanger.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          const Icon(Icons.error_outline, color: kDanger, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(color: Color(0xFFE7A6A6), fontSize: 11.5),
            ),
          ),
        ],
      ),
    );
  }
}
