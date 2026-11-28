import '../../auth/domain/user_role.dart';
import '../../auth/presentation/auth_providers.dart';
import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/supabase_config.dart';
import '../../activity/data/activity_repository.dart';
import '../domain/health_guide_entry.dart';
import '../domain/health_reminder.dart';
import 'health_guide_seed.dart';
import 'supabase_health_repository.dart';

/// Local (offline) persistence for health reminders, using the same
/// SharedPreferences JSON-list convention as ActivityRepository.
class HealthRepository {
  static const _remindersKey = 'feedsmart_health_reminders';

  Future<List<HealthReminder>> readLocalReminders() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_remindersKey);
    if (raw == null) return const [];

    try {
      final decoded = jsonDecode(raw) as List<dynamic>;
      return decoded
          .whereType<Map>()
          .map(
            (entry) =>
                HealthReminder.fromJson(Map<String, dynamic>.from(entry)),
          )
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> writeLocalReminders(List<HealthReminder> reminders) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _remindersKey,
      jsonEncode(reminders.map((r) => r.toJson()).toList()),
    );
  }
}

/// Health reminders: optimistic local state with Supabase sync when
/// configured, seeded from SharedPreferences so the first frame renders
/// instantly. Every mutation is audited through ActivityRepository
/// (database audit triggers online, local activity store offline).
class HealthRemindersNotifier extends StateNotifier<List<HealthReminder>> {
  HealthRemindersNotifier(
    super.initial,
    this._supabaseRepository,
    this._localRepository,
    this._activityRepository, {
    this.canManage,
  }) {
    unawaited(_loadAll());
  }

  final SupabaseHealthRepository? _supabaseRepository;
  final HealthRepository _localRepository;
  final ActivityRepository _activityRepository;
  final bool Function()? canManage;
  Object? lastSyncError;

  Future<void> _loadAll() async {
    final local = await _localRepository.readLocalReminders();
    if (mounted && local.isNotEmpty) state = local;

    final repository = _supabaseRepository;
    if (repository == null) return;

    try {
      final remote = await repository.fetchReminders();
      // Mirror PigsNotifier semantics: never wipe local data with an
      // empty remote result.
      if (remote.isNotEmpty) {
        state = remote;
        await _localRepository.writeLocalReminders(remote);
      }
      lastSyncError = null;
    } catch (error) {
      lastSyncError = error;
    }
  }

  void addReminder(HealthReminder reminder) {
    if (canManage != null && !canManage!()) return;
    state = [...state, reminder];
    unawaited(_persist(reminder, action: 'create_health_reminder'));
  }

  void updateReminder(HealthReminder updated) {
    if (canManage != null && !canManage!()) return;
    if (findById(updated.id)?.completedAt != null) return;
    state = [
      for (final r in state)
        if (r.id == updated.id) updated else r,
    ];
    unawaited(_persist(updated, action: 'update_health_reminder'));
  }

  void completeReminder(
    String id, {
    String? notes,
    DateTime? date,
    String product = '',
    String dosage = '',
    String observations = '',
  }) {
    final existing = findById(id);
    if (existing == null || existing.completedAt != null) return;
    final completed = existing.copyWith(
      status: HealthReminderStatus.completed,
      notes: _mergedNotes(existing.notes, notes),
      completedAt: date ?? DateTime.now(),
      product: product,
      dosage: dosage,
      observations: observations,
    );
    state = [
      for (final r in state)
        if (r.id == id) completed else r,
    ];
    unawaited(_persist(completed, action: 'complete_health_reminder'));
  }

  void skipReminder(String id, {String? notes}) {
    final existing = findById(id);
    if (existing == null || existing.completedAt != null) return;
    final skipped = existing.copyWith(
      status: HealthReminderStatus.skipped,
      notes: _mergedNotes(existing.notes, notes),
    );
    state = [
      for (final r in state)
        if (r.id == id) skipped else r,
    ];
    unawaited(_persist(skipped, action: 'skip_health_reminder'));
  }

  /// "Dismiss" — removes the reminder entirely.
  void deleteReminder(String id) {
    if (canManage != null && !canManage!()) return;
    final existing = findById(id);
    if (existing == null || existing.completedAt != null) return;
    state = state.where((r) => r.id != id).toList();
    unawaited(_deleteRemote(id));
    unawaited(_localRepository.writeLocalReminders(state));
    unawaited(_audit('delete_health_reminder', existing));
  }

  HealthReminder? findById(String id) {
    try {
      return state.firstWhere((r) => r.id == id);
    } catch (_) {
      return null;
    }
  }

  Future<void> _persist(
    HealthReminder reminder, {
    required String action,
  }) async {
    final repository = _supabaseRepository;
    if (repository != null) {
      try {
        await repository.upsertReminder(reminder);
        lastSyncError = null;
      } catch (error) {
        lastSyncError = error;
      }
    }
    await _localRepository.writeLocalReminders(state);
    await _audit(action, reminder);
  }

  Future<void> _deleteRemote(String id) async {
    final repository = _supabaseRepository;
    if (repository == null) return;

    try {
      await repository.deleteReminder(id);
      lastSyncError = null;
    } catch (error) {
      lastSyncError = error;
    }
  }

  Future<void> _audit(String action, HealthReminder reminder) {
    return _activityRepository.recordAudit(
      action: action,
      entityType: 'health_reminder',
      entityId: reminder.id,
      details: {
        'pig_rfid': reminder.pigRfid,
        'cage_id': reminder.cageId,
        'health_guide_id': reminder.guideId,
        'reminder_date': reminder.reminderDate.toIso8601String(),
        'status': reminder.status.name,
      },
    );
  }

  String _mergedNotes(String existing, String? added) {
    final trimmed = added?.trim() ?? '';
    if (trimmed.isEmpty) return existing;
    return existing.isEmpty ? trimmed : '$existing\n$trimmed';
  }
}

final supabaseHealthRepositoryProvider = Provider<SupabaseHealthRepository?>((
  ref,
) {
  final client = SupabaseConfig.client;
  if (client == null) return null;
  return SupabaseHealthRepository(client);
});

/// Guide catalog: the bundled seed list when Supabase is unconfigured or
/// the fetch fails/returns empty; the database catalog otherwise.
final healthGuideCatalogProvider = FutureProvider<List<HealthGuideEntry>>((
  ref,
) async {
  final repository = ref.watch(supabaseHealthRepositoryProvider);
  if (repository == null) return seedHealthGuideCatalog;

  try {
    final remote = await repository.fetchGuides();
    if (remote.isNotEmpty) return remote;
  } catch (_) {
    // Fall back to the bundled catalog when the fetch fails.
  }
  return seedHealthGuideCatalog;
});

final healthRemindersNotifierProvider =
    StateNotifierProvider<HealthRemindersNotifier, List<HealthReminder>>((ref) {
      return HealthRemindersNotifier(
        const [],
        ref.watch(supabaseHealthRepositoryProvider),
        HealthRepository(),
        ref.watch(activityRepositoryProvider),
        canManage: () => ref.read(currentUserProvider)?.role == UserRole.admin,
      );
    });
