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
    final records = <HealthReminder>[];
    for (var start = 0; ; start += 500) {
      final rows = await _client
          .from(remindersTable)
          .select()
          .order('id')
          .range(start, start + 499);
      records.addAll(
        rows.map(
          (row) => HealthReminder.fromJson(Map<String, dynamic>.from(row)),
        ),
      );
      if (rows.length < 500) break;
    }
    return records..sort((a, b) => a.reminderDate.compareTo(b.reminderDate));
  }

  Future<void> upsertReminder(HealthReminder reminder) async {
    // created_at is left to the server default so re-syncs never
    // rewrite the original creation time.
    final row = reminder.toJson()..remove('created_at');
    if (reminder.status != HealthReminderStatus.upcoming) {
      final updated = await _client
          .from(remindersTable)
          .update(row)
          .eq('id', reminder.id)
          .select('id');
      if (updated.isEmpty) throw StateError('Reminder is no longer available');
    } else {
      await _client.from(remindersTable).upsert(row, onConflict: 'id');
    }
  }

  Future<void> deleteReminder(String id) async {
    await _client.from(remindersTable).delete().eq('id', id);
  }
}
