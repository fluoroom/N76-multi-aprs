import 'package:material_ui/material_ui.dart';

import '../app/app_controller.dart';
import '../app/theme.dart';
import '../beacon/beacon_models.dart';
import '../radio/radio_models.dart';
import 'radio_page.dart';
import 'widgets.dart';

class TargetsPage extends StatefulWidget {
  const TargetsPage({super.key, required this.controller});

  final AppController controller;

  @override
  State<TargetsPage> createState() => _TargetsPageState();
}

class _TargetsPageState extends State<TargetsPage> {
  final TextEditingController _search = TextEditingController();
  final TextEditingController _frequency = TextEditingController();
  final TextEditingController _channelNumber = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    _frequency.dispose();
    _channelNumber.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final controller = widget.controller;
        return DefaultTabController(
          length: 2,
          child: Scaffold(
            appBar: AppBar(
              title: const Text('Beacon targets'),
              bottom: const TabBar(
                tabs: [
                  Tab(text: 'Selected'),
                  Tab(text: 'Radio channels'),
                ],
              ),
            ),
            body: TabBarView(
              children: [
                _buildSelected(context, controller),
                _buildChannels(context, controller),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildSelected(BuildContext context, AppController controller) {
    final targets = controller.config.targets;
    final mode = controller.config.mode;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
      children: [
        if (controller.sessionBusy)
          Container(
            margin: const EdgeInsets.only(bottom: 14),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: kAmber.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: kAmber.withValues(alpha: 0.3)),
            ),
            child: const Row(
              children: [
                Icon(Icons.lock_clock, size: 18, color: kAmber),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Targets are locked while a beacon session is running. '
                    'Stop the session to edit them.',
                    style: TextStyle(color: kAmber, fontSize: 11.5),
                  ),
                ),
              ],
            ),
          ),
        SectionCard(
          title: 'Order',
          subtitle: switch (controller.config.mode) {
            BeaconMode.native =>
              'Each cycle beacons from top to bottom, then returns to target '
                  '1. Only target 1 is monitored between cycles.',
            BeaconMode.singleVfo =>
              'Each cycle beacons from top to bottom; VFO A returns to target '
                  '1. Order matters for the channel you hear while waiting.',
            BeaconMode.nativeVfo =>
              'Each cycle beacons from top to bottom. The digital/APRS side '
                  'follows each beacon; VFO A/B add the extra monitors.',
            BeaconMode.dualVfo =>
              'Target 1 stays on VFO A; target 2 and later cycle through VFO '
                  'B, which stays selected after the cycle.',
          },
          trailing: StatusPill(
            label: '${targets.length}/32',
            color: kAccent,
            compact: true,
          ),
          child: Column(
            children: [
              if (targets.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 18),
                  child: Text(
                    'No targets selected. Open the Radio channels tab.',
                    style: TextStyle(color: Color(0xFF80949E), fontSize: 12),
                  ),
                )
              else
                for (var i = 0; i < targets.length; i++)
                  _SelectedTargetTile(
                    index: i,
                    target: targets[i],
                    controller: controller,
                  ),
              if (targets.any((target) => !target.isChannel) &&
                  mode.usesNativeBeaconChannel)
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text(
                    'Native modes cannot beacon manual frequencies. '
                    'Use Single VFO or Dual VFO mode.',
                    style: TextStyle(color: kAmber, fontSize: 11.5),
                  ),
                ),
              if (targets.isNotEmpty)
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text(
                    'TX power is forced when a target is loaded into a VFO. '
                    'Native modes use the saved channel power. It is left at '
                    'the last forced level, not restored at stop. The bolt '
                    'menu sets it per target.',
                    style: TextStyle(color: Color(0xFF81949E), fontSize: 11),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        SectionCard(
          title: 'Add a manual frequency',
          subtitle: 'Written to a hidden VFO slot, then selected for the beacon. VFO modes only.',
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _frequency,
                  enabled: mode.supportsManualFrequency,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    hintText: '145.390',
                    suffixText: 'MHz',
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              FilledButton(
                onPressed:
                    mode.supportsManualFrequency && !controller.sessionBusy
                    ? () => _addFrequency(context, controller)
                    : null,
                child: const Text('Add'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        SectionCard(
          title: 'Add a channel by number',
          subtitle:
              'Useful when the channel table is not loaded yet, or for a saved '
              'channel you want to type. Works in every mode.',
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _channelNumber,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    hintText: '1–255',
                    prefixText: 'CH ',
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              FilledButton(
                onPressed: controller.sessionBusy
                    ? null
                    : () => _addChannelNumber(context, controller),
                child: const Text('Add'),
              ),
            ],
          ),
        ),
        if (mode == BeaconMode.nativeVfo) ...[
          const SizedBox(height: 14),
          _MonitorChannelsCard(controller: controller),
        ],
        const SizedBox(height: 14),
        _ModeHints(mode: mode),
      ],
    );
  }

  Widget _buildChannels(BuildContext context, AppController controller) {
    final all = controller.channels
        .where((channel) => channel.isConfigured)
        .toList();
    final query = _query.trim().toLowerCase();
    final filtered = all.where((channel) {
      if (query.isEmpty) return true;
      return channel.name.toLowerCase().contains(query) ||
          channel.frequencyLabel.toLowerCase().contains(query) ||
          '${channel.channelId + 1}'.contains(query);
    }).toList();
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
          child: Column(
            children: [
              TextField(
                controller: _search,
                onChanged: (value) => setState(() => _query = value),
                decoration: InputDecoration(
                  hintText: 'Search name, channel number or frequency',
                  prefixIcon: const Icon(Icons.search, size: 20),
                  suffixIcon: _query.isEmpty
                      ? null
                      : IconButton(
                          onPressed: () {
                            _search.clear();
                            setState(() => _query = '');
                          },
                          icon: const Icon(Icons.close, size: 18),
                        ),
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Text(
                    '${filtered.length} programmed channel${filtered.length == 1 ? '' : 's'}',
                    style: const TextStyle(
                      color: Color(0xFF80949E),
                      fontSize: 11.5,
                    ),
                  ),
                  const Spacer(),
                  TextButton.icon(
                    onPressed: !controller.isConnected
                        ? () {
                            Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) =>
                                    RadioPage(controller: controller),
                              ),
                            );
                          }
                        : controller.sessionBusy || controller.connecting
                        ? null
                        : () async {
                            await controller.refreshChannels();
                          },
                    icon: Icon(
                      controller.isConnected ? Icons.refresh : Icons.bluetooth,
                      size: 16,
                    ),
                    label: Text(
                      controller.isConnected ? 'Refresh' : 'Connect radio',
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        Expanded(
          child: all.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(28),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.memory,
                          size: 38,
                          color: Color(0xFF687D88),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          controller.isConnected
                              ? 'The radio reported no programmed channels.'
                              : 'Connect the radio to read its channel table.',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Color(0xFF8EA2AC),
                            fontSize: 12.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
                  itemCount: filtered.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 7),
                  itemBuilder: (context, index) {
                    final channel = filtered[index];
                    return _ChannelRow(
                      channel: channel,
                      controller: controller,
                    );
                  },
                ),
        ),
      ],
    );
  }

  void _addChannelNumber(BuildContext context, AppController controller) {
    final number = int.tryParse(_channelNumber.text.trim());
    if (number == null || number < 1 || number > 255) {
      showErrorSnack(context, 'Enter a channel number between 1 and 255');
      return;
    }
    if (isVfoSlotId(number - 1)) {
      showErrorSnack(
        context,
        'Channels $number/programmed slots are hidden keypad VFOs',
      );
      return;
    }
    final target = BeaconTarget.channel(channelId: number - 1, channelName: '');
    if (controller.config.targets.contains(target)) {
      showInfoSnack(context, 'That channel is already in the list');
      return;
    }
    controller.addTarget(target);
    _channelNumber.clear();
    showInfoSnack(context, 'Added ${target.label}');
  }

  void _addFrequency(BuildContext context, AppController controller) {
    final raw = _frequency.text.trim().replaceAll(',', '.');
    final mhz = double.tryParse(raw);
    if (mhz == null || mhz < 100 || mhz > 1000) {
      showErrorSnack(context, 'Enter a frequency in MHz, e.g. 145.390');
      return;
    }
    final hz = (mhz * 1000000).round();
    final target = BeaconTarget.frequency(hz: hz);
    if (controller.config.targets.contains(target)) {
      showInfoSnack(context, 'That frequency is already in the list');
      return;
    }
    controller.addTarget(target);
    _frequency.clear();
    showInfoSnack(context, 'Added ${target.label}');
  }
}

class _SelectedTargetTile extends StatelessWidget {
  const _SelectedTargetTile({
    required this.index,
    required this.target,
    required this.controller,
  });

