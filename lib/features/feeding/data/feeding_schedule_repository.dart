import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/supabase_config.dart';
import '../../../models/feeding_schedule.dart';

class FeedingScheduleRepository {
  final SupabaseClient client;
  FeedingScheduleRepository(this.client);
  final _writing = <String>{};

  Future<void> _write(String id, Future<void> Function() action) async {
    if (!_writing.add(id)) {
      throw const FormatException('This schedule is already being saved.');
    }
    try {
      await action();
    } finally {
      _writing.remove(id);
    }
  }

  Future<List<FeedingSchedule>> fetch() async {
    final rows = await client
        .from('feeding_schedules')
        .select()
        .order('hour')
        .order('minute')
        .timeout(const Duration(seconds: 10));
    return rows
        .map(
          (row) => FeedingSchedule(
            id: row['id'] as String,
            name: row['name'] as String,
            cageId: row['cage_id'] as String,
            hour: (row['hour'] as num).toInt(),
            minute: (row['minute'] as num).toInt(),
            grams: (row['grams'] as num).toInt(),
            durationSeconds: 30,
            enabled: row['enabled'] == true,
            lastTriggeredAt: DateTime.tryParse(
              '${row['last_triggered_at']}',
            )?.toLocal(),
            lastAttemptedAt: DateTime.tryParse('${row['last_attempted_at']}'),
            lastRunStatus: row['last_run_status'] as String?,
            lastRunReason: row['last_run_reason'] as String?,
          ),
        )
        .toList();
  }

  Future<void> save(FeedingSchedule schedule) async {
    if (schedule.grams < 20) {
      throw const FormatException('Enter at least 20 grams per portion.');
    }
    await _write(schedule.id, () async {
      await client.rpc(
        'save_feeding_schedule',
        params: {
          'p_id': schedule.id,
          'p_name': schedule.name,
          'p_cage_id': schedule.cageId,
          'p_hour': schedule.hour,
          'p_minute': schedule.minute,
          'p_grams': schedule.grams,
          'p_enabled': schedule.enabled,
        },
      );
    });
  }

  Future<void> delete(String id) => _write(id, () async {
    await client.rpc('delete_feeding_schedule', params: {'p_id': id});
  });
}

final feedingScheduleRepositoryProvider = Provider<FeedingScheduleRepository?>((
  ref,
) {
  final client = SupabaseConfig.client;
  return client == null ? null : FeedingScheduleRepository(client);
});
