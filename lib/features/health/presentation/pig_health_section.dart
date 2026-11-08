import '../../auth/domain/user_role.dart';
import '../../auth/presentation/auth_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../models/pig.dart';
import '../data/health_guide_seed.dart';
import '../data/health_repository.dart';
import '../domain/health_guide_entry.dart';
import '../domain/health_reminder.dart';
import 'health_guide_entry_card.dart';
import 'health_reminder_editor_dialog.dart';

/// Embedded "Health Guide" section for the pig detail screen: guide items
/// matching the pig's current age, the next upcoming item, and the pig's
/// active reminders.
class PigHealthSection extends ConsumerWidget {
  final Pig pig;
  const PigHealthSection({super.key, required this.pig});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final catalogAsync = ref.watch(healthGuideCatalogProvider);
    final catalog = catalogAsync.value ?? seedHealthGuideCatalog;
    final reminders = ref.watch(healthRemindersNotifierProvider);

    final matching = catalog.where((e) => e.appliesToAge(pig.ageDays)).toList();

    HealthGuideEntry? nextEntry;
    for (final entry in catalog) {
      final entryAgeMin = entry.ageMin;
      if (entry.isConditional || entryAgeMin == null) continue;
      if (entryAgeMin <= pig.ageDays) continue;
      final nextAgeMin = nextEntry?.ageMin;
      if (nextEntry == null || nextAgeMin == null || entryAgeMin < nextAgeMin) {
        nextEntry = entry;
      }
    }

    final activeReminders = reminders
        .where(
          (r) =>
              r.pigRfid == pig.rfid &&
              r.status == HealthReminderStatus.upcoming,
        )
        .length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Health Guide',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            TextButton.icon(
              onPressed: () => context.go('/app/more/health'),
              icon: const Icon(Icons.open_in_new, size: 16),
              label: const Text('Open Guide'),
            ),
          ],
        ),
        const SizedBox(height: 4),
        if (matching.isNotEmpty)
          ...matching.map(
            (entry) => Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: HealthGuideEntryCard(
                entry: entry,
                dense: true,
                onAddReminder:
                    ref.watch(currentUserProvider)?.role != UserRole.admin
                    ? null
                    : () => showHealthReminderEditor(
                        context,
                        ref,
                        presetGuide: entry,
                        presetPig: pig,
                      ),
              ),
            ),
          )
        else
          Text(
            'No guide items match this pig\'s current age '
            '(${pig.ageDays} days).',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        if (nextEntry != null) ...[
          const SizedBox(height: 4),
          Text(
            'Next: Day ${nextEntry.ageMin} — ${nextEntry.title}',
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
        if (activeReminders > 0) ...[
          const SizedBox(height: 4),
          Text(
            '$activeReminders upcoming reminder(s) for this pig',
            style: theme.textTheme.labelSmall?.copyWith(
              color: Colors.orange.shade800,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ],
    );
  }
}
