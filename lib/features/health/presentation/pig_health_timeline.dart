import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../models/pig.dart';
import '../data/health_guide_seed.dart';
import '../data/health_repository.dart';
import '../domain/health_reminder.dart';

class _TimelineEntry {
  const _TimelineEntry(this.date, this.title, this.detail, this.icon);
  final DateTime date;
  final String title;
  final String detail;
  final IconData icon;
}

/// Only pig-specific reminders are shown: a pig's current cage cannot prove
/// which group reminders applied to it in the past.
class PigHealthTimeline extends ConsumerWidget {
  const PigHealthTimeline({super.key, required this.pig});
  final Pig pig;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final catalog =
        ref.watch(healthGuideCatalogProvider).value ?? seedHealthGuideCatalog;
    final guides = {for (final entry in catalog) entry.id: entry};
    final reminders = ref
        .watch(healthRemindersNotifierProvider)
        .where((r) => r.pigRfid == pig.rfid);
    final entries = <_TimelineEntry>[];
    for (final vaccination in pig.vaccinations) {
      entries.add(
        _TimelineEntry(
          vaccination.dateGiven,
          vaccination.vaccine,
          'Vaccination record • Given',
          Icons.vaccines_outlined,
        ),
      );
      if (vaccination.nextDueDate != null) {
        entries.add(
          _TimelineEntry(
            vaccination.nextDueDate!,
            vaccination.vaccine,
            'Booster scheduled',
            Icons.event_outlined,
          ),
        );
      }
    }
    for (final reminder in reminders) {
      final guide = guides[reminder.guideId];
      final completed = reminder.status == HealthReminderStatus.completed;
      final date = completed && reminder.completedAt != null
          ? reminder.completedAt!.toLocal()
          : reminder.reminderDate;
      final status = reminder.displayStatus.label;
      final detail = <String>[
        completed && reminder.completedAt == null
            ? 'Completed (scheduled date)'
            : status,
        if (guide != null && guide.dosage.trim().isNotEmpty)
          'Guide dosage: ${guide.dosage}',
        if (reminder.notes.trim().isNotEmpty) 'Notes: ${reminder.notes}',
      ].join('\n');
      entries.add(
        _TimelineEntry(
          date,
          guide?.title ?? 'Guide item unavailable',
          detail,
          Icons.event_note_outlined,
        ),
      );
    }
    entries.sort((a, b) => b.date.compareTo(a.date));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Health timeline',
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 8),
        if (entries.isEmpty)
          const Text(
            'No health reminders or vaccination records for this pig yet.',
          )
        else
          ...entries.map(
            (entry) => Card(
              elevation: 0,
              color: theme.colorScheme.surfaceContainerHighest,
              margin: const EdgeInsets.only(bottom: 6),
              child: ListTile(
                leading: Icon(entry.icon, size: 20),
                title: Text(entry.title),
                subtitle: Text(
                  '${DateFormat('MMM d, yyyy').format(entry.date)} • ${entry.detail}',
                ),
                isThreeLine: entry.detail.contains('\n'),
              ),
            ),
          ),
        const SizedBox(height: 6),
        Text(
          'Guide information is a reference; confirm care with a veterinarian.',
          style: theme.textTheme.bodySmall,
        ),
      ],
    );
  }
}
