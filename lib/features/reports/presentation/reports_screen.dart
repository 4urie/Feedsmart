import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../features/activity/data/activity_repository.dart';
import '../../../features/auth/domain/user_role.dart';
import '../../../features/auth/presentation/auth_providers.dart';
import '../../../features/iot/iot_providers.dart';
import '../../../models/history_entry.dart';
import '../data/records_repository.dart';
import 'saved_records_tabs.dart';

class ReportsScreen extends ConsumerWidget {
  const ReportsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final service = ref.watch(mockIotServiceProvider);
    final history = service.history;
    final user = ref.watch(currentUserProvider);
    final isAdmin = user?.role == UserRole.admin;
    final cloudHistory = ref.watch(recordsRepositoryProvider) != null;
    final tabs = [
      const Tab(text: 'All Logs'),
      const Tab(text: 'Feeding'),
      const Tab(text: 'Sensors'),
      const Tab(text: 'Pig Records'),
      const Tab(text: 'Handover'),
      if (isAdmin) const Tab(text: 'Activity'),
      if (isAdmin) const Tab(text: 'Recovery'),
    ];
    final views = [
      if (cloudHistory)
        const SavedMetricHistoryTab(kind: 'all')
      else
        _LogList(
          entries: history,
          type: null,
          onExport: () => _export(context, history),
        ),
      if (cloudHistory)
        const SavedMetricHistoryTab(kind: 'feeding')
      else
        _LogList(
          entries: history
              .where((e) => e.type == HistoryType.feedingLog)
              .toList(),
          type: HistoryType.feedingLog,
          onExport: () => _export(
            context,
            history.where((e) => e.type == HistoryType.feedingLog).toList(),
          ),
        ),
      if (cloudHistory)
        const SavedMetricHistoryTab(kind: 'sensors')
      else
        _LogList(
          entries: history
              .where((e) => e.type == HistoryType.sensorReading)
              .toList(),
          type: HistoryType.sensorReading,
          onExport: () => _export(
            context,
            history.where((e) => e.type == HistoryType.sensorReading).toList(),
          ),
        ),
      if (cloudHistory)
        const SavedMetricHistoryTab(kind: 'pigs')
      else
        _PigActivityLog(service: service),
      const _HandoverLogTab(),
      if (isAdmin) const _ActivityHistoryTab(),
      if (isAdmin) const BackupRecoveryTab(),
    ];

    return DefaultTabController(
      length: tabs.length,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Reports & History'),
          bottom: TabBar(isScrollable: true, tabs: tabs),
        ),
        body: TabBarView(children: views),
      ),
    );
  }

  void _export(BuildContext context, List<HistoryEntry> entries) {
    final csv = StringBuffer('Timestamp,Type,Message\n');
    for (final e in entries) {
      csv.writeln(
        '${e.timestamp.toIso8601String()},${e.type.key},"${e.message}"',
      );
    }
    Clipboard.setData(ClipboardData(text: csv.toString()));
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('CSV copied to clipboard')));
  }
}

class _LogList extends StatelessWidget {
  final List<HistoryEntry> entries;
  final HistoryType? type;
  final VoidCallback onExport;

