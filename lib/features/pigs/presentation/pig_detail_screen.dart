import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gal/gal.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:qr_flutter/qr_flutter.dart';
import '../../../models/pig.dart';
import '../../auth/domain/user_role.dart';
import '../../auth/domain/user_permission.dart';
import '../../auth/presentation/auth_providers.dart';
import '../../../models/weight_entry.dart';
import '../../../widgets/stage_chip.dart';
import '../data/pigs_repository.dart';
import '../domain/pig_qr_id.dart';
import '../domain/pig_qr_label.dart';
import '../../../features/cages/data/cages_repository.dart';
import '../../../features/health/presentation/pig_health_section.dart';
import '../../../features/health/presentation/pig_health_timeline.dart';
import '../../reminders/presentation/pig_care_plan_section.dart';
import '../../../shared/widgets/empty_state.dart';

class PigDetailScreen extends ConsumerWidget {
  final String rfid;
  const PigDetailScreen({super.key, required this.rfid});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    Pig? pig;
    for (final candidate in ref.watch(pigsNotifierProvider)) {
      if (candidate.rfid == rfid) {
        pig = candidate;
        break;
      }
    }

    if (pig == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Pig Details')),
        body: EmptyState(
          icon: Icons.pets,
          title: 'Pig not found',
          subtitle: 'QR ID: $rfid',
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
    final cages = ref.watch(activeCagesProvider);
    final cageName = _cageName(cages);
    final user = ref.watch(currentUserProvider);
    final canManage = user?.can(UserPermission.managePigs) ?? false;
    final isOwner = user?.role == UserRole.admin;

    return Scaffold(
      appBar: AppBar(
        title: Text(pig.name),
        actions: [
          if (canManage && !pig.isArchived && pig.rfid.isNotEmpty)
            IconButton(
              icon: const Icon(Icons.edit_outlined),
              tooltip: 'Edit pig',
              onPressed: () => context.push(
                '/app/pigs/${Uri.encodeComponent(pig.rfid)}/edit',
              ),
            ),
          if (canManage)
            IconButton(
              icon: Icon(
                pig.isArchived
                    ? Icons.unarchive_outlined
                    : Icons.archive_outlined,
              ),
              tooltip: pig.isArchived ? 'Restore pig' : 'Archive pig',
              onPressed: () => pig.isArchived
                  ? _restore(context, ref)
                  : _archive(context, ref),
            ),
          if (isOwner)
            IconButton(
              icon: const Icon(Icons.delete_outline),
              tooltip: 'Delete pig permanently',
              onPressed: () => _confirmDelete(context, ref),
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (pig.isArchived)
            Card(
              child: ListTile(
                leading: const Icon(Icons.archive_outlined),
                title: Text('Archived: ${pig.archiveReason!.label}'),
                subtitle: Text(
                  [
                    if (pig.archivedAt != null)
                      DateFormat('MMM d, yyyy').format(pig.archivedAt!),
                    if (pig.archiveNotes.isNotEmpty) pig.archiveNotes,
                  ].join(' ? '),
                ),
              ),
            ),
          // ── Header card ───────────────────────────────────────────
          Card(
            color: cs.primaryContainer,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Image.asset(
                      'assets/image/swine profile/swine profile.jpg',
                      width: 64,
                      height: 64,
                      fit: BoxFit.contain,
                      semanticLabel: 'Pig profile photo',
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              pig.name.isEmpty ? 'Unnamed pig' : pig.name,
                              style: theme.textTheme.headlineSmall?.copyWith(
                                fontWeight: FontWeight.w800,
                                color: cs.onPrimaryContainer,
                              ),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            StageChip(stage: pig.stage),
                          ],
                        ),
                        Text(
                          pig.rfid,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: cs.onPrimaryContainer.withValues(
                              alpha: 0.75,
                            ),
                            fontFamily: 'monospace',
                          ),
                        ),
                        const SizedBox(height: 4),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: _statusColor().withValues(alpha: 0.2),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            pig.isArchived
                                ? 'Archived ? ${pig.archiveReason!.label}'
                                : pig.statusLabel,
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
                value: pig.breed.isEmpty ? '—' : pig.breed,
              ),
              const SizedBox(width: 10),
              _InfoTile(
                icon: Icons.calendar_today_outlined,
                label: 'Age',
                value: '${pig.ageDays} days',
              ),
              const SizedBox(width: 10),
              _InfoTile(
                icon: Icons.monitor_weight_outlined,
                label: 'Latest Weight',
                value: '${pig.latestWeightKg.toStringAsFixed(1)} kg',
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              _InfoTile(
                icon: Icons.grid_view_rounded,
                label: 'Cage',
                value: cageName,
              ),
              const SizedBox(width: 10),
              _InfoTile(icon: Icons.qr_code_2, label: 'QR ID', value: pig.rfid),
              const SizedBox(width: 10),
              _InfoTile(
                icon: Icons.category_outlined,
                label: 'Stage',
                value: pig.stage.label,
              ),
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
                  Text(
                    'QR ID',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'This QR ID identifies the pig and links it to a cage. Water comes from one container shared by all cages.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),

          // ── Weight tracking ───────────────────────────────────────
          PigCarePlanSection(pig: pig),
          if (user?.can(UserPermission.viewHealthGuide) ?? false)
            const SizedBox(height: 14),
          if (pig.rfid.isNotEmpty) _PigQrCard(pig: pig),
          const SizedBox(height: 14),

          _WeightHistorySection(
            pig: pig,
            onAdd: pig.isArchived || !canManage
                ? null
                : () => _showAddWeightDialog(context, ref),
          ),
          const SizedBox(height: 14),

          // ── Vaccination records ───────────────────────────────────
          if (pig.vaccinations.isNotEmpty) ...[
            Text(
              'Vaccinations',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            ...pig.vaccinations.map(
              (v) => Card(
                elevation: 0,
                color: cs.surfaceContainerHighest,
                margin: const EdgeInsets.only(bottom: 6),
                child: ListTile(
                  leading: const Icon(Icons.vaccines_outlined, size: 20),
                  title: Text(
                    v.vaccine,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  subtitle: Text(
                    'Given: ${_fmtDate(v.dateGiven)}${v.nextDueDate != null ? '  •  Due: ${_fmtDate(v.nextDueDate!)}' : ''}',
                    style: theme.textTheme.labelSmall,
                  ),
                  dense: true,
                ),
              ),
            ),
            const SizedBox(height: 14),
          ],

          // ── Health guide relevance ──────────────────────────────
          if (user?.can(UserPermission.viewHealthGuide) ?? false) ...[
            PigHealthTimeline(pig: pig),
            const SizedBox(height: 14),
            PigHealthSection(pig: pig),
            const SizedBox(height: 14),
          ],

          // ── Notes ────────────────────────────────────────────────
          if (pig.notes.isNotEmpty) ...[
            Text(
              'Health Notes',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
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

  String _cageName(Iterable<dynamic> cages) {
    final cageId = pig.cageId;
    if (cageId == null) return 'Unassigned';

    for (final cage in cages) {
      if (cage.id == cageId) {
        final name = cage.name;
        if (name is String && name.trim().isNotEmpty) return name;
      }
    }
    return 'Unassigned';
  }

  Future<void> _showAddWeightDialog(BuildContext context, WidgetRef ref) async {
    final entry = await showDialog<WeightEntry>(
      context: context,
      builder: (_) => _AddWeightRecordDialog(pig: pig),
    );
    if (entry == null || !context.mounted) return;

    ref.read(pigsNotifierProvider.notifier).addWeightRecord(pig.rfid, entry);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          '${pig.name} weight recorded: ${entry.weightKg.toStringAsFixed(1)} kg.',
        ),
        backgroundColor: Colors.green.shade700,
      ),
    );
  }

  Future<void> _archive(BuildContext context, WidgetRef ref) async {
    final details = await showDialog<_ArchiveDetails>(
      context: context,
      builder: (_) => const _ArchiveDialog(),
    );
    if (details == null || !context.mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Confirm archive'),
        content: Text(
          'Archive ${pig.name} (${pig.rfid}) as ${details.reason.label} on ${DateFormat('MMM d, yyyy').format(details.date)}? The pig will be removed from its cage and active count.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Archive'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    try {
      await ref
          .read(pigsNotifierProvider.notifier)
          .setArchive(
            pig,
            reason: details.reason,
            date: details.date,
            notes: details.notes,
          );
      if (!context.mounted) return;
      ref
          .read(cagesNotifierProvider.notifier)
          .unassignPig(pig.rfid, persist: false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Pig archived.')));
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Could not archive pig. Check your connection and database setup.',
            ),
          ),
        );
      }
    }
  }

  Future<void> _restore(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Restore pig?'),
        content: Text(
          'Restore ${pig.name} to the active list? The pig will be unassigned.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Restore'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    try {
      await ref.read(pigsNotifierProvider.notifier).setArchive(pig);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Pig restored as unassigned.')),
        );
      }
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Could not restore pig.')));
      }
    }
  }

  Future<void> _confirmDelete(BuildContext context, WidgetRef ref) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete Pig Permanently'),
        content: Text(
          'Remove ${pig.name} (${pig.rfid}) from the system? This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red.shade600),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok == true && context.mounted) {
      try {
        await ref
            .read(pigsNotifierProvider.notifier)
            .deletePigPermanently(pig.rfid);
        if (!context.mounted) return;
        ref
            .read(cagesNotifierProvider.notifier)
            .unassignPig(pig.rfid, persist: false);
        context.pop();
      } catch (_) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Could not delete pig.')),
          );
        }
      }
    }
  }
}

