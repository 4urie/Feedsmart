import 'vaccination_record.dart';
import 'weight_entry.dart';

enum FeedingStatus { canEatNow, alreadyFed, nextFeeding }

/// Feeding stage. Lactating is retained only to read existing records/history.
enum PigStage { starter, grower, finisher, lactating }

const selectablePigStages = [
  PigStage.starter,
  PigStage.grower,
  PigStage.finisher,
];

enum PigArchiveReason { sold, slaughtered, died, other }

extension PigArchiveReasonLabel on PigArchiveReason {
  String get label => switch (this) {
    PigArchiveReason.sold => 'Sold',
    PigArchiveReason.slaughtered => 'Slaughtered',
    PigArchiveReason.died => 'Died',
    PigArchiveReason.other => 'Other',
  };
}

extension PigStageLabel on PigStage {
  String get label {
    switch (this) {
      case PigStage.starter:
        return 'Starter';
      case PigStage.grower:
        return 'Grower';
      case PigStage.finisher:
        return 'Finisher';
      case PigStage.lactating:
        return 'Lactating (legacy)';
    }
  }

  /// Suggested single-dispense amount in grams (mocked feed chart).
  int? get dispenseGrams {
    switch (this) {
      case PigStage.starter:
        return 150;
      case PigStage.grower:
        return 400;
      case PigStage.finisher:
        return null; // Configure a ration from the farm feed plan.
      case PigStage.lactating:
        return 650;
    }
  }
}

class Pig {
  final String rfid;
  final PigArchiveReason? archiveReason;
  final DateTime? archivedAt;
  final String archiveNotes;
  bool get isArchived => archiveReason != null;

  /// Alias exposed for the new domain layer.
  String get rfidTagId => rfid;

  /// Friendly display name for this pig.
  final String name;

  /// Breed description, e.g. 'Landrace', 'Yorkshire', 'Duroc'.
  final String breed;

  final int _ageDays;
  final DateTime? birthDate;
  int ageDaysAt(DateTime now) => birthDate == null
      ? _ageDays
      : DateTime.utc(now.year, now.month, now.day)
            .difference(
              DateTime.utc(birthDate!.year, birthDate!.month, birthDate!.day),
            )
            .inDays
            .clamp(0, 100000);
  int get ageDays => ageDaysAt(DateTime.now());
  final FeedingStatus status;
  final PigStage stage;
  final String? healthGroup;

  /// Current body weight in kilograms.
  final double weightKg;

  /// ID of the cage this pig is assigned to, or null if unassigned.
  final String? cageId;

  /// Weight measurements over time, stored oldest first when persisted.
  final List<WeightEntry> weightHistory;

  /// Vaccination records for this pig.
  final List<VaccinationRecord> vaccinations;

  /// Optional freeform notes from the farmer.
  final String notes;

  /// Last automatic feeding time.
  final DateTime? lastFedAt;

  /// Only used when [status] is [FeedingStatus.nextFeeding].
  final int? hoursUntilNextFeeding;

  const Pig({
    required this.rfid,
    this.archiveReason,
    this.archivedAt,
    this.archiveNotes = '',
    required this.name,
    required int ageDays,
    this.birthDate,
    required this.status,
    required this.stage,
    this.healthGroup,
    required this.weightKg,
    this.breed = '',
    this.cageId,
    this.weightHistory = const [],
    this.vaccinations = const [],
    this.notes = '',
    this.lastFedAt,
    this.hoursUntilNextFeeding,
  }) : _ageDays = ageDays;

  Pig copyWith({
    String? rfid,
    PigArchiveReason? archiveReason,
    DateTime? archivedAt,
    String? archiveNotes,
    bool clearArchive = false,
    String? name,
    String? breed,
    int? ageDays,
    DateTime? birthDate,
    FeedingStatus? status,
    PigStage? stage,
    String? healthGroup,
    double? weightKg,
    String? cageId,
    List<WeightEntry>? weightHistory,
    List<VaccinationRecord>? vaccinations,
    String? notes,
    DateTime? lastFedAt,
    int? hoursUntilNextFeeding,
    bool clearCageId = false,
  }) => Pig(
    rfid: rfid ?? this.rfid,
    archiveReason: clearArchive ? null : (archiveReason ?? this.archiveReason),
    archivedAt: clearArchive ? null : (archivedAt ?? this.archivedAt),
    archiveNotes: clearArchive ? '' : (archiveNotes ?? this.archiveNotes),
    name: name ?? this.name,
    breed: breed ?? this.breed,
    ageDays: ageDays ?? this.ageDays,
    birthDate: birthDate ?? this.birthDate,
    status: status ?? this.status,
    stage: stage ?? this.stage,
    healthGroup: healthGroup ?? this.healthGroup,
    weightKg: weightKg ?? this.weightKg,
    cageId: clearCageId ? null : (cageId ?? this.cageId),
    weightHistory: weightHistory ?? this.weightHistory,
    vaccinations: vaccinations ?? this.vaccinations,
    notes: notes ?? this.notes,
    lastFedAt: lastFedAt ?? this.lastFedAt,
    hoursUntilNextFeeding: hoursUntilNextFeeding ?? this.hoursUntilNextFeeding,
  );

  WeightEntry? get latestWeightEntry {
    if (weightHistory.isEmpty) return null;
    final sorted = [...weightHistory]..sort((a, b) => b.date.compareTo(a.date));
    return sorted.first;
  }

  double get latestWeightKg => latestWeightEntry?.weightKg ?? weightKg;

  List<WeightEntry> get weightHistoryNewestFirst =>
      [...weightHistory]..sort((a, b) => b.date.compareTo(a.date));

  List<WeightEntry> get weightHistoryOldestFirst =>
      [...weightHistory]..sort((a, b) => a.date.compareTo(b.date));

  String get statusLabel {
    switch (status) {
      case FeedingStatus.canEatNow:
        return 'Can eat now';
      case FeedingStatus.alreadyFed:
        return 'Already fed';
      case FeedingStatus.nextFeeding:
        final h = hoursUntilNextFeeding ?? 0;
        return 'Next feeding in ${h}h';
    }
  }

  /// Suggested daily feed ration in grams based on life stage.
  int? get suggestedDailyFeedGrams {
    switch (stage) {
      case PigStage.starter:
        return 600;
      case PigStage.grower:
        return 1800;
      case PigStage.finisher:
        return null;
      case PigStage.lactating:
        return 3000;
    }
  }

  /// Suggested daily water allowance in mL based on life stage.
  int? get suggestedDailyWaterMl {
    switch (stage) {
      case PigStage.starter:
        return 1500;
      case PigStage.grower:
        return 4000;
      case PigStage.finisher:
        return null;
      case PigStage.lactating:
        return 7000;
    }
  }
}
