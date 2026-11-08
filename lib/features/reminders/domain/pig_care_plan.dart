import '../../../models/pig.dart';
import 'farm_reminder.dart';

/// A schedule that has no corresponding recorded occurrence. This is a
/// preview only; it is never persisted, notified, or treated as treatment.
class CareMilestonePreview {
  const CareMilestonePreview(this.rule, this.date);
  final ReminderRule rule;
  final DateTime date;
}

class PigCarePlan {
  const PigCarePlan({
    required this.feedingRules,
    required this.due,
    required this.upcoming,
    required this.completed,
    required this.historyReview,
    required this.awaitingApproval,
    required this.futureMilestones,
  });
  final List<ReminderRule> feedingRules;
  final List<FarmReminder> due, upcoming, completed;
  final List<CareMilestonePreview> historyReview,
      awaitingApproval,
      futureMilestones;
}

/// Derives a view from the same configured rules and stored tasks used by the
/// reminders panel. Past one-off milestones are explicitly unknown, not due
/// treatments, when enrollment happened after their planned date.
PigCarePlan buildPigCarePlan({
  required Pig pig,
  required List<ReminderRule> rules,
  required List<FarmReminder> visibleTasks,
  required List<FarmReminder> allTasks,
  required DateTime now,
}) {
  final today = day(now);
  final birth = pig.birthDate;
  final age = birth == null ? null : daysBetween(today, birth);
  final validAge = age != null && age >= 0;
  final feeding = rules
      .where(
        (rule) =>
            validAge &&
            rule.enabled &&
            !rule.farmWide &&
            rule.category == FarmTaskCategory.feeding &&
            age >= rule.startAge &&
            (rule.endAge == null || age <= rule.endAge!),
      )
      .toList();
  final ownVisible = visibleTasks
      .where((task) => task.pigId == pig.rfid && !task.dismissed)
      .toList();
  final due =
      ownVisible
          .where(
            (task) =>
                task.completedAt == null && !day(task.dueDate).isAfter(today),
          )
          .toList()
        ..sort((a, b) => a.dueDate.compareTo(b.dueDate));
  final upcoming =
      ownVisible
          .where(
            (task) =>
                task.completedAt == null && day(task.dueDate).isAfter(today),
          )
          .toList()
        ..sort((a, b) => a.dueDate.compareTo(b.dueDate));
  final completed =
      allTasks
          .where(
            (task) =>
                task.pigId == pig.rfid &&
                !task.dismissed &&
                task.completedAt != null,
          )
          .toList()
        ..sort((a, b) => b.completedAt!.compareTo(a.completedAt!));
  final history = <CareMilestonePreview>[];
  final pendingApproval = <CareMilestonePreview>[];
  final futureMilestones = <CareMilestonePreview>[];
  if (validAge && !pig.isArchived) {
    final records = {for (final task in allTasks) task.id: task};
    for (final rule in rules) {
      if (rule.deleted ||
          !rule.enabled ||
          !matchesHealthGroup(rule, pig) ||
          rule.farmWide ||
          rule.repeatDays != 0) {
        continue;
      }
      final id = 'auto:${rule.id}:${pig.rfid}:${rule.startAge}';
      final existing = records[id];
      if (existing != null) {
        // Revoking approval hides existing pending tasks from the active list,
        // but the plan must still explain why they are inactive.
        if (!existing.dismissed &&
            existing.completedAt == null &&
            !existing.customized &&
            rule.medication &&
            !rule.active) {
          pendingApproval.add(CareMilestonePreview(rule, existing.dueDate));
        }
        continue;
      }
      final date = plusDays(birth!, rule.startAge);
      final preview = CareMilestonePreview(rule, date);
      if (day(date).isBefore(today)) {
        history.add(preview);
      } else if (rule.medication && !rule.active) {
        pendingApproval.add(preview);
      } else if (rule.active) {
        futureMilestones.add(preview);
      }
    }
  }
  history.sort((a, b) => a.date.compareTo(b.date));
  pendingApproval.sort((a, b) => a.date.compareTo(b.date));
  futureMilestones.sort((a, b) => a.date.compareTo(b.date));
  return PigCarePlan(
    feedingRules: feeding,
    due: due,
    upcoming: upcoming,
    completed: completed,
    historyReview: history,
    awaitingApproval: pendingApproval,
    futureMilestones: futureMilestones,
  );
}
