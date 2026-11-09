import '../../auth/domain/user_role.dart';
import '../../auth/presentation/auth_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../models/pig.dart';
import '../../cages/data/cages_repository.dart';
import '../../pigs/data/pigs_repository.dart';
import '../data/health_repository.dart';
import '../domain/health_guide_entry.dart';
import '../domain/health_reminder.dart';

/// Add / edit / reschedule dialog for a health reminder. Targets exactly
/// one pig or one group (cage) and one guide item. SwineSense only
/// schedules a human task — nothing is administered automatically.
Future<void> showHealthReminderEditor(
  BuildContext context,
  WidgetRef ref, {
  HealthReminder? existing,
  HealthGuideEntry? presetGuide,
  Pig? presetPig,
}) async {
  if (ref.read(currentUserProvider)?.role != UserRole.admin) return;
  final formKey = GlobalKey<FormState>();
  final notesController = TextEditingController(text: existing?.notes ?? '');

  final pigs = ref
      .read(pigsNotifierProvider)
      .where((p) => !p.isArchived)
      .toList();
  final cages = ref.read(activeCagesProvider);
  final catalog = await ref.read(healthGuideCatalogProvider.future);
  if (!context.mounted) return;

  final isEdit = existing != null;
  var scope = 'pig';
  if (existing != null) {
    scope = existing.pigRfid != null ? 'pig' : 'cage';
  }
  var selectedPigRfid =
      existing?.pigRfid ??
      presetPig?.rfid ??
      (pigs.isNotEmpty ? pigs.first.rfid : null);
  var selectedCageId =
      existing?.cageId ?? (cages.isNotEmpty ? cages.first.id : null);
  var selectedGuideId =
      existing?.guideId ??
      presetGuide?.id ??
      (catalog.isNotEmpty ? catalog.first.id : null);

  var initialDate = existing?.reminderDate ?? _today();
  if (!isEdit && presetPig != null && presetGuide != null) {
    initialDate = suggestedReminderDate(
      ageDays: presetPig.ageDays,
      guide: presetGuide,
    );
  }
  var selectedDate = initialDate;

  var saved = false;

  await showDialog<void>(
    context: context,
    builder: (dialogContext) {
      final theme = Theme.of(dialogContext);
      return StatefulBuilder(
        builder: (dialogContext, setDialogState) {
          return AlertDialog(
            title: Text(isEdit ? 'Edit Reminder' : 'Add Reminder'),
            content: Form(
              key: formKey,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (!isEdit) ...[
                      SegmentedButton<String>(
                        segments: const [
                          ButtonSegment(
                            value: 'pig',
                            icon: Icon(Icons.pets, size: 16),
                            label: Text('Pig'),
                          ),
                          ButtonSegment(
                            value: 'cage',
                            icon: Icon(Icons.grid_view_rounded, size: 16),
                            label: Text('Group'),
                          ),
                        ],
                        selected: {scope},
                        onSelectionChanged: (selection) {
                          setDialogState(() => scope = selection.first);
                        },
                      ),
                      const SizedBox(height: 12),
                    ],
                    if (scope == 'pig')
                      DropdownButtonFormField<String>(
                        isExpanded: true,
                        initialValue: selectedPigRfid,
                        decoration: const InputDecoration(labelText: 'Pig'),
                        items: pigs
                            .map(
                              (pig) => DropdownMenuItem(
                                value: pig.rfid,
                                child: Text(
                                  '${pig.name} (${pig.rfid}) — ${pig.ageDays} days',
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            )
                            .toList(),
                        onChanged: (value) {
                          if (value != null) {
                            setDialogState(() => selectedPigRfid = value);
                          }
                        },
                        validator: (value) =>
                            value == null ? 'Select a pig' : null,
                      )
                    else
                      DropdownButtonFormField<String>(
                        isExpanded: true,
                        initialValue: selectedCageId,
                        decoration: const InputDecoration(labelText: 'Group'),
                        items: cages
                            .map(
                              (cage) => DropdownMenuItem(
                                value: cage.id,
                                child: Text(
                                  cage.name,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            )
                            .toList(),
                        onChanged: (value) {
                          if (value != null) {
                            setDialogState(() => selectedCageId = value);
                          }
                        },
                        validator: (value) =>
                            value == null ? 'Select a group' : null,
                      ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      isExpanded: true,
                      initialValue: selectedGuideId,
                      decoration: const InputDecoration(
                        labelText: 'Guide item',
                      ),
                      items: catalog
                          .map(
                            (entry) => DropdownMenuItem(
                              value: entry.id,
                              child: Text(
                                '${entry.ageLabel} — ${entry.title}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: (value) {
                        if (value != null) {
                          setDialogState(() => selectedGuideId = value);
                        }
                      },
                      validator: (value) =>
                          value == null ? 'Select a guide item' : null,
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      onPressed: () async {
                        final now = DateTime.now();
                        final firstDate = now.subtract(
                          const Duration(days: 365),
                        ); // overdue fix-ups
                        final lastDate = now.add(const Duration(days: 730));
                        var initial = selectedDate;
                        if (initial.isBefore(firstDate)) initial = firstDate;
                        if (initial.isAfter(lastDate)) initial = lastDate;
                        final picked = await showDatePicker(
                          context: dialogContext,
                          initialDate: initial,
                          firstDate: firstDate,
                          lastDate: lastDate,
                        );
                        if (picked != null) {
                          setDialogState(() => selectedDate = picked);
                        }
                      },
                      icon: const Icon(Icons.calendar_today_outlined, size: 16),
                      label: Text(
                        'Date: ${DateFormat('MMM d, yyyy').format(selectedDate)}',
                      ),
                    ),
                    if (!isEdit &&
                        presetPig != null &&
                        presetGuide != null &&
                        !presetGuide.isConditional) ...[
                      const SizedBox(height: 8),
                      Text(
                        'Suggested: day ${presetGuide.ageMin} of the pig '
                        '(${DateFormat('MMM d, yyyy').format(initialDate)})',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: notesController,
                      decoration: const InputDecoration(
                        labelText: 'Notes (optional)',
                      ),
                      maxLines: 2,
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () {
                  if (!(formKey.currentState?.validate() ?? false)) return;
                  saved = true;
                  Navigator.of(dialogContext).pop();
                },
                child: Text(isEdit ? 'Save Changes' : 'Add Reminder'),
              ),
            ],
          );
        },
      );
    },
  );

  if (!saved) return;

  final notifier = ref.read(healthRemindersNotifierProvider.notifier);
  final reminder = HealthReminder(
    id: existing?.id ?? 'hr_${DateTime.now().microsecondsSinceEpoch}',
    pigRfid: scope == 'pig' ? selectedPigRfid : null,
    cageId: scope == 'cage' ? selectedCageId : null,
    guideId: selectedGuideId,
    reminderDate: _dateOnly(selectedDate),
    status: existing?.status ?? HealthReminderStatus.upcoming,
    notes: notesController.text.trim(),
    completedAt: existing?.completedAt,
    createdAt: existing?.createdAt ?? DateTime.now(),
  );

  if (existing == null) {
    notifier.addReminder(reminder);
  } else {
    notifier.updateReminder(reminder);
  }

  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          existing == null ? 'Reminder created' : 'Reminder updated',
        ),
      ),
    );
  }
}

/// Complete / skip confirmation dialog with an optional notes field.
Future<void> showReminderStatusDialog(
  BuildContext context,
  WidgetRef ref,
  HealthReminder reminder, {
  required bool complete,
}) async {
  final product = TextEditingController();
  final dosage = TextEditingController();
  var date = _today();
  final notesController = TextEditingController();
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => StatefulBuilder(
      builder: (dialogContext, setState) => AlertDialog(
        title: Text(complete ? 'Mark as completed?' : 'Skip this reminder?'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (complete) ...[
                ListTile(
                  title: Text(
                    'Actual date: ${DateFormat.yMMMd().format(date)}',
                  ),
                  onTap: () async {
                    final picked = await showDatePicker(
                      context: dialogContext,
                      initialDate: date,
                      firstDate: DateTime(2000),
                      lastDate: DateTime.now(),
                    );
                    if (picked != null) setState(() => date = picked);
                  },
                ),
                TextField(
                  controller: product,
                  decoration: const InputDecoration(
                    labelText: 'Product administered',
                  ),
                ),
                TextField(
                  controller: dosage,
                  decoration: const InputDecoration(
                    labelText: 'Actual dosage and units',
                  ),
                ),
              ],
              Text(
                complete
                    ? 'Record this reminder as done. SwineSense only tracks the '
                          'task — follow the guide and veterinarian advice.'
                    : 'Skip this reminder for now. You can still see it under '
                          'the Skipped filter.',
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: notesController,
                decoration: InputDecoration(
                  labelText: complete
                      ? 'Notes (optional)'
                      : 'Reason (optional)',
                ),
                maxLines: 2,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(complete ? 'Mark Completed' : 'Skip Reminder'),
          ),
        ],
      ),
    ),
  );

  if (confirmed != true) return;

  final notifier = ref.read(healthRemindersNotifierProvider.notifier);
  final notes = notesController.text.trim();
  if (complete) {
    notifier.completeReminder(
      reminder.id,
      date: date,
      product: product.text.trim(),
      dosage: dosage.text.trim(),
      observations: notes,
      notes: notes.isEmpty ? null : notes,
    );
  } else {
    notifier.skipReminder(reminder.id, notes: notes.isEmpty ? null : notes);
  }

  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(complete ? 'Reminder completed' : 'Reminder skipped'),
      ),
    );
  }
}

DateTime _today() {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day);
}

DateTime _dateOnly(DateTime dt) => DateTime(dt.year, dt.month, dt.day);