  final int index;
  final BeaconTarget target;
  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final mode = controller.config.mode;
    final monitorTag = index == 0
        ? switch (mode) {
            BeaconMode.native ||
            BeaconMode.singleVfo => ' · monitored between cycles',
            BeaconMode.dualVfo => ' · VFO A monitor',
            BeaconMode.nativeVfo => '',
          }
        : '';
    return Container(
      margin: const EdgeInsets.only(bottom: 7),
      padding: const EdgeInsets.fromLTRB(10, 8, 4, 8),
      decoration: BoxDecoration(
        color: kSurfaceHigh,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Container(
            width: 26,
            height: 26,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: const Color(0xFF22333D),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              '${index + 1}',
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                color: Color(0xFFB8C8D0),
              ),
            ),
          ),
          const SizedBox(width: 9),
          Icon(
            target.isChannel ? Icons.memory : Icons.radio,
            size: 16,
            color: target.isChannel ? kAccent : kAmber,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  target.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  '${target.isChannel ? 'Saved channel' : 'Manual frequency'}'
                  ' · TX ${target.txPowerLabel}$monitorTag',
                  style: const TextStyle(
                    color: Color(0xFF7B8F99),
                    fontSize: 10,
                  ),
                ),
              ],
            ),
          ),
          PopupMenuButton<TxPower?>(
            tooltip: 'TX power when loaded into a VFO',
            enabled: !controller.sessionBusy,
            icon: const Icon(Icons.bolt, size: 18),
            onSelected: (value) => controller.setTargetTxPower(index, value),
            itemBuilder: (context) => [
              PopupMenuItem<TxPower?>(
                value: null,
                child: Text(
                  target.isChannel ? 'Channel saved power' : 'High (default)',
                ),
              ),
              for (final power in TxPower.values)
                PopupMenuItem<TxPower?>(
                  value: power,
                  child: Row(
                    children: [
                      Icon(
                        target.txPower == power
                            ? Icons.radio_button_checked
                            : Icons.radio_button_unchecked,
                        size: 16,
                      ),
                      const SizedBox(width: 8),
                      Text(power.label),
                    ],
                  ),
                ),
            ],
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: 'Move up',
            onPressed: index == 0 || controller.sessionBusy
                ? null
                : () => controller.moveTarget(index, index - 1),
            icon: const Icon(Icons.keyboard_arrow_up, size: 18),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: 'Move down',
            onPressed:
                controller.sessionBusy ||
                    index >= controller.config.targets.length - 1
                ? null
                : () => controller.moveTarget(index, index + 1),
            icon: const Icon(Icons.keyboard_arrow_down, size: 18),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: 'Remove',
            onPressed: controller.sessionBusy
                ? null
                : () => controller.removeTargetAt(index),
            icon: const Icon(Icons.close, size: 17),
          ),
        ],
      ),
    );
  }
}

