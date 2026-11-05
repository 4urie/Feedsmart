import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/supabase_config.dart';
import '../domain/cage.dart';
import 'supabase_cages_repository.dart';
import '../../feeding/domain/feeder_target.dart';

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
  CagesNotifier(this._repository)
    : super(_repository == null ? _seedCages() : []) {
    _initialLoad = _repository == null
        ? _loadLocalAssignments()
        : loadRemoteCages();
  }

  static const _localAssignmentsKey = 'feedsmart_cage_feeder_assignments';
  static const _localPigAssignmentsKey = 'feedsmart_cage_pig_assignments';
  final SupabaseCagesRepository? _repository;
  late final Future<void> _initialLoad;
  Object? lastSyncError;
  bool remoteLoadComplete = false;

  Future<void> loadRemoteCages() async {
    final repository = _repository;
    if (repository == null) return;

    try {
      final remoteCages = await repository.fetchCages();
      lastSyncError = null;
      remoteLoadComplete = true;
      if (mounted) state = remoteCages;
    } catch (error) {
      lastSyncError = error;
      remoteLoadComplete = true;
      if (mounted) state = [];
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
    await _initialLoad;
    final currentCage = findById(cage.id) ?? cage;
    final updated = currentCage.copyWith(
      feederId: feederId,
      clearFeederId: feederId == null,
    );
    // Show success only after the remote assignment has actually been saved.
    if (_repository != null) {
      await _repository.assignFeeder(cage.id, feederId);
    }
    final updatedCages = [
      for (final current in state)
        if (current.id == cage.id)
          updated
        else if (feederId != null &&
            (current.feederId == feederId ||
                (FeederTarget.fromId(feederId) != null &&
                    FeederTarget.fromId(current.feederId)?.deviceId ==
                        FeederTarget.fromId(feederId)?.deviceId)))
          current.copyWith(clearFeederId: true)
        else
          current,
    ];
    if (_repository == null) {
      final preferences = await SharedPreferences.getInstance();
      final saved = await preferences.setString(
        _localAssignmentsKey,
        jsonEncode({
          for (final current in updatedCages) current.id: current.feederId,
        }),
      );
      if (!saved) {
        throw StateError('Could not save feeder assignments locally.');
      }
    }
    state = updatedCages;
  }

  Future<void> _loadLocalAssignments() async {
    final preferences = await SharedPreferences.getInstance();
    final pigAssignments = preferences.getString(_localPigAssignmentsKey);
    if (pigAssignments != null) {
      try {
        final assignments = Map<String, dynamic>.from(
          jsonDecode(pigAssignments) as Map,
        );
        if (!mounted) return;
        state = [
          for (final cage in state)
            cage.copyWith(
              assignedPigIds: (assignments[cage.id] as List? ?? [])
                  .whereType<String>()
                  .toList(),
            ),
        ];
      } on FormatException {
        /* Keep demo defaults. */
      } on TypeError {
        /* Keep demo defaults. */
      }
    }
    final saved = preferences.getString(_localAssignmentsKey);
    if (saved == null) return;
    try {
      final assignments = jsonDecode(saved) as Map<String, dynamic>;
      if (!mounted) return;
      state = [
        for (final cage in state)
          if (assignments.containsKey(cage.id))
            cage.copyWith(
              feederId: assignments[cage.id] as String?,
              clearFeederId: assignments[cage.id] == null,
            )
          else
            cage,
      ];
    } on FormatException {
      // Keep demo defaults if locally saved data is corrupt.
    } on TypeError {
      // Keep demo defaults if locally saved data has an unexpected shape.
    }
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
    if (_repository == null) {
      unawaited(_savePigAssignments());
    } else {
      unawaited(_repository.assignPig(cageId, pigRfid));
    }
  }

  void unassignPig(String pigRfid, {bool persist = true}) {
    state = [
      for (final c in state)
        c.copyWith(
          assignedPigIds: c.assignedPigIds
              .where((id) => id != pigRfid)
              .toList(),
        ),
    ];
    if (_repository == null) {
      unawaited(_savePigAssignments());
    } else if (persist) {
      unawaited(_repository.unassignPig(pigRfid));
    }
  }

  Future<void> _savePigAssignments() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _localPigAssignmentsKey,
      jsonEncode({for (final cage in state) cage.id: cage.assignedPigIds}),
    );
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
