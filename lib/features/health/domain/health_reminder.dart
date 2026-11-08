import 'health_guide_entry.dart';

/// Stored reminder status. Values match the `health_reminder_status`
/// Postgres enum in supabase/schema.sql.
enum HealthReminderStatus { upcoming, completed, skipped }

/// Display status shown in the UI. "Due" is never persisted — it is
/// derived from `status == upcoming` and a passed reminder date, so
/// reminders stay correct offline without any background job.
enum HealthReminderDisplayStatus { upcoming, due, completed, skipped }

extension HealthReminderDisplayStatusLabel on HealthReminderDisplayStatus {
  String get label {
    switch (this) {
      case HealthReminderDisplayStatus.upcoming:
        return 'Upcoming';
      case HealthReminderDisplayStatus.due:
        return 'Due';
      case HealthReminderDisplayStatus.completed:
        return 'Completed';
      case HealthReminderDisplayStatus.skipped:
        return 'Skipped';
    }
  }
}

/// A user-created reminder linked to exactly one pig OR one group (cage)
/// and one guide item. Reminders only prompt a human action — FeedSmart
/// never administers anything automatically.
class HealthReminder {
  /// Client-generated id, e.g. `hr_1690000000000000`.
  final String id;
  final String? pigRfid;
  final String? cageId;
  final String? guideId;

  /// Date-only (time is ignored everywhere).
  final DateTime reminderDate;
  final HealthReminderStatus status;
  final String notes;
  final String product, dosage, observations;
  final DateTime? completedAt;
  final DateTime createdAt;

  const HealthReminder({
    required this.id,
    required this.reminderDate,
    required this.status,
    required this.createdAt,
    this.pigRfid,
    this.cageId,
    this.guideId,
    this.notes = '',
    this.product = '',
    this.dosage = '',
    this.observations = '',
    this.completedAt,
  });

  factory HealthReminder.fromJson(Map<String, dynamic> json) {
    return HealthReminder(
      id: json['id'].toString(),
      pigRfid: json['pig_rfid'] as String?,
      cageId: json['cage_id'] as String?,
      guideId: json['health_guide_id'] as String?,
      reminderDate:
          DateTime.tryParse((json['reminder_date'] ?? '').toString()) ??
          DateTime.now(),
      status: _statusByName(json['status'] as String?),
      notes: (json['notes'] as String?) ?? '',
      product: json['product'] as String? ?? '',
      dosage: json['dosage'] as String? ?? '',
      observations: json['observations'] as String? ?? '',
      completedAt: _dateTimeOrNull(json['completed_at']),
      createdAt:
          DateTime.tryParse((json['created_at'] ?? '').toString()) ??
          DateTime.now(),
    );
  }

  /// Snake_case keys mirror the `health_reminders` table and are also
  /// used for the SharedPreferences offline store.
  Map<String, dynamic> toJson() => {
    'id': id,
    'pig_rfid': pigRfid,
    'cage_id': cageId,
    'health_guide_id': guideId,
    'reminder_date': _dateOnlyString(reminderDate),
    'status': status.name,
    'notes': notes,
    'product': product,
    'dosage': dosage,
    'observations': observations,
    'completed_at': completedAt?.toUtc().toIso8601String(),
    'created_at': createdAt.toUtc().toIso8601String(),
  };

  HealthReminderDisplayStatus get displayStatus {
    switch (status) {
      case HealthReminderStatus.completed:
        return HealthReminderDisplayStatus.completed;
      case HealthReminderStatus.skipped:
        return HealthReminderDisplayStatus.skipped;
      case HealthReminderStatus.upcoming:
        final today = _dateOnly(DateTime.now());
        return !_dateOnly(reminderDate).isAfter(today)
            ? HealthReminderDisplayStatus.due
            : HealthReminderDisplayStatus.upcoming;
    }
  }

  HealthReminder copyWith({
    String? id,
    String? pigRfid,
    String? cageId,
    String? guideId,
    DateTime? reminderDate,
    HealthReminderStatus? status,
    String? notes,
    String? product,
    String? dosage,
    String? observations,
    DateTime? completedAt,
    DateTime? createdAt,
  }) => HealthReminder(
    id: id ?? this.id,
    pigRfid: pigRfid ?? this.pigRfid,
    cageId: cageId ?? this.cageId,
    guideId: guideId ?? this.guideId,
    reminderDate: reminderDate ?? this.reminderDate,
    status: status ?? this.status,
    notes: notes ?? this.notes,
    product: product ?? this.product,
    dosage: dosage ?? this.dosage,
    observations: observations ?? this.observations,
    completedAt: completedAt ?? this.completedAt,
    createdAt: createdAt ?? this.createdAt,
  );

  static HealthReminderStatus _statusByName(String? name) {
    for (final status in HealthReminderStatus.values) {
      if (status.name == name) return status;
    }
    return HealthReminderStatus.upcoming;
  }

  static DateTime? _dateTimeOrNull(Object? value) {
    if (value is String && value.isNotEmpty) {
      return DateTime.tryParse(value)?.toLocal();
    }
    return null;
  }
}

/// Suggests a reminder date for [ageDays]-day-old pig so the reminder
/// lands on the first day of [guide]'s age window (never in the past).
DateTime suggestedReminderDate({
  required int ageDays,
  required HealthGuideEntry guide,
}) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final ageMin = guide.ageMin;
  if (guide.isConditional || ageMin == null) return today;

  final offset = ageMin - ageDays;
  if (offset <= 0) return today;
  return today.add(Duration(days: offset));
}

DateTime _dateOnly(DateTime dt) => DateTime(dt.year, dt.month, dt.day);

String _dateOnlyString(DateTime dt) =>
    '${dt.year.toString().padLeft(4, '0')}-'
    '${dt.month.toString().padLeft(2, '0')}-'
    '${dt.day.toString().padLeft(2, '0')}';
