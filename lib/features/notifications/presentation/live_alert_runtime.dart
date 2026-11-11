import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../app/app_router.dart';
import '../../auth/presentation/auth_providers.dart';
import '../../iot/iot_providers.dart';
import '../../reminders/data/farm_reminder_providers.dart';
import '../../reminders/data/reminder_notifications.dart';
import '../data/live_alert_notifications.dart';
import '../data/alerts_repository.dart';

class LiveAlertRuntime extends ConsumerStatefulWidget {
  const LiveAlertRuntime({super.key, required this.child});
  final Widget child;
  @override
  ConsumerState<LiveAlertRuntime> createState() => _LiveAlertRuntimeState();
}

class _LiveAlertRuntimeState extends ConsumerState<LiveAlertRuntime> {
  late final ReminderNotifications _notifications;
  bool _pendingOpen = false;
  void _open() {
    if (ref.read(currentUserProvider) == null) {
      _pendingOpen = true;
      return;
    }
    _pendingOpen = false;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(appRouterProvider).go('/app/more/notifications');
    });
  }

  void _deliver() {
    if (ref.read(currentUserProvider) == null ||
        ref.read(alertsDemoModeProvider)) {
      return;
    }
    final alerts = ref.read(alertsProvider);
    if (alerts.hasError || alerts.valueOrNull == null) return;
    unawaited(
      ref
          .read(liveAlertNotificationsProvider.notifier)
          .deliver(alerts.valueOrNull!)
          .catchError((Object _) {}),
    );
  }

  @override
  void initState() {
    super.initState();
    _notifications = ref.read(reminderNotificationsProvider);
    _notifications.onAlertTap = _open;
    unawaited(_notifications.initialize().catchError((Object _) {}));
  }

  @override
  void dispose() {
    _notifications.onAlertTap = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(currentUserProvider);
    ref.listen(currentUserProvider, (previous, next) {
      if (previous?.id != next?.id) {
        unawaited(_notifications.cancelLiveAlerts().catchError((Object _) {}));
        if (next != null && _pendingOpen) _open();
      }
    });
    if (user != null && !ref.watch(alertsDemoModeProvider)) {
      ref.watch(alertsProvider);
      ref.watch(liveAlertNotificationsProvider);
      ref.listen(alertsProvider, (_, _) => _deliver());
      ref.listen(liveAlertNotificationsProvider, (_, _) => _deliver());
    }
    return widget.child;
  }
}
