import 'dart:async';
import 'package:feedsmart/features/auth/domain/app_user.dart';
import 'package:feedsmart/features/auth/domain/user_role.dart';
import 'package:feedsmart/features/auth/domain/user_permission.dart';
import 'package:feedsmart/features/auth/presentation/auth_providers.dart';
import 'package:feedsmart/features/iot/iot_providers.dart';
import 'package:feedsmart/features/notifications/data/alerts_repository.dart';
import 'package:feedsmart/features/notifications/presentation/notifications_screen.dart';
import 'package:feedsmart/features/reminders/data/farm_reminder_providers.dart';
import 'package:feedsmart/models/alert_item.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'live_alert_notifications_test.dart' show AlertNotificationsFake;

class _UnusedClient implements SupabaseClient {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _Repository extends AlertsRepository {
  _Repository() : super(_UnusedClient());
  bool acknowledged = false, fail = false;
  Completer<void>? held;
  int requests = 0;
  @override
  Stream<List<AlertItem>> watch() => Stream.value([
    AlertItem(
      id: 'real-row',
      type: AlertType.waterLow,
      severity: AlertSeverity.critical,
      message: 'Shared tank is at 8%.',
      timestamp: DateTime(2026, 11, 11),
      acknowledged: acknowledged,
    ),
  ]);
  @override
  Future<void> acknowledge(String id, {required AlertSeverity severity}) async {
    expect(id, 'real-row');
    expect(severity, AlertSeverity.critical);
    requests++;
    if (held != null) await held!.future;
    if (fail) throw StateError('offline');
    acknowledged = true;
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  Future<void> show(
    WidgetTester tester,
    _Repository repository, {
    bool allowed = true,
    bool error = false,
    AlertNotificationsFake? notifications,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserProvider.overrideWithValue(
            AppUser(
              id: 'operator',
              username: 'Operator',
              role: UserRole.caretaker,
              permissions: allowed ? {UserPermission.acknowledgeAlerts} : {},
            ),
          ),
          alertsDemoModeProvider.overrideWithValue(false),
          alertsRepositoryProvider.overrideWithValue(repository),
          reminderNotificationsProvider.overrideWithValue(
            notifications ?? AlertNotificationsFake(),
          ),
          if (error)
            alertsProvider.overrideWith(
              (ref) => Stream.error(StateError('offline')),
            ),
        ],
        child: const MaterialApp(home: NotificationsScreen()),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'real alerts exclude samples and Ack waits for server confirmation',
    (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repository = _Repository()..held = Completer<void>();
      await show(tester, repository);
      expect(find.textContaining('Feed level is below'), findsNothing);
      await tester.scrollUntilVisible(find.text('Ack'), 200);
      await tester.tap(find.text('Ack'));
      await tester.pumpAndSettle();
      expect(find.text('Saving…'), findsOneWidget);
      expect(repository.acknowledged, false);
      repository.held!.complete();
      await tester.pumpAndSettle();
      expect(find.text('Active (0)'), findsOneWidget);
      await tester.ensureVisible(find.text('Recent history'));
      await tester.tap(find.text('Recent history'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.textContaining('Acknowledged'), 200);
      expect(find.textContaining('Acknowledged'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await show(
        tester,
        repository,
      ); // A new screen reads the durable acknowledgement.
      expect(find.text('Active (0)'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'failed acknowledgement stays actionable and unsigned permission is gated',
    (tester) async {
      final repository = _Repository()..fail = true;
      await show(tester, repository);
      await tester.ensureVisible(find.text('Ack'));
      await tester.tap(find.text('Ack'));
      await tester.pumpAndSettle();
      expect(find.text('Active (1)'), findsOneWidget);
      expect(find.textContaining('was not confirmed'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await show(tester, repository, allowed: false);
      expect(
        tester
            .widget<TextButton>(find.widgetWithText(TextButton, 'Ack'))
            .onPressed,
        isNull,
      );
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'fetch errors do not claim healthy and denied phone permission stays off',
    (tester) async {
      final notifications = AlertNotificationsFake()..permission = false;
      await show(
        tester,
        _Repository(),
        error: true,
        notifications: notifications,
      );
      expect(find.textContaining('health cannot be confirmed'), findsOneWidget);
      expect(find.text('All systems are running normally.'), findsNothing);
      await tester.tap(find.byType(SwitchListTile));
      await tester.pumpAndSettle();
      expect(
        tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
        false,
      );
      expect(find.textContaining('Allow notifications'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
