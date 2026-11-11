import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/supabase_config.dart';
import '../../../models/pig.dart';
import '../../../models/weight_entry.dart';
import '../../../services/mock_iot_service.dart';
import 'supabase_pigs_repository.dart';

/// Pig list seeded from MockIotService, then synced with Supabase when
/// SUPABASE_URL and SUPABASE_ANON_KEY are provided through dart-define.
///
/// CRUD updates the UI immediately and persists the change remotely.
class PigsNotifier extends StateNotifier<List<Pig>> {
  PigsNotifier(super.initial, this._repository) {
    unawaited(_repository == null ? _loadLocalArchives() : loadRemotePigs());
  }

  final SupabasePigsRepository? _repository;
  Object? lastSyncError;

  Future<void> loadRemotePigs() async {
    final repository = _repository;
    if (repository == null) return;

    try {
      final remotePigs = await repository.fetchPigs();
      if (mounted) state = remotePigs;
      lastSyncError = null;
    } catch (error) {
      lastSyncError = error;
    }
  }

  static const _localPigsKey = 'feedsmart_pigs_v1';

  Future<void> _loadLocalArchives() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_localPigsKey);
    if (raw == null || !mounted) return;
    try {
      final rows = jsonDecode(raw) as List;
      state = rows
          .map(
            (row) => SupabasePigsRepository.pigFromRow(
              Map<String, dynamic>.from(row as Map),
            ),
          )
          .toList();
    } on FormatException {
      return;
    } on TypeError {
      return;
    }
  }

  Future<void> _saveLocalArchives(List<Pig> pigs) async {
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setString(
      _localPigsKey,
      jsonEncode(pigs.map(SupabasePigsRepository.pigToRow).toList()),
    )) {
      throw StateError('Could not save pig changes.');
    }
  }

  Future<void> setArchive(
    Pig pig, {
    PigArchiveReason? reason,
    DateTime? date,
    String notes = '',
  }) async {
    final updated = reason == null
        ? pig.copyWith(clearArchive: true, clearCageId: true)
        : pig.copyWith(
            archiveReason: reason,
            archivedAt: date,
            archiveNotes: notes,
            clearCageId: true,
          );
    final next = [
      for (final p in state)
        if (p.rfid == pig.rfid) updated else p,
    ];
    if (_repository != null) {
      await _repository.upsertPig(updated);
    } else {
      await _saveLocalArchives(next);
    }
    if (mounted) state = next;
  }

  Future<void> deletePigPermanently(String rfid) async {
    final next = state.where((p) => p.rfid != rfid).toList();
    if (_repository != null) {
      await _repository.deletePig(rfid);
    } else {
      await _saveLocalArchives(next);
    }
    if (mounted) state = next;
  }

  void addPig(Pig pig) {
    state = [...state, pig];
    unawaited(_persistPig(pig));
  }

  void updatePig(Pig updated) {
    state = [
      for (final p in state)
        if (p.rfid == updated.rfid) updated else p,
    ];
    unawaited(_persistPig(updated));
  }

  /// Persist before reporting success for a stage-based cage assignment.
  Future<void> savePig(Pig pig, {required bool editing}) async {
    final next = editing
        ? [
            for (final current in state)
              if (current.rfid == pig.rfid) pig else current,
          ]
        : [...state, pig];
    if (editing && !state.any((current) => current.rfid == pig.rfid)) {
      throw StateError('Pig not found. Refresh and try again.');
    }
    if (!editing && state.any((current) => current.rfid == pig.rfid)) {
      throw StateError('QR ID already exists.');
    }
    if (_repository != null) {
      await _repository.upsertPig(pig);
    } else {
      await _saveLocalArchives(next);
    }
    if (mounted) state = next;
  }

  void addWeightRecord(String rfid, WeightEntry entry) {
    final pig = findByRfid(rfid);
    if (pig == null) return;

    final history = [...pig.weightHistory, entry]
      ..sort((a, b) => a.date.compareTo(b.date));
    final updated = pig.copyWith(
      weightKg: history.last.weightKg,
      weightHistory: history,
    );
    updatePig(updated);
  }

  void importWeightSession(Map<String, WeightEntry> sessionEntries) {
    if (sessionEntries.isEmpty) return;

    final updatedPigs = <Pig>[];
    state = [
      for (final pig in state)
        _applySessionEntry(pig, sessionEntries, updatedPigs),
    ];

    for (final pig in updatedPigs) {
      unawaited(_persistPig(pig));
    }
  }

  void deletePig(String rfid) {
    state = state.where((p) => p.rfid != rfid).toList();
    unawaited(_deleteRemotePig(rfid));
  }

  /// Assigns a pig to a cage (clears previous cage assignment).
  void assignToCage(String rfid, String cageId) {
    state = [
      for (final p in state)
        if (p.rfid == rfid) p.copyWith(cageId: cageId) else p,
    ];
    final pig = findByRfid(rfid);
    if (pig != null) {
      unawaited(_persistPig(pig));
    }
  }

  /// Removes a pig from its current cage.
  void removeFromCage(String rfid) {
    state = [
      for (final p in state)
        if (p.rfid == rfid) p.copyWith(clearCageId: true) else p,
    ];
    final pig = findByRfid(rfid);
    if (pig != null) {
      unawaited(_persistPig(pig));
    }
  }

  Pig? findByRfid(String rfid) {
    try {
      return state.firstWhere((p) => p.rfid == rfid);
    } catch (_) {
      return null;
    }
  }

  Pig _withWeightRecord(Pig pig, WeightEntry entry) {
    final history = [...pig.weightHistory, entry]
      ..sort((a, b) => a.date.compareTo(b.date));
    return pig.copyWith(
      weightKg: history.last.weightKg,
      weightHistory: history,
    );
  }

  Pig _applySessionEntry(
    Pig pig,
    Map<String, WeightEntry> sessionEntries,
    List<Pig> updatedPigs,
  ) {
    final entry = sessionEntries[pig.rfid];
    if (entry == null) return pig;

    final updated = _withWeightRecord(pig, entry);
    updatedPigs.add(updated);
    return updated;
  }

  Future<void> _persistPig(Pig pig) async {
    final repository = _repository;
    if (repository == null) {
      await _saveLocalArchives(state);
      return;
    }

    try {
      await repository.upsertPig(pig);
      lastSyncError = null;
    } catch (error) {
      lastSyncError = error;
    }
  }

  Future<void> _deleteRemotePig(String rfid) async {
    final repository = _repository;
    if (repository == null) return;

    try {
      await repository.deletePig(rfid);
      lastSyncError = null;
    } catch (error) {
      lastSyncError = error;
    }
  }
}

final supabasePigsRepositoryProvider = Provider<SupabasePigsRepository?>((ref) {
  final client = SupabaseConfig.client;
  if (client == null) return null;
  return SupabasePigsRepository(client);
});

final pigsNotifierProvider = StateNotifierProvider<PigsNotifier, List<Pig>>((
  ref,
) {
  return PigsNotifier(
    ref.watch(supabasePigsRepositoryProvider) == null
        ? MockIotService.instance.pigs
        : [],
    ref.watch(supabasePigsRepositoryProvider),
  );
});
