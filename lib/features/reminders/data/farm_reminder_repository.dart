import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// A durable outbox per account; cloud rows are shared by this single-farm app.
/// Only explicit user edits overwrite existing remote occurrences.
class FarmReminderRepository {
  FarmReminderRepository(
    this.scope,
    this.client, {
    this.completionOnly = false,
    this.requestTimeout = const Duration(seconds: 10),
  });
  final bool completionOnly;
  final String scope;
  final SupabaseClient? client;
  final Duration requestTimeout;
  Map<String, Map<String, dynamic>> rows = {};
  Map<String, bool> pending = {};
  String get _key => 'farm_reminders_v1_$scope';

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null) return;
    final data = jsonDecode(raw) as Map<String, dynamic>;
    rows = (data['rows'] as Map<String, dynamic>).map(
      (k, v) => MapEntry(k, Map<String, dynamic>.from(v)),
    );
    pending = Map<String, bool>.from(data['pending']);
  }

  Future<void> persist() async {
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setString(
      _key,
      jsonEncode({'rows': rows, 'pending': pending}),
    )) {
      throw StateError('Device storage could not save reminders.');
    }
  }

  Future<void> put(
    String kind,
    Map<String, dynamic> payload, {
    bool explicit = true,
  }) async {
    final key = '$kind:${payload['id']}';
    final row = {'id': key, 'kind': kind, 'payload': payload};
    final previous = rows[key]?['payload'];
    if (previous is Map && mapEquals(previous, payload)) return;
    rows[key] = row;
    pending[key] = explicit || pending[key] == true;
  }

  Future<void> sync() async {
    final remote = client;
    if (remote == null) return;
    for (final explicit in [false, true]) {
      final keys = pending.entries
          .where((e) => e.value == explicit)
          .map((e) => e.key)
          .toList();
      for (var start = 0; start < keys.length; start += 200) {
        final batch = keys.skip(start).take(200).toList();
        if (completionOnly) {
          for (final key in batch) {
            final updated = await remote
                .from('farm_reminder_records')
                .update({'payload': rows[key]!['payload']})
                .eq('id', key)
                .select('id')
                .timeout(requestTimeout);
            if (updated.isEmpty) throw StateError('Reminder not available');
          }
        } else {
          await remote
              .from('farm_reminder_records')
              .upsert(
                batch.map((key) => rows[key]!).toList(),
                onConflict: 'id',
                ignoreDuplicates: !explicit,
              )
              .timeout(requestTimeout);
        }
        for (final key in batch) {
          pending.remove(key);
        }
        await persist();
      }
    }
    // Page to avoid silently losing records at the PostgREST row limit.
    final fetched = <String, Map<String, dynamic>>{};
    for (var start = 0; ; start += 500) {
      final page = await remote
          .from('farm_reminder_records')
          .select()
          .order('id')
          .range(start, start + 499)
          .timeout(requestTimeout);
      for (final row in page) {
        fetched[row['id'] as String] = row;
      }
      if (page.length < 500) break;
    }
    rows = fetched;
    await persist();
  }
}
