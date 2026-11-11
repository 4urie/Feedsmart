import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:feedsmart/app/app_theme.dart';
import 'package:feedsmart/features/auth/domain/app_user.dart';
import 'package:feedsmart/features/auth/domain/user_permission.dart';
import 'package:feedsmart/features/auth/domain/user_role.dart';
import 'package:feedsmart/features/auth/presentation/auth_providers.dart';
import 'package:feedsmart/features/pigs/data/pigs_repository.dart';
import 'package:feedsmart/features/pigs/presentation/pig_detail_screen.dart';
import 'package:feedsmart/features/reminders/data/farm_reminder_providers.dart';
import 'package:feedsmart/features/reminders/data/farm_reminder_repository.dart';
import 'package:feedsmart/features/reminders/domain/farm_reminder.dart';
import 'package:feedsmart/features/reminders/presentation/pig_care_plan_section.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'farm_reminders_test.dart' show FakeNotifications, pig;

const caretaker = AppUser(
  id: 'test',
  username: 'caretaker',
  role: UserRole.caretaker,
  permissions: UserPermission.caretakerDefaults,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  testWidgets(
    'saved care plan remains visible when cloud sync stalls, times out and retries',
    (tester) async {
      final heldRequest = Completer<http.Response>();
      final animal = pig(plusDays(day(DateTime.now()), -21));
      final task = FarmReminder(
        id: 'saved-care',
        title: 'Saved water check',
        dueDate: day(DateTime.now()),
        category: FarmTaskCategory.health,
        pigId: animal.rfid,
      );
      var requests = 0;
      final client = SupabaseClient(
        'https://example.supabase.co',
        'test',
        httpClient: MockClient((request) async {
          if (++requests == 1) return heldRequest.future;
          return http.Response(
            request.method == 'POST'
                ? ''
                : jsonEncode([
                    {
                      'id': 'task:${task.id}',
                      'kind': 'task',
                      'payload': task.toJson(),
                    },
                  ]),
            request.method == 'POST' ? 201 : 200,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
      final repository = FarmReminderRepository('slow-care-plan', client);
      await repository.put('task', task.toJson());
      await repository.persist();
      final controller = FarmReminderController(
        repository,
        FakeNotifications(),
        () => [animal],
        () => false,
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserProvider.overrideWithValue(caretaker),
            farmReminderControllerProvider.overrideWith((ref) => controller),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: ListView(children: [PigCarePlanSection(pig: animal)]),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(controller.state.loading, false);
      expect(controller.state.syncing, true);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('Saved water check'), findsOneWidget);
      await tester.pump(const Duration(seconds: 11));
      await tester.pumpAndSettle();
      expect(controller.state.syncing, false);
      expect(controller.state.error, contains('Cloud sync pending'));
      expect(find.text('Retry sync'), findsOneWidget);
      expect(repository.pending, hasLength(1));
      // A late HTTP response must not clear the outbox after timeout.
      heldRequest.complete(http.Response('', 201));
      await tester.pumpAndSettle();
      expect(repository.pending, hasLength(1));
      await tester.ensureVisible(find.text('Retry sync'));
      await tester.tap(find.text('Retry sync'));
      await tester.pumpAndSettle();
      expect(requests, greaterThan(1));
      expect(controller.state.error, isNull);
      expect(controller.state.syncing, false);
      expect(repository.pending, isEmpty);
      expect(find.text('Saved water check'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await client.dispose();
    },
  );
  testWidgets(
    'pig care plan displays age, missed history and approval, then completes a task',
    (tester) async {
      tester.view.physicalSize = const Size(320, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final animal = pig(plusDays(day(DateTime.now()), -21));
      final repo = FarmReminderRepository('care-widget', null);
      final task = FarmReminder(
        id: 'unique-task',
        title: 'Check drinking water',
        dueDate: day(DateTime.now()),
        category: FarmTaskCategory.health,
        pigId: animal.rfid,
        notes: 'Confirm supply',
      );
      await repo.put('task', task.toJson());
      await repo.persist();
      final controller = FarmReminderController(
        repo,
        FakeNotifications(),
        () => [animal],
        () => true,
      );
      await controller.refresh();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserProvider.overrideWithValue(caretaker),
            farmReminderControllerProvider.overrideWith((ref) => controller),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
              body: ListView(children: [PigCarePlanSection(pig: animal)]),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Care plan'), findsOneWidget);
      expect(find.textContaining('21 days old'), findsOneWidget);
      expect(find.text('Pre-Starter feeding check'), findsWidgets);
      expect(find.textContaining('Past milestones to review'), findsOneWidget);
      expect(find.textContaining('Awaiting protocol approval'), findsOneWidget);
      expect(find.text('Hog Cholera vaccination'), findsOneWidget);
      expect(
        controller.state.allTasks.any(
          (t) => t.title == 'Hog Cholera vaccination',
        ),
        isFalse,
      );
      await tester.scrollUntilVisible(
        find.byTooltip('Complete Check drinking water'),
        200,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Complete Check drinking water'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save treatment'));
      await tester.pumpAndSettle();
      expect(
        controller.state.allTasks
            .firstWhere((r) => r.id == 'unique-task')
            .completedAt,
        isNotNull,
      );
      await Scrollable.ensureVisible(
        tester.element(find.textContaining('Completed care history')),
        alignment: 0.5,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Completed care history'));
      await tester.pumpAndSettle();
      expect(find.text('Check drinking water'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets('care plan is hidden without health permission', (tester) async {
    const restricted = AppUser(
      id: 'r',
      username: 'restricted',
      role: UserRole.caretaker,
      permissions: {},
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [currentUserProvider.overrideWithValue(restricted)],
        child: MaterialApp(
          home: Scaffold(body: PigCarePlanSection(pig: pig(null))),
        ),
      ),
    );
    expect(find.text('Care plan'), findsNothing);
  });
  testWidgets('care plan is reachable in the pig detail page', (tester) async {
    tester.view.physicalSize = const Size(320, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final animal = pig(plusDays(day(DateTime.now()), -21));
    final repo = FarmReminderRepository('detail-widget', null);
    final controller = FarmReminderController(
      repo,
      FakeNotifications(),
      () => [animal],
      () => true,
    );
    await controller.refresh();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserProvider.overrideWithValue(caretaker),
          pigsNotifierProvider.overrideWith(
            (ref) => PigsNotifier([animal], null),
          ),
          farmReminderControllerProvider.overrideWith((ref) => controller),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: PigDetailScreen(rfid: animal.rfid),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Care plan'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('21 days old'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
