import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../models/daily_consumption.dart';
import '../models/sensor_reading.dart';
import '../services/mock_iot_service.dart';

/// Historical Insights screen.
///
/// Shows:
///   1. 7-day pen-wide feed & water bar chart
///   2. 7-day temperature & humidity line chart
///   3. Feed prediction card (days until empty)
///   4. Top consumer card (pig with most feed today)
class InsightsScreen extends StatelessWidget {
  const InsightsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final service = MockIotService.instance;
    final consumptionHistory = service.penConsumptionHistory;
    final sensorHistory = service.sensorHistory;
    final theme = Theme.of(context);

    // ── Derived stats ──────────────────────────────────────────────────────
    final avgDailyFeedGrams = consumptionHistory.isEmpty
        ? 0
        : consumptionHistory
                .map((e) => e.feedGrams)
                .reduce((a, b) => a + b) ~/
            consumptionHistory.length;

    final currentFeedLevel =
        service.lastReading?.feedLevel ?? consumptionHistory.last.feedGrams / 100;

    // Silo capacity assumed at 50 000 g. Adjust when real hardware connected.
    const siloCapacityGrams = 50000;
    final siloRemainingGrams =
        (siloCapacityGrams * (currentFeedLevel / 100)).round();
    final daysUntilEmpty = avgDailyFeedGrams > 0
        ? (siloRemainingGrams / avgDailyFeedGrams).floor()
        : 0;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Insights'),
        centerTitle: false,
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // ── Quick stats row ─────────────────────────────────────────────
          Row(
            children: [
              Expanded(
                child: _StatChip(
                  theme: theme,
                  icon: Icons.eco_outlined,
                  color: Colors.green.shade600,
                  label: 'Avg Daily Feed',
                  value: '${(avgDailyFeedGrams / 1000).toStringAsFixed(1)} kg',
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _StatChip(
                  theme: theme,
                  icon: Icons.hourglass_bottom_outlined,
                  color: daysUntilEmpty <= 3
                      ? Colors.red.shade600
                      : Colors.orange.shade700,
                  label: 'Silo Empties In',
                  value: '~$daysUntilEmpty days',
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // ── Top consumer card ───────────────────────────────────────────
          // ── 7-day feed & water bar chart ────────────────────────────────
          _ConsumptionBarChart(
            history: consumptionHistory,
            theme: theme,
          ),
          const SizedBox(height: 14),

          // ── Temperature & humidity line chart ───────────────────────────
          _SensorTrendChart(history: sensorHistory, theme: theme),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Quick stat chip
// ---------------------------------------------------------------------------
class _StatChip extends StatelessWidget {
  final ThemeData theme;
  final IconData icon;
  final Color color;
  final String label;
  final String value;

  const _StatChip({
    required this.theme,
    required this.icon,
    required this.color,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      elevation: 0,
      color: color.withValues(alpha: 0.10),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: color, size: 22),
            const SizedBox(height: 6),
            Text(
              value,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w800,
                color: color,
              ),
            ),
            Text(
              label,
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 7-day feed & water bar chart
// ---------------------------------------------------------------------------
class _ConsumptionBarChart extends StatelessWidget {
  final List<DailyConsumption> history;
  final ThemeData theme;
  const _ConsumptionBarChart(
      {required this.history, required this.theme});

  String _dayLabel(DateTime dt) =>
      ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'][dt.weekday - 1];

  @override
  Widget build(BuildContext context) {
    final feedColor = Colors.green.shade500;
    final waterColor = Colors.blue.shade400;

    final groups = history.asMap().entries.map((e) {
      final i = e.key;
      final c = e.value;
      return BarChartGroupData(
        x: i,
        barRods: [
          BarChartRodData(
            toY: c.feedGrams / 1000, // display in kg
            color: feedColor,
            width: 8,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
          ),
          BarChartRodData(
            toY: c.waterMl / 1000, // display in litres
            color: waterColor,
            width: 8,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
          ),
        ],
        groupVertically: false,
        barsSpace: 3,
      );
    }).toList();

    return Card(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.bar_chart, color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                Text(
                  '7-Day Consumption',
                  style: theme.textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                _LegendDot(color: feedColor, label: 'Feed (kg)'),
                const SizedBox(width: 16),
                _LegendDot(color: waterColor, label: 'Water (L)'),
              ],
            ),
            const SizedBox(height: 16),
            SizedBox(
              height: 200,
              child: BarChart(
                BarChartData(
                  alignment: BarChartAlignment.spaceAround,
                  maxY: 15,
                  barGroups: groups,
                  gridData: FlGridData(
                    show: true,
                    drawVerticalLine: false,
                    horizontalInterval: 3,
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
                        getTitlesWidget: (value, _) {
                          final idx = value.toInt();
                          if (idx < 0 || idx >= history.length) {
                            return const SizedBox.shrink();
                          }
                          return Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(
                              _dayLabel(history[idx].date),
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                                fontSize: 10,
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    leftTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: 36,
                        interval: 3,
                        getTitlesWidget: (value, _) => Text(
                          value.toStringAsFixed(0),
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                            fontSize: 9,
                          ),
                        ),
                      ),
                    ),
                    topTitles: const AxisTitles(
                        sideTitles: SideTitles(showTitles: false)),
                    rightTitles: const AxisTitles(
                        sideTitles: SideTitles(showTitles: false)),
                  ),
                  barTouchData: BarTouchData(
                    touchTooltipData: BarTouchTooltipData(
                      getTooltipColor: (_) =>
                          theme.colorScheme.inverseSurface,
                      getTooltipItem: (group, groupIndex, rod, rodIndex) {
                        final unit = rodIndex == 0 ? 'kg feed' : 'L water';
                        return BarTooltipItem(
                          '${rod.toY.toStringAsFixed(1)} $unit',
                          TextStyle(
                            color: theme.colorScheme.onInverseSurface,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        );
                      },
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

class _LegendDot extends StatelessWidget {
  final Color color;
  final String label;
  const _LegendDot({required this.color, required this.label});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 4),
        Text(label,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                )),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// 7-day temperature & humidity line chart
// ---------------------------------------------------------------------------
class _SensorTrendChart extends StatelessWidget {
  final List<SensorReading> history;
  final ThemeData theme;
  const _SensorTrendChart({required this.history, required this.theme});

  @override
  Widget build(BuildContext context) {
    final tempColor = Colors.orange.shade600;
    final humidColor = Colors.teal.shade500;

    final tempSpots = history
        .asMap()
        .entries
        .map((e) => FlSpot(e.key.toDouble(), e.value.temperature))
        .toList();

    final humidSpots = history
        .asMap()
        .entries
        .map((e) => FlSpot(e.key.toDouble(), e.value.humidity))
        .toList();

    return Card(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.thermostat_outlined,
                    color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                Text(
                  'Temperature & Humidity (7d)',
                  style: theme.textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                _LegendDot(color: tempColor, label: 'Temp (°C)'),
                const SizedBox(width: 16),
                _LegendDot(color: humidColor, label: 'Humidity (%)'),
              ],
            ),
            const SizedBox(height: 16),
            SizedBox(
              height: 180,
              child: LineChart(
                LineChartData(
                  minY: 0,
                  maxY: 100,
                  gridData: FlGridData(
                    show: true,
                    drawVerticalLine: false,
                    horizontalInterval: 20,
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
                        interval: 20,
                        getTitlesWidget: (value, _) => Text(
                          value.toStringAsFixed(0),
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                            fontSize: 9,
                          ),
                        ),
                      ),
                    ),
                    bottomTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        getTitlesWidget: (value, _) {
                          final idx = value.toInt();
                          if (idx < 0 || idx >= history.length) {
                            return const SizedBox.shrink();
                          }
                          final d = history[idx].timestamp;
                          return Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(
                              '${d.month}/${d.day}',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                                fontSize: 9,
                              ),
                            ),
                          );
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
                      barWidth: 3,
                      dotData: FlDotData(
                        show: true,
                        getDotPainter: (_, _, _, _) =>
                            FlDotCirclePainter(
                          radius: 4,
                          color: tempColor,
                          strokeWidth: 2,
                          strokeColor: theme.colorScheme.surface,
                        ),
                      ),
                      belowBarData: BarAreaData(
                        show: true,
                        color: tempColor.withValues(alpha: 0.08),
                      ),
                    ),
                    LineChartBarData(
                      spots: humidSpots,
                      isCurved: true,
                      color: humidColor,
                      barWidth: 3,
                      dotData: FlDotData(
                        show: true,
                        getDotPainter: (_, _, _, _) =>
                            FlDotCirclePainter(
                          radius: 4,
                          color: humidColor,
                          strokeWidth: 2,
                          strokeColor: theme.colorScheme.surface,
                        ),
                      ),
                      belowBarData: BarAreaData(
                        show: true,
                        color: humidColor.withValues(alpha: 0.08),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

