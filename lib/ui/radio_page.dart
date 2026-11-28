import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../app/app_controller.dart';
import '../app/theme.dart';
import '../radio/transport.dart';
import 'widgets.dart';

class RadioPage extends StatefulWidget {
  const RadioPage({super.key, required this.controller});

  final AppController controller;

  @override
  State<RadioPage> createState() => _RadioPageState();
}

class _RadioPageState extends State<RadioPage> {
  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final controller = widget.controller;
        return Scaffold(
          appBar: AppBar(
            title: const Text('Radio link'),
            actions: [
              IconButton(
                tooltip: 'Refresh status',
                onPressed: controller.isConnected
                    ? () => controller.refreshStatus()
                    : null,
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
            children: [
              _ConnectionCard(controller: controller),
              const SizedBox(height: 14),
              if (controller.isConnected)
                _ConnectedCard(controller: controller)
              else
                _ScanCard(controller: controller),
              if (controller.channelProgressLabel.isNotEmpty) ...[
                const SizedBox(height: 12),
                SectionCard(
                  title: 'Reading radio',
                  subtitle: controller.channelProgressLabel,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: LinearProgressIndicator(
                      value: controller.channelProgress == 0
                          ? null
                          : controller.channelProgress,
                      minHeight: 6,
                      backgroundColor: kSurfaceHigh,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 14),
              _SnapshotsCard(controller: controller),
            ],
          ),
        );
      },
    );
  }
}

class _ConnectionCard extends StatelessWidget {
  const _ConnectionCard({required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final connected = controller.isConnected;
    final device = controller.connectedDevice;
    final info = controller.devInfo;
    return SectionCard(
      title: connected ? 'Link established' : 'Link status',
      subtitle: connected
          ? '${device?.name ?? 'Radio'} over ${device?.link.name.toUpperCase() ?? '—'}'
          : 'The N76 must be paired in Android settings for Classic SPP. iOS uses BLE.',
      trailing: StatusPill(
        label: connected
            ? 'CONNECTED'
            : controller.connecting
            ? 'CONNECTING'
            : 'OFFLINE',
        color: connected
            ? kAccent
            : controller.connecting
            ? kAmber
            : const Color(0xFF84949D),
        compact: true,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (connected) ...[
            KeyValueRow('Model', info?.modelName ?? '—'),
            KeyValueRow('Firmware', info?.firmwareLabel ?? '—'),
            KeyValueRow(
              'Bluetooth',
              '${device?.link.name.toUpperCase()}  ·  ${device?.id ?? ''}',
              mono: true,
            ),
            KeyValueRow('Battery', '${controller.battery?.percent ?? '—'} %'),
            KeyValueRow(
              'Current channel',
              controller.htStatus == null
                  ? '—'
                  : 'CH ${controller.htStatus!.currentChannelId + 1}'
                        '${controller.htStatus!.doubleChannel == 1
                            ? ' · VFO A'
                            : controller.htStatus!.doubleChannel == 2
                            ? ' · VFO B'
                            : ''}',
            ),
            KeyValueRow(
              'Beacon channel',
              controller.settings?.beaconChannelId == null
                  ? 'CURRENT'
                  : 'CH ${controller.settings!.beaconChannelId! + 1}',
            ),
            KeyValueRow(
              'Data mode',
              (controller.bss?.dataMode ?? false) ? 'ON' : 'OFF',
            ),
            KeyValueRow(
              'Auto share',
              controller.bss == null
                  ? '—'
                  : controller.bss!.locationShareInterval == 0
                  ? 'OFF'
                  : 'every ${controller.bss!.locationShareInterval}s',
            ),
          ] else
            const Text(
              'Scan for nearby radios. Classic mode lists paired devices first; '
              'BLE mode lists advertising radios.',
              style: TextStyle(color: Color(0xFF93A5AE), fontSize: 12),
            ),
          if (controller.connecting) ...[
            const SizedBox(height: 12),
            const LinearProgressIndicator(minHeight: 4),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              if (!connected)
                Expanded(
                  child: FilledButton.icon(
                    onPressed: controller.connecting || controller.sessionBusy
                        ? null
                        : () async {
                            await controller.scan();
                            if (!context.mounted) return;
                            final error = controller.connectionError;
                            if (error != null) showErrorSnack(context, error);
                          },
                    icon: controller.scanning
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: kBackground,
                            ),
                          )
                        : const Icon(Icons.bluetooth_searching),
                    label: Text(
                      controller.scanning ? 'Scanning…' : 'Scan for radios',
                    ),
                  ),
                )
              else
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: controller.sessionBusy || controller.connecting
                        ? null
                        : () async {
                            await controller.refreshChannels();
                          },
                    icon: const Icon(Icons.download),
                    label: const Text('Refresh channels'),
                  ),
                ),
              const SizedBox(width: 10),
              if (connected)
                IconButton.filledTonal(
                  tooltip: 'Disconnect',
                  onPressed: controller.busyStarting || controller.busyStopping
                      ? null
                      : () async {
                          await controller.disconnect();
                        },
                  icon: const Icon(Icons.link_off),
                ),
            ],
          ),
          if (!connected &&
              defaultTargetPlatform == TargetPlatform.android) ...[
            const SizedBox(height: 12),
            _LinkPicker(controller: controller),
          ],
        ],
      ),
    );
  }
}