class _ChannelRow extends StatelessWidget {
  const _ChannelRow({required this.channel, required this.controller});

  final RadioChannel channel;
  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final target = BeaconTarget.channel(
      channelId: channel.channelId,
      channelName: channel.name.trim(),
      frequencyHz: channel.rxFrequency,
    );
    final selected = controller.config.targets.contains(target);
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: controller.sessionBusy
          ? null
          : () {
              if (selected) {
                final index = controller.config.targets.indexOf(target);
                if (index >= 0) controller.removeTargetAt(index);
              } else {
                controller.addTarget(target);
              }
            },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: selected ? kAccent.withValues(alpha: 0.10) : kSurface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected
                ? kAccent.withValues(alpha: 0.4)
                : const Color(0x14FFFFFF),
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: selected ? kAccent : const Color(0xFF1A2A33),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                '${channel.channelId + 1}',
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 12,
                  color: selected ? kBackground : const Color(0xFFB0C0C8),
                ),
              ),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    channel.name.trim().isEmpty
                        ? 'Channel ${channel.channelId + 1}'
                        : channel.name.trim(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 12.5,
                    ),
                  ),
                  Text(
                    channel.frequencyLabel,
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      color: Color(0xFF82959F),
                      fontSize: 10.5,
                    ),
                  ),
                ],
              ),
            ),
            Icon(
              selected ? Icons.check_circle : Icons.add_circle_outline,
              size: 20,
              color: selected ? kAccent : const Color(0xFF657A85),
            ),
          ],
        ),
      ),
    );
  }
}

