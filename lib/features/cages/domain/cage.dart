/// Represents a physical pen/cage on the farm.
class Cage {
  final String id;
  final String name;
  final bool isArchived;
  final String? archiveReason;
  final DateTime? archivedAt;
  final String? feederId;

  /// Maximum number of pigs this cage can hold.
  final int capacity;

  /// RFID tag IDs of pigs currently assigned to this cage.
  final List<String> assignedPigIds;

  /// Feed measured by the cage dispenser/load cell today.
  final int feedConsumedGrams;

  /// Legacy field retained for existing stored cage records; not displayed.
  final int waterConsumedMl;

  /// Cage-level daily feed target.
  final int dailyFeedTargetGrams;

  /// Legacy field retained for existing stored cage records; not displayed.
  final int dailyWaterTargetMl;

  const Cage({
    required this.id,
    required this.name,
    this.isArchived = false,
    this.archiveReason,
    this.archivedAt,
    this.feederId,
    required this.capacity,
    this.assignedPigIds = const [],
    this.feedConsumedGrams = 0,
    this.waterConsumedMl = 0,
    this.dailyFeedTargetGrams = 0,
    this.dailyWaterTargetMl = 0,
  });

  int get occupancy => assignedPigIds.length;
  bool get isFull => assignedPigIds.length >= capacity;
  bool get isEmpty => assignedPigIds.isEmpty;

  double get occupancyRatio =>
      capacity > 0 ? assignedPigIds.length / capacity : 0;

  Cage copyWith({
    String? id,
    String? name,
    bool? isArchived,
    String? archiveReason,
    DateTime? archivedAt,
    String? feederId,
    bool clearFeederId = false,
    int? capacity,
    List<String>? assignedPigIds,
    int? feedConsumedGrams,
    int? waterConsumedMl,
    int? dailyFeedTargetGrams,
    int? dailyWaterTargetMl,
  }) => Cage(
    id: id ?? this.id,
    name: name ?? this.name,
    isArchived: isArchived ?? this.isArchived,
    archiveReason: archiveReason ?? this.archiveReason,
    archivedAt: archivedAt ?? this.archivedAt,
    feederId: clearFeederId ? null : feederId ?? this.feederId,
    capacity: capacity ?? this.capacity,
    assignedPigIds: assignedPigIds ?? this.assignedPigIds,
    feedConsumedGrams: feedConsumedGrams ?? this.feedConsumedGrams,
    waterConsumedMl: waterConsumedMl ?? this.waterConsumedMl,
    dailyFeedTargetGrams: dailyFeedTargetGrams ?? this.dailyFeedTargetGrams,
    dailyWaterTargetMl: dailyWaterTargetMl ?? this.dailyWaterTargetMl,
  );
}
