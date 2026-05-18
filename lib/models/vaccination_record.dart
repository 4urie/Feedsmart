/// A single vaccination event for a pig.
class VaccinationRecord {
  final String vaccine;
  final DateTime dateGiven;

  /// If null the vaccine has no scheduled booster.
  final DateTime? nextDueDate;

  const VaccinationRecord({
    required this.vaccine,
    required this.dateGiven,
    this.nextDueDate,
  });

  /// True when the next dose is due within 7 days (or already overdue).
  bool get isDue {
    final due = nextDueDate;
    if (due == null) return false;
    return due.difference(DateTime.now()).inDays <= 7;
  }

  /// True when the booster date has already passed.
  bool get isOverdue {
    final due = nextDueDate;
    if (due == null) return false;
    return due.isBefore(DateTime.now());
  }
}
