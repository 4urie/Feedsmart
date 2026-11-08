import 'package:feedsmart/features/auth/domain/app_user.dart';
import 'package:feedsmart/features/auth/domain/user_role.dart';
import 'package:feedsmart/features/auth/domain/user_permission.dart';
import 'package:feedsmart/features/auth/presentation/auth_providers.dart';
import 'package:feedsmart/app/app_theme.dart';
import 'package:feedsmart/features/pigs/data/pigs_repository.dart';
import 'package:feedsmart/features/reminders/data/farm_reminder_providers.dart';
import 'package:feedsmart/features/reminders/data/farm_reminder_repository.dart';
import 'package:feedsmart/features/reminders/domain/farm_reminder.dart';
import 'package:feedsmart/features/reminders/presentation/farm_reminders_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'farm_reminders_test.dart' show FakeNotifications, pig;

void main() {
  testWidgets(
    '320px panel shows details, edits tasks and completes reminders',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(320, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final pigs = [pig(null)];
      final repo = FarmReminderRepository('widget', null);
      await repo.put(
        'task',
        FarmReminder(
          id: 'manual',
          title: 'Inspect Luna',
          dueDate: DateTime.now(),
          category: FarmTaskCategory.health,
          pigId: 'p1',
          notes: 'Check appetite',
        ).toJson(),
      );
      await repo.persist();
      final controller = FarmReminderController(
        repo,
        FakeNotifications(),
        () => pigs,
        () => true,
      );
      await controller.refresh();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserProvider.overrideWithValue(
              const AppUser(
                id: 'admin',
                username: 'admin',
                role: UserRole.admin,
                permissions: UserPermission.all,
              ),
            ),
            farmReminderControllerProvider.overrideWith((ref) => controller),
            pigsNotifierProvider.overrideWith(
              (ref) => PigsNotifier(pigs, null),
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            home: const FarmRemindersScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.scrollUntilVisible(find.text('Inspect Luna'), 180);
      await tester.pumpAndSettle();
      final card = find.ancestor(
        of: find.text('Inspect Luna'),
        matching: find.byType(Card),
      );
      await tester.ensureVisible(
        find.descendant(of: card, matching: find.text('View details')),
      );
      await tester.tap(
        find.descendant(of: card, matching: find.text('View details')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Check appetite'), findsOneWidget);
      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.enterText(
        find.byType(TextFormField).first,
        'Inspect Luna today',
      );
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(
        controller.state.tasks.firstWhere((r) => r.id == 'manual').title,
        'Inspect Luna today',
      );
      final updated = find.ancestor(
        of: find.text('Inspect Luna today'),
        matching: find.byType(Card),
      );
      final complete = find.descendant(
        of: updated,
        matching: find.text('Complete'),
      );
      await Scrollable.ensureVisible(tester.element(complete), alignment: 0.5);
      await tester.pumpAndSettle();
      await tester.tap(complete);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save treatment'));
      await tester.pumpAndSettle();
      expect(
        controller.state.tasks.firstWhere((r) => r.id == 'manual').completedAt,
        isNotNull,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
