import 'cage_archive_dialog.dart';
import 'feeder1_level.dart';
import '../../sensors/presentation/shared_water_card.dart';
import '../../auth/presentation/auth_providers.dart';
import '../../auth/domain/user_permission.dart';
import 'package:feedsmart/shared/widgets/farm_art.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../features/cages/data/cages_repository.dart';
import '../../../features/cages/domain/cage.dart';
import '../../../features/pigs/data/pigs_repository.dart';
import '../../../features/pigs/domain/stage_cage_assignment.dart';
import '../../../models/pig.dart';
import '../../feeding/presentation/feeder_control_card.dart';
import '../../feeding/domain/feeder_target.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../../shared/widgets/section_header.dart';
import '../../../widgets/stage_chip.dart';

class CageDetailScreen extends ConsumerWidget {
  final String cageId;
  const CageDetailScreen({super.key, required this.cageId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cages = ref.watch(cagesNotifierProvider);
    final matches = cages.where((cage) => cage.id == cageId);
    final cage = matches.isEmpty ? null : matches.first;
    if (cage == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Cage')),
        body: const EmptyState(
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
    final canManage =
        ref.watch(currentUserProvider)?.can(UserPermission.manageCages) ??
        false;
    final allPigs = ref.watch(pigsNotifierProvider);
    final assignedPigs = allPigs
        .where((p) => cage.assignedPigIds.contains(p.rfid))
        .toList();

    return Scaffold(
      appBar: AppBar(
        title: Text(cage.name),
        actions: [
          if (canManage)
            IconButton(
              tooltip: cage.isArchived ? 'Restore cage' : 'Archive cage',
              icon: Icon(
                cage.isArchived
                    ? Icons.unarchive_outlined
                    : Icons.archive_outlined,
              ),
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => CageArchiveDialog(cage: cage),
              ),
            ),
          if (canManage && !cage.isArchived)
            IconButton(
              icon: const Icon(Icons.edit_outlined),
              tooltip: 'Assign feeder',
              onPressed: () => _showFeederDialog(context, ref),
            ),
          if (canManage && !cage.isArchived)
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
          if (cage.archivedAt != null)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  '${cage.isArchived ? "Archived" : "Last archived"}: ${cage.archivedAt!.toLocal().toString().split(".").first}\nReason: ${cage.archiveReason ?? ""}',
                ),
              ),
            ),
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
                  Expanded(
                    child: Column(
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
                          '${cage.occupancy} of ${cage.capacity} pigs',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: cs.onPrimaryContainer.withValues(
                              alpha: 0.75,
                            ),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          cage.feederId == null
                              ? 'Feeder not assigned'
                              : 'Feeder: ${cage.feederId}',
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: cs.onPrimaryContainer.withValues(
                              alpha: 0.85,
                            ),
                            fontWeight: FontWeight.w700,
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
          if (FeederTarget.fromId(cage.feederId) case final target?) ...[
            FeederLevelCard(target: target),
            const SizedBox(height: 14),
          ],
          const SharedWaterCard(),
          const SizedBox(height: 14),
          SectionHeader(title: 'Cage Feed Today'),
          _ConsumptionCard(
            icon: Icons.grass,
            color: Colors.green.shade600,
            label: 'Feed',
            consumed: cage.feedConsumedGrams,
            target: cage.dailyFeedTargetGrams,
            unit: 'g',
          ),
          const SizedBox(height: 14),
          if (!cage.isArchived)
            FeederControlCard(
              key: ValueKey('${cage.id}:${cage.feederId}'),
              cage: cage,
            ),
          const SizedBox(height: 14),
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
                onView: () {
                  final detailPath = p.rfid.isEmpty
                      ? '/app/pigs?missingQr=1'
                      : '/app/pigs/${Uri.encodeComponent(p.rfid)}';
                  context.push(detailPath);
                },
                onRemove: () => _unassign(context, ref, p),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _showFeederDialog(BuildContext context, WidgetRef ref) async {
    var selected = FeederTarget.fromId(cage.feederId)?.feederId ?? '';
    var saving = false;
    String? error;
    final assigned = ref
        .read(cagesNotifierProvider)
        .where((other) => other.id != cage.id)
        .map((other) => FeederTarget.fromId(other.feederId)?.feederId)
        .whereType<String>()
        .toSet();
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) {
          return AlertDialog(
            title: const Text('Assign Feeder'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: selected,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Feeder'),
                  items: [
                    const DropdownMenuItem(
                      value: '',
                      child: Text('Not assigned'),
                    ),
                    for (final target in FeederTarget.all)
                      DropdownMenuItem(
                        value: target.feederId,
                        child: Text(
                          '${target.label}${assigned.contains(target.feederId) ? " (move from another cage)" : ""}',
                        ),
                      ),
                  ],
                  onChanged: saving
                      ? null
                      : (value) => setDialogState(() => selected = value ?? ''),
                ),
                if (error != null) Text(error!),
              ],
            ),
            actions: [
              TextButton(
                onPressed: saving ? null : () => Navigator.pop(dialogContext),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: saving
                    ? null
                    : () async {
                        setDialogState(() {
                          saving = true;
                          error = null;
                        });
                        try {
                          await ref
                              .read(cagesNotifierProvider.notifier)
                              .assignFeeder(
                                cage,
                                selected.isEmpty ? null : selected,
                              );
                          if (dialogContext.mounted) {
                            Navigator.pop(dialogContext);
                          }
                        } catch (exception) {
                          if (dialogContext.mounted) {
                            setDialogState(() {
                              saving = false;
                              if (exception is PostgrestException &&
                                  exception.code == '23505') {
                                error =
                                    'This feeder is already assigned to another cage. Refresh the cages and try again.';
                              } else if (exception is PostgrestException &&
                                  exception.code == '42501') {
                                error =
                                    'Permission denied. Ask an admin to assign this feeder.';
                              } else if (exception is StateError) {
                                error =
                                    'Cage not found or update denied. Refresh the cages and check your account permissions.';
                              } else {
                                error =
                                    'Could not save the assignment. Check your connection and try again.';
                              }
                            });
                          }
                        }
                      },
                child: Text(saving ? 'Saving...' : 'Save'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _showAssignDialog(
    BuildContext context,
    WidgetRef ref,
    List<Pig> allPigs,
  ) async {
    final unassigned = allPigs
        .where(
          (p) =>
              !p.isArchived &&
              !cage.assignedPigIds.contains(p.rfid) &&
              cageForStage(p.stage, ref.read(cagesNotifierProvider))?.id ==
                  cage.id &&
              cageHasRoomFor(cage, p.rfid, currentCageId: p.cageId),
        )
        .toList();

    if (unassigned.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'No eligible pigs for this cage, or the cage is full. Check its feeder assignment and pig life stages.',
          ),
        ),
      );
      return;
    }

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Assign Pig'),
        content: SizedBox(
          width: 320,
          child: ListView.builder(
            shrinkWrap: true,
            itemCount: unassigned.length,
            itemBuilder: (ctx, i) {
              final p = unassigned[i];
              return ListTile(
                leading: const FarmArt(FarmAsset.pig, width: 40, height: 40),
                title: Text(p.name),
                subtitle: Text('QR ID: ${p.rfid}'),
                trailing: StageChip(stage: p.stage),
                onTap: () {
                  ref
                      .read(cagesNotifierProvider.notifier)
                      .assignPig(cage.id, p.rfid);
                  ref
                      .read(pigsNotifierProvider.notifier)
                      .assignToCage(p.rfid, cage.id);
                  Navigator.pop(dialogContext);
                },
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
  }

  Future<void> _unassign(BuildContext context, WidgetRef ref, Pig pig) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Remove pig from cage?'),
        content: Text('Remove ${pig.name} from ${cage.name}?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;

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
        leading: const FarmArt(FarmAsset.pig, width: 40, height: 40),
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