class _ArchiveDetails {
  final PigArchiveReason reason;
  final DateTime date;
  final String notes;
  const _ArchiveDetails(this.reason, this.date, this.notes);
}

class _ArchiveDialog extends StatefulWidget {
  const _ArchiveDialog();
  @override
  State<_ArchiveDialog> createState() => _ArchiveDialogState();
}

class _ArchiveDialogState extends State<_ArchiveDialog> {
  PigArchiveReason _reason = PigArchiveReason.sold;
  DateTime _date = DateTime.now();
  final _notes = TextEditingController();
  @override
  void dispose() {
    _notes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Archive Pig'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DropdownButtonFormField<PigArchiveReason>(
            initialValue: _reason,
            decoration: const InputDecoration(labelText: 'Reason'),
            items: [
              for (final reason in PigArchiveReason.values)
                DropdownMenuItem(value: reason, child: Text(reason.label)),
            ],
            onChanged: (value) {
              if (value != null) setState(() => _reason = value);
            },
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: () async {
              final picked = await showDatePicker(
                context: context,
                initialDate: _date,
                firstDate: DateTime(2000),
                lastDate: DateTime.now(),
              );
              if (picked != null && mounted) setState(() => _date = picked);
            },
            icon: const Icon(Icons.calendar_today_outlined),
            label: Text(DateFormat('MMM d, yyyy').format(_date)),
          ),
          TextField(
            controller: _notes,
            maxLines: 3,
            decoration: const InputDecoration(labelText: 'Notes (optional)'),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(
          context,
          _ArchiveDetails(_reason, _date, _notes.text.trim()),
        ),
        child: const Text('Continue'),
      ),
    ],
  );
}

