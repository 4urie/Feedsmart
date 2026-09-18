/// Reference catalog entry from the panel-provided pig health guide
/// ("Para sa Palakihing Baboy"). Medication names, dosages, and age
/// windows are preserved exactly as provided. FeedSmart never invents
/// or corrects them. This is a reference/reminder system, not a
/// veterinary diagnosis system.
library;

const kHealthGuideSource = 'Source: Panel-provided pig health guide';

const kHealthGuideDisclaimer =
    'This health guide is provided as a reference based on the '
    'panel-provided guide. It does not replace veterinary diagnosis or '
    'professional advice. Medication, vaccination, and treatment '
    'decisions should be confirmed with a qualified veterinarian.';

class HealthGuideEntry {
  final String id;

  /// Exact panel sentence, e.g. "Purgahin ng LATIGO-1000 upang maalis
  /// ang mga bulate na nagpapabagal sa paglaki".
  final String title;

  final int? ageMin;
  final int? ageMax;
  final double? weightMin;
  final double? weightMax;
  final String dosage;
  final String instructions;
  final String notes;
  final String source;

  const HealthGuideEntry({
    required this.id,
    required this.title,
    required this.dosage,
    this.ageMin,
    this.ageMax,
    this.weightMin,
    this.weightMax,
    this.instructions = '',
    this.notes = '',
    this.source = kHealthGuideSource,
  });

  factory HealthGuideEntry.fromRow(Map<String, dynamic> row) {
    return HealthGuideEntry(
      id: row['id'].toString(),
      title: (row['title'] as String?) ?? '',
      ageMin: row['age_min'] as int?,
      ageMax: row['age_max'] as int?,
      weightMin: (row['weight_min'] as num?)?.toDouble(),
      weightMax: (row['weight_max'] as num?)?.toDouble(),
      dosage: (row['dosage'] as String?) ?? '',
      instructions: (row['instructions'] as String?) ?? '',
      notes: (row['notes'] as String?) ?? '',
      source: (row['source'] as String?) ?? kHealthGuideSource,
    );
  }

  HealthGuideEntry copyWith({
    String? id,
    String? title,
    int? ageMin,
    int? ageMax,
    double? weightMin,
    double? weightMax,
    String? dosage,
    String? instructions,
    String? notes,
    String? source,
  }) =>
      HealthGuideEntry(
        id: id ?? this.id,
        title: title ?? this.title,
        ageMin: ageMin ?? this.ageMin,
        ageMax: ageMax ?? this.ageMax,
        weightMin: weightMin ?? this.weightMin,
        weightMax: weightMax ?? this.weightMax,
        dosage: dosage ?? this.dosage,
        instructions: instructions ?? this.instructions,
        notes: notes ?? this.notes,
        source: source ?? this.source,
      );

  /// The panel image gave no age window for this entry. It is a
  /// conditional instruction that must be verified with a veterinarian.
  bool get isConditional => ageMin == null && ageMax == null;

  bool get hasAgeWindow => ageMin != null || ageMax != null;

  /// True when the entry's age window covers [ageDays].
  /// Conditional, age-less entries never age-match.
  bool appliesToAge(int ageDays) {
    if (!hasAgeWindow) return false;
    final min = ageMin;
    final max = ageMax;
    if (min != null && ageDays < min) return false;
    if (max != null && ageDays > max) return false;
    return true;
  }

  /// True when the entry's weight window covers [weightKg].
  /// Open-ended ranges are supported for remote rows.
  bool appliesToWeight(double weightKg) {
    if (weightMin == null && weightMax == null) return false;
    final min = weightMin;
    final max = weightMax;
    if (min != null && weightKg < min) return false;
    if (max != null && weightKg > max) return false;
    return true;
  }

  String get ageLabel {
    final min = ageMin;
    final max = ageMax;
    if (min == null && max == null) {
      return 'Conditional - no age in panel image';
    }
    if (min != null && max != null) {
      if (min == max) return 'Day $min';
      return 'Days $min - $max';
    }
    if (min != null) return 'Day $min+';
    return 'Through day $max';
  }
}
