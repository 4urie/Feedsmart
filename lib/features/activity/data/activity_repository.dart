import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/supabase_config.dart';
import '../../auth/domain/app_user.dart';
import '../../auth/domain/user_role.dart';
import '../../auth/presentation/auth_providers.dart';

class HandoverLog {
  final String id;
  final String note;
  final String? cageId;
  final String? pigRfid;
  final String? createdByUsername;
  final String? createdByRole;
  final DateTime createdAt;

  const HandoverLog({
    required this.id,
    required this.note,
    required this.createdAt,
    this.cageId,
    this.pigRfid,
    this.createdByUsername,
    this.createdByRole,
  });

  factory HandoverLog.fromJson(Map<String, dynamic> json) {
    return HandoverLog(
      id: json['id'].toString(),
      note: (json['note'] as String?) ?? '',
      cageId: json['cage_id'] as String?,
      pigRfid: json['pig_rfid'] as String?,
      createdByUsername: json['created_by_username'] as String?,
      createdByRole: json['created_by_role'] as String?,
      createdAt:
          DateTime.tryParse((json['created_at'] ?? '').toString())?.toLocal() ??
          DateTime.now(),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'note': note,
    'cage_id': cageId,
    'pig_rfid': pigRfid,
    'created_by_username': createdByUsername,
    'created_by_role': createdByRole,
    'created_at': createdAt.toUtc().toIso8601String(),
  };
}

class ActivityLog {
  final String id;
  final String action;
  final String entityType;
  final String? entityId;
  final String? entityName;
  final String? actorUsername;
  final String? actorRole;
  final Map<String, dynamic> details;
  final DateTime createdAt;

  const ActivityLog({
    required this.id,
    required this.action,
    required this.entityType,
    required this.details,
    required this.createdAt,
    this.entityId,
    this.entityName,
    this.actorUsername,
    this.actorRole,
  });

  factory ActivityLog.fromJson(Map<String, dynamic> json) {
    return ActivityLog(
      id: json['id'].toString(),
      action: (json['action'] as String?) ?? '',
      entityType: (json['entity_type'] as String?) ?? '',
      entityId: json['entity_id'] as String?,
      entityName: json['entity_name'] as String?,
      actorUsername: json['actor_username'] as String?,
      actorRole: json['actor_role'] as String?,
      details: Map<String, dynamic>.from((json['details'] as Map?) ?? {}),
      createdAt:
          DateTime.tryParse((json['created_at'] ?? '').toString())?.toLocal() ??
          DateTime.now(),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'action': action,
    'entity_type': entityType,
    'entity_id': entityId,
    'entity_name': entityName,
    'actor_username': actorUsername,
    'actor_role': actorRole,
    'details': details,
    'created_at': createdAt.toUtc().toIso8601String(),
  };
}

class ActivityRepository {
  ActivityRepository(this._client, this._currentUser);

  final SupabaseClient? _client;
  final AppUser? _currentUser;

  static const _handoverKey = 'feedsmart_handover_logs';
  static const _activityKey = 'feedsmart_activity_logs';

  Future<List<HandoverLog>> fetchHandoverLogs({int limit = 100}) async {
    final client = _client;
    if (client != null) {
      final rows = await client
          .from('task_handover_logs')
          .select()
          .order('created_at', ascending: false)
          .limit(limit);

      return (rows as List<dynamic>)
          .map((row) => HandoverLog.fromJson(Map<String, dynamic>.from(row)))
          .toList();
    }

    final logs = await _readLocalList(
      _handoverKey,
      (json) => HandoverLog.fromJson(json),
    );
    return logs.take(limit).toList();
  }

  Future<List<ActivityLog>> fetchActivityLogs({int limit = 150}) async {
    final client = _client;
    if (client != null) {
      final rows = await client
          .from('audit_logs')
          .select()
          .order('created_at', ascending: false)
          .limit(limit);

      return (rows as List<dynamic>)
          .map((row) => ActivityLog.fromJson(Map<String, dynamic>.from(row)))
          .toList();
    }

    final logs = await _readLocalList(
      _activityKey,
      (json) => ActivityLog.fromJson(json),
    );
    return logs.take(limit).toList();
  }

  Future<void> addHandoverNote({
    required String note,
    String? cageId,
    String? pigRfid,
  }) async {
    final trimmed = note.trim();
    if (trimmed.isEmpty) return;

    final client = _client;
    if (client != null) {
      await client.from('task_handover_logs').insert({
        'note': trimmed,
        'cage_id': _blankToNull(cageId),
        'pig_rfid': _blankToNull(pigRfid),
      });
      return;
    }

    final log = HandoverLog(
      id: 'handover_${DateTime.now().microsecondsSinceEpoch}',
      note: trimmed,
      cageId: _blankToNull(cageId),
      pigRfid: _blankToNull(pigRfid),
      createdByUsername: _currentUser?.username ?? 'local user',
      createdByRole: _currentUser?.role.storageKey ?? 'caretaker',
      createdAt: DateTime.now(),
    );
    final logs = await _readLocalList(
      _handoverKey,
      (json) => HandoverLog.fromJson(json),
    );
    await _writeLocalList(
      _handoverKey,
      [log, ...logs].take(100).map((entry) => entry.toJson()).toList(),
    );
  }

  Future<void> recordAudit({
    required String action,
    required String entityType,
    String? entityId,
    String? entityName,
    Map<String, dynamic> details = const {},
  }) async {
    final client = _client;
    if (client != null) {
      await client.rpc(
        'write_audit_log',
        params: {
          'p_action': action,
          'p_entity_type': entityType,
          'p_entity_id': entityId,
          'p_entity_name': entityName,
          'p_details': details,
        },
      );
      return;
    }

    final log = ActivityLog(
      id: 'activity_${DateTime.now().microsecondsSinceEpoch}',
      action: action,
      entityType: entityType,
      entityId: entityId,
      entityName: entityName,
      actorUsername: _currentUser?.username ?? 'local user',
      actorRole: _currentUser?.role.storageKey ?? 'caretaker',
      details: details,
      createdAt: DateTime.now(),
    );
    final logs = await _readLocalList(
      _activityKey,
      (json) => ActivityLog.fromJson(json),
    );
    await _writeLocalList(
      _activityKey,
      [log, ...logs].take(150).map((entry) => entry.toJson()).toList(),
    );
  }

  String? _blankToNull(String? value) {
    final trimmed = value?.trim();
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  }

  Future<List<T>> _readLocalList<T>(
    String key,
    T Function(Map<String, dynamic>) fromJson,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(key);
    if (raw == null) return const [];

    try {
      final decoded = jsonDecode(raw) as List<dynamic>;
      return decoded
          .whereType<Map>()
          .map((entry) => fromJson(Map<String, dynamic>.from(entry)))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> _writeLocalList(
    String key,
    List<Map<String, dynamic>> rows,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(key, jsonEncode(rows));
  }
}

final activityRepositoryProvider = Provider<ActivityRepository>((ref) {
  return ActivityRepository(
    SupabaseConfig.client,
    ref.watch(currentUserProvider),
  );
});

final handoverLogsProvider = FutureProvider<List<HandoverLog>>((ref) {
  return ref.watch(activityRepositoryProvider).fetchHandoverLogs();
});

final activityLogsProvider = FutureProvider<List<ActivityLog>>((ref) {
  return ref.watch(activityRepositoryProvider).fetchActivityLogs();
});
