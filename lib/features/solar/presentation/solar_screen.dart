import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../features/iot/iot_providers.dart';
import '../../../models/power_status.dart';
import '../../../shared/widgets/status_badge.dart';

class SolarScreen extends ConsumerWidget {
  const SolarScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final powerAsync = ref.watch(powerStatusProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Solar Power Monitor')),
      body: powerAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('$e')),
        data: (power) {
          final batPct = power.batteryPercent;
          final batColor = batPct < 20
              ? Colors.red.shade600
              : batPct < 40
                  ? Colors.orange.shade700
                  : Colors.green.shade600;
          final batLevel = batPct < 20
              ? StatusLevel.danger
              : batPct < 40
                  ? StatusLevel.warning
                  : StatusLevel.safe;

          // Simulated 24-hour solar output data
          final solarSpots = _simulatedSolarCurve(power.solarWatts);

          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              // ── Battery & source card ────────────────────────────
              Card(
                color: batColor.withValues(alpha: 0.08),
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(_batteryIcon(batPct),
                              size: 36, color: batColor),
                          const SizedBox(width: 10),
                          Text(
                            '$batPct%',
                            style: Theme.of(context)
                                .textTheme
                                .displaySmall
                                ?.copyWith(
                                    fontWeight: FontWeight.w900,
                                    color: batColor),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text('Battery Charge',
                          style: Theme.of(context)
                              .textTheme
                              .bodySmall
                              ?.copyWith(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSurfaceVariant)),
                      const SizedBox(height: 8),
                      StatusBadge(
                        label: batPct < 20
                            ? 'Low Battery!'
                            : batPct < 40
                                ? 'Moderate'
                                : 'Healthy',
                        level: batLevel,
                      ),
                      const SizedBox(height: 12),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: LinearProgressIndicator(
                          value: batPct / 100,
                          minHeight: 14,
                          backgroundColor:
                              batColor.withValues(alpha: 0.2),
                          valueColor: AlwaysStoppedAnimation(batColor),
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
                  _SolarStat(
                    icon: Icons.wb_sunny_outlined,
                    color: Colors.amber.shade700,
                    label: 'Solar Output',
                    value: '${power.solarWatts.toStringAsFixed(0)} W',
                  ),
                  const SizedBox(width: 10),
                  _SolarStat(
                    icon: _sourceIcon(power.source),
                    color: _sourceColor(power.source),
                    label: 'Power Source',
                    value: power.source.label,
                  ),
                  const SizedBox(width: 10),
                  _SolarStat(
                    icon: power.online
                        ? Icons.cloud_done_outlined
                        : Icons.cloud_off_outlined,
                    color: power.online
                        ? Colors.green.shade600
                        : Colors.grey.shade600,
                    label: 'System',
                    value: power.online ? 'Online' : 'Autonomous',
                  ),
                ],
              ),
              const SizedBox(height: 14),

              // ── Estimated runtime ─────────────────────────────────
              Card(
                elevation: 0,
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
                child: ListTile(
                  leading: Icon(Icons.timelapse,
                      color: Colors.indigo.shade500),
                  title: const Text('Estimated Runtime'),
                  subtitle: const Text('Based on current consumption vs charge'),
                  trailing: Text(
                    _estimatedRuntime(batPct),
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: Colors.indigo.shade500),
                  ),
                ),
              ),
              const SizedBox(height: 14),

              // ── Solar curve chart ────────────────────────────────
              Text('Simulated Solar Output Today',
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
                    child: _SolarChart(
                        spots: solarSpots,
                        current: power.solarWatts,
                        theme: Theme.of(context)),
                  ),
                ),
              ),

              if (batPct < 20) ...[
                const SizedBox(height: 14),
                _AlertBanner(
                  message:
                      'Low battery ($batPct%). Connect to grid or reduce power consumption.',
                  color: Colors.red.shade600,
                ),
              ],
            ],
          );
        },
      ),
    );
  }

  IconData _batteryIcon(int pct) {
    if (pct >= 90) return Icons.battery_full;
    if (pct >= 70) return Icons.battery_6_bar;
    if (pct >= 50) return Icons.battery_4_bar;
    if (pct >= 20) return Icons.battery_2_bar;
    return Icons.battery_0_bar;
  }

  IconData _sourceIcon(PowerSource s) {
    switch (s) {
      case PowerSource.solar:
        return Icons.wb_sunny_outlined;
      case PowerSource.battery:
        return Icons.battery_charging_full;
      case PowerSource.grid:
        return Icons.power_outlined;
    }
  }

  Color _sourceColor(PowerSource s) {
    switch (s) {
      case PowerSource.solar:
        return Colors.amber.shade700;
      case PowerSource.battery:
        return Colors.green.shade600;
      case PowerSource.grid:
        return Colors.deepOrange.shade600;
    }
  }

  String _estimatedRuntime(int batPct) {
    // Rough estimate: 100% battery ~ 24h, linear
    final hours = (batPct * 0.24).round();
    if (hours < 1) return '< 1 hour';
    if (hours < 24) return '~$hours hours';
    return '~${(hours / 24).round()} days';
  }

  List<FlSpot> _simulatedSolarCurve(double current) {
    // Bell curve from 6am to 6pm, peak around noon
    return List.generate(24, (h) {
      final output = h >= 6 && h <= 18
          ? 220 *
              (1 - ((h - 12.0) / 6.0) * ((h - 12.0) / 6.0))
          : 0.0;
      return FlSpot(h.toDouble(), output.clamp(0, 250));
    });
  }
}

class _SolarStat extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String label;
  final String value;

  const _SolarStat({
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
                  style: theme.textTheme.labelLarge?.copyWith(
                      fontWeight: FontWeight.w800, color: color),
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis),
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

class _SolarChart extends StatelessWidget {
  final List<FlSpot> spots;
  final double current;
  final ThemeData theme;

  const _SolarChart(
      {required this.spots, required this.current, required this.theme});

  @override
  Widget build(BuildContext context) {
    final color = Colors.amber.shade600;
    final hour = DateTime.now().hour.toDouble();

    return LineChart(
      LineChartData(
        minY: 0,
        maxY: 250,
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
              interval: 6,
              getTitlesWidget: (v, _) => Text(
                  v == 0 ? '12am' : v == 6 ? '6am' : v == 12 ? '12pm' : v == 18 ? '6pm' : '',
                  style: theme.textTheme.labelSmall?.copyWith(
                      fontSize: 8,
                      color: theme.colorScheme.onSurfaceVariant)),
            ),
          ),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 30,
              interval: 100,
              getTitlesWidget: (v, _) => Text('${v.toStringAsFixed(0)}W',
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
        extraLinesData: ExtraLinesData(
          verticalLines: [
            VerticalLine(
              x: hour,
              color: Colors.red.shade400,
              strokeWidth: 1.5,
              dashArray: [4, 4],
            ),
          ],
        ),
        lineBarsData: [
          LineChartBarData(
            spots: spots,
            isCurved: true,
            color: color,
            barWidth: 3,
            dotData: const FlDotData(show: false),
            belowBarData: BarAreaData(
                show: true, color: color.withValues(alpha: 0.12)),
          ),
        ],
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