class _LinkPicker extends StatelessWidget {
  const _LinkPicker({required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: SegmentedButton<RadioLink>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(
                value: RadioLink.classic,
                label: Text('Classic'),
                icon: Icon(Icons.cable, size: 16),
              ),
              ButtonSegment(
                value: RadioLink.ble,
                label: Text('BLE'),
                icon: Icon(Icons.bluetooth, size: 16),
              ),
            ],
            selected: {controller.preferredLink},
            onSelectionChanged: (value) {
              controller.setPreferredLink(value.first);
            },
          ),
        ),
        const SizedBox(width: 10),
        IconButton(
          tooltip: 'Show all devices',
          onPressed: () =>
              controller.setShowAllDevices(!controller.config.showAllDevices),
          icon: Icon(
            controller.config.showAllDevices
                ? Icons.visibility
                : Icons.visibility_off_outlined,
          ),
        ),
      ],
    );
  }
}

class _ScanCard extends StatelessWidget {
  const _ScanCard({required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final devices = controller.devices;
    return SectionCard(
      title: 'Nearby radios',
      subtitle: devices.isEmpty
          ? 'No scan results yet.'
          : '${devices.length} device${devices.length == 1 ? '' : 's'} found',
      trailing: TextButton(
        onPressed: () => controller.scan(),
        child: const Text('Rescan'),
      ),
      child: devices.isEmpty
          ? Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 24),
              decoration: BoxDecoration(
                color: kSurfaceHigh,
                borderRadius: BorderRadius.circular(16),
              ),
              child: const Column(
                children: [
                  Icon(
                    Icons.bluetooth_searching,
                    color: Color(0xFF6C818C),
                    size: 30,
                  ),
                  SizedBox(height: 8),
                  Text(
                    'Tap Scan for radios',
                    style: TextStyle(color: Color(0xFF93A5AE), fontSize: 12),
                  ),
                ],
              ),
            )
          : Column(
              children: [
                for (final device in devices)
                  _DeviceTile(controller: controller, device: device),
              ],
            ),
    );
  }
}

class _DeviceTile extends StatelessWidget {
  const _DeviceTile({required this.controller, required this.device});

