import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../app/app_router.dart';
import '../../auth/domain/user_permission.dart';
import '../../auth/presentation/auth_providers.dart';
import '../../reminders/data/farm_reminder_providers.dart';
import '../data/temperature_push_service.dart';

class TemperaturePushRuntime extends ConsumerStatefulWidget {
  const TemperaturePushRuntime({super.key, required this.child});
  final Widget child;
  @override
  ConsumerState<TemperaturePushRuntime> createState() =>
      _TemperaturePushRuntimeState();
}

class _TemperaturePushRuntimeState
    extends ConsumerState<TemperaturePushRuntime> {
  final service = TemperaturePushService.instance;
  bool _pending = false;
  void _open() {
    if (!(ref.read(currentUserProvider)?.can(UserPermission.manageCooling) ??
        false)) {
      _pending = true;
      return;
    }
    _pending = false;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(appRouterProvider).go('/app/sensors/temperature');
    });
  }

  @override
  void initState() {
    super.initState();
    service.onOpen = _open;
    service.onMessage = (message) {
      final notification = message.notification;
      if (notification != null) {
        unawaited(
          ref
              .read(reminderNotificationsProvider)
              .showTemperature(
                title: notification.title ?? 'Temperature alert',
                body: notification.body ?? '',
              )
              .catchError((Object _) {}),
        );
      }
    };
    ref.read(reminderNotificationsProvider).onTemperatureTap = _open;
    unawaited(
      service
          .initialize()
          .then((_) => service.deliverPendingOpen())
          .catchError((Object _) {}),
    );
  }

  @override
  void dispose() {
    service.onOpen = null;
    service.onMessage = null;
    ref.read(reminderNotificationsProvider).onTemperatureTap = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(currentUserProvider, (previous, next) {
      if (next?.can(UserPermission.manageCooling) ?? false) {
        unawaited(service.refreshIfEnabled().catchError((Object _) => false));
        if (_pending) _open();
      }
    });
    return widget.child;
  }
}
