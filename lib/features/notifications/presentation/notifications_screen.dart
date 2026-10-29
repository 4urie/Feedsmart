import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../features/activity/data/activity_repository.dart';
import '../../../features/iot/iot_providers.dart';
import '../../../models/alert_item.dart';
import '../../../shared/widgets/empty_state.dart';

class NotificationsScreen extends ConsumerStatefulWidget {
  const NotificationsScreen({super.key});

  @override
  ConsumerState<NotificationsScreen> createState() =>
      _NotificationsScreenState();
}

class _NotificationsScreenState extends ConsumerState<NotificationsScreen> {
  AlertSeverity? _filter;
  final Set<String> _acknowledgedAlertIds = {};

  @override
  Widget build(BuildContext context) {
    final service = ref.watch(mockIotServiceProvider);
    final connection = ref.watch(deviceConnectionStatusProvider).value;
    final supabaseAlerts = ref.watch(alertsProvider).value ?? const [];
    final waterDemo = ref.watch(sharedWaterDemoModeProvider);
    final allAlerts = _activeAlerts(
      mockAlerts: waterDemo
          ? service.alerts
          : service.alerts.where((a) => a.type != AlertType.waterLow).toList(),
      supabaseAlerts: supabaseAlerts,
      connection: connection,
    );
    final filtered = _filter == null
        ? allAlerts
        : allAlerts.where((a) => a.severity == _filter).toList();

    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Notifications & Alerts'),
        actions: [
          if (_filter != null)
            TextButton(
              onPressed: () => setState(() => _filter = null),
              child: const Text('Clear Filter'),
            ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _SevChip(
                    label: 'All (${allAlerts.length})',
                    selected: _filter == null,
                    color: theme.colorScheme.primary,
                    onTap: () => setState(() => _filter = null),
                  ),
                  const SizedBox(width: 8),
                  _SevChip(
                    label: 'Critical',
                    selected: _filter == AlertSeverity.critical,
                    color: Colors.red.shade600,
                    onTap: () =>
                        setState(() => _filter = AlertSeverity.critical),
                  ),
                  const SizedBox(width: 8),
                  _SevChip(
                    label: 'Warning',
                    selected: _filter == AlertSeverity.warning,
                    color: Colors.orange.shade700,
                    onTap: () =>
                        setState(() => _filter = AlertSeverity.warning),
                  ),
                  const SizedBox(width: 8),
                  _SevChip(
                    label: 'Info',
                    selected: _filter == AlertSeverity.info,
                    color: Colors.blue.shade600,
                    onTap: () => setState(() => _filter = AlertSeverity.info),
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            child: filtered.isEmpty
                ? const EmptyState(
                    icon: Icons.notifications_none,
                    title: 'No alerts',
                    subtitle: 'All systems are running normally.',
                  )
                : ListView.builder(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 4,
                    ),
                    itemCount: filtered.length,
                    itemBuilder: (_, i) {
                      final alert = filtered[i];
                      final id = _alertId(alert);
                      return _NotificationCard(
                        alert: alert,
                        acknowledged: _acknowledgedAlertIds.contains(id),
                        onAcknowledge: () => _acknowledge(alert),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  void _acknowledge(AlertItem alert) {
    final id = _alertId(alert);
    setState(() => _acknowledgedAlertIds.add(id));
    unawaited(
      ref
          .read(activityRepositoryProvider)
          .recordAudit(
            action: 'acknowledge_alert',
            entityType: 'alert',
            entityId: id,
            entityName: alert.message,
            details: {'type': alert.type.key, 'severity': alert.severity.key},
          ),
    );
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Alert acknowledged.')));
  }

  String _alertId(AlertItem alert) =>
      '${alert.type.key}_${alert.timestamp.toIso8601String()}';
}

List<AlertItem> _activeAlerts({
  required List<AlertItem> mockAlerts,
  required List<AlertItem> supabaseAlerts,
  required DeviceConnectionStatus? connection,
}) {
  final alerts = <AlertItem>[...supabaseAlerts, ...mockAlerts];

  if (connection != null &&
      connection.hasLiveSource &&
      !connection.isOnline &&
      !alerts.any((alert) => alert.type == AlertType.offlineAutonomous)) {
    alerts.insert(
      0,
      AlertItem(
        type: AlertType.offlineAutonomous,
        message: connection.offlineMessage,
        severity: AlertSeverity.warning,
        timestamp: DateTime.now(),
      ),
    );
  }

  alerts.sort((a, b) => b.timestamp.compareTo(a.timestamp));
  return alerts;
}

class _SevChip extends StatelessWidget {
  final String label;
  final bool selected;
  final Color color;
  final VoidCallback onTap;

  const _SevChip({
    required this.label,
    required this.selected,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return FilterChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => onTap(),
      selectedColor: color.withValues(alpha: 0.15),
      checkmarkColor: color,
      labelStyle: TextStyle(
        color: selected
            ? color
            : Theme.of(context).colorScheme.onSurfaceVariant,
        fontWeight: selected ? FontWeight.w700 : FontWeight.w400,
      ),
    );
  }
}

class _NotificationCard extends StatelessWidget {
  final AlertItem alert;
  final bool acknowledged;
  final VoidCallback onAcknowledge;

  const _NotificationCard({
    required this.alert,
    required this.acknowledged,
    required this.onAcknowledge,
  });

  Color _color() {
    switch (alert.severity) {
      case AlertSeverity.critical:
        return Colors.red.shade600;
      case AlertSeverity.warning:
        return Colors.orange.shade700;
      case AlertSeverity.info:
        return Colors.blue.shade600;
    }
  }

  IconData _icon() {
    switch (alert.type) {
      case AlertType.feedLow:
        return Icons.grass;
      case AlertType.waterLow:
        return Icons.water_drop;
      case AlertType.highTemperature:
        return Icons.thermostat;
      case AlertType.feedingMissed:
        return Icons.alarm_off;
      case AlertType.airQualityBad:
        return Icons.air;
      case AlertType.powerFallback:
        return Icons.power_off;
      case AlertType.offlineAutonomous:
        return Icons.cloud_off_outlined;
    }
  }

  String _timeAgo() {
    final diff = DateTime.now().difference(alert.timestamp);
    if (diff.inMinutes < 1) return 'Just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    return '${diff.inDays}d ago';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = _color();

    return Card(
      elevation: 0,
      color: color.withValues(alpha: 0.07),
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        leading: Container(
          padding: const EdgeInsets.all(9),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.15),
            shape: BoxShape.circle,
          ),
          child: Icon(_icon(), color: color, size: 20),
        ),
        title: Text(
          alert.message,
          style: theme.textTheme.bodyMedium?.copyWith(
            fontWeight: FontWeight.w600,
          ),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Text(
          _timeAgo(),
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        trailing: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                alert.severity.badgeLabel,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: color,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            const SizedBox(height: 4),
            TextButton(
              onPressed: acknowledged ? null : onAcknowledge,
              style: TextButton.styleFrom(
                minimumSize: const Size(0, 28),
                padding: const EdgeInsets.symmetric(horizontal: 8),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Text(acknowledged ? 'Acked' : 'Ack'),
            ),
          ],
        ),
      ),
    );
  }
}
