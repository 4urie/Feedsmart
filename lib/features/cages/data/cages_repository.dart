import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/supabase_config.dart';
import '../domain/cage.dart';
import 'supabase_cages_repository.dart';
import '../../feeding/domain/feeder_target.dart';
import '../../iot/iot_providers.dart';

List<Cage> _seedCages() => [
  const Cage(
    id: 'cage1',
    name: 'Cage 1 - Growers',
    feederId: 'feeder_2',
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
    feederId: 'feeder_3',
    capacity: 8,
    assignedPigIds: ['RFID002', 'RFID004'],
    feedConsumedGrams: 600,
    waterConsumedMl: 1900,
    dailyFeedTargetGrams: 1200,
    dailyWaterTargetMl: 3000,
  ),
  const Cage(
    id: 'cage3',
    name: 'Cage 3 - Finishers',
    feederId: 'feeder1',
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
  CagesNotifier(this._repository, {this.isFeeding})
    : super(_repository == null ? _seedCages() : []) {
    _initialLoad = _repository == null
        ? _loadLocalAssignments()
        : loadRemoteCages();
  }

  static const _archiveKey = 'feedsmart_cage_archives';
  static const _localAssignmentsKey = 'feedsmart_cage_feeder_assignments';
  static const _localPigAssignmentsKey = 'feedsmart_cage_pig_assignments';
  final SupabaseCagesRepository? _repository;
  final bool Function()? isFeeding;
  late final Future<void> _initialLoad;
  Future<void> get ready => _initialLoad;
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

  Future<void> setArchived(
    String id, {
    required bool archived,
    String reason = '',
  }) async {
    await _initialLoad;
    final cage = findById(id);
    if (cage == null) {
      throw StateError('Cage not found. Refresh and try again.');
    }
    if (cage.isArchived == archived) return;
    final trimmed = reason.trim();
    if (archived) {
      if (trimmed.isEmpty || trimmed.length > 500) {
        throw StateError('Enter an archive reason of 1 to 500 characters.');
      }
      if (!cage.isEmpty) {
        throw StateError('Move all pigs out before archiving.');
      }
      if (cage.feederId != null) {
        throw StateError('Unassign the feeder before archiving.');
      }
    }
    final prefs = await SharedPreferences.getInstance();
    if (archived) {
      if (_repository == null && isFeeding?.call() == true) {
        throw StateError(
          'Wait for the current feeding to finish before archiving.',
        );
      }
      final schedules =
          jsonDecode(prefs.getString('feedsmart_feeding_schedules') ?? '[]')
              as List;
      if (schedules.any((s) => s['cageId'] == id && s['enabled'] == true)) {
        throw StateError(
          'Disable feeding schedules for this cage before archiving.',
        );
      }
    }
    final updated = _repository != null
        ? await _repository.setArchived(cage, archived, trimmed)
        : cage.copyWith(
            isArchived: archived,
            archiveReason: archived ? trimmed : null,
            archivedAt: archived ? DateTime.now() : null,
          );
    if (_repository == null) {
      final records =
          jsonDecode(prefs.getString(_archiveKey) ?? '{}')
              as Map<String, dynamic>;
      records[id] = {
        'isArchived': updated.isArchived,
        'reason': updated.archiveReason,
        'at': updated.archivedAt?.toIso8601String(),
      };
      if (!await prefs.setString(_archiveKey, jsonEncode(records))) {
        throw StateError('Could not save the cage archive. Try again.');
      }
    }
    if (mounted) {
      state = [
        for (final c in state)
          if (c.id == id) updated else c,
      ];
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
    if (currentCage.isArchived) {
      throw StateError('Restore this cage before assigning a feeder.');
    }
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
    try {
      final records =
          jsonDecode(preferences.getString(_archiveKey) ?? '{}')
              as Map<String, dynamic>;
      state = [
        for (final c in state)
          if (records[c.id] is Map)
            c.copyWith(
              isArchived: records[c.id]['isArchived'] == true,
              archiveReason: records[c.id]['reason'] as String?,
              archivedAt: DateTime.tryParse(
                records[c.id]['at'] as String? ?? '',
              ),
            )
          else
            c,
      ];
    } on FormatException {
      /* Keep existing state. */
    } on TypeError {
      /* Keep existing state. */
    }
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

  void assignPig(String cageId, String pigRfid, {bool persist = true}) {
    final target = findById(cageId);
    if (target == null) {
      throw StateError('Cage not found. Refresh and try again.');
    }
    if (target.isArchived) {
      throw StateError('Restore this cage before assigning pigs.');
    }
    state = [
      for (final c in state)
        if (c.id == cageId)
          c.copyWith(
            assignedPigIds: [
              ...c.assignedPigIds.where((id) => id != pigRfid),
              pigRfid,
            ],
          )
        else if (c.assignedPigIds.contains(pigRfid))
          c.copyWith(
            assignedPigIds: c.assignedPigIds
                .where((id) => id != pigRfid)
                .toList(),
          )
        else
          c,
    ];
    if (_repository == null) {
      unawaited(_savePigAssignments());
    } else if (persist) {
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
  (ref) => CagesNotifier(
    ref.watch(supabaseCagesRepositoryProvider),
    isFeeding: () => ref.read(mockIotServiceProvider).feederMotorOn,
  ),
);

final activeCagesCountProvider = Provider<int>((ref) {
  return ref
      .watch(cagesNotifierProvider)
      .where((c) => !c.isArchived && c.occupancy > 0)
      .length;
});

final activeCagesProvider = Provider<List<Cage>>(
  (ref) =>
      ref.watch(cagesNotifierProvider).where((c) => !c.isArchived).toList(),
);
