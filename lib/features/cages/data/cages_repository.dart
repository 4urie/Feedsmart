import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../domain/cage.dart';

List<Cage> _seedCages() => [
      const Cage(
        id: 'cage1',
        name: 'Cage 1 – Growers',
        capacity: 10,
        assignedPigIds: ['RFID001', 'RFID003'],
        feedConsumedGrams: 1000,
        waterConsumedMl: 5600,
        dailyFeedTargetGrams: 3600,
        dailyWaterTargetMl: 8000,
      ),
      const Cage(
        id: 'cage2',
        name: 'Cage 2 – Starters',
        capacity: 8,
        assignedPigIds: ['RFID002', 'RFID004'],
        feedConsumedGrams: 600,
        waterConsumedMl: 1900,
        dailyFeedTargetGrams: 1200,
        dailyWaterTargetMl: 3000,
      ),
      const Cage(
        id: 'cage3',
        name: 'Cage 3 – Sows',
        capacity: 6,
        assignedPigIds: ['RFID005'],
        feedConsumedGrams: 2100,
        waterConsumedMl: 5200,
        dailyFeedTargetGrams: 3000,
        dailyWaterTargetMl: 7000,
      ),
      const Cage(
        id: 'cage4',
        name: 'Cage 4 – Quarantine',
        capacity: 4,
        assignedPigIds: [],
      ),
    ];

class CagesNotifier extends StateNotifier<List<Cage>> {
  CagesNotifier() : super(_seedCages());

  void addCage(Cage cage) => state = [...state, cage];

  void updateCage(Cage updated) {
    state = [
      for (final c in state)
        if (c.id == updated.id) updated else c,
    ];
  }

  void deleteCage(String id) {
    state = state.where((c) => c.id != id).toList();
  }

  /// Assigns a pig RFID to this cage.
  void assignPig(String cageId, String pigRfid) {
    state = [
      for (final c in state)
        if (c.id == cageId && !c.assignedPigIds.contains(pigRfid))
          c.copyWith(assignedPigIds: [...c.assignedPigIds, pigRfid])
        else
          c,
    ];
  }

  /// Removes a pig from whichever cage it is currently in.
  void unassignPig(String pigRfid) {
    state = [
      for (final c in state)
        c.copyWith(
          assignedPigIds:
              c.assignedPigIds.where((id) => id != pigRfid).toList(),
        ),
    ];
  }

  Cage? findById(String id) {
    try {
      return state.firstWhere((c) => c.id == id);
    } catch (_) {
      return null;
    }
  }
}

final cagesNotifierProvider =
    StateNotifierProvider<CagesNotifier, List<Cage>>(
  (_) => CagesNotifier(),
);

/// Convenience: count of cages that have at least one pig assigned.
final activeCagesCountProvider = Provider<int>((ref) {
  return ref
      .watch(cagesNotifierProvider)
      .where((c) => c.occupancy > 0)
      .length;
});
