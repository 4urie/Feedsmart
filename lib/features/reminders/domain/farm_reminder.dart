import '../../../models/pig.dart';

DateTime day(DateTime date) => DateTime(date.year, date.month, date.day);
DateTime plusDays(DateTime date, int days) =>
    DateTime(date.year, date.month, date.day + days);
String dateKey(DateTime date) => date.toIso8601String().split('T').first;
int daysBetween(DateTime a, DateTime b) => DateTime.utc(
  a.year,
  a.month,
  a.day,
).difference(DateTime.utc(b.year, b.month, b.day)).inDays;

enum FarmTaskCategory {
  feeding,
  vaccination,
  deworming,
  health,
  piglet,
  cleaning,
  medication,
  disinfection,
}

class ReminderRule {
  const ReminderRule({
    required this.id,
    required this.title,
    required this.category,
    this.startAge = 0,
    this.endAge,
    this.repeatDays = 0,
    this.farmWide = false,
    this.enabled = true,
    this.requiresApproval = false,
    this.approval = '',
    this.notes = '',
    this.deleted = false,
    this.group = 'all',
  });
  final String id, title, approval, notes;
  final bool deleted;
  final String group;
  final FarmTaskCategory category;
  final int startAge, repeatDays;
  final int? endAge;
  final bool farmWide, enabled, requiresApproval;
  bool get medication =>
      requiresApproval ||
      category == FarmTaskCategory.medication ||
      category == FarmTaskCategory.vaccination ||
      category == FarmTaskCategory.deworming;
  bool get active =>
      !deleted && enabled && (!medication || approval.trim().isNotEmpty);
  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'category': category.name,
    'group': group,
    'deleted': deleted,
    'start_age': startAge,
    'end_age': endAge,
    'repeat_days': repeatDays,
    'farm_wide': farmWide,
    'enabled': enabled,
    'requires_medical': medication,
    'approval': approval,
    'notes': notes,
  };
  factory ReminderRule.fromJson(Map<String, dynamic> j) => ReminderRule(
    id: j['id'],
    title: j['title'],
    category: FarmTaskCategory.values.byName(j['category']),
    group: j['group'] ?? 'all',
    deleted: j['deleted'] ?? false,
    startAge: j['start_age'],
    endAge: j['end_age'],
    repeatDays: j['repeat_days'],
    farmWide: j['farm_wide'],
    enabled: j['enabled'],
    requiresApproval: j['requires_medical'],
    approval: j['approval'],
    notes: j['notes'],
  );
}

class FarmReminder {
  const FarmReminder({
    required this.id,
    required this.title,
    required this.dueDate,
    required this.category,
    this.pigId,
    this.ruleId,
    this.notes = '',
    this.completedAt,
    this.customized = false,
    this.dismissed = false,
    this.requiresApproval = false,
    this.approval = '',
    this.product = '',
    this.dosage = '',
    this.observations = '',
  });
  final String id, title, notes, approval;
  final String product, dosage, observations;
  final String? pigId, ruleId;
  final DateTime dueDate;
  final DateTime? completedAt;
  final FarmTaskCategory category;
  final bool customized, dismissed, requiresApproval;
  bool get medication =>
      requiresApproval ||
      category == FarmTaskCategory.medication ||
      category == FarmTaskCategory.vaccination ||
      category == FarmTaskCategory.deworming;
  bool get actionable =>
      !dismissed && (!medication || approval.trim().isNotEmpty);
  String statusAt(DateTime now) => completedAt != null
      ? 'Completed'
      : day(dueDate).isBefore(day(now))
      ? 'Overdue'
      : day(dueDate) == day(now)
      ? 'Due Today'
      : 'Upcoming';
  FarmReminder copyWith({
    DateTime? completedAt,
    String? product,
    String? dosage,
    String? observations,
    bool reopen = false,
    bool? dismissed,
  }) => FarmReminder(
    id: id,
    title: title,
    dueDate: dueDate,
    category: category,
    pigId: pigId,
    ruleId: ruleId,
    notes: notes,
    product: product ?? this.product,
    dosage: dosage ?? this.dosage,
    observations: observations ?? this.observations,
    completedAt: reopen ? null : completedAt ?? this.completedAt,
    customized: customized,
    dismissed: dismissed ?? this.dismissed,
    requiresApproval: requiresApproval,
    approval: approval,
  );
  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'due_date': dateKey(dueDate),
    'category': category.name,
    'pig_id': pigId,
    'rule_id': ruleId,
    'notes': notes,
    'product': product,
    'dosage': dosage,
    'observations': observations,
    'completed_at': completedAt?.toUtc().toIso8601String(),
    'customized': customized,
    'dismissed': dismissed,
    'requires_medical': medication,
    'approval': approval,
  };
  factory FarmReminder.fromJson(Map<String, dynamic> j) => FarmReminder(
    id: j['id'],
    title: j['title'],
    dueDate: DateTime.parse(j['due_date']),
    category: FarmTaskCategory.values.byName(j['category']),
    pigId: j['pig_id'],
    ruleId: j['rule_id'],
    notes: j['notes'],
    product: j['product'] ?? '',
    dosage: j['dosage'] ?? '',
    observations: j['observations'] ?? '',
    completedAt: j['completed_at'] == null
        ? null
        : DateTime.parse(j['completed_at']),
    customized: j['customized'],
    dismissed: j['dismissed'],
    requiresApproval: j['requires_medical'],
    approval: j['approval'],
  );
}

