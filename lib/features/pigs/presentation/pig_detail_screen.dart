import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../models/pig.dart';
import '../../../widgets/stage_chip.dart';
import '../data/pigs_repository.dart';
import '../../../features/cages/data/cages_repository.dart';
import '../../../features/health/presentation/pig_health_section.dart';
import '../../../shared/widgets/empty_state.dart';

class PigDetailScreen extends ConsumerWidget {
  final String rfid;
  const PigDetailScreen({super.key, required this.rfid});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pig = ref
        .watch(pigsNotifierProvider)
        .cast<Pig?>()
        .firstWhere((p) => p?.rfid == rfid, orElse: () => null);

    if (pig == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Pig Details')),
        body: EmptyState(
          icon: Icons.pets,
          title: 'Pig not found',
          subtitle: 'RFID: $rfid',
        ),
      );
    }

    return _PigDetailView(pig: pig);
  }
}

class _PigDetailView extends ConsumerWidget {
  final Pig pig;
  const _PigDetailView({required this.pig});

  Color _statusColor() {
    switch (pig.status) {
      case FeedingStatus.canEatNow:
        return Colors.green.shade600;
      case FeedingStatus.alreadyFed:
        return Colors.grey.shade600;
      case FeedingStatus.nextFeeding:
        return Colors.orange.shade700;
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final cages = ref.watch(cagesNotifierProvider);
    final cage = cages.cast<dynamic>().where((c) => c.id == pig.cageId).cast<dynamic>().toList();
    final cageName = cage.isNotEmpty ? cage.first.name as String : 'Unassigned';

    return Scaffold(
      appBar: AppBar(
        title: Text(pig.name),
        actions: [
          IconButton(
            icon: const Icon(Icons.edit_outlined),
            tooltip: 'Edit pig',
            onPressed: () => context.push('/app/pigs/${pig.rfid}/edit'),
          ),
          IconButton(
            icon: const Icon(Icons.delete_outline),
            tooltip: 'Delete pig',
            onPressed: () => _confirmDelete(context, ref),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // ── Header card ───────────────────────────────────────────
          Card(
            color: cs.primaryContainer,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 32,
                    backgroundColor:
                        cs.onPrimaryContainer.withValues(alpha: 0.15),
                    child: Icon(Icons.pets,
                        color: cs.onPrimaryContainer, size: 30),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              pig.name,
                              style: theme.textTheme.headlineSmall?.copyWith(
                                fontWeight: FontWeight.w800,
                                color: cs.onPrimaryContainer,
                              ),
                            ),
                            const SizedBox(width: 8),
                            StageChip(stage: pig.stage),
                          ],
                        ),
                        Text(
                          pig.rfid,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: cs.onPrimaryContainer.withValues(alpha: 0.75),
                            fontFamily: 'monospace',
                          ),
                        ),
                        const SizedBox(height: 4),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: _statusColor().withValues(alpha: 0.2),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            pig.statusLabel,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: _statusColor(),
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),

          // ── Info grid ─────────────────────────────────────────────
          Row(
            children: [
              _InfoTile(
                  icon: Icons.category_outlined,
                  label: 'Breed',
                  value: pig.breed.isEmpty ? '—' : pig.breed),
              const SizedBox(width: 10),
              _InfoTile(
                  icon: Icons.calendar_today_outlined,
                  label: 'Age',
                  value: '${pig.ageDays} days'),
              const SizedBox(width: 10),
              _InfoTile(
                  icon: Icons.monitor_weight_outlined,
                  label: 'Weight',
                  value: '${pig.weightKg.toStringAsFixed(1)} kg'),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              _InfoTile(
                  icon: Icons.grid_view_rounded,
                  label: 'Cage',
                  value: cageName),
              const SizedBox(width: 10),
              _InfoTile(
                  icon: Icons.nfc,
                  label: 'RFID',
                  value: pig.rfid),
              const SizedBox(width: 10),
              _InfoTile(
                  icon: Icons.category_outlined,
                  label: 'Stage',
                  value: pig.stage.label),
            ],
          ),
          const SizedBox(height: 14),

          // ── Daily targets ─────────────────────────────────────────
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('RFID Usage',
                      style: theme.textTheme.titleSmall
                          ?.copyWith(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 8),
                  Text(
                    'This RFID tag identifies the pig and links it to a cage. Feed and water consumption are measured only at cage level.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),

          // ── Weight history chart ──────────────────────────────────
          if (pig.weightHistory.isNotEmpty) ...[
            _WeightChart(pig: pig, theme: theme),
            const SizedBox(height: 14),
          ],

          // ── Vaccination records ───────────────────────────────────
          if (pig.vaccinations.isNotEmpty) ...[
            Text('Vaccinations',
                style: theme.textTheme.titleSmall
                    ?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            ...pig.vaccinations.map((v) => Card(
                  elevation: 0,
                  color: cs.surfaceContainerHighest,
                  margin: const EdgeInsets.only(bottom: 6),
                  child: ListTile(
                    leading: const Icon(Icons.vaccines_outlined, size: 20),
                    title: Text(v.vaccine,
                        style: theme.textTheme.bodyMedium
                            ?.copyWith(fontWeight: FontWeight.w600)),
                    subtitle: Text(
                      'Given: ${_fmtDate(v.dateGiven)}${v.nextDueDate != null ? '  •  Due: ${_fmtDate(v.nextDueDate!)}' : ''}',
                      style: theme.textTheme.labelSmall,
                    ),
                    dense: true,
                  ),
                )),
            const SizedBox(height: 14),
          ],

          // ── Health guide relevance ──────────────────────────────
          PigHealthSection(pig: pig),
          const SizedBox(height: 14),

          // ── Notes ────────────────────────────────────────────────
          if (pig.notes.isNotEmpty) ...[
            Text('Health Notes',
                style: theme.textTheme.titleSmall
                    ?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            Card(
              elevation: 0,
              color: cs.surfaceContainerHighest,
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Text(pig.notes, style: theme.textTheme.bodyMedium),
              ),
            ),
            const SizedBox(height: 14),
          ],
        ],
      ),
    );
  }

  String _fmtDate(DateTime dt) =>
      '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')}/${dt.year}';

  Future<void> _confirmDelete(BuildContext context, WidgetRef ref) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Delete Pig'),
        content: Text(
            'Remove ${pig.name} (${pig.rfid}) from the system? This cannot be undone.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(
                backgroundColor: Colors.red.shade600),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok == true && context.mounted) {
      ref.read(pigsNotifierProvider.notifier).deletePig(pig.rfid);
      ref.read(cagesNotifierProvider.notifier).unassignPig(pig.rfid);
      context.pop();
    }
  }
}

