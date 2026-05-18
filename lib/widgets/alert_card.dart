import 'package:flutter/material.dart';

import '../models/alert_item.dart';

class AlertCard extends StatelessWidget {
  final AlertItem alert;

  const AlertCard({super.key, required this.alert});

  Color _severityColor() {
    switch (alert.severity) {
      case AlertSeverity.info:
        return Colors.blue.shade600;
      case AlertSeverity.warning:
        return Colors.orange.shade700;
      case AlertSeverity.critical:
        return Colors.red.shade600;
    }
  }

  IconData _severityIcon() {
    switch (alert.severity) {
      case AlertSeverity.info:
        return Icons.info_outline;
      case AlertSeverity.warning:
        return Icons.warning_amber_rounded;
      case AlertSeverity.critical:
        return Icons.error_outline;
    }
  }

  String _typeTitle() {
    switch (alert.type) {
      case AlertType.feedLow:
        return 'Feed Level Low';
      case AlertType.waterLow:
        return 'Water Level Low';
      case AlertType.highTemperature:
        return 'High Temperature';
      case AlertType.feedingMissed:
        return 'Feeding Missed';
      case AlertType.airQualityBad:
        return 'Poor Air Quality';
      case AlertType.powerFallback:
        return 'Power Source Change';
      case AlertType.offlineAutonomous:
        return 'Autonomous Mode';
    }
  }

  String _formatTime(DateTime dt) {
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    return '$h:$m';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = _severityColor();

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: color.withValues(alpha: 0.35), width: 1),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(_severityIcon(), color: color),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          _typeTitle(),
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: color,
                          ),
                        ),
                      ),
                      Text(
                        _formatTime(alert.timestamp),
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    alert.message,
                    style: theme.textTheme.bodyMedium,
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
