import 'package:flutter/material.dart';

import '../models/dispense_event.dart';
import '../models/pig.dart';

class DispenseEventTile extends StatelessWidget {
  final DispenseEvent event;
  const DispenseEventTile({super.key, required this.event});

  String _formatTime(DateTime dt) {
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    final s = dt.second.toString().padLeft(2, '0');
    return '$h:$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ok = event.metSlaTime;
    final slaColor = ok ? Colors.green.shade600 : Colors.red.shade600;
    final triggerColor = event.autonomous
        ? Colors.orange.shade700
        : Colors.blue.shade700;
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            CircleAvatar(
              radius: 20,
              backgroundColor: theme.colorScheme.primaryContainer,
              child: Icon(
                Icons.restaurant_menu,
                color: theme.colorScheme.onPrimaryContainer,
                size: 20,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${event.cageName}  •  ${event.grams}g ${event.feedType.label}',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      Icon(Icons.schedule, size: 14, color: slaColor),
                      const SizedBox(width: 4),
                      Text(
                        '${event.durationSeconds.toStringAsFixed(1)}s '
                        '${ok ? "(within 15s SLA)" : "(OVER SLA)"}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: slaColor,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: triggerColor.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: triggerColor.withValues(alpha: 0.25)),
                        ),
                        child: Text(
                          event.autonomous ? 'AUTOMATIC' : 'MANUAL',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: triggerColor,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            Text(
              _formatTime(event.timestamp),
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
