import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../features/auth/domain/user_permission.dart';
import '../../../features/auth/presentation/auth_providers.dart';
import '../../../features/cages/data/cages_repository.dart';
import '../../../features/iot/iot_providers.dart';
import '../../../features/pigs/data/pigs_repository.dart';
import '../../../models/daily_consumption.dart';
import '../../../models/feed_weight.dart';
import '../../../models/pig.dart';

class AdminAnalyticsScreen extends ConsumerWidget {
  const AdminAnalyticsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(currentUserProvider);

    // Role guard: redirect caretakers with a clear message.
    if (user?.can(UserPermission.viewAdminAnalytics) != true) {
      return Scaffold(
        appBar: AppBar(title: const Text('Admin Analytics')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.lock_outline,
                  size: 64,
                  color: Theme.of(
                    context,
                  ).colorScheme.onSurfaceVariant.withValues(alpha: 0.4),
                ),
                const SizedBox(height: 16),
                Text(
                  'Admin Access Required',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'This section is only available to Admin users. Contact your farm administrator for access.',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return _AdminContent();
  }
}

class _AdminContent extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final service = ref.watch(mockIotServiceProvider);
    final pigs = ref
        .watch(pigsNotifierProvider)
        .where((p) => !p.isArchived)
        .toList();
    final cages = ref.watch(cagesNotifierProvider);
    final feedHistoryAsync = ref.watch(feedHistoryProvider);
    final sensorAsync = ref.watch(sensorReadingProvider);
    final theme = Theme.of(context);
    final history = feedHistoryAsync.value?.isNotEmpty == true
        ? _dailyFromFeedHistory(feedHistoryAsync.value!)
        : service.penConsumptionHistory;
    final sensorHistory = sensorAsync.value == null
        ? service.sensorHistory
        : [sensorAsync.value!];

    return Scaffold(
      appBar: AppBar(
        title: const Text('Admin Analytics'),
        actions: [
          Chip(
            label: const Text('Admin'),
            avatar: const Icon(Icons.admin_panel_settings_outlined, size: 16),
            backgroundColor: theme.colorScheme.primaryContainer,
            labelStyle: TextStyle(
              color: theme.colorScheme.onPrimaryContainer,
              fontWeight: FontWeight.w600,
              fontSize: 12,
            ),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // ── Overview KPIs ─────────────────────────────────────
          Text(
            'Farm Overview',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              _AdminKpi(
                icon: Icons.pets,
                color: Colors.green.shade700,
                label: 'Total Pigs',
                value: '${pigs.length}',
              ),
              const SizedBox(width: 10),
              _AdminKpi(
                icon: Icons.grid_view_rounded,
                color: Colors.teal.shade600,
                label: 'Active Cages',
                value:
                    '${cages.where((c) => c.occupancy > 0).length}/${cages.length}',
              ),
              const SizedBox(width: 10),
              _AdminKpi(
                icon: Icons.monitor_weight_outlined,
                color: Colors.indigo.shade500,
                label: 'Total Weight',
                value:
                    '${pigs.fold<double>(0, (s, p) => s + p.weightKg).toStringAsFixed(0)} kg',
              ),
            ],
          ),
          const SizedBox(height: 20),

          // ── Feed consumption trends ───────────────────────────
          Text(
            'Feed Consumption Trend',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 10),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: SizedBox(
                height: 180,
                child: LineChart(_feedTrendChart(history, theme)),
              ),
            ),
          ),
          const SizedBox(height: 20),

          // ── Environmental trends ──────────────────────────────
          Text(
            'Environmental Trends (7 Days)',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 10),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: SizedBox(
                height: 180,
                child: LineChart(_envTrendChart(sensorHistory, theme)),
              ),
            ),
          ),
          const SizedBox(height: 20),

