import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../models/pig.dart';
import '../models/vaccination_record.dart';
import '../widgets/stage_chip.dart';

/// Full-page profile for a single pig.
///
/// Sections:
///   1. Hero header (avatar, name, QR ID, age, stage)
///   2. Weight card  — current weight + 7-day line chart
///   3. Today's consumption — feed & water progress bars
///   4. Vaccinations — list with due-soon/overdue badges
///   5. Notes        — freeform farmer notes
class PigDetailScreen extends StatelessWidget {
  final Pig pig;

  const PigDetailScreen({super.key, required this.pig});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(pig.name), centerTitle: false),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _HeroCard(pig: pig, theme: theme),
          const SizedBox(height: 14),
          _WeightCard(pig: pig, theme: theme),
          const SizedBox(height: 14),
          _RfidUsageCard(pig: pig, theme: theme),
          const SizedBox(height: 14),
          _VaccinationCard(pig: pig, theme: theme),
          const SizedBox(height: 14),
          if (pig.notes.isNotEmpty) _NotesCard(pig: pig, theme: theme),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Hero header
// ---------------------------------------------------------------------------
class _HeroCard extends StatelessWidget {
  final Pig pig;
  final ThemeData theme;
  const _HeroCard({required this.pig, required this.theme});

  String _lastFedLabel() {
    final dt = pig.lastFedAt;
    if (dt == null) return 'Never fed';
    final diff = DateTime.now().difference(dt);
    if (diff.inMinutes < 1) return 'Fed just now';
    if (diff.inMinutes < 60) return 'Fed ${diff.inMinutes}m ago';
    if (diff.inHours < 24) return 'Fed ${diff.inHours}h ago';
    return 'Fed ${diff.inDays}d ago';
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      elevation: 0,
      color: theme.colorScheme.primaryContainer,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            CircleAvatar(
              radius: 34,
              backgroundColor: theme.colorScheme.primary,
              child: Icon(
                Icons.pets,
                size: 36,
                color: theme.colorScheme.onPrimary,
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    pig.name,
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: theme.colorScheme.onPrimaryContainer,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    pig.rfid,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onPrimaryContainer.withValues(
                        alpha: 0.75,
                      ),
                      fontFamily: 'monospace',
                    ),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      StageChip(stage: pig.stage),
                      const SizedBox(width: 8),
                      Text(
                        '${pig.ageDays} days old',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onPrimaryContainer,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _lastFedLabel(),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onPrimaryContainer.withValues(
                        alpha: 0.75,
                      ),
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

// ---------------------------------------------------------------------------
// Weight card with line chart
// ---------------------------------------------------------------------------
class _WeightCard extends StatelessWidget {
  final Pig pig;
  final ThemeData theme;
  const _WeightCard({required this.pig, required this.theme});

  @override
  Widget build(BuildContext context) {
    final history = pig.weightHistory;
    final spots = history
        .asMap()
        .entries
        .map((e) => FlSpot(e.key.toDouble(), e.value.weightKg))
        .toList();

    final minY =
        (history.map((e) => e.weightKg).reduce((a, b) => a < b ? a : b) - 1)
            .clamp(0, double.infinity)
            .toDouble();
    final maxY =
        history.map((e) => e.weightKg).reduce((a, b) => a > b ? a : b) + 1;

    return Card(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.monitor_weight_outlined,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Text(
                  'Weight Tracking',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    '${pig.weightKg.toStringAsFixed(1)} kg',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: theme.colorScheme.onPrimaryContainer,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            SizedBox(
              height: 160,
              child: LineChart(
                LineChartData(
                  minY: minY,
                  maxY: maxY,
                  gridData: FlGridData(
                    show: true,
                    drawVerticalLine: false,
                    horizontalInterval: 1,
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
                        reservedSize: 40,
                        getTitlesWidget: (value, _) => Text(
                          '${value.toStringAsFixed(0)} kg',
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
                          if (value.toInt() >= history.length) {
                            return const SizedBox.shrink();
                          }
                          final d = history[value.toInt()].date;
                          final label = '${d.month}/${d.day}';
                          return Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(
                              label,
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
                      color: theme.colorScheme.primary,
                      barWidth: 3,
                      dotData: FlDotData(
                        show: true,
                        getDotPainter: (spot, _, _, _) => FlDotCirclePainter(
                          radius: 4,
                          color: theme.colorScheme.primary,
                          strokeWidth: 2,
                          strokeColor: theme.colorScheme.surface,
                        ),
                      ),
                      belowBarData: BarAreaData(
                        show: true,
                        color: theme.colorScheme.primary.withValues(
                          alpha: 0.10,
                        ),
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

// ---------------------------------------------------------------------------
// Today's consumption progress bars
// ---------------------------------------------------------------------------
class _RfidUsageCard extends StatelessWidget {
  final Pig pig;
  final ThemeData theme;
  const _RfidUsageCard({required this.pig, required this.theme});

  @override
  Widget build(BuildContext context) {
    return Card(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.nfc, color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                Text(
                  'QR ID',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              'This QR ID identifies the pig and links it to a cage. Feed and water consumption are measured only at cage level.',
              style: theme.textTheme.bodySmall?.copyWith(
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
// Vaccination list
// ---------------------------------------------------------------------------
class _VaccinationCard extends StatelessWidget {
  final Pig pig;
  final ThemeData theme;
  const _VaccinationCard({required this.pig, required this.theme});

  @override
  Widget build(BuildContext context) {
    final records = pig.vaccinations;
    return Card(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.vaccines_outlined, color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                Text(
                  'Vaccinations',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (records.isEmpty)
              Text(
                'No vaccination records.',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              )
            else
              ...records.map((v) => _VaccineRow(record: v, theme: theme)),
          ],
        ),
      ),
    );
  }
}

class _VaccineRow extends StatelessWidget {
  final VaccinationRecord record;
  final ThemeData theme;
  const _VaccineRow({required this.record, required this.theme});

  String _formatDate(DateTime dt) =>
      '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final isOverdue = record.isOverdue;
    final isDue = record.isDue && !isOverdue;
    final due = record.nextDueDate;

    Color badgeColor = Colors.green.shade600;
    String badgeLabel = 'Up to date';
    if (isOverdue) {
      badgeColor = Colors.red.shade600;
      badgeLabel = 'Overdue';
    } else if (isDue) {
      badgeColor = Colors.orange.shade700;
      badgeLabel = 'Due soon';
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.check_circle_outline, size: 18, color: badgeColor),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  record.vaccine,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Given: ${_formatDate(record.dateGiven)}'
                  '${due != null ? '  •  Next: ${_formatDate(due)}' : '  •  No booster needed'}',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: badgeColor.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(
              badgeLabel,
              style: theme.textTheme.labelSmall?.copyWith(
                color: badgeColor,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Notes card
// ---------------------------------------------------------------------------
class _NotesCard extends StatelessWidget {
  final Pig pig;
  final ThemeData theme;
  const _NotesCard({required this.pig, required this.theme});

  @override
  Widget build(BuildContext context) {
    return Card(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.notes_outlined, color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                Text(
                  'Farmer Notes',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              pig.notes,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                height: 1.5,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
