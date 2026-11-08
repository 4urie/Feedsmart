import 'package:feedsmart/features/reminders/domain/farm_reminder.dart';
import 'package:feedsmart/features/reminders/domain/pig_care_plan.dart';
import 'package:flutter_test/flutter_test.dart';
import 'farm_reminders_test.dart' show pig;

void main() {
  final today = DateTime(2026, 11, 4);
  const feeding = ReminderRule(
    id: 'feed',
    title: 'Custom feed stage',
    category: FarmTaskCategory.feeding,
    startAge: 10,
    endAge: 30,
    repeatDays: 1,
  );
  const iron = ReminderRule(
    id: 'iron',
    title: 'Iron',
    category: FarmTaskCategory.piglet,
    startAge: 3,
    requiresApproval: true,
  );
  const vaccine = ReminderRule(
    id: 'vaccine',
    title: 'Hog Cholera',
    category: FarmTaskCategory.vaccination,
    startAge: 21,
  );
  const late = ReminderRule(
    id: 'late',
    title: 'Later check',
    category: FarmTaskCategory.health,
    startAge: 200,
  );
  const disabled = ReminderRule(
    id: 'off',
    title: 'Disabled',
    category: FarmTaskCategory.health,
    enabled: false,
  );
  final rules = [feeding, iron, vaccine, late, disabled];
  test(
    'plan uses configured age bands, shows unknown past and inactive vaccine preview',
    () {
      final animal = pig(plusDays(today, -15));
      final plan = buildPigCarePlan(
        pig: animal,
        rules: rules,
        visibleTasks: [],
        allTasks: [],
        now: today,
      );
      expect(plan.feedingRules.single.title, 'Custom feed stage');
      expect(plan.historyReview.map((item) => item.rule.id), ['iron']);
      expect(plan.historyReview.single.date, plusDays(today, -12));
      expect(plan.awaitingApproval.map((item) => item.rule.id), ['vaccine']);
      expect(plan.futureMilestones.map((item) => item.rule.id), ['late']);
      expect(plan.due, isEmpty);
      expect(plan.completed, isEmpty);
    },
  );
  test(
    'approved medical schedule is a preview before scheduling and a task when generated',
    () {
      final animal = pig(plusDays(today, -15));
      final approved = ReminderRule.fromJson(
        vaccine.toJson()..['approval'] = 'Dr Smith / plan',
      );
      final before = buildPigCarePlan(
        pig: animal,
        rules: [approved],
        visibleTasks: [],
        allTasks: [],
        now: today,
      );
      expect(before.awaitingApproval, isEmpty);
      expect(before.futureMilestones.single.rule.approval, 'Dr Smith / plan');
      final generated = generateReminders(
        pigs: [animal],
        rules: [approved],
        existing: [],
        now: today,
      );
      final after = buildPigCarePlan(
        pig: animal,
        rules: [approved],
        visibleTasks: generated,
        allTasks: generated,
        now: today,
      );
      expect(after.futureMilestones, isEmpty);
      expect(after.upcoming.single.title, 'Hog Cholera');
    },
  );
  test(
    'completed, customized and dismissed records suppress duplicate history previews',
    () {
      final animal = pig(plusDays(today, -15));
      final historic = FarmReminder(
        id: 'auto:iron:p1:3',
        title: 'Iron',
        dueDate: plusDays(today, -12),
        category: FarmTaskCategory.piglet,
        pigId: 'p1',
        ruleId: 'iron',
        completedAt: today,
        requiresApproval: true,
        approval: 'Dr Smith',
      );
      for (final item in [
        historic,
        historic.copyWith(dismissed: true),
        FarmReminder.fromJson(historic.toJson()..['customized'] = true),
      ]) {
        final plan = buildPigCarePlan(
          pig: animal,
          rules: [iron],
          visibleTasks: [item],
          allTasks: [item],
          now: today,
        );
        expect(plan.historyReview, isEmpty);
      }
      final plan = buildPigCarePlan(
        pig: animal,
        rules: [iron],
        visibleTasks: [],
        allTasks: [historic],
        now: today,
      );
      expect(plan.completed.single.approval, 'Dr Smith');
    },
  );
  test('missing or future birth dates do not invent age-based milestones', () {
    for (final birth in [null, plusDays(today, 1)]) {
      final plan = buildPigCarePlan(
        pig: pig(birth),
        rules: rules,
        visibleTasks: [],
        allTasks: [],
        now: today,
      );
      expect(plan.feedingRules, isEmpty);
      expect(plan.historyReview, isEmpty);
      expect(plan.awaitingApproval, isEmpty);
      expect(plan.futureMilestones, isEmpty);
    }
  });
  test(
    'revoked approval remains visible for previously generated pending tasks',
    () {
      final animal = pig(plusDays(today, -15));
      final approved = ReminderRule.fromJson(
        vaccine.toJson()..['approval'] = 'Dr Smith',
      );
      final tasks = generateReminders(
        pigs: [animal],
        rules: [approved],
        existing: [],
        now: today,
      );
      final plan = buildPigCarePlan(
        pig: animal,
        rules: [vaccine],
        visibleTasks: [],
        allTasks: tasks,
        now: today,
      );
      expect(plan.awaitingApproval.single.rule.id, 'vaccine');
      expect(plan.upcoming, isEmpty);
      expect(plan.historyReview, isEmpty);
    },
  );
  test(
    'archived pig keeps completed history but has no active previews or tasks',
    () {
      final animal = pig(plusDays(today, -15), archived: true);
      final done = FarmReminder(
        id: 'manual',
        title: 'Health check',
        dueDate: today,
        category: FarmTaskCategory.health,
        pigId: 'p1',
        completedAt: today,
      );
      final plan = buildPigCarePlan(
        pig: animal,
        rules: rules,
        visibleTasks: [],
        allTasks: [done],
        now: today,
      );
      expect(plan.completed.single.title, 'Health check');
      expect(plan.due, isEmpty);
      expect(plan.historyReview, isEmpty);
      expect(plan.awaitingApproval, isEmpty);
    },
  );
}
