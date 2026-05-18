import 'package:flutter/material.dart';

import '../models/power_status.dart';
import '../services/mock_iot_service.dart';

class SystemStatusBanner extends StatelessWidget {
  const SystemStatusBanner({super.key});

  IconData _sourceIcon(PowerSource s) {
    switch (s) {
      case PowerSource.solar:
        return Icons.wb_sunny_outlined;
      case PowerSource.battery:
        return Icons.battery_charging_full;
      case PowerSource.grid:
        return Icons.power_outlined;
    }
  }

  Color _sourceColor(PowerSource s) {
    switch (s) {
      case PowerSource.solar:
        return Colors.amber.shade700;
      case PowerSource.battery:
        return Colors.green.shade600;
      case PowerSource.grid:
        return Colors.deepOrange.shade600;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return StreamBuilder<PowerStatus>(
      stream: MockIotService.instance.power,
      initialData: MockIotService.instance.lastPower,
      builder: (context, snap) {
        final p = snap.data;
        if (p == null) return const SizedBox.shrink();
        final color = _sourceColor(p.source);
        return Card(
          elevation: 0,
          color: theme.colorScheme.surfaceContainerHighest,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(_sourceIcon(p.source), color: color),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Power: ${p.source.label}  •  Battery ${p.batteryPercent}%',
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Solar ${p.solarWatts.toStringAsFixed(0)} W',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                _OnlineIndicator(online: p.online),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _OnlineIndicator extends StatelessWidget {
  final bool online;
  const _OnlineIndicator({required this.online});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = online ? Colors.green.shade600 : Colors.grey.shade600;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            online ? Icons.cloud_done_outlined : Icons.cloud_off_outlined,
            size: 16,
            color: color,
          ),
          const SizedBox(width: 6),
          Text(
            online ? 'Online' : 'Autonomous',
            style: theme.textTheme.labelMedium?.copyWith(
              color: color,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}
