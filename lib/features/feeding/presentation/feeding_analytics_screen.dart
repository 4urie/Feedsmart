import 'dart:async';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../features/activity/data/activity_repository.dart';
import '../../../features/iot/iot_providers.dart';
import '../../../features/pigs/domain/feeding_log_entry.dart';
import '../../../features/cages/data/cages_repository.dart';
import '../../../features/cages/domain/cage.dart';
import '../../../models/feeding_schedule.dart';
import '../../../models/feed_weight.dart';
import '../../../models/daily_consumption.dart';
import '../../../services/mock_iot_service.dart';

class FeedingAnalyticsScreen extends ConsumerWidget {
  const FeedingAnalyticsScreen({super.key});

  List<DailyConsumption> _dailyFromHistory(List<FeedWeight> history) {
    final now = DateTime.now();
    final days = List.generate(7, (i) {
      final date = DateTime(
        now.year,
        now.month,
        now.day,
      ).subtract(Duration(days: 6 - i));
      return DailyConsumption(date: date, feedGrams: 0, waterMl: 0);
    });

    for (final day in days) {
      final start = day.date;
      final end = start.add(const Duration(days: 1));
      final weights = history
          .where((e) => e.timestamp != null)
          .where(
            (e) => e.timestamp!.isAfter(start) && e.timestamp!.isBefore(end),
          )
          .map((e) => e.weightKg)
          .toList();

      if (weights.length >= 2) {
        final maxW = weights.reduce((a, b) => a > b ? a : b);
        final minW = weights.reduce((a, b) => a < b ? a : b);
        final grams = ((maxW - minW) * 1000).round();
        final idx = days.indexOf(day);
        days[idx] = DailyConsumption(
          date: day.date,
          feedGrams: grams < 0 ? 0 : grams,
          waterMl: 0,
        );
      }
    }

    return days;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final service = ref.watch(mockIotServiceProvider);
    final cages = ref.watch(cagesNotifierProvider);
    final sensorAsync = ref.watch(sensorReadingProvider);
    final feedHistoryAsync = ref.watch(feedHistoryProvider);
    final feedCurrentAsync = ref.watch(feedCurrentProvider);
    final feedingSchedulesAsync = ref.watch(feedingSchedulesProvider);
    final feedingLogsAsync = ref.watch(feedingLogsProvider);
    final activeCage = cages.isNotEmpty
        ? cages.firstWhere(
            (cage) => cage.feederId != null,
            orElse: () => cages.first,
          )
        : null;
    final history = feedHistoryAsync.value?.isNotEmpty == true
        ? _dailyFromHistory(feedHistoryAsync.value!)
        : service.penConsumptionHistory;
    final feedingSchedules = feedingSchedulesAsync.value?.isNotEmpty == true
        ? feedingSchedulesAsync.value!
        : service.feedingSchedules;
    final feedingLogs = feedingLogsAsync.value?.isNotEmpty == true
        ? feedingLogsAsync.value!
        : service.feedingLogs;
    final theme = Theme.of(context);

    final avgDailyGrams = history.isEmpty
        ? 0
        : history.map((e) => e.feedGrams).reduce((a, b) => a + b) ~/
              history.length;
    final weeklyTotal = history.fold<int>(0, (s, e) => s + e.feedGrams);
    final expectedWeekly =
        cages.fold<int>(0, (s, c) => s + c.dailyFeedTargetGrams) * 7;

    return Scaffold(
      appBar: AppBar(title: const Text('Feed Analytics')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // ── Summary row ──────────────────────────────────────────
          Row(
            children: [
              _StatChip(
                icon: Icons.eco_outlined,
                color: Colors.green.shade600,
                label: 'Avg Daily',
                value: '${(avgDailyGrams / 1000).toStringAsFixed(1)} kg',
              ),
              const SizedBox(width: 10),
              _StatChip(
                icon: Icons.calendar_view_week,
                color: Colors.teal.shade600,
                label: 'Weekly Total',
                value: '${(weeklyTotal / 1000).toStringAsFixed(1)} kg',
              ),
              const SizedBox(width: 10),
              _StatChip(
                icon: Icons.trending_up,
                color: Colors.indigo.shade500,
                label: 'vs Target',
                value: expectedWeekly > 0
                    ? '${((weeklyTotal / expectedWeekly) * 100).toStringAsFixed(0)}%'
                    : '—',
              ),
            ],
          ),
          const SizedBox(height: 14),

          // ── Silo status ──────────────────────────────────────────
          sensorAsync.when(
            loading: () => const SizedBox.shrink(),
            error: (_, _) => const SizedBox.shrink(),
            data: (reading) {
              const capacityKg = 50.0;
              final feedWeightKg = feedCurrentAsync.value?.weightKg;
              final feedPct = feedWeightKg == null
                  ? reading.feedLevel
                  : ((feedWeightKg / capacityKg) * 100)
                        .clamp(0, 100)
                        .toDouble();
              final siloGrams =
                  ((feedWeightKg ?? (capacityKg * feedPct / 100)) * 1000)
                      .round();
              final daysLeft = avgDailyGrams > 0
                  ? (siloGrams / avgDailyGrams).floor()
                  : 0;
              return _SiloCard(
                siloGrams: siloGrams,
                daysLeft: daysLeft,
                feedPct: feedPct,
              );
            },
          ),
          const SizedBox(height: 14),

          // ── 7-day bar chart ──────────────────────────────────────
          Text(
            '7-Day Feed Consumption',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 10),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: SizedBox(
                height: 200,
                child: BarChart(_buildBarChart(history, theme)),
              ),
            ),
          ),
          const SizedBox(height: 14),

          // ── Per-pig consumption table ─────────────────────────────
          Text(
            'Cage Consumption Today',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 10),
          _CageConsumptionTable(cages: cages),
          const SizedBox(height: 14),

          // ── Anomaly detection ─────────────────────────────────────
          _AnomalyCard(cages: cages),
          const SizedBox(height: 14),

          // ── Feeding control + schedule management ────────────────
          _FeedingActionCard(
            motorOn: service.feederMotorOn,
            cage: activeCage,
            onFeedNow: (durationSeconds) =>
                _handleFeedNow(
                  context,
                  ref,
                  service,
                  durationSeconds,
                  activeCage,
                ),
          ),
          const SizedBox(height: 14),
          _FeedingSchedulesCard(
            schedules: feedingSchedules,
            cages: cages,
            onAdd: () => _showScheduleEditor(
              context,
              service,
              activityRepository: ref.read(activityRepositoryProvider),
              cages: cages,
            ),
            onEdit: (schedule) => _showScheduleEditor(
              context,
              service,
              activityRepository: ref.read(activityRepositoryProvider),
              cages: cages,
              existing: schedule,
            ),
            onDelete: (schedule) => _confirmDeleteSchedule(
              context,
              service,
              ref.read(activityRepositoryProvider),
              schedule,
            ),
            onToggle: (schedule, enabled) {
              service.upsertFeedingSchedule(
                schedule.copyWith(enabled: enabled),
              );
              unawaited(
                ref
                    .read(activityRepositoryProvider)
                    .recordAudit(
                      action: enabled ? 'enable_schedule' : 'disable_schedule',
                      entityType: 'feeding_schedule',
                      entityId: schedule.id,
                      entityName: schedule.name,
                      details: {
                        'cage_id': schedule.cageId,
                        'grams': schedule.grams,
                        'duration_seconds': schedule.durationSeconds,
                      },
                    ),
              );
            },
          ),
          const SizedBox(height: 14),
          _FeedingLogsCard(logs: feedingLogs),
        ],
      ),
    );
  }

  Future<void> _handleFeedNow(
    BuildContext context,
    WidgetRef ref,
    MockIotService service,
    double durationSeconds,
    Cage? cage,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final error = await service.publishFeedCommand(
      cageId: cage?.id ?? "cage1",
      feederId: cage?.feederId,
      durationSeconds: durationSeconds,
    );
    if (error == null) {
      service.feedNow(
        cageId: cage?.id ?? "cage1",
        cageName: cage?.name ?? "Cage 1",
        feederId: cage?.feederId,
        durationSeconds: durationSeconds,
      );
      unawaited(
        ref
            .read(activityRepositoryProvider)
            .recordAudit(
              action: 'trigger_feeding',
              entityType: 'feed_command',
              entityName: cage == null ? 'Manual Feed' : '${cage.name} Feed',
              details: {
                'device_id': 'esp32_1',
                'cage_id': cage?.id ?? "cage1",
                'feeder_id': cage?.feederId,
                'duration_seconds': durationSeconds,
                'trigger': 'manual',
              },
            ),
      );
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            'Feed command sent for ${durationSeconds.toStringAsFixed(0)} seconds.',
          ),
        ),
      );
    } else {
      messenger.showSnackBar(
        SnackBar(content: Text('Feed command failed: $error')),
      );
    }
  }

  BarChartData _buildBarChart(List<dynamic> history, ThemeData theme) {
    final feedColor = Colors.green.shade500;
    final groups = history.asMap().entries.map((e) {
      return BarChartGroupData(
        x: e.key,
        barRods: [
          BarChartRodData(
            toY: (e.value.feedGrams as int) / 1000.0,
            color: feedColor,
            width: 16,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
          ),
        ],
      );
    }).toList();

    return BarChartData(
      maxY: 8,
      barGroups: groups,
      alignment: BarChartAlignment.spaceAround,
      gridData: FlGridData(
        show: true,
        drawVerticalLine: false,
        getDrawingHorizontalLine: (_) => FlLine(
          color: theme.dividerColor.withValues(alpha: 0.3),
          strokeWidth: 1,
        ),
      ),
      titlesData: FlTitlesData(
        show: true,
        topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
        rightTitles: const AxisTitles(
          sideTitles: SideTitles(showTitles: false),
        ),
        bottomTitles: AxisTitles(
          sideTitles: SideTitles(
            showTitles: true,
            getTitlesWidget: (value, meta) {
              if (value.toInt() >= 0 && value.toInt() < history.length) {
                final date = history[value.toInt()].date;
                return Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    DateFormat('MMM d').format(date),
                    style: theme.textTheme.labelSmall,
                  ),
                );
              }
              return const SizedBox.shrink();
            },
          ),
        ),
        leftTitles: AxisTitles(
          sideTitles: SideTitles(
            showTitles: true,
            reservedSize: 40,
            getTitlesWidget: (value, meta) {
              return Text(
                '${value.toInt()}kg',
                style: theme.textTheme.labelSmall,
              );
            },
          ),
        ),
      ),
      borderData: FlBorderData(show: false),
      barTouchData: BarTouchData(
        touchTooltipData: BarTouchTooltipData(
          getTooltipColor: (_) => theme.colorScheme.inverseSurface,
          getTooltipItem: (group, gi, rod, ri) => BarTooltipItem(
            '${rod.toY.toStringAsFixed(1)} kg',
            TextStyle(
              color: theme.colorScheme.onInverseSurface,
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}

class _StatChip extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String label;
  final String value;

  const _StatChip({
    required this.icon,
    required this.color,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Expanded(
      child: Card(
        elevation: 0,
        color: color.withValues(alpha: 0.10),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: color, size: 20),
              const SizedBox(height: 6),
              Text(
                value,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: color,
                ),
              ),
              Text(
                label,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  fontSize: 9,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SiloCard extends StatelessWidget {
  final int siloGrams;
  final int daysLeft;
  final double feedPct;

  const _SiloCard({
    required this.siloGrams,
    required this.daysLeft,
    required this.feedPct,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = daysLeft <= 2
        ? Colors.red.shade600
        : daysLeft <= 5
        ? Colors.orange.shade700
        : Colors.green.shade600;

    return Card(
      color: color.withValues(alpha: 0.08),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            Icon(Icons.storage_rounded, size: 32, color: color),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Silo Status',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    '${(siloGrams / 1000).toStringAsFixed(1)} kg remaining  •  ~$daysLeft days left',
                    style: theme.textTheme.bodySmall?.copyWith(color: color),
                  ),
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: feedPct / 100,
                      minHeight: 7,
                      backgroundColor: color.withValues(alpha: 0.2),
                      valueColor: AlwaysStoppedAnimation(color),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CageConsumptionTable extends StatelessWidget {
  final List<Cage> cages;
  const _CageConsumptionTable({required this.cages});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (cages.isEmpty) return const SizedBox.shrink();

    return Card(
      child: Column(
        children: cages.map((cage) {
          final ratio = cage.dailyFeedTargetGrams > 0
              ? (cage.feedConsumedGrams / cage.dailyFeedTargetGrams).clamp(
                  0.0,
                  1.2,
                )
              : 0.0;
          final isAnomaly = ratio > 1.1 || ratio < 0.3;
          return ListTile(
            leading: CircleAvatar(
              backgroundColor: isAnomaly
                  ? Colors.orange.shade100
                  : theme.colorScheme.primaryContainer,
              child: Icon(
                isAnomaly
                    ? Icons.warning_amber_rounded
                    : Icons.grid_view_rounded,
                size: 18,
                color: isAnomaly
                    ? Colors.orange.shade700
                    : theme.colorScheme.onPrimaryContainer,
              ),
            ),
            title: Text(
              cage.name,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            subtitle: Text(
              '${cage.feedConsumedGrams} g / ${cage.dailyFeedTargetGrams} g target',
              style: theme.textTheme.labelSmall,
            ),
            trailing: SizedBox(
              width: 80,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    '${(ratio * 100).toStringAsFixed(0)}%',
                    style: theme.textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: isAnomaly
                          ? Colors.orange.shade700
                          : Colors.green.shade600,
                    ),
                  ),
                  const SizedBox(height: 3),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(3),
                    child: LinearProgressIndicator(
                      value: ratio.clamp(0.0, 1.0),
                      minHeight: 5,
                      backgroundColor: Colors.green.withValues(alpha: 0.15),
                      valueColor: AlwaysStoppedAnimation(
                        isAnomaly
                            ? Colors.orange.shade700
                            : Colors.green.shade600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            dense: true,
          );
        }).toList(),
      ),
    );
  }
}

class _AnomalyCard extends StatelessWidget {
  final List<Cage> cages;
  const _AnomalyCard({required this.cages});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final anomalies = cages.where((cage) {
      if (cage.dailyFeedTargetGrams == 0) return false;
      final ratio = cage.feedConsumedGrams / cage.dailyFeedTargetGrams;
      return ratio > 1.1 || ratio < 0.3;
    }).toList();

    if (anomalies.isEmpty) {
      return Card(
        color: Colors.green.shade50,
        elevation: 0,
        child: ListTile(
          leading: Icon(
            Icons.check_circle_outline,
            color: Colors.green.shade600,
          ),
          title: const Text('No abnormal cage consumption detected'),
          subtitle: const Text('All cages are feeding within normal range.'),
        ),
      );
    }

    return Card(
      color: Colors.orange.shade50,
      elevation: 0,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
            child: Text(
              'Abnormal Consumption Detected',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
                color: Colors.orange.shade800,
              ),
            ),
          ),
          ...anomalies.map((cage) {
            final ratio = cage.feedConsumedGrams / cage.dailyFeedTargetGrams;
            return ListTile(
              leading: Icon(
                Icons.warning_amber_rounded,
                color: Colors.orange.shade700,
                size: 20,
              ),
              title: Text(
                cage.name,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              subtitle: Text(
                ratio < 0.3
                    ? 'Low cage consumption: ${cage.feedConsumedGrams}g (${(ratio * 100).toStringAsFixed(0)}% of target)'
                    : 'High cage consumption: ${cage.feedConsumedGrams}g (${(ratio * 100).toStringAsFixed(0)}% of target)',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: Colors.orange.shade700,
                ),
              ),
              dense: true,
            );
          }),
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}

class _FeedingActionCard extends StatefulWidget {
  final bool motorOn;
  final Cage? cage;
  final ValueChanged<double> onFeedNow;

  const _FeedingActionCard({
    required this.motorOn,
    required this.cage,
    required this.onFeedNow,
  });

  @override
  State<_FeedingActionCard> createState() => _FeedingActionCardState();
}

class _FeedingActionCardState extends State<_FeedingActionCard> {
  double _durationSeconds = 5;

  void _adjustDuration(double delta) {
    setState(() {
      _durationSeconds = (_durationSeconds + delta).clamp(1, 30).toDouble();
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = widget.motorOn ? Colors.green.shade600 : Colors.blue.shade700;
    final durationLabel = '${_durationSeconds.toStringAsFixed(0)}s';

    return Card(
      elevation: 0,
      color: color.withValues(alpha: 0.08),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.settings_remote, color: color),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Feeder Motor',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    widget.motorOn ? 'ON' : 'IDLE',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: color,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              widget.cage == null
                  ? 'No cage is assigned to a feeder yet.'
                  : 'Target: ${widget.cage!.name}${widget.cage!.feederId == null ? '' : ' • ${widget.cage!.feederId}'}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              widget.motorOn
                  ? 'The feeder motor is currently dispensing feed.'
                  : 'Trigger a manual feed cycle for the selected cage or let a schedule start it automatically.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Text(
                  'Duration',
                  style: theme.textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const Spacer(),
                IconButton.filledTonal(
                  tooltip: 'Decrease duration',
                  onPressed: widget.motorOn ? null : () => _adjustDuration(-1),
                  icon: const Icon(Icons.remove),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  width: 52,
                  child: Center(
                    child: Text(
                      durationLabel,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filledTonal(
                  tooltip: 'Increase duration',
                  onPressed: widget.motorOn ? null : () => _adjustDuration(1),
                  icon: const Icon(Icons.add),
                ),
              ],
            ),
            Slider(
              value: _durationSeconds,
              min: 1,
              max: 30,
              divisions: 29,
              label: durationLabel,
              onChanged: widget.motorOn
                  ? null
                  : (value) => setState(() => _durationSeconds = value),
            ),
            const SizedBox(height: 8),
            FilledButton.icon(
              onPressed: widget.motorOn
                  ? null
                  : () => widget.onFeedNow(_durationSeconds),
              icon: const Icon(Icons.play_arrow_rounded),
              label: Text('Feed Now ($durationLabel)'),
            ),
          ],
        ),
      ),
    );
  }
}

class _FeedingSchedulesCard extends StatelessWidget {
  final List<FeedingSchedule> schedules;
  final List<Cage> cages;
  final VoidCallback onAdd;
  final ValueChanged<FeedingSchedule> onEdit;
  final ValueChanged<FeedingSchedule> onDelete;
  final void Function(FeedingSchedule schedule, bool enabled) onToggle;

  const _FeedingSchedulesCard({
    required this.schedules,
    required this.cages,
    required this.onAdd,
    required this.onEdit,
    required this.onDelete,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Feeding Schedules',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                TextButton.icon(
                  onPressed: onAdd,
                  icon: const Icon(Icons.add, size: 16),
                  label: const Text('Add'),
                ),
              ],
            ),
            const SizedBox(height: 6),
            if (schedules.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  'No feeding schedules yet. Add one to automate the feeder motor.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              )
            else
              ...schedules.map(
                (schedule) => Card(
                  margin: const EdgeInsets.only(top: 10),
                  color: theme.colorScheme.surfaceContainerHighest,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                schedule.name,
                                style: theme.textTheme.titleSmall?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            Switch(
                              value: schedule.enabled,
                              onChanged: (value) => onToggle(schedule, value),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            _MiniChip(
                              icon: Icons.schedule,
                              label: schedule.timeLabel,
                              color: Colors.blue.shade700,
                            ),
                            _MiniChip(
                              icon: Icons.view_module_outlined,
                              label: cages
                                  .firstWhere(
                                    (cage) => cage.id == schedule.cageId,
                                    orElse: () => Cage(
                                      id: schedule.cageId,
                                      name: schedule.cageId,
                                      capacity: 0,
                                    ),
                                  )
                                  .name,
                              color: Colors.indigo.shade700,
                            ),
                            _MiniChip(
                              icon: Icons.grass_rounded,
                              label: '${schedule.grams} g',
                              color: Colors.green.shade700,
                            ),
                            _MiniChip(
                              icon: Icons.timer_outlined,
                              label:
                                  '${schedule.durationSeconds.toStringAsFixed(0)} s',
                              color: Colors.orange.shade700,
                            ),
                            _MiniChip(
                              icon: schedule.enabled
                                  ? Icons.toggle_on
                                  : Icons.toggle_off,
                              label: schedule.enabled ? 'Enabled' : 'Paused',
                              color: schedule.enabled
                                  ? Colors.green.shade700
                                  : Colors.grey.shade700,
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Text(
                              schedule.lastTriggeredAt == null
                                  ? 'Never triggered'
                                  : 'Last triggered ${DateFormat('MMM d, HH:mm').format(schedule.lastTriggeredAt!)}',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                            const Spacer(),
                            IconButton(
                              tooltip: 'Edit schedule',
                              onPressed: () => onEdit(schedule),
                              icon: const Icon(Icons.edit_outlined),
                            ),
                            IconButton(
                              tooltip: 'Delete schedule',
                              onPressed: () => onDelete(schedule),
                              icon: Icon(
                                Icons.delete_outline,
                                color: Colors.red.shade600,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _FeedingLogsCard extends StatelessWidget {
  final List<FeedingLogEntry> logs;

  const _FeedingLogsCard({required this.logs});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Feeding History',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            if (logs.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  'No feeding logs yet. Automatic and manual feeds will be stored here.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              )
            else
              ...logs
                  .take(8)
                  .map(
                    (log) => Card(
                      margin: const EdgeInsets.only(top: 10),
                      color: theme.colorScheme.surfaceContainerHighest,
                      child: ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 4,
                        ),
                        leading: CircleAvatar(
                          backgroundColor: log.trigger == FeedingTrigger.manual
                              ? Colors.blue.shade100
                              : Colors.orange.shade100,
                          child: Icon(
                            log.trigger == FeedingTrigger.manual
                                ? Icons.touch_app
                                : Icons.auto_awesome,
                            color: log.trigger == FeedingTrigger.manual
                                ? Colors.blue.shade700
                                : Colors.orange.shade700,
                            size: 18,
                          ),
                        ),
                        title: Text(
                          log.scheduleName,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        subtitle: Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                            _MiniChip(
                              icon: Icons.label_outline,
                              label: log.trigger.label,
                              color: log.trigger == FeedingTrigger.manual
                                  ? Colors.blue.shade700
                                  : Colors.orange.shade700,
                            ),
                            _MiniChip(
                              icon: Icons.view_module_outlined,
                              label: log.cageName,
                              color: Colors.indigo.shade700,
                            ),
                            _MiniChip(
                              icon: Icons.verified_outlined,
                              label: log.status.label,
                                color: Colors.green.shade700,
                              ),
                              _MiniChip(
                                icon: Icons.timer_outlined,
                                label:
                                    '${log.durationSeconds.toStringAsFixed(1)} s',
                                color: Colors.teal.shade700,
                              ),
                              _MiniChip(
                                icon: Icons.grass_rounded,
                                label: '${log.grams} g',
                                color: Colors.green.shade700,
                              ),
                            ],
                          ),
                        ),
                        trailing: Text(
                          DateFormat('MMM d, HH:mm').format(log.timestamp),
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ),
                  ),
          ],
        ),
      ),
    );
  }
}

class _MiniChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;

  const _MiniChip({
    required this.icon,
    required this.label,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 4),
          Text(
            label,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: color,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

Future<void> _confirmDeleteSchedule(
  BuildContext context,
  MockIotService service,
  ActivityRepository activityRepository,
  FeedingSchedule schedule,
) async {
  final shouldDelete = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Delete schedule?'),
      content: Text('Remove "${schedule.name}" from the feeding plan?'),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: const Text('Delete'),
        ),
      ],
    ),
  );

  if (shouldDelete == true) {
    await service.deleteFeedingSchedule(schedule.id);
    unawaited(
      activityRepository.recordAudit(
        action: 'delete_feeding_schedule',
        entityType: 'feeding_schedule',
        entityId: schedule.id,
        entityName: schedule.name,
        details: {'grams': schedule.grams},
      ),
    );
  }
}

Future<void> _showScheduleEditor(
  BuildContext context,
  MockIotService service, {
  required ActivityRepository activityRepository,
  required List<Cage> cages,
  FeedingSchedule? existing,
}) async {
  final formKey = GlobalKey<FormState>();
  final nameController = TextEditingController(text: existing?.name ?? '');
  final gramsController = TextEditingController(
    text: (existing?.grams ?? 400).toString(),
  );
  final durationController = TextEditingController(
    text: (existing?.durationSeconds ?? 5).toStringAsFixed(0),
  );
  var selectedCageId =
      existing?.cageId ?? (cages.isNotEmpty ? cages.first.id : 'cage1');
  var selectedTime = TimeOfDay(
    hour: existing?.hour ?? TimeOfDay.now().hour,
    minute: existing?.minute ?? TimeOfDay.now().minute,
  );
  var enabled = existing?.enabled ?? true;

  await showDialog<void>(
    context: context,
    builder: (dialogContext) {
      return StatefulBuilder(
        builder: (dialogContext, setState) {
          return AlertDialog(
            title: Text(existing == null ? 'Add Schedule' : 'Edit Schedule'),
            content: Form(
              key: formKey,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextFormField(
                      controller: nameController,
                      decoration: const InputDecoration(
                        labelText: 'Schedule name',
                      ),
                      validator: (value) =>
                          value == null || value.trim().isEmpty
                          ? 'Enter a schedule name'
                          : null,
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue: selectedCageId,
                      decoration: const InputDecoration(labelText: 'Cage'),
                      items: cages.isEmpty
                          ? [
                              DropdownMenuItem(
                                value: selectedCageId,
                                child: Text(selectedCageId),
                              ),
                            ]
                          : cages
                              .map(
                                (cage) => DropdownMenuItem(
                                  value: cage.id,
                                  child: Text(
                                    cage.feederId == null
                                        ? cage.name
                                        : '${cage.name} (${cage.feederId})',
                                  ),
                                ),
                              )
                              .toList(),
                      onChanged: (value) {
                        if (value != null) {
                          setState(() => selectedCageId = value);
                        }
                      },
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () async {
                              final picked = await showTimePicker(
                                context: dialogContext,
                                initialTime: selectedTime,
                              );
                              if (picked != null) {
                                setState(() => selectedTime = picked);
                              }
                            },
                            icon: const Icon(Icons.schedule),
                            label: Text(
                              'Time: ${selectedTime.format(dialogContext)}',
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: gramsController,
                      decoration: const InputDecoration(
                        labelText: 'Feed amount (g)',
                      ),
                      keyboardType: TextInputType.number,
                      validator: (value) {
                        final grams = int.tryParse(value ?? '');
                        if (grams == null || grams <= 0) {
                          return 'Enter a valid feed amount';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: durationController,
                      decoration: const InputDecoration(
                        labelText: 'Motor run duration (seconds)',
                      ),
                      keyboardType: TextInputType.number,
                      validator: (value) {
                        final duration = double.tryParse(value ?? '');
                        if (duration == null || duration <= 0) {
                          return 'Enter a valid duration';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 8),
                    SwitchListTile.adaptive(
                      value: enabled,
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Enabled'),
                      onChanged: (value) => setState(() => enabled = value),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () {
                  if (formKey.currentState!.validate()) {
                    Navigator.of(dialogContext).pop();
                    final schedule = FeedingSchedule(
                      id:
                          existing?.id ??
                          DateTime.now().millisecondsSinceEpoch.toString(),
                      name: nameController.text.trim(),
                      cageId: selectedCageId,
                      hour: selectedTime.hour,
                      minute: selectedTime.minute,
                      grams: int.parse(gramsController.text.trim()),
                      durationSeconds: double.parse(
                        durationController.text.trim(),
                      ),
                      enabled: enabled,
                    );
                    service.upsertFeedingSchedule(schedule);
                    unawaited(
                      activityRepository.recordAudit(
                        action: existing == null
                            ? 'create_feeding_schedule'
                            : 'update_feeding_schedule',
                        entityType: 'feeding_schedule',
                        entityId: schedule.id,
                        entityName: schedule.name,
        details: {
          'hour': schedule.hour,
          'minute': schedule.minute,
          'cage_id': schedule.cageId,
          'grams': schedule.grams,
          'duration_seconds': schedule.durationSeconds,
          'enabled': schedule.enabled,
                        },
                      ),
                    );
                  }
                },
                child: Text(existing == null ? 'Add' : 'Save'),
              ),
            ],
          );
        },
      );
    },
  );
}


