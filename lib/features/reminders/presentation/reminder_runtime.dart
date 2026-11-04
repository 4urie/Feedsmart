import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../app/app_router.dart';
import '../../auth/domain/user_permission.dart';
import '../../auth/presentation/auth_providers.dart';
import '../data/farm_reminder_providers.dart';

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
  bool get _allowed =>
      ref.read(currentUserProvider)?.can(UserPermission.viewHealthGuide) ??
      false;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _timer = Timer.periodic(const Duration(minutes: 15), (_) => _refresh());
    ref.read(reminderNotificationsProvider).onTap = () {
      if (_allowed) ref.read(appRouterProvider).go('/app/more/reminders');
    };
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
      }
    });
    if (user?.can(UserPermission.viewHealthGuide) ?? false) {
      ref.watch(farmReminderControllerProvider);
    }
    return widget.child;
  }
}
