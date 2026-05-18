import 'package:flutter/material.dart';

enum StatusLevel { safe, warning, danger, info, ok }

extension StatusLevelStyle on StatusLevel {
  Color color(BuildContext context) {
    switch (this) {
      case StatusLevel.safe:
      case StatusLevel.ok:
        return Colors.green.shade600;
      case StatusLevel.warning:
        return Colors.orange.shade700;
      case StatusLevel.danger:
        return Colors.red.shade600;
      case StatusLevel.info:
        return Colors.blue.shade600;
    }
  }

  IconData get icon {
    switch (this) {
      case StatusLevel.safe:
      case StatusLevel.ok:
        return Icons.check_circle_outline;
      case StatusLevel.warning:
        return Icons.warning_amber_rounded;
      case StatusLevel.danger:
        return Icons.error_outline;
      case StatusLevel.info:
        return Icons.info_outline;
    }
  }
}

class StatusBadge extends StatelessWidget {
  final String label;
  final StatusLevel level;

  const StatusBadge({super.key, required this.label, required this.level});

  @override
  Widget build(BuildContext context) {
    final color = level.color(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(level.icon, size: 14, color: color),
          const SizedBox(width: 5),
          Text(
            label,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: color,
                  fontWeight: FontWeight.w700,
                ),
          ),
        ],
      ),
    );
  }
}
