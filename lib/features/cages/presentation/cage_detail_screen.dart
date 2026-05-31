import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../features/cages/data/cages_repository.dart';
import '../../../features/cages/domain/cage.dart';
import '../../../features/pigs/data/pigs_repository.dart';
import '../../../models/pig.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../../shared/widgets/section_header.dart';
import '../../../widgets/stage_chip.dart';

class CageDetailScreen extends ConsumerWidget {
  final String cageId;
  const CageDetailScreen({super.key, required this.cageId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cage = ref.watch(cagesNotifierProvider.notifier).findById(cageId);
    if (cage == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Cage')),
        body: EmptyState(
          icon: Icons.grid_view_rounded,
          title: 'Cage not found',
        ),
      );
    }
    return _CageDetailView(cage: cage);
  }
}

class _CageDetailView extends ConsumerWidget {
  final Cage cage;
  const _CageDetailView({required this.cage});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final allPigs = ref.watch(pigsNotifierProvider);
    final assignedPigs = allPigs
        .where((p) => cage.assignedPigIds.contains(p.rfid))
        .toList();

    return Scaffold(
      appBar: AppBar(
        title: Text(cage.name),
        actions: [
          IconButton(
            icon: const Icon(Icons.person_add_outlined),
            tooltip: 'Assign pig',
            onPressed: () => _showAssignDialog(context, ref, allPigs),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // ── Header ────────────────────────────────────────────────
          Card(
            color: cs.primaryContainer,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Icon(
                    Icons.grid_view_rounded,
                    size: 40,
                    color: cs.onPrimaryContainer,
                  ),
                  const SizedBox(width: 14),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        cage.name,
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w800,
                          color: cs.onPrimaryContainer,
                        ),
                      ),
                      Text(
                        '${cage.occupancy} of ${cage.capacity} pigs  •  ${cage.isFull
                            ? "Full"
                            : cage.isEmpty
                            ? "Empty"
                            : "Available"}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: cs.onPrimaryContainer.withValues(alpha: 0.75),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),

          // ── Consumption estimates ──────────────────────────────────
          SectionHeader(title: 'Cage Consumption Today'),
          Row(
            children: [
              Expanded(
                child: _ConsumptionCard(
                  icon: Icons.grass,
                  color: Colors.green.shade600,
                  label: 'Feed',
                  consumed: cage.feedConsumedGrams,
                  target: cage.dailyFeedTargetGrams,
                  unit: 'g',
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _ConsumptionCard(
                  icon: Icons.water_drop,
                  color: Colors.blue.shade600,
                  label: 'Water',
                  consumed: cage.waterConsumedMl,
                  target: cage.dailyWaterTargetMl,
                  unit: 'mL',
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // ── Assigned pigs ─────────────────────────────────────────
          SectionHeader(title: 'Assigned Pigs (${assignedPigs.length})'),
          if (assignedPigs.isEmpty)
            const EmptyState(
              icon: Icons.pets,
              title: 'No pigs assigned',
              subtitle: 'Tap the + icon to assign pigs to this cage.',
            )
          else
            ...assignedPigs.map(
              (p) => _PigListTile(
                pig: p,
                onView: () => context.push('/app/pigs/${p.rfid}'),
                onRemove: () => _unassign(context, ref, p),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _showAssignDialog(
    BuildContext context,
    WidgetRef ref,
    List<Pig> allPigs,
  ) async {
    final unassigned = allPigs
        .where((p) => !cage.assignedPigIds.contains(p.rfid))
        .toList();

    if (unassigned.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('All pigs are already assigned to a cage.'),
        ),
      );
      return;
    }

    await showDialog<void>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Assign Pig'),
        content: SizedBox(
          width: 320,
          child: ListView.builder(
            shrinkWrap: true,
            itemCount: unassigned.length,
            itemBuilder: (ctx, i) {
              final p = unassigned[i];
              return ListTile(
                leading: const Icon(Icons.pets),
                title: Text(p.name),
                subtitle: Text(p.rfid),
                trailing: StageChip(stage: p.stage),
                onTap: () {
                  ref
                      .read(cagesNotifierProvider.notifier)
                      .assignPig(cage.id, p.rfid);
                  ref
                      .read(pigsNotifierProvider.notifier)
                      .assignToCage(p.rfid, cage.id);
                  Navigator.pop(ctx);
                },
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
  }

  void _unassign(BuildContext context, WidgetRef ref, Pig pig) {
    ref.read(cagesNotifierProvider.notifier).unassignPig(pig.rfid);
    ref.read(pigsNotifierProvider.notifier).removeFromCage(pig.rfid);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('${pig.name} removed from ${cage.name}.')),
    );
  }
}

class _ConsumptionCard extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String label;
  final int consumed;
  final int target;
  final String unit;

  const _ConsumptionCard({
    required this.icon,
    required this.color,
    required this.label,
    required this.consumed,
    required this.target,
    required this.unit,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ratio = target > 0 ? (consumed / target).clamp(0.0, 1.0) : 0.0;
    return Card(
      elevation: 0,
      color: color.withValues(alpha: 0.08),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 16, color: color),
                const SizedBox(width: 6),
                Text(label, style: theme.textTheme.labelSmall),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              target == 0 ? '—' : '$consumed / $target $unit',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w800,
                color: color,
              ),
            ),
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: ratio,
                minHeight: 6,
                backgroundColor: color.withValues(alpha: 0.2),
                valueColor: AlwaysStoppedAnimation(color),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PigListTile extends StatelessWidget {
  final Pig pig;
  final VoidCallback onView;
  final VoidCallback onRemove;

  const _PigListTile({
    required this.pig,
    required this.onView,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      elevation: 0,
      color: theme.colorScheme.surfaceContainerHighest,
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: const CircleAvatar(child: Icon(Icons.pets, size: 18)),
        title: Text(
          pig.name,
          style: theme.textTheme.bodyMedium?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        subtitle: Text(
          '${pig.rfid}  •  ${pig.weightKg.toStringAsFixed(1)} kg',
          style: theme.textTheme.labelSmall,
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            StageChip(stage: pig.stage),
            const SizedBox(width: 4),
            IconButton(
              icon: const Icon(Icons.open_in_new, size: 18),
              onPressed: onView,
              tooltip: 'View pig details',
            ),
            IconButton(
              icon: Icon(
                Icons.remove_circle_outline,
                size: 18,
                color: Colors.red.shade600,
              ),
              onPressed: onRemove,
              tooltip: 'Remove from cage',
            ),
          ],
        ),
        dense: true,
        onTap: onView,
      ),
    );
  }
}
