import 'dart:convert';

import 'package:feedsmart/features/health/data/health_repository.dart';
import 'package:feedsmart/features/health/data/health_notification_preferences.dart';
import 'package:feedsmart/features/health/domain/health_guide_entry.dart';
import 'package:feedsmart/features/health/domain/health_reminder.dart';
import 'package:feedsmart/features/health/presentation/health_guide_entry_card.dart';
import 'package:feedsmart/features/health/presentation/health_guide_screen.dart';
import 'package:feedsmart/features/health/presentation/pig_health_timeline.dart';
import 'package:feedsmart/features/auth/domain/app_user.dart';
import 'package:feedsmart/features/auth/domain/user_permission.dart';
import 'package:feedsmart/features/auth/domain/user_role.dart';
import 'package:feedsmart/features/auth/presentation/auth_providers.dart';
import 'package:feedsmart/features/reminders/data/farm_reminder_providers.dart';
import 'package:feedsmart/features/reminders/data/farm_reminder_repository.dart';
import 'package:feedsmart/features/reminders/data/reminder_notifications.dart';
import 'package:feedsmart/features/reminders/domain/farm_reminder.dart';
import 'package:feedsmart/features/reminders/presentation/reminder_runtime.dart';
import 'package:feedsmart/models/pig.dart';
import 'package:feedsmart/models/vaccination_record.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeNotifications extends ReminderNotifications {
  final updates = <List<HealthReminder>>[];
  int cancellations = 0;
  @override
  Future<void> scheduleHealth(List<HealthReminder> reminders) async {
    updates.add(List.of(reminders));
  }

  @override
  Future<void> schedule(List<FarmReminder> tasks) async {}
  @override
  Future<void> cancel() async {
    cancellations++;
  }

  @override
  Future<bool> requestPermission() async => true;
}

final _testUser = StateProvider<AppUser?>(
  (ref) => const AppUser(
    id: 'operator',
    username: 'Operator',
    role: UserRole.caretaker,
    permissions: {UserPermission.viewHealthGuide},
  ),
);