/// Defaults are editable planning templates, not prescriptions or ration sizes.
const defaultReminderRules = [
  ReminderRule(
    id: 'feed_booster',
    title: 'Booster feeding check',
    category: FarmTaskCategory.feeding,
    startAge: 7,
    endAge: 20,
    repeatDays: 1,
    notes:
        'Confirm feed type and ration with your farm feeding plan. Default age bands are editable.',
  ),
  ReminderRule(
    id: 'feed_pre',
    title: 'Pre-Starter feeding check',
    category: FarmTaskCategory.feeding,
    startAge: 21,
    endAge: 34,
    repeatDays: 1,
  ),
  ReminderRule(
    id: 'feed_starter',
    title: 'Starter feeding check',
    category: FarmTaskCategory.feeding,
    startAge: 35,
    endAge: 60,
    repeatDays: 1,
  ),
  ReminderRule(
    id: 'feed_grower',
    title: 'Grower feeding check',
    category: FarmTaskCategory.feeding,
    startAge: 61,
    endAge: 120,
    repeatDays: 1,
  ),
  ReminderRule(
    id: 'feed_finisher',
    title: 'Finisher feeding check',
    category: FarmTaskCategory.feeding,
    startAge: 121,
    repeatDays: 1,
  ),
  ReminderRule(
    id: 'colostrum',
    title: 'Check colostrum intake',
    category: FarmTaskCategory.piglet,
    notes:
        'Newborn care check; consult the farm veterinarian for the care plan.',
  ),
  ReminderRule(
    id: 'iron',
    title: 'Iron supplementation',
    category: FarmTaskCategory.piglet,
    startAge: 3,
    requiresApproval: true,
    notes:
        'Reference: bundled piglet guide hg_14. Confirm product, timing and dose with veterinarian.',
  ),
  ReminderRule(
    id: 'weaning',
    title: 'Review weaning readiness',
    category: FarmTaskCategory.piglet,
    startAge: 28,
    notes:
        'Editable planning date within the supplied guide weaning window; confirm farm plan.',
  ),
  ReminderRule(
    id: 'cholera',
    title: 'Hog Cholera vaccination',
    category: FarmTaskCategory.vaccination,
    startAge: 21,
    notes: 'Reference: hg_18. Veterinarian must confirm vaccine and schedule.',
  ),
  ReminderRule(
    id: 'cholera_booster',
    title: 'Hog Cholera booster',
    category: FarmTaskCategory.vaccination,
    startAge: 42,
    notes: 'Reference: hg_03. Verify prior vaccination and veterinarian plan.',
  ),
  ReminderRule(
    id: 'deworm',
    title: 'Deworming',
    category: FarmTaskCategory.deworming,
    startAge: 35,
    notes: 'Reference: hg_01. Confirm treatment with veterinarian.',
  ),
  ReminderRule(
    id: 'deworm_followup',
    title: 'Follow-up deworming',
    category: FarmTaskCategory.deworming,
    startAge: 66,
    notes: 'Reference: hg_08; confirm timing and product with veterinarian.',
  ),
  ReminderRule(
    id: 'health',
    title: 'Observe appetite, movement and health',
    category: FarmTaskCategory.health,
    repeatDays: 1,
  ),
  ReminderRule(
    id: 'clean',
    title: 'Clean pens and check bedding',
    category: FarmTaskCategory.cleaning,
    repeatDays: 1,
    farmWide: true,
  ),
  ReminderRule(
    id: 'disinfect',
    title: 'Review pen disinfection plan',
    category: FarmTaskCategory.cleaning,
    repeatDays: 7,
    farmWide: true,
    notes:
        'Follow farm biosecurity plan and product label; customize frequency.',
  ),
];