final pigQrLabelGeneratorProvider = Provider((ref) => createPigQrLabel);

class _PigQrCard extends ConsumerStatefulWidget {
  final Pig pig;
  const _PigQrCard({required this.pig});

  @override
  ConsumerState<_PigQrCard> createState() => _PigQrCardState();
}

class _PigQrCardState extends ConsumerState<_PigQrCard> {
  bool _saving = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final qrId = widget.pig.rfid;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.qr_code_2, color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Pig QR Code',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Copy QR ID',
                  icon: const Icon(Icons.copy_outlined),
                  onPressed: () => _copyQrId(context, qrId),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Center(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: QrImageView(
                    data: pigQrPayload(qrId),
                    version: QrVersions.auto,
                    size: 190,
                    backgroundColor: Colors.white,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Center(
              child: SelectableText(
                qrId,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontFamily: 'monospace',
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(height: 16),
            Center(
              child: OutlinedButton.icon(
                onPressed: _saving ? null : _saveLabel,
                icon: _saving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.download_outlined),
                label: Text(_saving ? 'Saving...' : 'Save QR Image'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _saveLabel() async {
    final supported =
        !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS ||
            defaultTargetPlatform == TargetPlatform.macOS ||
            defaultTargetPlatform == TargetPlatform.windows);
    if (!supported) {
      _showMessage('Saving QR images is not available on this platform.');
      return;
    }
    setState(() => _saving = true);
    try {
      final bytes = await ref.read(pigQrLabelGeneratorProvider)(
        widget.pig.rfid,
      );
      final id = widget.pig.rfid.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
      final safeId = id.substring(0, id.length.clamp(0, 40));
      await Gal.putImageBytes(
        bytes,
        name: 'SwineSense-${safeId}_${DateTime.now().millisecondsSinceEpoch}',
      );
      if (mounted) {
        _showMessage('QR image saved. Open your photos to print it.');
      }
    } on GalException catch (error) {
      if (mounted) {
        _showMessage(
          error.type == GalExceptionType.accessDenied
              ? 'Photo access was denied. Allow access in device settings and try again.'
              : 'Could not save the QR image. Check storage and try again.',
        );
      }
    } catch (_) {
      if (mounted) {
        _showMessage('Could not save the QR image. Please try again.');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _copyQrId(BuildContext context, String qrId) async {
    await Clipboard.setData(ClipboardData(text: qrId));
    if (!context.mounted) return;

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('Pig QR ID copied')));
  }
}

class _WeightHistorySection extends StatelessWidget {
  final Pig pig;
  final VoidCallback? onAdd;
  const _WeightHistorySection({required this.pig, required this.onAdd});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final records = pig.weightHistoryNewestFirst;
    final latest = pig.latestWeightEntry;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Weight Tracking',
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        latest == null
                            ? 'Latest weight uses the profile value until a record is added.'
                            : 'Latest record: ${DateFormat('MMM d, yyyy').format(latest.date)}',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                if (onAdd != null)
                  FilledButton.icon(
                    // The app theme gives every FilledButton an infinite
                    // minimum width (full-width buttons in forms). Inside a
                    // Row that constraint is unbounded and crashes layout, so
                    // this compact button overrides it to size to its content.
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(64, 40),
                    ),
                    onPressed: onAdd,
                    icon: const Icon(Icons.add),
                    label: const Text('Add'),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            _LatestWeightBanner(pig: pig),
            if (records.isNotEmpty) ...[
              if (records.length >= 2) ...[
                const SizedBox(height: 14),
                _WeightTrendBars(records: pig.weightHistoryOldestFirst),
                const SizedBox(height: 14),
              ] else
                const SizedBox(height: 14),
              ...records.map((entry) => _WeightRecordTile(entry: entry)),
            ] else ...[
              const SizedBox(height: 12),
              EmptyState(
                icon: Icons.monitor_weight_outlined,
                title: 'No weight records yet',
                subtitle: 'Add the first record to start tracking growth.',
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _LatestWeightBanner extends StatelessWidget {
  final Pig pig;
  const _LatestWeightBanner({required this.pig});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final latest = pig.latestWeightEntry;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: cs.primaryContainer.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          Icon(Icons.monitor_weight_outlined, color: cs.primary),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${pig.latestWeightKg.toStringAsFixed(1)} kg',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: cs.onPrimaryContainer,
                  ),
                ),
                Text(
                  latest == null
                      ? 'Current profile weight'
                      : 'Most recent measurement',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: cs.onPrimaryContainer.withValues(alpha: 0.75),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _WeightRecordTile extends StatelessWidget {
  final WeightEntry entry;
  const _WeightRecordTile({required this.entry});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
      ),
      child: ListTile(
        leading: const Icon(Icons.monitor_weight_outlined, size: 20),
        title: Text(
          '${entry.weightKg.toStringAsFixed(1)} kg',
          style: theme.textTheme.bodyMedium?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        subtitle: Text(
          [
            DateFormat('MMM d, yyyy').format(entry.date),
            if (entry.notes.trim().isNotEmpty) entry.notes.trim(),
          ].join('  •  '),
          style: theme.textTheme.labelSmall,
        ),
        dense: true,
      ),
    );
  }
}

class _AddWeightRecordDialog extends StatefulWidget {
  final Pig pig;
  const _AddWeightRecordDialog({required this.pig});

  @override
  State<_AddWeightRecordDialog> createState() => _AddWeightRecordDialogState();
}

class _AddWeightRecordDialogState extends State<_AddWeightRecordDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _weightCtrl;
  late final TextEditingController _notesCtrl;
  late DateTime _selectedDate;

  @override
  void initState() {
    super.initState();
    _selectedDate = DateTime.now();
    _weightCtrl = TextEditingController();
    _notesCtrl = TextEditingController();
  }

  @override
  void dispose() {
    _weightCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return AlertDialog(
      title: const Text('Add Weight Record'),
      content: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: _weightCtrl,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'Weight (kg)',
                  prefixIcon: Icon(Icons.monitor_weight_outlined),
                ),
                validator: (value) {
                  final parsed = double.tryParse(value?.trim() ?? '');
                  if (parsed == null) return 'Enter a valid weight';
                  if (parsed <= 0) return 'Weight must be greater than 0';
                  return null;
                },
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: _pickDate,
                icon: const Icon(Icons.calendar_today_outlined),
                label: Text(DateFormat('MMM d, yyyy').format(_selectedDate)),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _notesCtrl,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Notes',
                  prefixIcon: Icon(Icons.notes_outlined),
                  alignLabelWithHint: true,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                widget.pig.name,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _save, child: const Text('Save')),
      ],
    );
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
    );
    if (picked != null) {
      setState(() => _selectedDate = picked);
    }
  }

  void _save() {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    Navigator.pop(
      context,
      WeightEntry(
        date: _selectedDate,
        weightKg: double.parse(_weightCtrl.text.trim()),
        notes: _notesCtrl.text.trim(),
      ),
    );
  }
}

class _InfoTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  const _InfoTile({
    required this.icon,
    required this.label,
    required this.value,
  });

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
              Text(
                value,
                style: theme.textTheme.labelMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              Text(
                label,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  fontSize: 9,
                ),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _WeightTrendBars extends StatelessWidget {
  final List<WeightEntry> records;
  const _WeightTrendBars({required this.records});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final visibleRecords = records.length > 8
        ? records.sublist(records.length - 8)
        : records;
    final weights = visibleRecords.map((entry) => entry.weightKg).toList();
    final minWeight = weights.reduce((a, b) => a < b ? a : b);
    final maxWeight = weights.reduce((a, b) => a > b ? a : b);
    final range = maxWeight - minWeight;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Weight Trend',
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 14),
        SizedBox(
          height: 120,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (final entry in visibleRecords) ...[
                Expanded(
                  child: _WeightTrendBar(
                    entry: entry,
                    heightFactor: range == 0
                        ? 0.5
                        : ((entry.weightKg - minWeight) / range)
                              .clamp(0.12, 1.0)
                              .toDouble(),
                    color: cs.primary,
                  ),
                ),
                if (entry != visibleRecords.last) const SizedBox(width: 8),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _WeightTrendBar extends StatelessWidget {
  final WeightEntry entry;
  final double heightFactor;
  final Color color;

  const _WeightTrendBar({
    required this.entry,
    required this.heightFactor,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Column(
      children: [
        Expanded(
          child: Align(
            alignment: Alignment.bottomCenter,
            child: FractionallySizedBox(
              heightFactor: heightFactor,
              widthFactor: 1,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.72),
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          '${entry.date.month}/${entry.date.day}',
          style: theme.textTheme.labelSmall?.copyWith(fontSize: 8),
          maxLines: 1,
          overflow: TextOverflow.clip,
        ),
      ],
    );
  }
}
