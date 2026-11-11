import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../features/auth/presentation/auth_providers.dart';
import 'app_router.dart';
import 'app_theme.dart';
import '../features/reminders/presentation/reminder_runtime.dart';
import '../features/notifications/presentation/temperature_push_runtime.dart';
import '../features/notifications/presentation/live_alert_runtime.dart';
import '../features/app_update/presentation/app_update_runtime.dart';

/// Root application widget.
///
/// Uses [MaterialApp.router] with go_router for deep-link-aware navigation
/// and Riverpod for all state management.
class FeedSmartApp extends ConsumerWidget {
  const FeedSmartApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(appRouterProvider);
    final themeIdx = ref.watch(themeModeProvider);

    final themeMode = switch (themeIdx) {
      1 => ThemeMode.light,
      2 => ThemeMode.dark,
      _ => ThemeMode.system,
    };

    return MaterialApp.router(
      builder: (context, child) => ReminderRuntime(
        child: TemperaturePushRuntime(
          child: LiveAlertRuntime(
            child: AppUpdateRuntime(child: child ?? const SizedBox.shrink()),
          ),
        ),
      ),
      title: 'SwineSense',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode: themeMode,
      routerConfig: router,
    );
  }
}
