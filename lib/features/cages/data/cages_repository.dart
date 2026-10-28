import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/supabase_config.dart';
import '../domain/cage.dart';
import 'supabase_cages_repository.dart';

List<Cage> _seedCages() => [
  const Cage(
    id: 'cage1',
    name: 'Cage 1 - Growers',
    feederId: 'feeder1',
    capacity: 10,
    assignedPigIds: ['RFID001', 'RFID003'],
    feedConsumedGrams: 1000,
    waterConsumedMl: 5600,
    dailyFeedTargetGrams: 3600,
    dailyWaterTargetMl: 8000,
  ),
  const Cage(
    id: 'cage2',
    name: 'Cage 2 - Starters',
    capacity: 8,
    assignedPigIds: ['RFID002', 'RFID004'],
    feedConsumedGrams: 600,
    waterConsumedMl: 1900,
    dailyFeedTargetGrams: 1200,
    dailyWaterTargetMl: 3000,
  ),
  const Cage(
    id: 'cage3',
    name: 'Cage 3 - Sows',
    capacity: 6,
    assignedPigIds: ['RFID005'],
    feedConsumedGrams: 2100,
    waterConsumedMl: 5200,
    dailyFeedTargetGrams: 3000,
    dailyWaterTargetMl: 7000,
  ),
  const Cage(
    id: 'cage4',
    name: 'Cage 4 - Quarantine',
    capacity: 4,
    assignedPigIds: [],
  ),
];

class CagesNotifier extends StateNotifier<List<Cage>> {
  CagesNotifier(this._repository) : super(_seedCages()) {
    unawaited(loadRemoteCages());
  }

  final SupabaseCagesRepository? _repository;
  Object? lastSyncError;

  Future<void> loadRemoteCages() async {
    final repository = _repository;
    if (repository == null) return;

    try {
      final remoteCages = await repository.fetchCages();
      if (remoteCages.isNotEmpty) {
        state = remoteCages;
      }
      lastSyncError = null;
    } catch (error) {
      lastSyncError = error;
    }
  }

  void addCage(Cage cage) {
    state = [...state, cage];
    unawaited(_persistCage(cage));
  }

  void updateCage(Cage updated) {
    state = [
      for (final c in state)
        if (c.id == updated.id) updated else c,
    ];
    unawaited(_persistCage(updated));
  }

  Future<void> assignFeeder(Cage cage, String? feederId) async {
    final updated = cage.copyWith(
      feederId: feederId,
      clearFeederId: feederId == null,
    );
    // Show success only after the remote assignment has actually been saved.
    await _repository?.assignFeeder(cage.id, feederId);
    state = [
      for (final current in state)
        if (current.id == cage.id)
          updated
        else if (feederId != null && current.feederId == feederId)
          current.copyWith(clearFeederId: true)
        else
          current,
    ];
  }

  void deleteCage(String id) {
    state = state.where((c) => c.id != id).toList();
    unawaited(_deleteRemoteCage(id));
  }

  void assignPig(String cageId, String pigRfid) {
    state = [
      for (final c in state)
        if (c.id == cageId && !c.assignedPigIds.contains(pigRfid))
          c.copyWith(assignedPigIds: [...c.assignedPigIds, pigRfid])
        else
          c,
    ];
    unawaited(_repository?.assignPig(cageId, pigRfid));
  }

  void unassignPig(String pigRfid) {
    state = [
      for (final c in state)
        c.copyWith(
          assignedPigIds: c.assignedPigIds
              .where((id) => id != pigRfid)
              .toList(),
        ),
    ];
    unawaited(_repository?.unassignPig(pigRfid));
  }

  Cage? findById(String id) {
    try {
      return state.firstWhere((c) => c.id == id);
    } catch (_) {
      return null;
    }
  }

  Future<void> _persistCage(Cage cage) async {
    final repository = _repository;
    if (repository == null) return;

    try {
      await repository.upsertCage(cage);
      lastSyncError = null;
    } catch (error) {
      lastSyncError = error;
    }
  }

  Future<void> _deleteRemoteCage(String id) async {
    final repository = _repository;
    if (repository == null) return;

    try {
      await repository.deleteCage(id);
      lastSyncError = null;
    } catch (error) {
      lastSyncError = error;
    }
  }
}

final supabaseCagesRepositoryProvider = Provider<SupabaseCagesRepository?>((
  ref,
) {
  final client = SupabaseConfig.client;
  if (client == null) return null;
  return SupabaseCagesRepository(client);
});

final cagesNotifierProvider = StateNotifierProvider<CagesNotifier, List<Cage>>(
  (ref) => CagesNotifier(ref.watch(supabaseCagesRepositoryProvider)),
);

final activeCagesCountProvider = Provider<int>((ref) {
  return ref.watch(cagesNotifierProvider).where((c) => c.occupancy > 0).length;
});
