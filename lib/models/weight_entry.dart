/// A single weight measurement for a pig on a given date.
class WeightEntry {
  final DateTime date;
  final double weightKg;
  final String notes;

  const WeightEntry({
    required this.date,
    required this.weightKg,
    this.notes = '',
  });
}
