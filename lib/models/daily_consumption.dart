/// Pen-wide consumption totals for a single day.
///
/// Used to power the 7-day bar chart in InsightsScreen.
class DailyConsumption {
  final DateTime date;

  /// Total feed dispensed pen-wide, in grams.
  final int feedGrams;

  /// Total water consumed pen-wide, in millilitres.
  final int waterMl;

  const DailyConsumption({
    required this.date,
    required this.feedGrams,
    required this.waterMl,
  });
}
