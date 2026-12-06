import 'package:material_ui/material_ui.dart';

import '../app/app_config.dart';
import '../app/app_controller.dart';
import '../app/theme.dart';
import 'widgets.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key, required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final config = controller.config;
        return Scaffold(
          appBar: AppBar(title: const Text('Settings')),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
            children: [
              SectionCard(
                title: 'Beacon cycle',
                subtitle: 'Timing for the sequencer and each radio switch.',
                child: Column(
                  children: [
                    _ValueTile(
                      title: 'Interval',
                      subtitle: 'Wait between full cycles',
                      value: config.intervalLabel,
                      onTap: controller.sessionBusy
                          ? null
                          : () => _editInterval(context),
                    ),
                    const Divider(),
                    _ValueTile(
                      title: 'Channel settle',
                      subtitle: 'Wait after WRITE_SETTINGS before triggering the beacon',
                      value: '${config.settleMs} ms',
                      onTap: controller.sessionBusy
                          ? null
                          : () => _editMilliseconds(
                              context,
                              title: 'Channel settle delay',
                              current: config.settleMs,
                              min: 300,
                              max: 8000,
                              onSaved: (value) => controller.updateConfig(
                                config.copyWith(settleMs: value),
                              ),
                            ),
                    ),
                    const Divider(),
                    _ValueTile(
                      title: 'TX hold',
                      subtitle: 'Time reserved for the APRS transmission before moving on',
                      value: '${config.txMs} ms',
                      onTap: controller.sessionBusy
                          ? null
                          : () => _editMilliseconds(
                              context,
                              title: 'TX hold time',
                              current: config.txMs,
                              min: 800,
                              max: 15000,
                              onSaved: (value) => controller.updateConfig(
                                config.copyWith(txMs: value),
                              ),
                            ),
                    ),
                    const Divider(),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'Beacon immediately on start',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      subtitle: const Text(
                        'Otherwise wait one full interval first',
                        style: TextStyle(fontSize: 11),
                      ),
                      value: config.beaconOnStart,
                      onChanged: controller.sessionBusy
                          ? null
                          : (value) => controller.updateConfig(
                              config.copyWith(beaconOnStart: value),
                            ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              SectionCard(
                title: 'Position',
                subtitle: 'The phone feeds the radio. APRS packet data stays in the radio.',
                child: Column(
                  children: [
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'Use phone GPS',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      subtitle: const Text(
                        'Push SET_POSITION before each beacon and every ~10 s',
                        style: TextStyle(fontSize: 11),
                      ),
                      value: config.usePhoneGps,
                      onChanged: controller.sessionBusy
                          ? null
                          : (value) => controller.updateConfig(
                              config.copyWith(usePhoneGps: value),
                            ),
                    ),
                    const Divider(),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'New GPS fix for each target',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      subtitle: const Text(
                        'Ask the GPS for a current position before every '
                        'channel/frequency beacon instead of reusing the '
                        'previous fix',
                        style: TextStyle(fontSize: 11),
                      ),
                      value: config.freshFixPerTarget,
                      onChanged: controller.sessionBusy || !config.usePhoneGps
                          ? null
                          : (value) => controller.updateConfig(
                              config.copyWith(freshFixPerTarget: value),
                            ),
                    ),
                    if (controller.lastFix != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            '${controller.lastFix!.latitude.toStringAsFixed(5)}, '
                            '${controller.lastFix!.longitude.toStringAsFixed(5)}  ·  '
                            '±${controller.lastFix!.accuracy.toStringAsFixed(0)} m',
                            style: const TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 10.5,
                              color: Color(0xFF7F939E),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              SectionCard(
                title: 'Session safety',
                subtitle: 'Restore the radio state captured at session start.',
                child: Column(
                  children: [
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'Restore config on stop',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      subtitle: const Text(
                        'Beacon channel, VFO A/B, dual-watch, data mode and auto-share interval',
                        style: TextStyle(fontSize: 11),
                      ),
                      value: config.restoreOnStop,
                      onChanged: controller.sessionBusy
                          ? null
                          : (value) => controller.updateConfig(
                              config.copyWith(restoreOnStop: value),
                            ),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'Auto-connect last radio',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      subtitle: const Text(
                        'Reconnect and retry after a dropout while beaconing',
                        style: TextStyle(fontSize: 11),
                      ),
                      value: config.autoConnect,
                      onChanged: (value) => controller.updateConfig(
                        config.copyWith(autoConnect: value),
                      ),
                    ),
                    const Divider(),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'Saved snapshot',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      subtitle: Text(
                        controller.pendingSnapshot?.describe() ?? 'None',
                        style: const TextStyle(fontSize: 11),
                      ),
                      trailing: Row(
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
                                controller.radioReady &&
                                    !controller.sessionBusy &&
                                    controller.pendingSnapshot != null
                                ? () async {
                                    final error = await controller
                                        .restorePendingSnapshot();
                                    if (!context.mounted) return;
                                    if (error == null) {
                                      showInfoSnack(
                                        context,
                                        'Radio configuration restored',
                                      );
                                    } else {
                                      showErrorSnack(context, error);
                                    }
                                  }
                                : null,
                            child: const Text('Restore'),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              SectionCard(
                title: 'Bluetooth',
                subtitle: 'Android connects over Classic SPP first; BLE is the iOS path.',
                child: Column(
                  children: [
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'Show all Bluetooth devices',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      subtitle: const Text(
                        'Useful when the radio name is rebranded',
                        style: TextStyle(fontSize: 11),
                      ),
                      value: config.showAllDevices,
                      onChanged: controller.setShowAllDevices,
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'Verbose command log',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      subtitle: const Text(
                        'Log every TX/RX frame in hex',
                        style: TextStyle(fontSize: 11),
                      ),
                      value: config.verboseLogging,
                      onChanged: (value) {
                        controller.updateConfig(
                          config.copyWith(verboseLogging: value),
                        );
                        controller.radio?.verboseLogging = value;
                      },
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              SectionCard(
                title: 'About',
                subtitle: 'N76 Multi APRS 0.1.6 · Apache-2.0',
                child: const Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'This is a trigger manager and GPS server, not a TNC. '
                      'Beacons use the radio-native APRS engine (DO_PROG_FUNC '
                      'sendLocation); APRS callsign, comment, icon and path are '
                      'configured on the radio.',
                      style: TextStyle(
                        color: Color(0xFF91A5AF),
                        fontSize: 11.5,
                        height: 1.5,
                      ),
                    ),
                    SizedBox(height: 10),
                    Text(
                      'Protocol reference: HTCommander by Ylian Saint-Hilaire '
                      '(Apache-2.0). Amateur radio license required to transmit.',
                      style: TextStyle(
                        color: Color(0xFF748994),
                        fontSize: 10.5,
                        height: 1.45,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              OutlinedButton.icon(
                onPressed: controller.sessionBusy
                    ? null
                    : () => _confirmReset(context),
                icon: const Icon(Icons.restart_alt, size: 18),
                label: const Text('Reset app settings'),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _editInterval(BuildContext context) async {
    final config = controller.config;
    final units = config.intervalSeconds % 3600 == 0
        ? 'hours'
        : config.intervalSeconds % 60 == 0
        ? 'minutes'
        : 'seconds';
    final valueController = TextEditingController(
      text: units == 'hours'
          ? '${config.intervalSeconds ~/ 3600}'
          : units == 'minutes'
          ? '${config.intervalSeconds ~/ 60}'
          : '${config.intervalSeconds}',
    );
    var selectedUnit = units;
    final result = await showDialog<int>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: const Text('Beacon interval'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: valueController,
                autofocus: true,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Value'),
              ),
              const SizedBox(height: 12),
              SegmentedButton<String>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: 'seconds', label: Text('sec')),
                  ButtonSegment(value: 'minutes', label: Text('min')),
                  ButtonSegment(value: 'hours', label: Text('hr')),
                ],
                selected: {selectedUnit},
                onSelectionChanged: (value) {
                  setState(() => selectedUnit = value.first);
                },
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                final value = int.tryParse(valueController.text.trim());
                if (value == null || value <= 0) return;
                final seconds = switch (selectedUnit) {
                  'hours' => value * 3600,
                  'minutes' => value * 60,
                  _ => value,
                };
                Navigator.of(dialogContext).pop(seconds.clamp(15, 21600));
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    valueController.dispose();
    if (result == null) return;
    controller.updateConfig(config.copyWith(intervalSeconds: result));
  }

  Future<void> _editMilliseconds(
    BuildContext context, {
    required String title,
    required int current,
    required int min,
    required int max,
    required ValueChanged<int> onSaved,
  }) async {
    var value = current.toDouble();
    final result = await showDialog<int>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: Text(title),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${value.round()} ms',
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: kAccent,
                ),
              ),
              Slider(
                value: value,
                min: min.toDouble(),
                max: max.toDouble(),
                divisions: ((max - min) / 100).round().clamp(1, 200),
                label: '${value.round()} ms',
                onChanged: (next) => setState(() => value = next),
              ),
              const Text(
                'Shorter is faster but may switch the radio before its APRS '
                'engine is ready.',
                style: TextStyle(color: Color(0xFF82959F), fontSize: 11),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(value.round()),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    if (result != null) onSaved(result);
  }

  Future<void> _confirmReset(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Reset app settings?'),
        content: const Text(
          'Targets, timing and connection preferences will be cleared. '
          'The radio itself is not changed.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Reset'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    // Keep the radio selection but reset everything else.
    final config = controller.config;
    controller.updateConfig(
      AppConfigDefaults.withRadio(
        id: config.lastRadioId,
        name: config.lastRadioName,
        link: config.lastRadioLink,
      ),
    );
    if (context.mounted) showInfoSnack(context, 'App settings reset');
  }
}

class _ValueTile extends StatelessWidget {
  const _ValueTile({
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final String value;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      fontSize: 11,
                      color: Color(0xFF7F939E),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Text(
              value,
              style: TextStyle(
                color: onTap == null ? const Color(0xFF6F838D) : kAccent,
                fontWeight: FontWeight.w700,
                fontSize: 12.5,
              ),
            ),
            Icon(
              Icons.chevron_right,
              size: 18,
              color: onTap == null
                  ? const Color(0xFF3D4B53)
                  : const Color(0xFF657A85),
            ),
          ],
        ),
      ),
    );
  }
}

class AppConfigDefaults {
  static AppConfig withRadio({String? id, String? name, String? link}) {
    return AppConfig(lastRadioId: id, lastRadioName: name, lastRadioLink: link);
  }
}