          // ── Cage comparison ───────────────────────────────────
          Text(
            'Cage Comparison',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 10),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: SizedBox(
                height: 180,
                child: BarChart(_cageComparisonChart(cages, pigs, theme)),
              ),
            ),
          ),
          const SizedBox(height: 20),

          // ── Pig growth table ──────────────────────────────────
          Text(
            'Pig Growth Summary',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 10),
          Card(
            child: Column(
              children: pigs.map((p) {
                final weekGain = p.weightHistory.length >= 2
                    ? p.weightHistory.last.weightKg -
                          p.weightHistory.first.weightKg
                    : 0.0;
                final gainColor = weekGain >= 2.0
                    ? Colors.green.shade600
                    : weekGain >= 0.5
                    ? Colors.orange.shade700
                    : Colors.red.shade600;
                return ListTile(
                  leading: const Icon(Icons.pets, size: 18),
                  title: Text(
                    p.name,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  subtitle: Text(
                    '${p.weightKg.toStringAsFixed(1)} kg  •  ${p.stage.label}',
                    style: theme.textTheme.labelSmall,
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        weekGain >= 0 ? Icons.trending_up : Icons.trending_down,
                        color: gainColor,
                        size: 16,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        '+${weekGain.toStringAsFixed(1)} kg/7d',
                        style: theme.textTheme.labelMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: gainColor,
                        ),
                      ),
                    ],
                  ),
                  dense: true,
                );
              }).toList(),
            ),
          ),
        ],
      ),
    );
  }

  List<DailyConsumption> _dailyFromFeedHistory(List<FeedWeight> history) {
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

  LineChartData _feedTrendChart(List<dynamic> history, ThemeData theme) {
    final color = Colors.green.shade500;
    final spots = history
        .asMap()
        .entries
        .map(
          (e) => FlSpot(e.key.toDouble(), (e.value.feedGrams as int) / 1000.0),
        )
        .toList();

    return LineChartData(
      gridData: FlGridData(
        show: true,
        drawVerticalLine: false,
        getDrawingHorizontalLine: (_) => FlLine(
          color: theme.dividerColor.withValues(alpha: 0.3),
          strokeWidth: 1,
        ),
      ),
      borderData: FlBorderData(show: false),
      titlesData: _simpleTitles(history, theme, unit: 'kg'),
      lineBarsData: [
        LineChartBarData(
          spots: spots,
          isCurved: true,
          color: color,
          barWidth: 3,
          dotData: FlDotData(
            show: true,
            getDotPainter: (spot, xp, bar, idx) => FlDotCirclePainter(
              radius: 4,
              color: color,
              strokeWidth: 2,
              strokeColor: theme.colorScheme.surface,
            ),
          ),
          belowBarData: BarAreaData(
            show: true,
            color: color.withValues(alpha: 0.1),
          ),
        ),
      ],
    );
  }

  LineChartData _envTrendChart(List<dynamic> history, ThemeData theme) {
    final tempColor = Colors.orange.shade600;
    final airColor = Colors.teal.shade500;
    final tempSpots = history
        .asMap()
        .entries
        .map((e) => FlSpot(e.key.toDouble(), (e.value.temperature as double)))
        .toList();
    final airSpots = history
        .asMap()
        .entries
        .map(
          (e) => FlSpot(
            e.key.toDouble(),
            (e.value.airQualityPpm as double) / 10.0,
          ),
        )
        .toList(); // Scaled /10 for display

    return LineChartData(
      gridData: FlGridData(
        show: true,
        drawVerticalLine: false,
        getDrawingHorizontalLine: (_) => FlLine(
          color: theme.dividerColor.withValues(alpha: 0.3),
          strokeWidth: 1,
        ),
      ),
      borderData: FlBorderData(show: false),
      titlesData: FlTitlesData(
        bottomTitles: AxisTitles(
          sideTitles: SideTitles(
            showTitles: true,
            getTitlesWidget: (v, _) {
              final idx = v.toInt();
              if (idx < 0 || idx >= history.length) {
                return const SizedBox.shrink();
              }
              final d = history[idx].timestamp as DateTime;
              return Text(
                '${d.month}/${d.day}',
                style: theme.textTheme.labelSmall?.copyWith(
                  fontSize: 8,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              );
            },
          ),
        ),
        leftTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
        topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
        rightTitles: const AxisTitles(
          sideTitles: SideTitles(showTitles: false),
        ),
      ),
      lineBarsData: [
        LineChartBarData(
          spots: tempSpots,
          isCurved: true,
          color: tempColor,
          barWidth: 2.5,
          dotData: const FlDotData(show: false),
        ),
        LineChartBarData(
          spots: airSpots,
          isCurved: true,
          color: airColor,
          barWidth: 2.5,
          dotData: const FlDotData(show: false),
        ),
      ],
    );
  }

  BarChartData _cageComparisonChart(
    List<dynamic> cages,
    List<dynamic> pigs,
    ThemeData theme,
  ) {
    final groups = cages.asMap().entries.map((e) {
      final cage = e.value;
      final assigned = pigs
          .where((p) => (cage.assignedPigIds as List).contains(p.rfid))
          .length;
      return BarChartGroupData(
        x: e.key,
        barRods: [
          BarChartRodData(
            toY: assigned.toDouble(),
            color: Colors.teal.shade400,
            width: 24,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
          ),
        ],
      );
    }).toList();

    return BarChartData(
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
      borderData: FlBorderData(show: false),
      titlesData: FlTitlesData(
        bottomTitles: AxisTitles(
          sideTitles: SideTitles(
            showTitles: true,
            getTitlesWidget: (v, _) {
              final idx = v.toInt();
              if (idx < 0 || idx >= cages.length) {
                return const SizedBox.shrink();
              }
              return Text(
                'C${idx + 1}',
                style: theme.textTheme.labelSmall?.copyWith(
                  fontSize: 9,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              );
            },
          ),
        ),
        leftTitles: AxisTitles(
          sideTitles: SideTitles(
            showTitles: true,
            reservedSize: 20,
            getTitlesWidget: (v, _) => Text(
              v.toStringAsFixed(0),
              style: theme.textTheme.labelSmall?.copyWith(
                fontSize: 8,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
        topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
        rightTitles: const AxisTitles(
          sideTitles: SideTitles(showTitles: false),
        ),
      ),
    );
  }

  FlTitlesData _simpleTitles(
    List<dynamic> history,
    ThemeData theme, {
    required String unit,
  }) {
    return FlTitlesData(
      bottomTitles: AxisTitles(
        sideTitles: SideTitles(
          showTitles: true,
          getTitlesWidget: (v, _) {
            final idx = v.toInt();
            if (idx < 0 || idx >= history.length) {
              return const SizedBox.shrink();
            }
            final d = history[idx].date as DateTime;
            return Text(
              '${d.month}/${d.day}',
              style: theme.textTheme.labelSmall?.copyWith(
                fontSize: 8,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            );
          },
        ),
      ),
      leftTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
      topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
      rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
    );
  }
}

class _AdminKpi extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String label;
  final String value;

  const _AdminKpi({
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
            children: [
              Icon(icon, color: color, size: 22),
              const SizedBox(height: 6),
              Text(
                value,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: color,
                ),
                textAlign: TextAlign.center,
              ),
              Text(
                label,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  fontSize: 9,
                ),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
