import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../features/iot/iot_providers.dart';
import '../../../shared/widgets/status_badge.dart';

class AirQualityScreen extends ConsumerWidget {
  const AirQualityScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sensorAsync = ref.watch(sensorReadingProvider);
    final service = ref.watch(mockIotServiceProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Air Quality – Ammonia Monitor')),
      body: sensorAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('$e')),
        data: (reading) {
          final ppm = reading.airQualityPpm;
          final statusLevel = ppm > 500
              ? StatusLevel.danger
              : ppm > 350
                  ? StatusLevel.warning
                  : StatusLevel.safe;
          final statusLabel = ppm > 500
              ? 'Dangerous – Ventilate Now!'
              : ppm > 350
                  ? 'Warning – Poor Quality'
                  : 'Safe';
          final airColor = ppm > 500
              ? Colors.red.shade600
              : ppm > 350
                  ? Colors.orange.shade700
                  : Colors.teal.shade600;
          final progress = (ppm / 620).clamp(0.0, 1.0);

          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              // ── Big reading ─────────────────────────────────────
              Card(
                color: airColor.withValues(alpha: 0.08),
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    children: [
                      Icon(Icons.air, size: 40, color: airColor),
                      const SizedBox(height: 8),
                      Text(
                        '${ppm.toStringAsFixed(0)} ppm',
                        style: Theme.of(context)
                            .textTheme
                            .displaySmall
                            ?.copyWith(
                                fontWeight: FontWeight.w900,
                                color: airColor),
                      ),
                      const SizedBox(height: 6),
                      Text('NH₃ (Ammonia) – MQ135 Sensor',
                          style: Theme.of(context)
                              .textTheme
                              .bodySmall
                              ?.copyWith(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSurfaceVariant)),
                      const SizedBox(height: 8),
                      StatusBadge(label: statusLabel, level: statusLevel),
                      const SizedBox(height: 12),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: LinearProgressIndicator(
                          value: progress,
                          minHeight: 12,
                          backgroundColor:
                              airColor.withValues(alpha: 0.2),
                          valueColor: AlwaysStoppedAnimation(airColor),
                        ),
                      ),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text('0 ppm (Clean)',
                              style: Theme.of(context)
                                  .textTheme
                                  .labelSmall),
                          Text('620+ ppm (Toxic)',
                              style: Theme.of(context)
                                  .textTheme
                                  .labelSmall),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),

              // ── Reference table ──────────────────────────────────
              Card(
                elevation: 0,
                color:
                    Theme.of(context).colorScheme.surfaceContainerHighest,
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Ammonia Level Reference',
                          style: Theme.of(context)
                              .textTheme
                              .titleSmall
                              ?.copyWith(fontWeight: FontWeight.w700)),
                      const SizedBox(height: 10),
                      _RefRow(color: Colors.teal.shade600, label: 'Safe – Normal ventilation', range: '< 350 ppm'),
                      const SizedBox(height: 6),
                      _RefRow(color: Colors.orange.shade700, label: 'Warning – Increase airflow', range: '350–500 ppm'),
                      const SizedBox(height: 6),
                      _RefRow(color: Colors.red.shade600, label: 'Dangerous – Evacuate & ventilate', range: '> 500 ppm'),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),

              // ── 7-day trend ──────────────────────────────────────
              Text('Air Quality Trend (7 Days)',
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
                    child: _AirChart(
                        history: service.sensorHistory,
                        theme: Theme.of(context)),
                  ),
                ),
              ),

              if (ppm > 350) ...[
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: airColor.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                        color: airColor.withValues(alpha: 0.3)),
                  ),
                  child: Row(
                    children: [
                      Icon(
                          ppm > 500
                              ? Icons.error_outline
                              : Icons.warning_amber_rounded,
                          color: airColor,
                          size: 24),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          ppm > 500
                              ? 'DANGER: Ammonia level is toxic! Open all vents immediately and evacuate the barn.'
                              : 'Warning: Ammonia is elevated. Increase ventilation and monitor closely.',
                          style: Theme.of(context)
                              .textTheme
                              .bodyMedium
                              ?.copyWith(
                                  color: airColor,
                                  fontWeight: FontWeight.w600),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _RefRow extends StatelessWidget {
  final Color color;
  final String label;
  final String range;

  const _RefRow({required this.color, required this.label, required this.range});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(width: 12, height: 12,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
        const SizedBox(width: 10),
        Expanded(child: Text(label, style: Theme.of(context).textTheme.bodySmall)),
        Text(range,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                fontWeight: FontWeight.w700, color: color)),
      ],
    );
  }
}

class _AirChart extends StatelessWidget {
  final List<dynamic> history;
  final ThemeData theme;
  const _AirChart({required this.history, required this.theme});

  @override
  Widget build(BuildContext context) {
    final color = Colors.teal.shade500;
    final spots = history
        .asMap()
        .entries
        .map((e) => FlSpot(
            e.key.toDouble(), (e.value.airQualityPpm as double)))
        .toList();

    return LineChart(
      LineChartData(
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
              reservedSize: 36,
              getTitlesWidget: (v, _) => Text(v.toStringAsFixed(0),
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
                show: true, color: color.withValues(alpha: 0.1)),
          ),
        ],
      ),
    );
  }
}
