import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/supabase_config.dart';
import '../domain/feeder_target.dart';

class FeederRepository {
  final SupabaseClient client;
  FeederRepository(this.client);

  Future<FeederSnapshot> fetchStatus(FeederTarget target) async {
    final device = await client
        .from('devices')
        .select()
        .eq('device_id', target.deviceId)
        .maybeSingle();
    // An old unresolved command takes precedence over the latest completed one.
    final active = await client
        .from('feed_commands')
        .select('status, created_at')
        .eq('device_id', target.deviceId)
        .inFilter('status', ['pending', 'processing'])
        .order('created_at')
        .limit(1);
    final rows = active.isNotEmpty
        ? active
        : await client
              .from('feed_commands')
              .select('status, created_at')
              .eq('device_id', target.deviceId)
              .order('created_at', ascending: false)
              .limit(1);
    final command = rows.isEmpty ? null : rows.first;
    var lastSeenAt = DateTime.tryParse(
      device?['last_seen_at']?.toString() ?? '',
    );
    if (target.number == 1 && lastSeenAt == null) {
      final sensor = await client
          .from('sensor_current')
          .select('updated_at')
          .eq('device_id', target.deviceId)
          .maybeSingle();
      lastSeenAt = DateTime.tryParse(sensor?['updated_at']?.toString() ?? '');
    }
    return FeederSnapshot(
      lastSeenAt: lastSeenAt,
      armed: device?['armed'] as bool?,
      calibrated: device?['calibrated'] as bool?,
      scaleMode: device?['scale_mode'] as String?,
      commandStatus: command?['status'] as String?,
      commandAt: DateTime.tryParse(command?['created_at']?.toString() ?? ''),
    );
  }

  Future<void> enqueue({
    required String cageId,
    String? expectedFeederId,
    int grams = 50,
    double durationSeconds = 5,
  }) async {
    if (client.auth.currentUser == null) {
      throw const FormatException('Sign in before sending a feeding command.');
    }
    // Use the saved cage assignment, including for scheduled feedings.
    final cage = await client
        .from('cages')
        .select('feeder_id')
        .eq('id', cageId)
        .single();
    final assignedId = cage['feeder_id'] as String?;
    final target = FeederTarget.fromId(assignedId);
    if (target == null) {
      throw const FormatException(
        'Assign this cage to Feeder 1, 2 or 3 first.',
      );
    }
    if (expectedFeederId != null &&
        FeederTarget.fromId(expectedFeederId)?.deviceId != target.deviceId) {
      throw const FormatException(
        'The feeder assignment changed. Refresh and try again.',
      );
    }
    if (!durationSeconds.isFinite ||
        durationSeconds < 1 ||
        durationSeconds > 30) {
      throw const FormatException('Duration must be from 1 to 30 seconds.');
    }
    final status = await fetchStatus(target);
    final reason = status.unavailableReason(target);
    if (reason != null) throw FormatException(reason);
    final timed = target.number == 2 && status.calibrated != true;
    if (target.usesWeight && !timed && (grams < 20 || grams > 2000)) {
      throw const FormatException('Enter an amount from 20 to 2000 grams.');
    }
    await client.from('feed_commands').insert({
      'device_id': target.deviceId,
      'cage_id': cageId,
      'feeder_id': assignedId,
      'action': 'feed',
      'status': 'pending',
      'grams': timed ? 0 : grams,
      'duration_seconds': durationSeconds,
    });
  }
}

final feederRepositoryProvider = Provider<FeederRepository?>((ref) {
  final client = SupabaseConfig.client;
  return client == null ? null : FeederRepository(client);
});

final feederStatusProvider = StreamProvider.autoDispose
    .family<FeederSnapshot, int>((ref, number) async* {
      final repository = ref.watch(feederRepositoryProvider);
      if (repository == null) {
        yield const FeederSnapshot();
        return;
      }
      final target = FeederTarget.all.firstWhere(
        (item) => item.number == number,
      );
      yield await repository.fetchStatus(target);
      yield* Stream.periodic(
        const Duration(seconds: 5),
      ).asyncMap((_) => repository.fetchStatus(target));
    });
