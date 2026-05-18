import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/supabase_config.dart';
import '../../../models/pig.dart';
import '../../../services/mock_iot_service.dart';
import 'supabase_pigs_repository.dart';

/// Pig list seeded from MockIotService, then synced with Supabase when
/// SUPABASE_URL and SUPABASE_ANON_KEY are provided through dart-define.
///
/// CRUD updates the UI immediately and persists the change remotely.
class PigsNotifier extends StateNotifier<List<Pig>> {
  PigsNotifier(super.initial, this._repository) {
    unawaited(loadRemotePigs());
  }

  final SupabasePigsRepository? _repository;
  Object? lastSyncError;

  Future<void> loadRemotePigs() async {
    final repository = _repository;
    if (repository == null) return;

    try {
      final remotePigs = await repository.fetchPigs();
      if (remotePigs.isNotEmpty) {
        state = remotePigs;
      }
      lastSyncError = null;
    } catch (error) {
      lastSyncError = error;
    }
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

  Future<void> _persistPig(Pig pig) async {
    final repository = _repository;
    if (repository == null) return;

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

final pigsNotifierProvider =
    StateNotifierProvider<PigsNotifier, List<Pig>>((ref) {
  return PigsNotifier(
    MockIotService.instance.pigs,
    ref.watch(supabasePigsRepositoryProvider),
  );
});
