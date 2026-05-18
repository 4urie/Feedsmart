import 'package:flutter/material.dart';

import '../models/analysis_result.dart';

class AnalysisBadge extends StatelessWidget {
  final AnalysisResult result;
  const AnalysisBadge({super.key, required this.result});

  Color _color() {
    switch (result.condition) {
      case PenCondition.normal:
        return Colors.green.shade600;
      case PenCondition.warning:
        return Colors.orange.shade700;
      case PenCondition.depleted:
        return Colors.red.shade700;
    }
  }

  IconData _icon() {
    switch (result.condition) {
      case PenCondition.normal:
        return Icons.verified_outlined;
      case PenCondition.warning:
        return Icons.warning_amber_rounded;
      case PenCondition.depleted:
        return Icons.error_outline;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = _color();
    return Card(
      margin: EdgeInsets.zero,
      color: color.withValues(alpha: 0.08),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: color.withValues(alpha: 0.4)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.2),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(_icon(), color: color),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        'Pen condition: ${result.condition.label}',
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: color,
                        ),
                      ),
                      const SizedBox(width: 8),
                      if (result.coolingNeeded)
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                            color: Colors.blue.shade50,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: Colors.blue.shade300),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.ac_unit,
                                  size: 12, color: Colors.blue.shade700),
                              const SizedBox(width: 4),
                              Text(
                                'Cooling',
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: Colors.blue.shade700,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  ...result.reasons.map(
                    (r) => Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        '• $r',
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
