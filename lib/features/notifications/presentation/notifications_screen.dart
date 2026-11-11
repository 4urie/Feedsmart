import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../models/alert_item.dart';
import '../../auth/domain/user_permission.dart';
import '../../auth/presentation/auth_providers.dart';
import '../../iot/iot_providers.dart';
import '../../reminders/data/farm_reminder_providers.dart';
import '../data/alerts_repository.dart';
import '../data/live_alert_notifications.dart';
import 'temperature_notifications_card.dart';

class NotificationsScreen extends ConsumerStatefulWidget {
  const NotificationsScreen({super.key});
  @override
  ConsumerState<NotificationsScreen> createState() =>
      _NotificationsScreenState();
}

class _NotificationsScreenState extends ConsumerState<NotificationsScreen> {
  AlertSeverity? _filter;
  bool _history = false, _permissionBusy = false;
  final Set<String> _saving = {};
  Future<void> _acknowledge(AlertItem alert) async {
    final id = alert.id;
    final repository = ref.read(alertsRepositoryProvider);
    if (id == null ||
        repository == null ||
        _saving.contains(id) ||
        ref.read(currentUserProvider)?.can(UserPermission.acknowledgeAlerts) !=
            true) {
      return;
    }
    setState(() => _saving.add(id));
    try {
      await repository.acknowledge(id, severity: alert.severity);
      if (!mounted) return;
      ref.invalidate(alertsProvider);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Acknowledgement saved. Check the condition before taking further action.',
          ),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ref.invalidate(alertsProvider);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Acknowledgement was not confirmed. Check the connection and retry.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving.remove(id));
    }
  }

  Future<void> _phoneAlerts(bool enabled) async {
    final account = ref.read(currentUserProvider)?.id;
    final settings = ref.read(liveAlertNotificationsProvider.notifier);
    setState(() => _permissionBusy = true);
    try {
      final notifications = ref.read(reminderNotificationsProvider);
      if (enabled &&
          (!notifications.supported ||
              !await notifications.requestPermission())) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Allow notifications in your phone settings. Phone alerts require Android or iOS.',
              ),
            ),
          );
        }
        return;
      }
      if (!mounted || ref.read(currentUserProvider)?.id != account) return;
      await settings.setEnabled(enabled);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Could not save phone notification settings. Try again.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _permissionBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final demo = ref.watch(alertsDemoModeProvider);
    final data = ref.watch(alertsProvider);
    final preference = ref.watch(liveAlertNotificationsProvider);
    final user = ref.watch(currentUserProvider);
    ref.listen(currentUserProvider, (previous, next) {
      if (previous?.id != next?.id) {
        _saving.clear();
      }
    });
    final all = demo
        ? ref.watch(mockIotServiceProvider).alerts
        : data.valueOrNull ?? <AlertItem>[];
    bool acked(AlertItem a) => a.acknowledged;
    final active = all.where((a) => a.resolvedAt == null && !acked(a)).toList();
    final filtered = (_history ? all : active)
        .where((a) => _filter == null || a.severity == _filter)
        .toList();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Notifications & Alerts'),
        actions: [
          IconButton(
            tooltip: 'Refresh alerts',
            onPressed: () => ref.invalidate(alertsProvider),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(alertsProvider);
          try {
            await ref.read(alertsProvider.future);
          } catch (_) {}
        },
        child: ListView(
          padding: const EdgeInsets.all(16),
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            if (demo)
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(12),
                  child: Text(
                    'Demo mode: these are sample alerts. Connect Supabase and a feeder for live monitoring.',
                  ),
                ),
              )
            else ...[
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Phone alerts while app is open'),
                subtitle: const Text(
                  'Notify once for new live warnings and critical alerts. Background temperature push is configured below.',
                ),
                value: preference.valueOrNull ?? false,
                onChanged:
                    user != null && !_permissionBusy && !preference.isLoading
                    ? _phoneAlerts
                    : null,
              ),
              if (preference.hasError)
                const Text(
                  'Phone notification settings or delivery failed. Enable again to retry.',
                ),
              const TemperatureNotificationsCard(),
            ],
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              children: [
                ChoiceChip(
                  label: Text('Active (${active.length})'),
                  selected: !_history,
                  onSelected: (_) => setState(() => _history = false),
                ),
                ChoiceChip(
                  label: const Text('Recent history'),
                  selected: _history,
                  onSelected: (_) => setState(() => _history = true),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                ChoiceChip(
                  label: const Text('All severities'),
                  selected: _filter == null,
                  onSelected: (_) => setState(() => _filter = null),
                ),
                for (final severity in AlertSeverity.values)
                  ChoiceChip(
                    label: Text(severity.badgeLabel),
                    selected: _filter == severity,
                    onSelected: (_) => setState(() => _filter = severity),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            if (!demo && data.hasError) ...[
              const Text(
                'Live alerts could not be refreshed. Check your connection or ask an administrator to check alert setup. Current system health cannot be confirmed.',
              ),
              TextButton(
                onPressed: () => ref.invalidate(alertsProvider),
                child: const Text('Retry alerts'),
              ),
            ],
            if (!demo && data.isLoading && data.valueOrNull == null)
              const Center(child: CircularProgressIndicator())
            else if (filtered.isEmpty)
              Text(
                data.hasError
                    ? 'No verified alert list is available.'
                    : _history
                    ? 'No recent alert records.'
                    : 'No unacknowledged alerts match this view. Missing readings are not proof that every system is healthy.',
              ),
            for (final alert in filtered)
              Card(
                child: ListTile(
                  isThreeLine: true,
                  leading: Icon(
                    alert.severity == AlertSeverity.critical
                        ? Icons.error_outline
                        : Icons.notifications_outlined,
                    color: alert.severity == AlertSeverity.critical
                        ? Theme.of(context).colorScheme.error
                        : Theme.of(context).colorScheme.primary,
                  ),
                  title: Text(alert.message),
                  subtitle: Text(
                    '${alert.severity.badgeLabel} · ${alert.timestamp.toLocal()}\n${alert.resolvedAt != null ? 'Recovered' : 'Condition not recorded as recovered'}${acked(alert) ? ' · Acknowledged' : ''}',
                  ),
                  trailing: acked(alert)
                      ? const Icon(
                          Icons.check_circle_outline,
                          semanticLabel: 'Acknowledged',
                        )
                      : TextButton(
                          onPressed:
                              !demo &&
                                  alert.id != null &&
                                  !_saving.contains(alert.id) &&
                                  user?.can(UserPermission.acknowledgeAlerts) ==
                                      true
                              ? () => _acknowledge(alert)
                              : null,
                          child: Text(
                            _saving.contains(alert.id) ? 'Saving…' : 'Ack',
                          ),
                        ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
