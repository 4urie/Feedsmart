import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../features/iot/iot_providers.dart';
import '../../../shared/widgets/status_badge.dart';

final manualCoolingProvider = StateProvider<bool>((_) => false);

class TemperatureScreen extends ConsumerWidget {
  const TemperatureScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sensorAsync = ref.watch(sensorReadingProvider);
    final farmTempAsync = ref.watch(farmTemperatureProvider);
    final service = ref.watch(mockIotServiceProvider);
    final manualCooling = ref.watch(manualCoolingProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Temperature & Cooling')),
      body: sensorAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('$e')),
        data: (reading) {
          final ambient =
              farmTempAsync.value?.ambientC ?? reading.temperature;
          final objectTemp =
              farmTempAsync.value?.objectC ?? reading.objectTemperature;
          final humidity = reading.humidity;

            final coolingAuto = ambient >= 34;
            final critical = ambient >= 38;
            final warm = ambient >= 30 && ambient < 34;
            final coolingActive = manualCooling || coolingAuto;

            final tempColor = critical
              ? Colors.red.shade700
              : coolingAuto
                ? Colors.red.shade600
                : warm
                  ? Colors.orange.shade700
                  : Colors.green.shade600;
            final statusLevel = critical
              ? StatusLevel.danger
              : (coolingAuto || warm)
                ? StatusLevel.warning
                : StatusLevel.safe;
            final statusLabel = critical
              ? 'Critical Alert'
              : coolingAuto
                ? 'Cooling ON'
                : warm
                  ? 'Warm'
                  : 'Normal';

          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              // ── Temperature hero ────────────────────────────────
              Card(
                color: tempColor.withValues(alpha: 0.08),
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(Icons.thermostat,
                                    size: 28, color: tempColor),
                                const SizedBox(width: 8),
                                Text('Temperature',
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleMedium
                                        ?.copyWith(
                                            fontWeight: FontWeight.w700)),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Text(
                              '${ambient.toStringAsFixed(1)}°C',
                              style: Theme.of(context)
                                  .textTheme
                                  .displaySmall
                                  ?.copyWith(
                                      fontWeight: FontWeight.w900,
                                      color: tempColor),
                            ),
                            const SizedBox(height: 8),
                            StatusBadge(
                              label: statusLabel,
                              level: statusLevel,
                            ),
                          ],
                        ),
                      ),
                      // Object temp + humidity
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Icon(Icons.thermostat_auto,
                              size: 22, color: Colors.indigo.shade400),
                          const SizedBox(height: 4),
                          Text(
                            objectTemp > 0
                                ? '${objectTemp.toStringAsFixed(1)}°C'
                                : '—',
                            style: Theme.of(context)
                                .textTheme
                                .headlineMedium
                                ?.copyWith(fontWeight: FontWeight.w800),
                          ),
                          Text('Object',
                              style: Theme.of(context)
                                  .textTheme
                                  .labelSmall
                                  ?.copyWith(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .onSurfaceVariant)),
                          const SizedBox(height: 10),
                          Icon(Icons.water_outlined,
                              size: 22, color: Colors.indigo.shade400),
                          const SizedBox(height: 4),
                          Text(
                            '${humidity.toStringAsFixed(0)}%',
                            style: Theme.of(context)
                                .textTheme
                                .headlineMedium
                                ?.copyWith(fontWeight: FontWeight.w800),
                          ),
                          Text('Humidity',
                              style: Theme.of(context)
                                  .textTheme
                                  .labelSmall
                                  ?.copyWith(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .onSurfaceVariant)),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),

              // ── Cooling status ──────────────────────────────────
              _CoolingCard(
                active: coolingActive,
                manual: manualCooling,
                temp: ambient,
                onToggle: (value) => ref
                    .read(manualCoolingProvider.notifier)
                    .state = value,
              ),
              const SizedBox(height: 14),

              // ── Thresholds reference ────────────────────────────
              _ThresholdsCard(),
              const SizedBox(height: 14),

              // ── 7-day temp + humidity chart ──────────────────────
              Text('Temperature & Humidity (7 Days)',
                  style: Theme.of(context)
                      .textTheme
                      .titleMedium
                      ?.copyWith(fontWeight: FontWeight.w700)),
              const SizedBox(height: 10),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: SizedBox(
                    height: 180,
                    child: _TempHumidChart(
                        history: service.sensorHistory),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _CoolingCard extends StatelessWidget {
  final bool active;
  final bool manual;
  final double temp;
  final ValueChanged<bool> onToggle;

  const _CoolingCard({
    required this.active,
    required this.manual,
    required this.temp,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = active ? Colors.blue.shade700 : Colors.grey.shade600;
    final modeLabel = manual ? 'Manual override' : 'Auto control';
    return Card(
      color: color.withValues(alpha: 0.08),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 500),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: color.withValues(alpha: active ? 0.20 : 0.10),
                shape: BoxShape.circle,
              ),
              child: Icon(Icons.ac_unit, color: color, size: 28),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Cooling System',
                    style: theme.textTheme.titleSmall
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    active
                        ? 'Cooling active — ambient ${temp.toStringAsFixed(1)}°C.'
                        : 'Standby — ambient ${temp.toStringAsFixed(1)}°C.',
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: color),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    modeLabel,
                    style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
            Column(
              children: [
                Switch(value: manual, onChanged: onToggle),
                Container(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    active ? 'ON' : 'OFF',
                    style: theme.textTheme.titleMedium?.copyWith(
                        color: color, fontWeight: FontWeight.w900),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ThresholdsCard extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      elevation: 0,
      color: theme.colorScheme.surfaceContainerHighest,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Swine Temperature Thresholds',
                style: theme.textTheme.titleSmall
                    ?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 10),
            _ThreshRow(
              color: Colors.green.shade600,
              label: 'Normal',
              range: '< 30°C',
            ),
            const SizedBox(height: 6),
            _ThreshRow(
              color: Colors.orange.shade700,
              label: 'Warm',
              range: '30 – 33°C',
            ),
            const SizedBox(height: 6),
            _ThreshRow(
              color: Colors.red.shade600,
              label: 'Cooling ON',
              range: '34 – 37°C',
            ),
            const SizedBox(height: 6),
            _ThreshRow(
              color: Colors.red.shade700,
              label: 'Critical alert',
              range: '≥ 38°C',
            ),
          ],
        ),
      ),
    );
  }
}

