import 'package:flutter/material.dart';

import '../domain/health_guide_entry.dart';

/// Card for one panel guide entry, used by the Guide tab and (in dense
/// mode) by the pig detail health section.
class HealthGuideEntryCard extends StatelessWidget {
  final HealthGuideEntry entry;
  final VoidCallback? onAddReminder;

  /// Compact layout for embedded use (smaller padding, no source line).
  final bool dense;

  const HealthGuideEntryCard({
    super.key,
    required this.entry,
    this.onAddReminder,
    this.dense = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final conditional = entry.isConditional;
    final accent = conditional ? Colors.orange.shade700 : Colors.teal.shade600;

    return Card(
      elevation: 0,
      margin: EdgeInsets.zero,
      color: cs.surfaceContainerHighest,
      child: Padding(
        padding: EdgeInsets.all(dense ? 12 : 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    conditional ? Icons.flag_outlined : Icons.cake_outlined,
                    size: 13,
                    color: accent,
                  ),
                  const SizedBox(width: 5),
                  Text(
                    conditional
                        ? 'Conditional — verify with veterinarian'
                        : entry.ageLabel,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: accent,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Text(
              entry.title,
              style: theme.textTheme.titleSmall
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
            if (entry.dosage.isNotEmpty) ...[
              const SizedBox(height: 6),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.medication_outlined,
                      size: 16, color: cs.onSurfaceVariant),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Dosage: ${entry.dosage}',
                      style: theme.textTheme.bodySmall
                          ?.copyWith(fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
            ],
            if (entry.instructions.isNotEmpty) ...[
              const SizedBox(height: 6),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.format_list_bulleted,
                      size: 16, color: cs.onSurfaceVariant),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      entry.instructions,
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                ],
              ),
            ],
            if (entry.notes.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                entry.notes,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: Colors.orange.shade800,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            if (!dense) ...[
              const SizedBox(height: 4),
              Text(
                entry.source,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: cs.onSurfaceVariant,
                  fontStyle: FontStyle.italic,
                ),
              ),
            ],
            if (onAddReminder != null) ...[
              const SizedBox(height: 4),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: onAddReminder,
                  icon: const Icon(Icons.add_alarm_outlined, size: 16),
                  label: const Text('Add Reminder'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
