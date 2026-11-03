import 'package:feedsmart/shared/widgets/farm_art.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../features/iot/iot_providers.dart';
import '../../pigs/data/pigs_repository.dart';
import '../../../services/mock_iot_service.dart';
import '../../../models/sensor_reading.dart';
import '../../../shared/widgets/status_badge.dart';

class FeedSensorScreen extends ConsumerWidget {
  const FeedSensorScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sensorAsync = ref.watch(sensorReadingProvider);
    final feedCurrentAsync = ref.watch(feedCurrentProvider);
    final feedHistoryAsync = ref.watch(feedHistoryProvider);
    final service = ref.watch(mockIotServiceProvider);
    final activePigs = ref.watch(pigsNotifierProvider).where((pig) => !pig.isArchived).length;

    return Scaffold(
      appBar: AppBar(title: const Text('Load Cell – Feeder 1')),
      body: sensorAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('$e')),
        data: (reading) {
          const capacityKg = 50.0;
          final feedWeightKg = feedCurrentAsync.value?.weightKg;
          final feedPct = _feedPct(feedWeightKg, reading.feedLevel, capacityKg);
          final siloGrams = ((feedWeightKg ?? (capacityKg * feedPct / 100)) * 1000)
              .round();
          final history = feedHistoryAsync.value?.isNotEmpty == true
              ? feedHistoryAsync.value!
              : service.sensorHistory;

          final feedColor = feedPct < 10
              ? Colors.red.shade600
              : feedPct < 25
                  ? Colors.orange.shade700
                  : Colors.green.shade600;
          final statusLevel = feedPct < 10
              ? StatusLevel.danger
              : feedPct < 25
                  ? StatusLevel.warning
                  : StatusLevel.safe;
          final statusLabel = feedPct < 10
              ? 'Critically Low'
              : feedPct < 25
                  ? 'Running Low'
                  : 'Normal';

          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              // ── Big gauge ────────────────────────────────────────
              Card(
                color: feedColor.withValues(alpha: 0.08),
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    children: [
                      const FarmArt(FarmAsset.feeder, width: 170, height: 150),
                      const SizedBox(height: 8),
                      Text(
                        '${feedPct.toStringAsFixed(1)}%',
                        style: Theme.of(context)
                            .textTheme
                            .displayMedium
                            ?.copyWith(
                                fontWeight: FontWeight.w900,
                                color: feedColor),
                      ),
                      const SizedBox(height: 6),
                      StatusBadge(
                          label: statusLabel, level: statusLevel),
                      const SizedBox(height: 12),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: LinearProgressIndicator(
                          value: feedPct / 100,
                          minHeight: 14,
                          backgroundColor:
                              feedColor.withValues(alpha: 0.2),
                          valueColor: AlwaysStoppedAnimation(feedColor),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),

              // ── Stats row ────────────────────────────────────────
              Row(
                children: [
                  _StatCard(
                    icon: Icons.scale,
                    color: Colors.brown.shade600,
                    label: 'Silo Remaining',
                    value: '${(siloGrams / 1000).toStringAsFixed(1)} kg',
                  ),
                  const SizedBox(width: 10),
                  _StatCard(
                    icon: Icons.hourglass_bottom,
                    color: Colors.orange.shade700,
                    label: 'Est. Days Left',
                    value: _daysLeft(service),
                  ),
                  const SizedBox(width: 10),
                  _StatCard(
                    icon: Icons.pets,
                    color: Colors.green.shade700,
                    label: 'Pigs Served',
                    value: '$activePigs',
                  ),
                ],
              ),
              const SizedBox(height: 14),

              // ── 7-day feed level chart ────────────────────────────
              Text('Feeder 1 Feed Level (7 Days)',
                  style: Theme.of(context)
                      .textTheme
                      .titleMedium
                      ?.copyWith(fontWeight: FontWeight.w700)),
              const SizedBox(height: 10),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: SizedBox(
                    height: 160,
                    child: LineChart(_buildLineChart(history, context, capacityKg)),
                  ),
                ),
              ),
              const SizedBox(height: 14),

              // ── Low feed alert ───────────────────────────────────
              if (feedPct < 25)
                _AlertBanner(
                  color: feedColor,
                  icon: Icons.warning_amber_rounded,
                  message: feedPct < 10
                      ? 'Critical: Feed level is below 10%. Refill the silo immediately!'
                      : 'Warning: Feed level is below 25%. Schedule a refill soon.',
                ),
            ],
          );
        },
      ),
    );
  }

  double _feedPct(double? feedWeightKg, double fallbackPct, double capacityKg) {
    if (feedWeightKg == null) return fallbackPct;
    return ((feedWeightKg / capacityKg) * 100).clamp(0, 100).toDouble();
  }

  String _daysLeft(MockIotService service) {
    final history = service.penConsumptionHistory;
    if (history.isEmpty) return '—';
    final avg =
        history.map((e) => e.feedGrams).reduce((a, b) => a + b) ~/
            history.length;
    final remaining = (50000 *
            ((service.lastReading?.feedLevel ?? 80) / 100))
        .round();
    if (avg == 0) return '—';
    return '~${(remaining / avg).floor()} days';
  }

  LineChartData _buildLineChart(
    List<dynamic> history,
    BuildContext context,
    double capacityKg,
  ) {
    final theme = Theme.of(context);
    final color = Colors.green.shade500;
    final spots = history
        .asMap()
        .entries
        .map((e) {
          final value = e.value;
          if (value is SensorReading) {
            return FlSpot(e.key.toDouble(), value.feedLevel);
          }
          final weight = value.weightKg as double;
          final pct = ((weight / capacityKg) * 100).clamp(0, 100).toDouble();
          return FlSpot(e.key.toDouble(), pct);
        })
        .toList();

    return LineChartData(
      minY: 0,
      maxY: 100,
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
        leftTitles: AxisTitles(
          sideTitles: SideTitles(
            showTitles: true,
            reservedSize: 32,
            interval: 25,
            getTitlesWidget: (v, _) => Text('${v.toStringAsFixed(0)}%',
                style: theme.textTheme.labelSmall?.copyWith(
                    fontSize: 8,
                    color: theme.colorScheme.onSurfaceVariant)),
          ),
        ),
        bottomTitles: AxisTitles(
          sideTitles: SideTitles(
            showTitles: true,
            getTitlesWidget: (v, _) {
              final idx = v.toInt();
              if (idx < 0 || idx >= history.length) {
                return const SizedBox.shrink();
              }
              final d = history[idx].timestamp as DateTime;
              return Text('${d.month}/${d.day}',
                  style: theme.textTheme.labelSmall?.copyWith(
                      fontSize: 8,
                      color: theme.colorScheme.onSurfaceVariant));
            },
          ),
        ),
        topTitles: const AxisTitles(
            sideTitles: SideTitles(showTitles: false)),
        rightTitles: const AxisTitles(
            sideTitles: SideTitles(showTitles: false)),
      ),
      lineBarsData: [
        LineChartBarData(
          spots: spots,
          isCurved: true,
          color: color,
          barWidth: 3,
          dotData: const FlDotData(show: false),
          belowBarData: BarAreaData(
            show: true,
            color: color.withValues(alpha: 0.1),
          ),
        ),
      ],
    );
  }
}

class _StatCard extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String label;
  final String value;

  const _StatCard({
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
        color: color.withValues(alpha: 0.09),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            children: [
              Icon(icon, color: color, size: 22),
              const SizedBox(height: 6),
              Text(value,
                  style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w800, color: color)),
              Text(label,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    fontSize: 9,
                  ),
                  textAlign: TextAlign.center),
            ],
          ),
        ),
      ),
    );
  }
}

class _AlertBanner extends StatelessWidget {
  final Color color;
  final IconData icon;
  final String message;

  const _AlertBanner(
      {required this.color, required this.icon, required this.message});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          Icon(icon, color: color, size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: Text(message,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: color, fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
  }
}
