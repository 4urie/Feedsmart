import 'dart:convert';

import 'package:feedsmart/app/app_theme.dart';
import 'package:feedsmart/features/auth/domain/app_user.dart';
import 'package:feedsmart/features/auth/domain/user_permission.dart';
import 'package:feedsmart/features/auth/domain/user_role.dart';
import 'package:feedsmart/features/auth/presentation/auth_providers.dart';
import 'package:feedsmart/features/cages/domain/cage.dart';
import 'package:feedsmart/features/dashboard/presentation/dashboard_health_reminders.dart';
import 'package:feedsmart/features/dashboard/presentation/dashboard_screen.dart';
import 'package:feedsmart/features/health/data/health_repository.dart';
import 'package:feedsmart/features/health/domain/health_guide_entry.dart';
import 'package:feedsmart/features/health/domain/health_reminder.dart';
import 'package:feedsmart/features/iot/iot_providers.dart';
import 'package:feedsmart/models/pig.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final now = DateTime.now();
  HealthReminder reminder(
    String id,
    int days, {
    String? pig = 'p1',
    String? cage,
    String guide = 'vaccine',
    HealthReminderStatus status = HealthReminderStatus.upcoming,
  }) => HealthReminder(
    id: id,
    pigRfid: pig,
    cageId: cage,
    guideId: guide,
    reminderDate: DateTime(now.year, now.month, now.day + days),
    createdAt: now,
    status: status,
  );

  testWidgets('shows due pig and group details, including guide dosage', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var opened = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: SingleChildScrollView(
            child: DashboardHealthReminders(
              reminders: [
                reminder('today', 0),
                reminder('late', -1, pig: null, cage: 'c1', guide: 'missing'),
                reminder('future', 1),
                reminder(
                  'completed',
                  0,
                  status: HealthReminderStatus.completed,
                ),
                reminder('skipped', 0, status: HealthReminderStatus.skipped),
              ],
              pigs: const [
                Pig(
                  rfid: 'p1',
                  name: 'Pig 1',
                  ageDays: 42,
                  status: FeedingStatus.canEatNow,
                  stage: PigStage.grower,
                  weightKg: 20,
                ),
              ],
              cages: const [Cage(id: 'c1', name: 'Cage 1', capacity: 5)],
              catalog: const [
                HealthGuideEntry(
                  id: 'vaccine',
                  title: 'Bakuna',
                  dosage: '2 mL kada ulo',
                ),
              ],
              onOpenGuide: () => opened = true,
            ),
          ),
        ),
      ),
    );
    expect(find.text('Due: 2'), findsOneWidget);
    expect(find.text('Upcoming: 1'), findsOneWidget);
    expect(find.text('Completed: 1'), findsOneWidget);
    expect(find.text('Pig 1 (p1)'), findsOneWidget);
    expect(find.text('Bakuna'), findsOneWidget);
    expect(find.text('Guide dosage: 2 mL kada ulo'), findsOneWidget);
    expect(find.text('Cage 1'), findsOneWidget);
    expect(find.text('Guide item unavailable'), findsOneWidget);
    expect(find.textContaining('Overdue •'), findsOneWidget);
    expect(find.textContaining('Due today •'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Cage 1')).dy,
      lessThan(tester.getTopLeft(find.text('Pig 1 (p1)')).dy),
    );
    await tester.tap(find.text('Pig 1 (p1)'));
    expect(opened, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('dashboard loads local reminders and updates after completion', (
    tester,
  ) async {
    final due = reminder('local', 0, pig: 'RFID001', guide: 'hg_03');
    SharedPreferences.setMockInitialValues({
      'feedsmart_health_reminders': jsonEncode([due.toJson()]),
    });
    final container = ProviderContainer(
      overrides: [
        currentUserProvider.overrideWithValue(
          const AppUser(
            id: 'operator',
            username: 'Operator',
            role: UserRole.caretaker,
            permissions: {UserPermission.viewHealthGuide},
          ),
        ),
        farmTemperatureProvider.overrideWith((ref) => const Stream.empty()),
        feedCurrentProvider.overrideWith((ref) => const Stream.empty()),
      ],
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light,
          home: const DashboardScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Bruno (RFID001)'),
      400,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Guide dosage: 2 mL kada ulo'), findsOneWidget);
    expect(find.textContaining('COGLAPEST'), findsOneWidget);
    container
        .read(healthRemindersNotifierProvider.notifier)
        .completeReminder('local');
    await tester.pumpAndSettle();
    expect(find.text('Bruno (RFID001)'), findsNothing);
    tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position
        .jumpTo(0);
    await tester.pump();
    await tester.scrollUntilVisible(
      find.text('Completed: 1'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Completed: 1'), findsOneWidget);
    container.updateOverrides([
      currentUserProvider.overrideWithValue(
        const AppUser(
          id: 'operator',
          username: 'Operator',
          role: UserRole.caretaker,
          permissions: {UserPermission.viewDashboard},
        ),
      ),
      farmTemperatureProvider.overrideWith((ref) => const Stream.empty()),
      feedCurrentProvider.overrideWith((ref) => const Stream.empty()),
    ]);
    await tester.pumpAndSettle();
    expect(find.byType(DashboardHealthReminders), findsNothing);
    expect(find.text('Health Reminders'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    container.dispose();
    await tester.pump();
  });
}
