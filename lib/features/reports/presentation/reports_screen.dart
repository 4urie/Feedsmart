import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../features/iot/iot_providers.dart';
import '../../../models/history_entry.dart';

class ReportsScreen extends ConsumerWidget {
  const ReportsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final service = ref.watch(mockIotServiceProvider);
    final history = service.history;

    return DefaultTabController(
      length: 4,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Reports & History'),
          bottom: const TabBar(
            isScrollable: true,
            tabs: [
              Tab(text: 'All Logs'),
              Tab(text: 'Feeding'),
              Tab(text: 'Sensors'),
              Tab(text: 'Pig Records'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            _LogList(
                entries: history,
                type: null,
                onExport: () => _export(context, history)),
            _LogList(
                entries: history
                    .where(
                        (e) => e.type == HistoryType.feedingLog)
                    .toList(),
                type: HistoryType.feedingLog,
                onExport: () => _export(
                    context,
                    history
                        .where((e) => e.type == HistoryType.feedingLog)
                        .toList())),
            _LogList(
                entries: history
                    .where((e) =>
                        e.type == HistoryType.sensorReading)
                    .toList(),
                type: HistoryType.sensorReading,
                onExport: () => _export(
                    context,
                    history
                        .where((e) =>
                            e.type == HistoryType.sensorReading)
                        .toList())),
            _PigActivityLog(service: service),
          ],
        ),
      ),
    );
  }

  void _export(BuildContext context, List<HistoryEntry> entries) {
    final csv = StringBuffer('Timestamp,Type,Message\n');
    for (final e in entries) {
      csv.writeln(
          '${e.timestamp.toIso8601String()},${e.type.key},"${e.message}"');
    }
    Clipboard.setData(ClipboardData(text: csv.toString()));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('CSV copied to clipboard')),
    );
  }
}

class _LogList extends StatelessWidget {
  final List<HistoryEntry> entries;
  final HistoryType? type;
  final VoidCallback onExport;

  const _LogList(
      {required this.entries, required this.type, required this.onExport});

  IconData _icon(HistoryEntry e) {
    switch (e.type) {
      case HistoryType.feedingLog:
        return Icons.restaurant;
      case HistoryType.sensorReading:
        return Icons.sensors;
    }
  }

  Color _iconColor(HistoryEntry e) {
    switch (e.type) {
      case HistoryType.feedingLog:
        return Colors.green.shade600;
      case HistoryType.sensorReading:
        return Colors.teal.shade600;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      children: [
        Padding(
          padding:
              const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            children: [
              Text('${entries.length} records',
                  style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant)),
              const Spacer(),
              TextButton.icon(
                icon: const Icon(Icons.copy, size: 16),
                label: const Text('Export CSV'),
                onPressed: onExport,
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView.separated(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            itemCount: entries.length,
            separatorBuilder: (_, _) => const SizedBox(height: 6),
            itemBuilder: (_, i) {
              final e = entries[i];
              return Card(
                elevation: 0,
                color:
                    theme.colorScheme.surfaceContainerHighest,
                child: ListTile(
                  leading: Icon(_icon(e),
                      color: _iconColor(e), size: 20),
                  title: Text(e.message,
                      style: theme.textTheme.bodySmall,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis),
                  trailing: Text(
                    _fmt(e.timestamp),
                    style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant),
                  ),
                  dense: true,
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  String _fmt(DateTime dt) {
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    return '${dt.month}/${dt.day} $h:$m';
  }
}

class _PigActivityLog extends StatelessWidget {
  final dynamic service;
  const _PigActivityLog({required this.service});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final pigs = service.pigs as List<dynamic>;
    return ListView.separated(
      padding: const EdgeInsets.all(12),
      itemCount: pigs.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (_, i) {
        final p = pigs[i];
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.pets, size: 18),
                    const SizedBox(width: 8),
                    Text(p.name as String,
                        style: theme.textTheme.titleSmall
                            ?.copyWith(fontWeight: FontWeight.w700)),
                    const SizedBox(width: 8),
                    Text(p.rfid as String,
                        style: theme.textTheme.labelSmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                            fontFamily: 'monospace')),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    _ActivityChip(
                      icon: Icons.nfc,
                      color: Colors.purple.shade600,
                      label: 'RFID ID',
                    ),
                    const SizedBox(width: 8),
                    _ActivityChip(
                      icon: Icons.grid_view_rounded,
                      color: Colors.teal.shade600,
                      label: 'Cage: ${p.cageId ?? 'Unassigned'}',
                    ),
                  ],
                ),
                if ((p.lastFedAt as DateTime?) != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    'Last fed: ${_ago(p.lastFedAt as DateTime)}',
                    style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  String _ago(DateTime dt) {
    final diff = DateTime.now().difference(dt);
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    return '${diff.inHours}h ago';
  }
}

class _ActivityChip extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String label;

  const _ActivityChip(
      {required this.icon, required this.color, required this.label});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding:
          const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: color),
          const SizedBox(width: 5),
          Text(label,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: color, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}