void main() {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  HealthReminder reminder(
    String id,
    int days,
    HealthReminderStatus status, {
    String? pig = 'p1',
    String? cage,
  }) => HealthReminder(
    id: id,
    pigRfid: pig,
    cageId: cage,
    guideId: 'guide',
    reminderDate: today.add(Duration(days: days)),
    status: status,
    createdAt: today,
    completedAt: status == HealthReminderStatus.completed ? today : null,
    notes: id == 'done' ? 'Recorded by caretaker' : '',
  );

  test(
    'daily health digest counts due and overdue, excluding finished and future',
    () {
      final reminders = [
        reminder('overdue', -2, HealthReminderStatus.upcoming),
        reminder('due', 0, HealthReminderStatus.upcoming),
        reminder('future', 1, HealthReminderStatus.upcoming),
        reminder('done', -1, HealthReminderStatus.completed),
        reminder('skipped', -1, HealthReminderStatus.skipped),
      ];
      expect(healthRemindersDueOn(reminders, today), 2);
      expect(
        healthRemindersDueOn(reminders, today.add(const Duration(days: 1))),
        3,
      );
      expect(healthRemindersDueOn([], today), 0);
    },
  );

  testWidgets(
    'pig timeline shows direct reminders and vaccinations without claiming group history',
    (tester) async {
      tester.view.physicalSize = const Size(320, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final reminders = [
        reminder('due', 1, HealthReminderStatus.upcoming),
        reminder('done', -1, HealthReminderStatus.completed),
        reminder('other', 0, HealthReminderStatus.upcoming, pig: 'p2'),
        reminder(
          'group',
          0,
          HealthReminderStatus.upcoming,
          pig: null,
          cage: 'c1',
        ),
      ];
      SharedPreferences.setMockInitialValues({
        'feedsmart_health_reminders': jsonEncode(
          reminders.map((r) => r.toJson()).toList(),
        ),
      });
      final pig = Pig(
        rfid: 'p1',
        name: 'Pig 1',
        ageDays: 42,
        status: FeedingStatus.canEatNow,
        stage: PigStage.grower,
        weightKg: 20,
        vaccinations: [
          VaccinationRecord(
            vaccine: 'Existing vaccination',
            dateGiven: today.subtract(const Duration(days: 5)),
            nextDueDate: today.add(const Duration(days: 3)),
          ),
        ],
      );
      final container = ProviderContainer(
        overrides: [
          healthGuideCatalogProvider.overrideWith(
            (ref) async => const [
              HealthGuideEntry(
                id: 'guide',
                title: 'Guide vaccination',
                dosage: 'Guide dose',
                source: 'Reference source',
              ),
            ],
          ),
        ],
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(child: PigHealthTimeline(pig: pig)),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Health timeline'), findsOneWidget);
      expect(find.text('Guide vaccination'), findsNWidgets(2));
      expect(find.text('Existing vaccination'), findsNWidgets(2));
      expect(find.textContaining('Booster scheduled'), findsOneWidget);
      expect(find.textContaining('Vaccination record • Given'), findsOneWidget);
      expect(find.textContaining('Completed'), findsOneWidget);
      expect(find.textContaining('Recorded by caretaker'), findsOneWidget);
      expect(find.textContaining('Guide dosage: Guide dose'), findsNWidgets(2));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
      await tester.pump();
    },
  );

  testWidgets('guide labels preserve source and dose as reference', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: HealthGuideEntryCard(
              entry: HealthGuideEntry(
                id: 'guide',
                title: 'Care item',
                ageMin: 1,
                dosage: 'Original dose',
                source: 'Original source',
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Care item'));
    await tester.pumpAndSettle();
    expect(find.text('Guide dosage (reference only)'), findsOneWidget);
    expect(find.text('Original dose'), findsOneWidget);
    expect(find.text('Source'), findsOneWidget);
    expect(find.text('Original source'), findsOneWidget);
    expect(find.text('Confirm with a veterinarian.'), findsOneWidget);
  });

  testWidgets('runtime schedules health changes and cancels on sign out', (
    tester,
  ) async {
    final due = reminder('due', 0, HealthReminderStatus.upcoming);
    SharedPreferences.setMockInitialValues({
      'feedsmart_health_reminders': jsonEncode([due.toJson()]),
      'health_reminder_notifications_enabled': true,
    });
    final notifications = _FakeNotifications();
    final container = ProviderContainer(
      overrides: [
        currentUserProvider.overrideWith((ref) => ref.watch(_testUser)),
        reminderNotificationsProvider.overrideWithValue(notifications),
        farmReminderControllerProvider.overrideWith(
          (ref) => FarmReminderController(
            FarmReminderRepository('test', null),
            notifications,
            () => [],
            () => false,
          ),
        ),
      ],
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: ReminderRuntime(child: SizedBox())),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      notifications.updates.last.single.status,
      HealthReminderStatus.upcoming,
    );
    container
        .read(healthRemindersNotifierProvider.notifier)
        .completeReminder('due');
    await tester.pumpAndSettle();
    expect(
      notifications.updates.last.single.status,
      HealthReminderStatus.completed,
    );
    await container
        .read(healthNotificationPreferencesProvider.notifier)
        .setEnabled(false);
    await tester.pumpAndSettle();
    expect(notifications.updates.last, isEmpty);
    final updatesAfterDisable = notifications.updates.length;
    container
        .read(healthRemindersNotifierProvider.notifier)
        .addReminder(reminder('new', 0, HealthReminderStatus.upcoming));
    await tester.pumpAndSettle();
    expect(notifications.updates.length, updatesAfterDisable);
    container.read(_testUser.notifier).state = null;
    await tester.pumpAndSettle();
    expect(notifications.cancellations, greaterThan(0));
    await tester.pumpWidget(const SizedBox.shrink());
    container.dispose();
    await tester.pump();
  });

  testWidgets(
    'notification opens reminders tab and enable action schedules it',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final notifications = _FakeNotifications();
      final container = ProviderContainer(
        overrides: [
          reminderNotificationsProvider.overrideWithValue(notifications),
          healthGuideCatalogProvider.overrideWith((ref) async => const []),
        ],
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: HealthGuideScreen(initialReminders: true),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Enable daily notifications'), findsOneWidget);
      await tester.tap(find.text('Enable daily notifications'));
      await tester.pumpAndSettle();
      expect(notifications.updates, hasLength(1));
      expect(
        find.textContaining('Daily reminders enabled around 8:00 AM'),
        findsOneWidget,
      );
      expect(find.text('Disable health notifications'), findsOneWidget);
      await tester.tap(find.text('Disable health notifications'));
      await tester.pumpAndSettle();
      expect(notifications.updates.last, isEmpty);
      expect(
        (await SharedPreferences.getInstance()).getBool(
          'health_reminder_notifications_enabled',
        ),
        isFalse,
      );
      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
      await tester.pump();
    },
  );
}