class _ThreshRow extends StatelessWidget {
  final Color color;
  final String label;
  final String range;

  const _ThreshRow(
      {required this.color, required this.label, required this.range});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(width: 12, height: 12,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
        const SizedBox(width: 10),
        Expanded(
            child: Text(label,
                style: Theme.of(context).textTheme.bodySmall)),
        Text(range,
            style: Theme.of(context)
                .textTheme
                .labelSmall
                ?.copyWith(fontWeight: FontWeight.w700, color: color)),
      ],
    );
  }
}

class _TempHumidChart extends StatelessWidget {
  final List<dynamic> history;
  const _TempHumidChart({required this.history});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tempColor = Colors.orange.shade600;
    final humidColor = Colors.indigo.shade400;

    final tempSpots = history
        .asMap()
        .entries
        .map((e) => FlSpot(
            e.key.toDouble(), (e.value.temperature as double)))
        .toList();
    final humidSpots = history
        .asMap()
        .entries
        .map((e) =>
            FlSpot(e.key.toDouble(), (e.value.humidity as double)))
        .toList();

    return LineChart(
      LineChartData(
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
              reservedSize: 30,
              interval: 20,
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
            spots: tempSpots,
            isCurved: true,
            color: tempColor,
            barWidth: 2.5,
            dotData: const FlDotData(show: false),
          ),
          LineChartBarData(
            spots: humidSpots,
            isCurved: true,
            color: humidColor,
            barWidth: 2.5,
            dotData: const FlDotData(show: false),
          ),
        ],
      ),
    );
  }
}
