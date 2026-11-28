import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';

import '../app/app_controller.dart';
import '../app/theme.dart';
import 'widgets.dart';

class LogsPage extends StatefulWidget {
  const LogsPage({super.key, required this.controller});

  final AppController controller;

  @override
  State<LogsPage> createState() => _LogsPageState();
}

class _LogsPageState extends State<LogsPage> {
  String _filter = 'All';

  List<AppLogEntry> _filtered() {
    final entries = widget.controller.logs.reversed.toList();
    switch (_filter) {
      case 'Errors':
        return entries.where((entry) => entry.isError).toList();
      case 'Beacon':
        return entries.where((entry) => entry.source == 'Beacon').toList();
      case 'Radio':
        return entries.where((entry) => entry.source == 'Radio').toList();
      default:
        return entries;
    }
  }

  String _asText(List<AppLogEntry> entries) {
    final buffer = StringBuffer();
    for (final entry in entries) {
      buffer.write(
        '${DateFormat('yyyy-MM-dd HH:mm:ss').format(entry.time)} '
        '${entry.source.padRight(8)} ${entry.message}',
      );
      if (entry.detail != null) buffer.write('\n    ${entry.detail}');
      buffer.writeln();
    }
    return buffer.toString();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final entries = _filtered();
        return Scaffold(
          appBar: AppBar(
            title: const Text('Log'),
            actions: [
              IconButton(
                tooltip: 'Copy visible log',
                onPressed: entries.isEmpty
                    ? null
                    : () async {
                        await Clipboard.setData(
                          ClipboardData(text: _asText(entries)),
                        );
                        if (!context.mounted) return;
                        showInfoSnack(context, 'Log copied');
                      },
                icon: const Icon(Icons.copy_all),
              ),
              IconButton(
                tooltip: 'Share visible log',
                onPressed: entries.isEmpty
                    ? null
                    : () async {
                        await SharePlus.instance.share(
                          ShareParams(
                            subject: 'N76 Multi APRS log',
                            text: _asText(entries),
                          ),
                        );
                      },
                icon: const Icon(Icons.share_outlined),
              ),
              IconButton(
                tooltip: 'Clear log',
                onPressed: entries.isEmpty
                    ? null
                    : () => widget.controller.clearLogs(),
                icon: const Icon(Icons.delete_sweep_outlined),
              ),
            ],
          ),
          body: Column(
            children: [
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
                child: Row(
                  children: [
                    for (final filter in const [
                      'All',
                      'Errors',
                      'Beacon',
                      'Radio',
                    ])
                      Padding(
                        padding: const EdgeInsets.only(right: 7),
                        child: ChoiceChip(
                          label: Text(filter),
                          selected: _filter == filter,
                          onSelected: (_) => setState(() => _filter = filter),
                          showCheckmark: false,
                          labelStyle: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: _filter == filter
                                ? kBackground
                                : const Color(0xFFA7B8C1),
                          ),
                          selectedColor: kAccent,
                          backgroundColor: kSurfaceHigh,
                          side: BorderSide.none,
                        ),
                      ),
                    Padding(
                      padding: const EdgeInsets.only(left: 4),
                      child: Text(
                        '${entries.length} entries',
                        style: const TextStyle(
                          color: Color(0xFF71858F),
                          fontSize: 10.5,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: entries.isEmpty
                    ? const Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.receipt_long,
                              size: 36,
                              color: Color(0xFF5F747F),
                            ),
                            SizedBox(height: 8),
                            Text(
                              'No log entries',
                              style: TextStyle(
                                color: Color(0xFF80949E),
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
                        itemCount: entries.length,
                        itemBuilder: (context, index) {
                          return _LogTile(entry: entries[index]);
                        },
                      ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _LogTile extends StatelessWidget {
  const _LogTile({required this.entry});

  final AppLogEntry entry;

  @override
  Widget build(BuildContext context) {
    final accent = entry.isError ? kAmber : kAccent;
    return Container(
      margin: const EdgeInsets.only(bottom: 7),
      padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
      decoration: BoxDecoration(
        color: kSurface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: entry.isError
              ? kAmber.withValues(alpha: 0.22)
              : const Color(0x12FFFFFF),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                DateFormat('HH:mm:ss').format(entry.time),
                style: const TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 10.5,
                  color: Color(0xFF718690),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(5),
                ),
                child: Text(
                  entry.source.toUpperCase(),
                  style: TextStyle(
                    color: accent,
                    fontWeight: FontWeight.w800,
                    fontSize: 8.5,
                    letterSpacing: 0.5,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          Text(
            entry.message,
            style: TextStyle(
              fontSize: 12,
              height: 1.35,
              color: entry.isError
                  ? const Color(0xFFE6BE7E)
                  : const Color(0xFFCBD8DE),
            ),
          ),
          if (entry.detail != null && entry.detail!.isNotEmpty) ...[
            const SizedBox(height: 5),
            SelectableText(
              entry.detail!,
              style: const TextStyle(
                fontFamily: 'monospace',
                fontSize: 9.5,
                height: 1.35,
                color: Color(0xFF71858F),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