  final AppController controller;
  final RadioDevice device;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
      decoration: BoxDecoration(
        color: kSurfaceHigh,
        borderRadius: BorderRadius.circular(15),
      ),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: device.likelyN76
                  ? kAccent.withValues(alpha: 0.12)
                  : const Color(0xFF1B2A33),
              borderRadius: BorderRadius.circular(11),
            ),
            child: Icon(
              device.link == RadioLink.ble ? Icons.bluetooth : Icons.cable,
              size: 18,
              color: device.likelyN76 ? kAccent : const Color(0xFF8EA1AB),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  device.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  '${device.id}${device.rssi != 0 ? '  ·  ${device.rssi} dBm' : ''}'
                  '${device.paired ? '  ·  paired' : ''}',
                  style: const TextStyle(
                    color: Color(0xFF7F939E),
                    fontSize: 10,
                    fontFamily: 'monospace',
                  ),
                ),
              ],
            ),
          ),
          if (device.likelyN76)
            const Padding(
              padding: EdgeInsets.only(right: 4),
              child: StatusPill(label: 'N76', color: kAccent, compact: true),
            ),
          if (device.link == RadioLink.classic && !device.paired)
            IconButton(
              tooltip: 'Pair',
              onPressed: controller.connecting
                  ? null
                  : () async {
                      await controller.pairDevice(device);
                      if (!context.mounted) return;
                      showInfoSnack(
                        context,
                        'Confirm pairing on the phone, then rescan',
                      );
                    },
              icon: const Icon(Icons.link, size: 19),
            ),
          FilledButton.tonal(
            onPressed: controller.connecting || controller.sessionBusy
                ? null
                : () async {
                    try {
                      await controller.connect(device);
                      if (!context.mounted) return;
                      showInfoSnack(context, 'Radio connected');
                    } catch (error) {
                      if (!context.mounted) return;
                      showErrorSnack(context, '$error');
                    }
                  },
            style: FilledButton.styleFrom(
              minimumSize: const Size(76, 38),
              padding: const EdgeInsets.symmetric(horizontal: 12),
            ),
            child: const Text('Connect', style: TextStyle(fontSize: 12)),
          ),
        ],
      ),
    );
  }
}

class _ConnectedCard extends StatelessWidget {
  const _ConnectedCard({required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final settings = controller.settings;
    return SectionCard(
      title: 'Live radio state',
      subtitle: 'Polled after every write; values reflect what the firmware committed.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (settings != null)
            KeyValueRow(
              'VFO select',
              settings.doubleChannel == 0
                  ? 'Single channel'
                  : 'Dual watch · VFO ${settings.doubleChannel == 1 ? 'A' : 'B'}',
            ),
          if (settings != null)
            KeyValueRow(
              'Channels',
              'A: ${settings.channelA + 1}  B: ${settings.channelB + 1}',
            ),
          if (settings != null)
            KeyValueRow(
              'Beacon channel',
              settings.beaconChannelId == null
                  ? 'CURRENT'
                  : 'CH ${settings.beaconChannelId! + 1}',
            ),
          KeyValueRow(
            'GPS',
            controller.htStatus?.gpsLocked == true
                ? 'Radio lock'
                : 'No radio lock',
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: controller.sessionBusy || controller.connecting
                      ? null
                      : () async {
                          final error = await controller.testBeacon();
                          if (!context.mounted) return;
                          if (error == null) {
                            showInfoSnack(
                              context,
                              'Native beacon trigger sent',
                            );
                          } else {
                            showErrorSnack(context, error);
                          }
                        },
                  icon: const Icon(Icons.send, size: 16),
                  label: const Text('Test beacon'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: controller.busyStarting || controller.busyStopping
                      ? null
                      : () async {
                          await controller.disconnect();
                          if (!context.mounted) return;
                          Navigator.of(context).maybePop();
                        },
                  icon: const Icon(Icons.link_off, size: 16),
                  label: const Text('Disconnect'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SnapshotsCard extends StatelessWidget {
  const _SnapshotsCard({required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final snapshot = controller.pendingSnapshot;
    return SectionCard(
      title: 'Configuration restore',
      subtitle:
          'The app snapshots the beacon channel, VFO channels, data mode and auto-share '
          'interval before changing anything.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (snapshot == null)
            const Text(
              'No saved snapshot. One is created when a session starts.',
              style: TextStyle(color: Color(0xFF7F939E), fontSize: 12),
            )
          else ...[
            KeyValueRow(
              'Saved',
              snapshot.takenAt.toLocal().toString().split('.').first,
            ),
            KeyValueRow('Snapshot', snapshot.describe(), mono: true),
            const SizedBox(height: 10),
            FilledButton.tonalIcon(
              onPressed: controller.radioReady && !controller.sessionBusy
                  ? () async {
                      final error = await controller.restorePendingSnapshot();
                      if (!context.mounted) return;
                      if (error == null) {
                        showInfoSnack(context, 'Radio configuration restored');
                      } else {
                        showErrorSnack(context, error);
                      }
                    }
                  : null,
              icon: const Icon(Icons.restore),
              label: const Text('Restore this snapshot'),
            ),
          ],
        ],
      ),
    );
  }
}