class _MonitorChannelsCard extends StatelessWidget {
  const _MonitorChannelsCard({required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final targets = controller.config.targets;
    final monitors = controller.config.monitorChannels;
    int? indexOf(BeaconTarget? target) {
      if (target == null) return null;
      final index = targets.indexOf(target);
      return index >= 0 ? index : null;
    }

    final first = monitors.isNotEmpty ? indexOf(monitors[0]) : null;
    var second = monitors.length > 1 ? indexOf(monitors[1]) : null;
    if (second == first) second = null;

    void update(int? firstIndex, int? secondIndex) {
      final next = <BeaconTarget>[];
      if (firstIndex != null && firstIndex < targets.length) {
        next.add(targets[firstIndex]);
      }
      if (secondIndex != null &&
          secondIndex < targets.length &&
          secondIndex != firstIndex) {
        next.add(targets[secondIndex]);
      }
      controller.setMonitorChannels(next);
    }

    return SectionCard(
      title: 'Monitor channels',
      subtitle:
          'The digital/APRS receiver follows the beacon sequence. VFO A/B add '
          'up to two simultaneous monitor channels. With only one monitor, '
          'dual-watch stays off.',
      child: Column(
        children: [
          _MonitorDropdown(
            label: 'VFO A',
            value: first,
            targets: targets,
            exclude: null,
            enabled: !controller.sessionBusy,
            onChanged: (value) => update(value, second),
          ),
          const SizedBox(height: 8),
          _MonitorDropdown(
            label: 'VFO B',
            value: second,
            targets: targets,
            exclude: first,
            enabled: !controller.sessionBusy,
            onChanged: (value) => update(first, value),
          ),
        ],
      ),
    );
  }
}

class _MonitorDropdown extends StatelessWidget {
  const _MonitorDropdown({
    required this.label,
    required this.value,
    required this.targets,
    required this.exclude,
    required this.onChanged,
    this.enabled = true,
  });

  final String label;
  final int? value;
  final List<BeaconTarget> targets;
  final int? exclude;
  final ValueChanged<int?> onChanged;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(
          width: 58,
          child: Text(
            label,
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 11.5),
          ),
        ),
        Expanded(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: kSurfaceHigh,
              borderRadius: BorderRadius.circular(12),
            ),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<int?>(
                value: value,
                isExpanded: true,
                dropdownColor: kSurfaceHigh,
                hint: const Text(
                  'None',
                  style: TextStyle(fontSize: 12, color: Color(0xFF8498A2)),
                ),
                items: [
                  const DropdownMenuItem<int?>(
                    value: null,
                    child: Text('None', style: TextStyle(fontSize: 12)),
                  ),
                  for (var i = 0; i < targets.length; i++)
                    if (i != exclude)
                      DropdownMenuItem<int?>(
                        value: i,
                        child: Text(
                          targets[i].label,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                ],
                onChanged: enabled ? onChanged : null,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _ModeHints extends StatelessWidget {
  const _ModeHints({required this.mode});

  final BeaconMode mode;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: kSurface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0x14FFFFFF)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.info_outline, size: 18, color: kAccent),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              '${mode.label}: ${mode.description}\n${mode.receiveSummary}',
              style: const TextStyle(
                color: Color(0xFF91A5AF),
                fontSize: 11.5,
                height: 1.45,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