class _InfoTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  const _InfoTile(
      {required this.icon, required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Expanded(
      child: Card(
        elevation: 0,
        color: theme.colorScheme.surfaceContainerHighest,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 10),
          child: Column(
            children: [
              Icon(icon, size: 18, color: theme.colorScheme.primary),
              const SizedBox(height: 4),
              Text(value,
                  style: theme.textTheme.labelMedium
                      ?.copyWith(fontWeight: FontWeight.w700),
                  textAlign: TextAlign.center,
                  maxLines: 1,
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

class _WeightChart extends StatelessWidget {
  final Pig pig;
  final ThemeData theme;
  const _WeightChart({required this.pig, required this.theme});

  @override
  Widget build(BuildContext context) {
    final spots = pig.weightHistory
        .asMap()
        .entries
        .map((e) => FlSpot(e.key.toDouble(), e.value.weightKg))
        .toList();

    final color = Colors.deepPurple.shade400;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Weight Trend (7 days)',
                style: theme.textTheme.titleSmall
                    ?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 14),
            SizedBox(
              height: 140,
              child: LineChart(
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
                        reservedSize: 40,
                        getTitlesWidget: (v, _) => Text(
                          '${v.toStringAsFixed(0)} kg',
                          style: theme.textTheme.labelSmall?.copyWith(
                              fontSize: 8,
                              color: theme.colorScheme.onSurfaceVariant),
                        ),
                      ),
                    ),
                    bottomTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        getTitlesWidget: (v, _) {
                          final idx = v.toInt();
                          if (idx < 0 || idx >= pig.weightHistory.length) {
                            return const SizedBox.shrink();
                          }
                          final d = pig.weightHistory[idx].date;
                          return Text('${d.month}/${d.day}',
                              style: theme.textTheme.labelSmall?.copyWith(
                                  fontSize: 8,
                                  color:
                                      theme.colorScheme.onSurfaceVariant));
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
                      dotData: FlDotData(
                        show: true,
                        getDotPainter: (spot, xp, bar, idx) =>
                            FlDotCirclePainter(
                          radius: 4,
                          color: color,
                          strokeWidth: 2,
                          strokeColor: theme.colorScheme.surface,
                        ),
                      ),
                      belowBarData: BarAreaData(
                        show: true,
                        color: color.withValues(alpha: 0.08),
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
