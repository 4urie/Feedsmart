import 'package:flutter/material.dart';

import '../models/pig.dart';

class StageChip extends StatelessWidget {
  final PigStage stage;
  const StageChip({super.key, required this.stage});

  Color _color() {
    switch (stage) {
      case PigStage.starter:
        return Colors.indigo.shade500;
      case PigStage.grower:
        return Colors.teal.shade600;
      case PigStage.finisher:
        return Colors.orange.shade700;
      case PigStage.lactating:
        return Colors.pink.shade500;
    }
  }

  IconData _icon() {
    switch (stage) {
      case PigStage.starter:
        return Icons.egg_outlined;
      case PigStage.grower:
        return Icons.trending_up;
      case PigStage.finisher:
        return Icons.check_circle_outline;
      case PigStage.lactating:
        return Icons.favorite_outline;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = _color();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(_icon(), size: 14, color: color),
          const SizedBox(width: 4),
          Text(
            stage.label,
            style: theme.textTheme.labelSmall?.copyWith(
              color: color,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}