  const _LogList({
    required this.entries,
    required this.type,
    required this.onExport,
  });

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
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            children: [
              Text(
                '${entries.length} records',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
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
                color: theme.colorScheme.surfaceContainerHighest,
                child: ListTile(
                  leading: Icon(_icon(e), color: _iconColor(e), size: 20),
                  title: Text(
                    e.message,
                    style: theme.textTheme.bodySmall,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: Text(
                    _fmt(e.timestamp),
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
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

class _HandoverLogTab extends ConsumerStatefulWidget {
  const _HandoverLogTab();

  @override
  ConsumerState<_HandoverLogTab> createState() => _HandoverLogTabState();
}

class _HandoverLogTabState extends ConsumerState<_HandoverLogTab> {
  final _noteController = TextEditingController();
  final _cageController = TextEditingController();
  final _pigController = TextEditingController();
  bool _saving = false;

  @override
  void dispose() {
    _noteController.dispose();
    _cageController.dispose();
    _pigController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final logsAsync = ref.watch(handoverLogsProvider);
    final theme = Theme.of(context);

    return Column(
      children: [
        Card(
          margin: const EdgeInsets.all(12),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              children: [
                TextField(
                  controller: _noteController,
                  minLines: 2,
                  maxLines: 4,
                  decoration: const InputDecoration(
                    labelText: 'Shift handover note',
                    hintText: 'Cage 3 feeder checked',
                    prefixIcon: Icon(Icons.edit_note),
                    alignLabelWithHint: true,
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _cageController,
                        decoration: const InputDecoration(
                          labelText: 'Cage',
                          hintText: 'cage3',
                          prefixIcon: Icon(Icons.grid_view_rounded),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: _pigController,
                        decoration: const InputDecoration(
                          labelText: 'Pig QR ID',
                          hintText: 'PIG-XXXXXXXX',
                          prefixIcon: Icon(Icons.qr_code_2),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Align(
                  alignment: Alignment.centerRight,
                  child: FilledButton.icon(
                    onPressed: _saving ? null : _save,
                    icon: const Icon(Icons.add_comment_outlined),
                    label: Text(_saving ? 'Saving...' : 'Add Note'),
                  ),
                ),
              ],
            ),
          ),
        ),
        Expanded(
          child: logsAsync.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (error, _) => Center(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text('Unable to load handover notes: $error'),
              ),
            ),
            data: (logs) {
              if (logs.isEmpty) {
                return Center(
                  child: Text(
                    'No handover notes yet.',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                );
              }

              return RefreshIndicator(
                onRefresh: () => ref.refresh(handoverLogsProvider.future),
                child: ListView.separated(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                  itemCount: logs.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (_, i) => _HandoverTile(log: logs[i]),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Future<void> _save() async {
    final note = _noteController.text.trim();
    if (note.isEmpty) return;

    setState(() => _saving = true);
    try {
      await ref
          .read(activityRepositoryProvider)
          .addHandoverNote(
            note: note,
            cageId: _cageController.text,
            pigRfid: _pigController.text.toUpperCase(),
          );
      _noteController.clear();
      _cageController.clear();
      _pigController.clear();
      ref.invalidate(handoverLogsProvider);
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Handover note added.')));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }
}

class _HandoverTile extends StatelessWidget {
  final HandoverLog log;

  const _HandoverTile({required this.log});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: ListTile(
        leading: const Icon(Icons.assignment_turned_in_outlined),
        title: Text(log.note),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              _ActivityChip(
                icon: Icons.person_outline,
                color: theme.colorScheme.primary,
                label: log.createdByUsername ?? 'unknown',
              ),
              if (log.cageId != null)
                _ActivityChip(
                  icon: Icons.grid_view_rounded,
                  color: Colors.teal.shade700,
                  label: log.cageId!,
                ),
              if (log.pigRfid != null)
                _ActivityChip(
                  icon: Icons.nfc,
                  color: Colors.purple.shade600,
                  label: log.pigRfid!,
                ),
            ],
          ),
        ),
        trailing: Text(
          _fmt(log.createdAt),
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }

  String _fmt(DateTime dt) {
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    return '${dt.month}/${dt.day} $h:$m';
  }
}

class _ActivityHistoryTab extends ConsumerWidget {
  const _ActivityHistoryTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final logsAsync = ref.watch(activityLogsProvider);
    final theme = Theme.of(context);

    return logsAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, _) => Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Text('Unable to load activity history: $error'),
        ),
      ),
      data: (logs) {
        if (logs.isEmpty) {
          return Center(
            child: Text(
              'No activity recorded yet.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          );
        }

        return RefreshIndicator(
          onRefresh: () => ref.refresh(activityLogsProvider.future),
          child: ListView.separated(
            padding: const EdgeInsets.all(12),
            itemCount: logs.length,
            separatorBuilder: (_, _) => const SizedBox(height: 8),
            itemBuilder: (_, i) => _ActivityLogTile(log: logs[i]),
          ),
        );
      },
    );
  }
}

class _ActivityLogTile extends StatelessWidget {
  final ActivityLog log;

  const _ActivityLogTile({required this.log});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final title = _actionLabel(log.action);
    return Card(
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: theme.colorScheme.primaryContainer,
          child: Icon(
            _actionIcon(log.action),
            color: theme.colorScheme.onPrimaryContainer,
            size: 18,
          ),
        ),
        title: Text(
          log.entityName == null ? title : '$title: ${log.entityName}',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodyMedium?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              _ActivityChip(
                icon: Icons.person_outline,
                color: Colors.indigo.shade600,
                label: log.actorUsername ?? 'unknown',
              ),
              _ActivityChip(
                icon: Icons.category_outlined,
                color: Colors.blueGrey.shade700,
                label: log.entityType,
              ),
              if (log.actorRole != null)
                _ActivityChip(
                  icon: Icons.verified_user_outlined,
                  color: Colors.green.shade700,
                  label: log.actorRole!,
                ),
            ],
          ),
        ),
        trailing: Text(
          _fmt(log.createdAt),
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }

  IconData _actionIcon(String action) {
    if (action.contains('pig')) return Icons.pets;
    if (action.contains('feeding') || action.contains('feed')) {
      return Icons.restaurant;
    }
    if (action.contains('schedule')) return Icons.schedule;
    if (action.contains('alert')) return Icons.notifications_active_outlined;
    if (action.contains('account') || action.contains('user')) {
      return Icons.manage_accounts_outlined;
    }
    return Icons.history;
  }

  String _actionLabel(String action) {
    return action
        .split('_')
        .where((part) => part.isNotEmpty)
        .map((part) => part[0].toUpperCase() + part.substring(1))
        .join(' ');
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
                    Text(
                      p.name as String,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      p.rfid as String,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                        fontFamily: 'monospace',
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    _ActivityChip(
                      icon: Icons.qr_code_2,
                      color: Colors.purple.shade600,
                      label: 'QR ID',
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
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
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

  const _ActivityChip({
    required this.icon,
    required this.color,
    required this.label,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: color),
          const SizedBox(width: 5),
          Text(
            label,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: color,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
