import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../models/pig.dart';
import '../../cages/domain/cage.dart';
import '../../health/domain/health_guide_entry.dart';
import '../../health/domain/health_reminder.dart';

class DashboardHealthReminders extends StatelessWidget {
  const DashboardHealthReminders({
    super.key,
    required this.reminders,
    required this.pigs,
    required this.cages,
    required this.catalog,
    required this.onOpenGuide,
  });

  final List<HealthReminder> reminders;
  final List<Pig> pigs;
  final List<Cage> cages;
  final List<HealthGuideEntry> catalog;
  final VoidCallback onOpenGuide;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final due =
        reminders
            .where((r) => r.displayStatus == HealthReminderDisplayStatus.due)
            .toList()
          ..sort((a, b) => a.reminderDate.compareTo(b.reminderDate));
    final pigsById = {for (final pig in pigs) pig.rfid: pig};
    final cagesById = {for (final cage in cages) cage.id: cage};
    final guidesById = {for (final guide in catalog) guide.id: guide};
    final upcoming = reminders
        .where((r) => r.displayStatus == HealthReminderDisplayStatus.upcoming)
        .length;
    final completed = reminders
        .where((r) => r.displayStatus == HealthReminderDisplayStatus.completed)
        .length;

    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(26),
        onTap: onOpenGuide,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 14,
                runSpacing: 6,
                children: [
                  Text('Due: ${due.length}'),
                  Text('Upcoming: $upcoming'),
                  Text('Completed: $completed'),
                ],
              ),
              if (due.isNotEmpty) ...[
                const SizedBox(height: 14),
                Text(
                  'Due today and overdue',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                for (final reminder in due) ...[
                  const Divider(height: 24),
                  Builder(
                    builder: (context) {
                      final pig = pigsById[reminder.pigRfid];
                      final cage = cagesById[reminder.cageId];
                      final target = reminder.pigRfid != null
                          ? (pig == null
                                ? 'Pig ${reminder.pigRfid}'
                                : '${pig.name} (${pig.rfid})')
                          : (cage?.name ?? reminder.cageId ?? 'Group');
                      final guide = guidesById[reminder.guideId];
                      final today = DateUtils.isSameDay(
                        reminder.reminderDate,
                        DateTime.now(),
                      );
                      final date = DateFormat(
                        'MMM d, yyyy',
                      ).format(reminder.reminderDate);
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            target,
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(guide?.title ?? 'Guide item unavailable'),
                          if (guide != null)
                            Text(
                              guide.dosage.trim().isEmpty
                                  ? 'Guide dosage not provided'
                                  : 'Guide dosage: ${guide.dosage}',
                            ),
                          if (reminder.notes.trim().isNotEmpty)
                            Text('Notes: ${reminder.notes}'),
                          const SizedBox(height: 3),
                          Text(
                            today ? 'Due today • $date' : 'Overdue • $date',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colors.error,
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ],
                const SizedBox(height: 10),
                Text(
                  'Confirm medication and dosage with a veterinarian.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
