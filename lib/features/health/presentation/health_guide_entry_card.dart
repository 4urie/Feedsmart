import 'package:flutter/material.dart';

import '../domain/health_guide_entry.dart';

/// Expandable reference card, also used in the pig detail health section.
class HealthGuideEntryCard extends StatelessWidget {
  final HealthGuideEntry entry;
  final VoidCallback? onAddReminder;

  /// Smaller padding for embedded use.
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
    final padding = dense ? 12.0 : 14.0;
    // Shorten only the preview; the full panel text stays in the details.
    final summary = entry.title.split(' upang ').first;
    final timing = entry.notes.startsWith('Timing: ')
        ? entry.notes.substring('Timing: '.length)
        : null;

    return Card(
      elevation: 0,
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      color: cs.surfaceContainerHighest,
      child: ExpansionTile(
        key: PageStorageKey('health-guide-${entry.id}'),
        tilePadding: EdgeInsets.symmetric(horizontal: padding, vertical: 4),
        childrenPadding: EdgeInsets.fromLTRB(padding, 0, padding, padding),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        shape: const Border(),
        collapsedShape: const Border(),
        title: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  _GuideBadge(
                    icon: conditional
                        ? Icons.flag_outlined
                        : Icons.cake_outlined,
                    label: conditional ? 'Conditional' : entry.ageLabel,
                    color: accent,
                  ),
                  if (timing != null)
                    _GuideBadge(
                      icon: Icons.schedule,
                      label: timing,
                      color: cs.primary,
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                summary,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
        children: [
          const Divider(height: 16),
          Text(entry.title, style: theme.textTheme.bodyMedium),
          const SizedBox(height: 8),
          Text(
            'Confirm with a veterinarian.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: accent,
              fontWeight: FontWeight.w600,
            ),
          ),
          if (entry.dosage.isNotEmpty)
            _GuideDetail(
              icon: Icons.medication_outlined,
              label: 'Guide dosage (reference only)',
              text: entry.dosage,
            ),
          if (entry.instructions.isNotEmpty)
            _GuideDetail(
              icon: Icons.format_list_bulleted,
              label: 'Instructions',
              text: entry.instructions,
            ),
          if (entry.notes.isNotEmpty)
            _GuideDetail(
              icon: Icons.info_outline,
              label: 'Notes',
              text: entry.notes,
            ),
          _GuideDetail(
            icon: Icons.source_outlined,
            label: 'Source',
            text: entry.source,
          ),
          if (onAddReminder != null) ...[
            const SizedBox(height: 8),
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
    );
  }
}

class _GuideBadge extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;

  const _GuideBadge({
    required this.icon,
    required this.label,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: color),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              label,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: color,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _GuideDetail extends StatelessWidget {
  final IconData icon;
  final String label;
  final String text;

  const _GuideDetail({
    required this.icon,
    required this.label,
    required this.text,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: theme.colorScheme.onSurfaceVariant),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(text, style: theme.textTheme.bodySmall),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
