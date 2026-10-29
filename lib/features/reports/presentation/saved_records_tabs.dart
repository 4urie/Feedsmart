import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../data/records_repository.dart';

String _time(DateTime value) =>
    DateFormat('yyyy-MM-dd HH:mm:ss').format(value.toLocal());

class SavedMetricHistoryTab extends ConsumerWidget {
  final String kind;
  const SavedMetricHistoryTab({super.key, required this.kind});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = metricHistoryProvider(kind);
    return ref
        .watch(provider)
        .when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (_, _) => _LoadError(
            message:
                'Saved history is unavailable. Check your connection and database setup.',
            retry: () => ref.invalidate(provider),
          ),
          data: (rows) => Column(
            children: [
              Padding(
                padding: const EdgeInsets.all(12),
                child: Wrap(
                  spacing: 12,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text('Latest ${rows.length} saved records (up to 200)'),
                    IconButton(
                      tooltip: 'Refresh history',
                      onPressed: () => ref.invalidate(provider),
                      icon: const Icon(Icons.refresh),
                    ),
                    TextButton.icon(
                      onPressed: rows.isEmpty
                          ? null
                          : () async {
                              await Clipboard.setData(
                                ClipboardData(text: metricsCsv(rows)),
                              );
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text(
                                      'Displayed records copied as CSV with UTC timestamps.',
                                    ),
                                  ),
                                );
                              }
                            },
                      icon: const Icon(Icons.copy),
                      label: const Text('Export displayed'),
                    ),
                    const Text('Times shown in your device timezone.'),
                  ],
                ),
              ),
              Expanded(
                child: rows.isEmpty
                    ? const Center(child: Text('No saved records yet.'))
                    : ListView.builder(
                        itemCount: rows.length,
                        itemBuilder: (context, index) {
                          final row = rows[index];
                          return Card(
                            margin: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 4,
                            ),
                            child: Padding(
                              padding: const EdgeInsets.all(12),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    row.title,
                                    style: Theme.of(
                                      context,
                                    ).textTheme.titleSmall,
                                  ),
                                  Text(row.summary),
                                  Text(
                                    '${row.operation == 'baseline' ? 'Imported existing record' : row.operation} · Recorded ${_time(row.recordedAt)}',
                                  ),
                                  if (row.sourceTime != null)
                                    Text(
                                      'Source time: ${_time(row.sourceTime!)}',
                                    ),
                                  if (row.clockWarning)
                                    const Text(
                                      'Source clock is missing or suspect; use the recorded time.',
                                    ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        );
  }
}

class BackupRecoveryTab extends ConsumerWidget {
  const BackupRecoveryTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(recordsRepositoryProvider) == null) {
      return const Center(
        child: Text('Demo mode: cloud backups are not configured.'),
      );
    }
    return ref
        .watch(backupRunsProvider)
        .when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (_, _) => _LoadError(
            message:
                'Backup status is unavailable. Check your connection and database setup.',
            retry: () => ref.invalidate(backupRunsProvider),
          ),
          data: (runs) {
            final current = runs.any(
              (run) => run.isCurrentAt(DateTime.now().toUtc()),
            );
            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(
                  'Database recovery',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 8),
                Text(
                  runs.isEmpty
                      ? 'No backup run recorded. Backup setup is required.'
                      : current
                      ? 'A recent backup upload is recorded.'
                      : 'Backup overdue or unavailable. Check the backup workflow.',
                ),
                const SizedBox(height: 8),
                const Text(
                  'Scheduled daily at 02:17 Singapore time. Encrypted backups are retained for 7 days. '
                  'A completed run means the archive was checked and uploaded; a restore drill is still required.',
                ),
                TextButton.icon(
                  onPressed: () => ref.invalidate(backupRunsProvider),
                  icon: const Icon(Icons.refresh),
                  label: const Text('Refresh backup status'),
                ),
                for (final run in runs)
                  Card(
                    child: ListTile(
                      leading: Icon(
                        run.status == 'completed'
                            ? Icons.cloud_done_outlined
                            : run.status == 'failed'
                            ? Icons.error_outline
                            : Icons.schedule,
                      ),
                      title: Text(
                        run.status == 'running' &&
                                DateTime.now()
                                        .toUtc()
                                        .difference(run.startedAt)
                                        .inHours >=
                                    1
                            ? 'Interrupted or stalled backup'
                            : run.status,
                      ),
                      subtitle: Text(
                        'Started ${_time(run.startedAt)}'
                        '${run.completedAt == null ? '' : '\nFinished ${_time(run.completedAt!)}'}'
                        '${run.expiresAt == null ? '' : '\nRetention ends ${_time(run.expiresAt!)}'}',
                      ),
                    ),
                  ),
                const SizedBox(height: 12),
                const Text(
                  'Recovery: retrieve the encrypted archive from the private repository, verify it, '
                  'and restore into a separate Supabase project using the recovery guide. '
                  'Keep feeders disarmed until records and schedules have been checked.',
                ),
              ],
            );
          },
        );
  }
}

class _LoadError extends StatelessWidget {
  final String message;
  final VoidCallback retry;
  const _LoadError({required this.message, required this.retry});
  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(message),
          TextButton(onPressed: retry, child: const Text('Retry')),
        ],
      ),
    ),
  );
}