/// Stable occurrence IDs prevent duplicate tasks across devices and app restarts.
/// On first enrollment, only future milestones and current recurring tasks are created.
List<FarmReminder> generateReminders({
  required List<Pig> pigs,
  required List<ReminderRule> rules,
  required List<FarmReminder> existing,
  required DateTime now,
  int horizon = 60,
}) {
  final today = day(now);
  final until = plusDays(today, horizon);
  final result = <String, FarmReminder>{for (final r in existing) r.id: r};
  for (final old in existing) {
    if (old.ruleId == null ||
        old.completedAt != null ||
        old.customized ||
        old.dismissed) {
      continue;
    }
    final rule = rules.where((r) => r.id == old.ruleId).firstOrNull;
    final pig = pigs.where((p) => p.rfid == old.pigId).firstOrNull;
    final origin = rule?.farmWide == true
        ? DateTime(2020, 1, 1)
        : pig?.birthDate;
    final offset = int.tryParse(old.id.split(':').last);
    if (rule == null || !rule.active || origin == null || offset == null) {
      continue;
    }
    result[old.id] = FarmReminder(
      id: old.id,
      title: rule.title,
      dueDate: plusDays(origin, offset),
      category: rule.category,
      pigId: old.pigId,
      ruleId: old.ruleId,
      notes: rule.notes,
      requiresApproval: rule.medication,
      approval: rule.approval,
    );
  }
  for (final rule in rules.where((r) => r.active)) {
    final targets = rule.farmWide
        ? <Pig?>[null]
        : pigs
              .where(
                (p) =>
                    !p.isArchived &&
                    p.birthDate != null &&
                    !day(p.birthDate!).isAfter(today) &&
                    matchesHealthGroup(rule, p),
              )
              .toList();
    for (final pig in targets) {
      final origin = pig?.birthDate ?? DateTime(2020, 1, 1);
      final age = daysBetween(today, origin);
      var offset = rule.startAge;
      if (rule.repeatDays > 0 && age > offset) {
        offset +=
            ((age - offset + rule.repeatDays - 1) ~/ rule.repeatDays) *
            rule.repeatDays;
      }
      while (true) {
        final due = plusDays(origin, offset);
        if (due.isAfter(until) ||
            (rule.endAge != null && offset > rule.endAge!)) {
          break;
        }
        final id = 'auto:${rule.id}:${pig?.rfid ?? "farm"}:$offset';
        final old = result[id];
        if ((!due.isBefore(today) || old != null) &&
            old?.completedAt == null &&
            old?.customized != true &&
            old?.dismissed != true) {
          result[id] = FarmReminder(
            id: id,
            title: rule.title,
            dueDate: due,
            category: rule.category,
            pigId: pig?.rfid,
            ruleId: rule.id,
            notes: rule.notes,
            requiresApproval: rule.medication,
            approval: rule.approval,
          );
        }
        if (rule.repeatDays <= 0) break;
        offset += rule.repeatDays;
      }
    }
  }
  return result.values.toList()..sort((a, b) => a.dueDate.compareTo(b.dueDate));
}

List<FarmReminder> visibleReminders(
  List<FarmReminder> reminders,
  List<ReminderRule> rules,
  List<Pig> pigs,
) {
  final activePigs = pigs
      .where((p) => !p.isArchived)
      .map((p) => p.rfid)
      .toSet();
  final activeRules = rules.where((r) => r.active).map((r) => r.id).toSet();
  return reminders
      .where(
        (r) =>
            !r.dismissed &&
            (r.pigId == null || activePigs.contains(r.pigId)) &&
            (r.completedAt != null ||
                r.ruleId == null ||
                (activeRules.contains(r.ruleId) &&
                    _matchesRule(r, rules) &&
                    (r.pigId == null ||
                        pigs.any(
                          (p) =>
                              p.rfid == r.pigId &&
                              p.birthDate != null &&
                              matchesHealthGroup(
                                rules.firstWhere((rule) => rule.id == r.ruleId),
                                p,
                              ),
                        )))),
      )
      .toList();
}

bool _matchesRule(FarmReminder task, List<ReminderRule> rules) {
  if (task.customized) return true;
  final rule = rules.where((r) => r.id == task.ruleId).firstOrNull;
  final offset = int.tryParse(task.id.split(':').last);
  if (rule == null || offset == null) return false;
  return offset >= rule.startAge &&
      (rule.endAge == null || offset <= rule.endAge!) &&
      (rule.repeatDays == 0
          ? offset == rule.startAge
          : (offset - rule.startAge) % rule.repeatDays == 0);
}

// Groups are explicit schedule audiences; age windows remain admin-configurable.
bool matchesHealthGroup(ReminderRule rule, Pig pig) =>
    rule.group != 'all' &&
        pig.healthGroup != null &&
        pig.healthGroup != 'automatic'
    ? rule.group == pig.healthGroup
    : switch (rule.group) {
        'piglets' => pig.stage == PigStage.starter,
        'growers' => pig.stage == PigStage.grower,
        'breeding' => pig.stage == PigStage.lactating,
        _ => true,
      };
