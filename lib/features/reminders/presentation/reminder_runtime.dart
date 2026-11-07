import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../app/app_router.dart';
import '../../auth/domain/user_permission.dart';
import '../../auth/presentation/auth_providers.dart';
import '../data/farm_reminder_providers.dart';
import '../data/reminder_notifications.dart';
import '../../health/data/health_repository.dart';
import '../../health/data/health_notification_preferences.dart';

/// Keeps schedules current regardless of which tab is visible.
class ReminderRuntime extends ConsumerStatefulWidget {
  const ReminderRuntime({super.key, required this.child});
  final Widget child;
  @override
  ConsumerState<ReminderRuntime> createState() => _ReminderRuntimeState();
}

class _ReminderRuntimeState extends ConsumerState<ReminderRuntime>
    with WidgetsBindingObserver {
  Timer? _timer;
  late final ReminderNotifications _notifications;
  bool get _allowed =>
      ref.read(currentUserProvider)?.can(UserPermission.viewHealthGuide) ??
      false;
  @override
  void initState() {
    super.initState();
    _notifications = ref.read(reminderNotificationsProvider);
    WidgetsBinding.instance.addObserver(this);
    _timer = Timer.periodic(const Duration(minutes: 15), (_) => _refresh());
    _notifications.onTap = () {
      if (_allowed) ref.read(appRouterProvider).go('/app/more/reminders');
    };
    _notifications.onHealthTap = () {
      if (_allowed) {
        ref.read(appRouterProvider).go('/app/more/health?tab=reminders');
      }
    };
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _allowed) _scheduleHealth();
    });
  }

  void _scheduleHealth() {
    final enabled = ref.read(healthNotificationPreferencesProvider);
    if (enabled == null) return;
    unawaited(
      ref
          .read(reminderNotificationsProvider)
          .scheduleHealth(
            enabled ? ref.read(healthRemindersNotifierProvider) : [],
          )
          .catchError((Object _) {}),
    );
  }

  void _refresh() {
    if (_allowed) {
      unawaited(ref.read(farmReminderControllerProvider.notifier).refresh());
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _notifications.onTap = null;
    _notifications.onHealthTap = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(currentUserProvider);
    ref.listen(currentUserProvider, (previous, next) {
      if (previous?.id != next?.id ||
          !(next?.can(UserPermission.viewHealthGuide) ?? false)) {
        unawaited(
          ref
              .read(reminderNotificationsProvider)
              .cancel()
              .catchError((Object _) {}),
        );
        ref.invalidate(farmReminderControllerProvider);
        if (next?.can(UserPermission.viewHealthGuide) ?? false) {
          _scheduleHealth();
        }
      }
    });
    if (user?.can(UserPermission.viewHealthGuide) ?? false) {
      ref.watch(farmReminderControllerProvider);
      ref.watch(healthRemindersNotifierProvider);
      ref.watch(healthNotificationPreferencesProvider);
      ref.listen(healthRemindersNotifierProvider, (_, next) {
        if (ref.read(healthNotificationPreferencesProvider) != true) return;
        unawaited(
          ref
              .read(reminderNotificationsProvider)
              .scheduleHealth(next)
              .catchError((Object _) {}),
        );
      });
      ref.listen(
        healthNotificationPreferencesProvider,
        (_, next) => _scheduleHealth(),
      );
    }
    return widget.child;
  }
}
