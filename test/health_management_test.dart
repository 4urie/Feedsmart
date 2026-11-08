import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:feedsmart/features/reminders/domain/farm_reminder.dart';
import 'package:feedsmart/features/reminders/data/farm_reminder_providers.dart';
import 'package:feedsmart/features/reminders/data/farm_reminder_repository.dart';
import 'package:feedsmart/features/auth/domain/app_user.dart';
import 'farm_reminders_test.dart' show pig, FakeNotifications;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  test('Unsupported roles are rejected instead of becoming caretakers', () {
    expect(
      () => AppUser.fromJson({
        'id': 'old',
        'username': 'old',
        'role': 'veterinarian',
      }),
      throwsFormatException,
    );
  });
  test(
    'Breeding audience is independent of feeding stage; deleted rules preserve history',
    () {
      final now = DateTime(2026, 11, 8);
      final animal = pig(now).copyWith(healthGroup: 'breeding');
      const rule = ReminderRule(
        id: 'breeding',
        title: 'Review',
        category: FarmTaskCategory.health,
        group: 'breeding',
      );
      final generated = generateReminders(
        pigs: [animal],
        rules: [rule],
        existing: [],
        now: now,
      );
      expect(generated, hasLength(1));
      expect(
        generateReminders(
          pigs: [pig(now)],
          rules: [rule],
          existing: [],
          now: now,
        ),
        isEmpty,
      );
      final deleted = ReminderRule.fromJson({
        ...rule.toJson(),
        'deleted': true,
      });
      expect(visibleReminders(generated, [deleted], [animal]), isEmpty);
      final completed = generated.single.copyWith(
        completedAt: now,
        product: 'Recorded',
        dosage: 'Actual',
        observations: 'Healthy',
      );
      expect(
        visibleReminders([completed], [deleted], [animal]).single.observations,
        'Healthy',
      );
      expect(FarmReminder.fromJson(completed.toJson()).product, 'Recorded');
    },
  );
  test(
    'Caretaker can record treatment but cannot edit schedules or bypass actual fields',
    () async {
      final repo = FarmReminderRepository('permissions', null);
      final task = FarmReminder(
        id: 'medical',
        title: 'Treatment',
        dueDate: DateTime.now(),
        category: FarmTaskCategory.medication,
        approval: 'Verified protocol',
      );
      await repo.put('task', task.toJson());
      await repo.persist();
      final controller = FarmReminderController(
        repo,
        FakeNotifications(),
        () => [],
        () => false,
        canComplete: () => true,
      );
      addTearDown(controller.dispose);
      await controller.refresh();
      await controller.saveRule(
        const ReminderRule(
          id: 'no',
          title: 'Denied',
          category: FarmTaskCategory.health,
        ),
      );
      expect(controller.state.rules, isEmpty);
      await controller.completeTask(task.id, date: DateTime.now());
      expect(controller.state.allTasks.single.completedAt, isNull);
      await controller.completeTask(
        task.id,
        date: DateTime.now(),
        product: 'Actual product',
        dosage: 'Actual dose',
        observations: 'Observed',
      );
      expect(controller.state.allTasks.single.product, 'Actual product');
      expect(controller.state.allTasks.single.completedAt, isNotNull);
    },
  );
}
