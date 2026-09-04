import 'package:supabase_flutter/supabase_flutter.dart';

import '../domain/health_guide_entry.dart';
import '../domain/health_reminder.dart';

/// Direct postgREST access to the health guide catalog and reminders.
///
/// No joins — reminder tiles resolve pig/cage/guide names in the UI
/// against the pigs/cages notifiers and the guide catalog, so the same
/// lookups work online and offline.
class SupabaseHealthRepository {
  SupabaseHealthRepository(this._client);

  final SupabaseClient _client;

  static const guidesTable = 'health_guides';
  static const remindersTable = 'health_reminders';

  Future<List<HealthGuideEntry>> fetchGuides() async {
    final rows = await _client.from(guidesTable).select().order('id');
    return rows
        .map((row) => HealthGuideEntry.fromRow(Map<String, dynamic>.from(row)))
        .toList();
  }

  Future<List<HealthReminder>> fetchReminders() async {
    final rows = await _client
        .from(remindersTable)
        .select()
        .order('reminder_date');
    return rows
        .map((row) => HealthReminder.fromJson(Map<String, dynamic>.from(row)))
        .toList();
  }

  Future<void> upsertReminder(HealthReminder reminder) async {
    // created_at is left to the server default so re-syncs never
    // rewrite the original creation time.
    final row = reminder.toJson()..remove('created_at');
    await _client.from(remindersTable).upsert(row, onConflict: 'id');
  }

  Future<void> deleteReminder(String id) async {
    await _client.from(remindersTable).delete().eq('id', id);
  }
}
