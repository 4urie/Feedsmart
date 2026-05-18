import 'package:flutter/material.dart';

import '../models/pig.dart';
import 'stage_chip.dart';

class PigCard extends StatelessWidget {
  final Pig pig;
  final VoidCallback? onTap;

  const PigCard({super.key, required this.pig, this.onTap});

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

  IconData _statusIcon() {
    switch (pig.status) {
      case FeedingStatus.canEatNow:
        return Icons.restaurant;
      case FeedingStatus.alreadyFed:
        return Icons.check_circle_outline;
      case FeedingStatus.nextFeeding:
        return Icons.schedule;
    }
  }

  String _lastFedLabel() {
    final dt = pig.lastFedAt;
    if (dt == null) return 'Never fed';
    final diff = DateTime.now().difference(dt);
    if (diff.inMinutes < 1) return 'Fed just now';
    if (diff.inMinutes < 60) return 'Fed ${diff.inMinutes}m ago';
    if (diff.inHours < 24) return 'Fed ${diff.inHours}h ago';
    return 'Fed ${diff.inDays}d ago';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final statusColor = _statusColor();

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    radius: 26,
                    backgroundColor: theme.colorScheme.primaryContainer,
                    child: Icon(
                      Icons.pets,
                      color: theme.colorScheme.onPrimaryContainer,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                pig.name,
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            StageChip(stage: pig.stage),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${pig.rfid}  •  ${pig.ageDays} days  •  ${_lastFedLabel()}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(
                    Icons.chevron_right,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: _ConsumptionStat(
                      icon: Icons.nfc,
                      color: Colors.purple.shade600,
                      label: 'RFID',
                      value: pig.rfid,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _ConsumptionStat(
                      icon: Icons.grid_view_rounded,
                      color: Colors.teal.shade600,
                      label: 'Cage',
                      value: pig.cageId ?? 'Unassigned',
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _ConsumptionStat(
                      icon: Icons.monitor_weight_outlined,
                      color: Colors.deepPurple.shade400,
                      label: 'Weight',
                      value: '${pig.weightKg.toStringAsFixed(1)} kg',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(_statusIcon(), size: 16, color: statusColor),
                    const SizedBox(width: 6),
                    Text(
                      pig.statusLabel,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: statusColor,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ConsumptionStat extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String label;
  final String value;

  const _ConsumptionStat({
    required this.icon,
    required this.color,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Icon(icon, color: color, size: 18),
          const SizedBox(width: 6),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    fontSize: 9,
                  ),
                ),
                Text(
                  value,
                  style: theme.textTheme.labelSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    fontSize: 11,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
