import 'package:feedsmart/shared/widgets/farm_art.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../features/iot/iot_providers.dart';
import '../../../shared/widgets/status_badge.dart';

class WaterSensorScreen extends ConsumerWidget {
  const WaterSensorScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final demo = ref.watch(sharedWaterDemoModeProvider);
    if (!demo) {
      return Scaffold(
        appBar: AppBar(title: const Text('Shared Water Container')),
        body: const Center(
          child: SingleChildScrollView(
            padding: EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                FarmArt(FarmAsset.waterContainer, width: 200, height: 200),
                SizedBox(height: 20),
                Text(
                  'One water container supplies all cages. Live water level and consumption data are not available yet.',
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ),
      );
    }
    final sensorAsync = ref.watch(sensorReadingProvider);
    final service = ref.watch(mockIotServiceProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Shared Water Container')),
      body: sensorAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('$e')),
        data: (reading) {
          final waterPct = reading.waterLevel;
          // Assume tank capacity of 500 L (500,000 mL)
          const tankCapacityL = 500.0;
          final volumeL = tankCapacityL * (waterPct / 100);
          // Assume tank height of 2m, circular cross section (radius ~0.4m)
          final depthCm = (200 * (waterPct / 100)).round();

          final waterColor = waterPct < 10
              ? Colors.red.shade600
              : waterPct < 25
                  ? Colors.orange.shade700
                  : Colors.blue.shade600;
          final statusLevel = waterPct < 10
              ? StatusLevel.danger
              : waterPct < 25
                  ? StatusLevel.warning
                  : StatusLevel.safe;
          final statusLabel = waterPct < 10
              ? 'Critically Low'
              : waterPct < 25
                  ? 'Running Low'
                  : 'Normal';

          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              const Text('Demo values and estimates for the container shared by all cages.'),
              const SizedBox(height: 12),
              // ── Big gauge ────────────────────────────────────────
              Card(
                color: waterColor.withValues(alpha: 0.08),
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    children: [
                      const FarmArt(
                        FarmAsset.waterContainer,
                        width: 170,
                        height: 150,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '${waterPct.toStringAsFixed(1)}%',
                        style: Theme.of(context)
                            .textTheme
                            .displayMedium
                            ?.copyWith(
                                fontWeight: FontWeight.w900,
                                color: waterColor),
                      ),
                      const SizedBox(height: 6),
                      StatusBadge(
                          label: statusLabel, level: statusLevel),
                      const SizedBox(height: 12),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: LinearProgressIndicator(
                          value: waterPct / 100,
                          minHeight: 14,
                          backgroundColor:
                              waterColor.withValues(alpha: 0.2),
                          valueColor:
                              AlwaysStoppedAnimation(waterColor),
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
                  _StatBox(
                    icon: Icons.water,
                    color: Colors.blue.shade600,
                    label: 'Volume',
                    value: '${volumeL.toStringAsFixed(0)} L',
                  ),
                  const SizedBox(width: 10),
                  _StatBox(
                    icon: Icons.straighten,
                    color: Colors.indigo.shade500,
                    label: 'Depth',
                    value: '$depthCm cm',
                  ),
                  const SizedBox(width: 10),
                  _StatBox(
                    icon: Icons.pets,
                    color: Colors.teal.shade600,
                    label: 'Daily Usage',
                    value: '~12 L',
                  ),
                ],
              ),
              const SizedBox(height: 14),

              // ── 7-day trend chart ─────────────────────────────────
              Text('Water Level Trend (7 Days)',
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
                    child: LineChart(_buildChart(
                        service.sensorHistory, context, waterColor)),
                  ),
                ),
              ),
              const SizedBox(height: 14),

              // ── 7-day consumption bar chart ───────────────────────
              Text('Daily Water Consumption (7 Days)',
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
                    child: BarChart(
                      _buildBarChart(service.penConsumptionHistory, context),
                    ),
                  ),
                ),
              ),
              if (waterPct < 25) ...[
                const SizedBox(height: 14),
                _AlertBanner(
                  color: waterColor,
                  message: waterPct < 10
                      ? 'Critical: Water tank is nearly empty! Refill immediately.'
                      : 'Warning: Water level below 25%. Schedule a refill.',
                ),
              ],
            ],
          );
        },
      ),
    );
  }

  LineChartData _buildChart(
      List<dynamic> history, BuildContext context, Color color) {
    final theme = Theme.of(context);
    final spots = history
        .asMap()
        .entries
        .map((e) =>
            FlSpot(e.key.toDouble(), (e.value.waterLevel as double)))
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
              show: true, color: color.withValues(alpha: 0.1)),
        ),
      ],
    );
  }

  BarChartData _buildBarChart(List<dynamic> history, BuildContext context) {
    final theme = Theme.of(context);
    final color = Colors.blue.shade400;
    final groups = history.asMap().entries.map((e) {
      return BarChartGroupData(
        x: e.key,
        barRods: [
          BarChartRodData(
            toY: (e.value.waterMl as int) / 1000.0,
            color: color,
            width: 14,
            borderRadius:
                const BorderRadius.vertical(top: Radius.circular(4)),
          ),
        ],
      );
    }).toList();

    return BarChartData(
      maxY: 15,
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
              if (idx < 0 || idx >= history.length) {
                return const SizedBox.shrink();
              }
              final d = history[idx].date as DateTime;
              return Text(
                  ['Mo', 'Tu', 'We', 'Th', 'Fr', 'Sa', 'Su']
                      [d.weekday - 1],
                  style: theme.textTheme.labelSmall?.copyWith(
                      fontSize: 8,
                      color: theme.colorScheme.onSurfaceVariant));
            },
          ),
        ),
        leftTitles: AxisTitles(
          sideTitles: SideTitles(
            showTitles: true,
            reservedSize: 28,
            interval: 5,
            getTitlesWidget: (v, _) => Text('${v.toStringAsFixed(0)}L',
                style: theme.textTheme.labelSmall?.copyWith(
                    fontSize: 8,
                    color: theme.colorScheme.onSurfaceVariant)),
          ),
        ),
        topTitles: const AxisTitles(
            sideTitles: SideTitles(showTitles: false)),
        rightTitles: const AxisTitles(
            sideTitles: SideTitles(showTitles: false)),
      ),
    );
  }
}

class _StatBox extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String label;
  final String value;

  const _StatBox({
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
                  style: theme.textTheme.titleSmall
                      ?.copyWith(fontWeight: FontWeight.w800, color: color)),
              Text(label,
                  style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                      fontSize: 9),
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
  final String message;

  const _AlertBanner({required this.color, required this.message});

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
          Icon(Icons.warning_amber_rounded, color: color, size: 22),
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
