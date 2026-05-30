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
    final airCurrentAsync = ref.watch(airQualityCurrentProvider);
    final airHistoryAsync = ref.watch(airQualityHistoryProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Air Quality')),
      body: sensorAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('$e')),
        data: (_) {
          final liveAir = airCurrentAsync.value;
          final value = liveAir?.value;
          final updatedAt = liveAir?.timestamp;
          final history = airHistoryAsync.value ?? const <AirQualityReading>[];
          final status = value == null
              ? _AirQualityStatus(
                  label: 'Waiting',
                  level: StatusLevel.info,
                  color: Colors.blue.shade600,
                )
              : _classifyAirQuality(value);
          final progress = value == null ? 0.0 : (value / 250).clamp(0.0, 1.0);

          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Card(
                color: status.color.withValues(alpha: 0.08),
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.air, size: 32, color: status.color),
                          const SizedBox(width: 10),
                          Text(
                            'Air Quality',
                            style: Theme.of(context).textTheme.titleLarge
                                ?.copyWith(fontWeight: FontWeight.w800),
                          ),
                        ],
                      ),
                      const SizedBox(height: 18),
                      _MetricRow(
                        label: 'Current Sensor Value',
                        value: value?.toStringAsFixed(0) ?? '--',
                        color: status.color,
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Text(
                            'Status:',
                            style: Theme.of(context).textTheme.bodyMedium
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(width: 8),
                          StatusBadge(label: status.label, level: status.level),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'Last Updated: ${updatedAt == null ? 'Waiting for ESP32' : _formatUpdatedAt(updatedAt)}',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 14),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: LinearProgressIndicator(
                          value: progress,
                          minHeight: 12,
                          backgroundColor: status.color.withValues(alpha: 0.2),
                          valueColor: AlwaysStoppedAnimation(status.color),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Card(
                elevation: 0,
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Classification',
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 10),
                      _RefRow(
                        color: Colors.green.shade600,
                        label: 'Good',
                        range: '0-50',
                      ),
                      const SizedBox(height: 6),
                      _RefRow(
                        color: Colors.blue.shade600,
                        label: 'Moderate',
                        range: '51-100',
                      ),
                      const SizedBox(height: 6),
                      _RefRow(
                        color: Colors.orange.shade700,
                        label: 'Warning',
                        range: '101-200',
                      ),
                      const SizedBox(height: 6),
                      _RefRow(
                        color: Colors.red.shade600,
                        label: 'Poor',
                        range: '201+',
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                'Air Quality Values Over Time',
                style: Theme.of(
                  context,
                ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 10),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: SizedBox(
                    height: 160,
                    child: _AirChart(
                      history: history,
                      theme: Theme.of(context),
                    ),
                  ),
                ),
              ),
              if (value != null &&
                  (status.level == StatusLevel.warning ||
                      status.level == StatusLevel.danger)) ...[
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: status.color.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: status.color.withValues(alpha: 0.3),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(status.level.icon, color: status.color, size: 24),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          status.level == StatusLevel.danger
                              ? 'Air quality is poor. Increase ventilation and inspect the area.'
                              : 'Air quality needs attention. Improve airflow and continue monitoring.',
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(
                                color: status.color,
                                fontWeight: FontWeight.w600,
                              ),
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

  String _formatUpdatedAt(DateTime dateTime) {
    final local = dateTime.toLocal();
    final hour = local.hour.toString().padLeft(2, '0');
    final minute = local.minute.toString().padLeft(2, '0');
    return '${local.month}/${local.day} $hour:$minute';
  }
}

class _AirQualityStatus {
  final String label;
  final StatusLevel level;
  final Color color;

  const _AirQualityStatus({
    required this.label,
    required this.level,
    required this.color,
  });
}

_AirQualityStatus _classifyAirQuality(double value) {
  if (value <= 50) {
    return _AirQualityStatus(
      label: 'Good',
      level: StatusLevel.safe,
      color: Colors.green.shade600,
    );
  }
  if (value <= 100) {
    return _AirQualityStatus(
      label: 'Moderate',
      level: StatusLevel.info,
      color: Colors.blue.shade600,
    );
  }
  if (value <= 200) {
    return _AirQualityStatus(
      label: 'Warning',
      level: StatusLevel.warning,
      color: Colors.orange.shade700,
    );
  }
  return _AirQualityStatus(
    label: 'Poor',
    level: StatusLevel.danger,
    color: Colors.red.shade600,
  );
}

class _MetricRow extends StatelessWidget {
  final String label;
  final String value;
  final Color color;

  const _MetricRow({
    required this.label,
    required this.value,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: Text(
            '$label:',
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        Text(
          value,
          style: theme.textTheme.displaySmall?.copyWith(
            fontWeight: FontWeight.w900,
            color: color,
          ),
        ),
      ],
    );
  }
}

class _RefRow extends StatelessWidget {
  final Color color;
  final String label;
  final String range;

  const _RefRow({
    required this.color,
    required this.label,
    required this.range,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 12,
          height: 12,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(label, style: Theme.of(context).textTheme.bodySmall),
        ),
        Text(
          range,
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
            fontWeight: FontWeight.w700,
            color: color,
          ),
        ),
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
    final spots = history.asMap().entries.map((entry) {
      final value = entry.value;
      final airValue = value is AirQualityReading
          ? value.value
          : value.airQualityPpm as double;
      return FlSpot(entry.key.toDouble(), airValue);
    }).toList();

    if (spots.isEmpty) {
      return Center(
        child: Text(
          'No air quality history yet',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      );
    }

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
              getTitlesWidget: (v, _) => Text(
                v.toStringAsFixed(0),
                style: theme.textTheme.labelSmall?.copyWith(
                  fontSize: 8,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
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

                final timestamp = history[idx].timestamp;
                if (timestamp is! DateTime) return const SizedBox.shrink();

                return Text(
                  '${timestamp.month}/${timestamp.day}',
                  style: theme.textTheme.labelSmall?.copyWith(
                    fontSize: 8,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                );
              },
            ),
          ),
          topTitles: const AxisTitles(
            sideTitles: SideTitles(showTitles: false),
          ),
          rightTitles: const AxisTitles(
            sideTitles: SideTitles(showTitles: false),
          ),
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
      ),
    );
  }
}
