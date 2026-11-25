import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/supabase_config.dart';
import '../domain/feeder_target.dart';

class FeederRepository {
  static int _nextSubscription = 0;
  final SupabaseClient client;
  FeederRepository(this.client);

  Future<Map<String, dynamic>?> emptyStatus(String deviceId) async {
    final result = await client
        .rpc('get_feeder_empty', params: {'p_device_id': deviceId})
        .timeout(const Duration(seconds: 5));
    return result == null ? null : Map<String, dynamic>.from(result as Map);
  }

  Future<void> requestEmpty(String cageId, String deviceId, bool start) async {
    await client
        .rpc(
          'request_feeder_empty',
          params: {
            'p_cage_id': cageId,
            'p_device_id': deviceId,
            'p_start': start,
          },
        )
        .timeout(const Duration(seconds: 5));
  }

  /// Notifications trigger a fresh read, including command readiness checks.
  Stream<void> watchChanges(FeederTarget target) {
    late StreamController<void> events;
    RealtimeChannel? channel;
    RealtimeChannel? controlChannel;
    events = StreamController<void>(
      onListen: () {
        channel = client.channel(
          'feeder-status-${target.deviceId}-${_nextSubscription++}',
        );
        for (final table in ['devices', 'feed_commands']) {
          channel!.onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: table,
            filter: PostgresChangeFilter(
              type: PostgresChangeFilterType.eq,
              column: 'device_id',
              value: target.deviceId,
            ),
            callback: (_) {
              if (!events.isClosed) events.add(null);
            },
          );
        }
        channel!.subscribe((status, error) {
          // Resync after joining/rejoining; fallback reads cover socket outages.
          if (!events.isClosed) events.add(null);
        });
        // A missing optional control migration must not break heartbeat updates.
        controlChannel = client.channel(
          'feeder-control-${target.deviceId}-${_nextSubscription++}',
        );
        controlChannel!
            .onPostgresChanges(
              event: PostgresChangeEvent.all,
              schema: 'public',
              table: 'feeder_control_requests',
              filter: PostgresChangeFilter(
                type: PostgresChangeFilterType.eq,
                column: 'device_id',
                value: target.deviceId,
              ),
              callback: (_) {
                if (!events.isClosed) events.add(null);
              },
            )
            .subscribe((status, error) {
              if (!events.isClosed) events.add(null);
            });
      },
      onCancel: () async {
        if (channel != null) await client.removeChannel(channel!);
        if (controlChannel != null) await client.removeChannel(controlChannel!);
      },
    );
    return events.stream;
  }

  Stream<FeederSnapshot> watchStatus(
    FeederTarget target, {
    DateTime Function()? now,
  }) {
    final currentTime = now ?? DateTime.now;
    late StreamController<FeederSnapshot> output;
    StreamSubscription<void>? changes;
    Timer? clock;
    Timer? fallback;
    FeederSnapshot? latest;
    FeederSnapshot? published;
    var stopped = false;
    var fetching = false;
    var dirty = false;
    var failed = false;

    void publish() {
      if (!stopped && latest != null) {
        final next = latest!.atTime(currentTime(), refreshFailed: failed);
        final previous = published;
        if (previous != null && _sameVisibleStatus(previous, next)) return;
        published = next;
        output.add(next);
      }
    }

    Future<void> refresh() async {
      if (stopped) return;
      if (fetching) {
        dirty = true;
        return;
      }
      fetching = true;
      do {
        dirty = false;
        try {
          latest = await fetchStatus(
            target,
          ).timeout(const Duration(seconds: 10));
          failed = false;
          publish();
        } catch (error, stack) {
          failed = true;
          if (latest != null) {
            publish();
          } else if (!stopped) {
            output.addError(error, stack);
          }
        }
      } while (dirty && !stopped);
      fetching = false;
    }

    output = StreamController<FeederSnapshot>(
      onListen: () {
        changes = watchChanges(target).listen(
          (_) => unawaited(refresh()),
          onError: (Object _) => unawaited(refresh()),
        );
        clock = Timer.periodic(const Duration(seconds: 1), (_) => publish());
        // Realtime notifications still trigger immediate reads; this is the
        // fallback when notifications are missed or the socket is unavailable.
        fallback = Timer.periodic(
          const Duration(seconds: 15),
          (_) => unawaited(refresh()),
        );
        unawaited(refresh());
      },
      onCancel: () async {
        stopped = true;
        clock?.cancel();
        fallback?.cancel();
        await changes?.cancel();
      },
    );
    return output.stream;
  }

  bool _sameVisibleStatus(FeederSnapshot a, FeederSnapshot b) =>
      a.firmwareVersion == b.firmwareVersion &&
      a.dispensedGrams == b.dispensedGrams &&
      a.lastSettledGrams == b.lastSettledGrams &&
      a.requestedGrams == b.requestedGrams &&
      a.resultReason == b.resultReason &&
      a.deviceName == b.deviceName &&
      a.wifiRssi == b.wifiRssi &&
      (a.lastSeenAt == null) == (b.lastSeenAt == null) &&
      a.armed == b.armed &&
      a.calibrated == b.calibrated &&
      a.scaleMode == b.scaleMode &&
      a.commandStatus == b.commandStatus &&
      a.commandAt == b.commandAt &&
      a.controlBootId == b.controlBootId &&
      a.controlStatus == b.controlStatus &&
      a.requestedEnabled == b.requestedEnabled &&
      a.controlExpiresAt == b.controlExpiresAt &&
      a.isOnline == b.isOnline &&
      a.refreshFailed == b.refreshFailed &&
      a.connectionLabel == b.connectionLabel &&
      a.controlPending == b.controlPending &&
      a.controlTimedOut == b.controlTimedOut;

  Future<FeederSnapshot> fetchStatus(FeederTarget target) async {
    final device = await client
        .from('devices')
        .select()
        .eq('device_id', target.deviceId)
        .maybeSingle();
    // An old unresolved command takes precedence over the latest completed one.
    final active = await client
        .from('feed_commands')
        .select()
        .eq('device_id', target.deviceId)
        .inFilter('status', ['pending', 'processing'])
        .order('created_at')
        .limit(1);
    final rows = active.isNotEmpty
        ? active
        : await client
              .from('feed_commands')
              .select()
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
    final bootId = device?['control_boot_id'] as String?;
    Map<String, dynamic>? control;
    if (bootId != null) {
      final controls = await client
          .from('feeder_control_requests')
          .select('status, enabled, expires_at')
          .eq('device_id', target.deviceId)
          .eq('boot_id', bootId)
          .order('created_at', ascending: false)
          .limit(1);
      if (controls.isNotEmpty) control = controls.first;
    }
    return FeederSnapshot(
      firmwareVersion: device?['firmware_version'] as String?,
      dispensedGrams: (command?['dispensed_grams'] as num?)?.toDouble(),
      lastSettledGrams: (command?['last_settled_grams'] as num?)?.toDouble(),
      requestedGrams: (command?['grams'] as num?)?.toDouble(),
      resultReason: command?['result_reason'] as String?,
      deviceName: device?['name'] as String?,
      wifiRssi: (device?['wifi_rssi'] as num?)?.toInt(),
      lastSeenAt: lastSeenAt,
      armed: device?['armed'] as bool?,
      calibrated: device?['calibrated'] as bool?,
      scaleMode: device?['scale_mode'] as String?,
      commandStatus: command?['status'] as String?,
      commandAt: DateTime.tryParse(command?['created_at']?.toString() ?? ''),
      controlBootId: bootId,
      controlStatus: control?['status'] as String?,
      requestedEnabled: control?['enabled'] as bool?,
      controlExpiresAt: DateTime.tryParse(
        control?['expires_at']?.toString() ?? '',
      ),
    );
  }

  Future<void> setEnabled({
    required String cageId,
    required FeederTarget target,
    required bool enabled,
  }) async {
    if (client.auth.currentUser == null) {
      throw const FormatException('Sign in before changing feeder state.');
    }
    await client.rpc(
      'request_feeder_control',
      params: {
        'p_cage_id': cageId,
        'p_device_id': target.deviceId,
        'p_enabled': enabled,
      },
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
    if (grams < 20 || grams > 2000) {
      throw const FormatException('Enter an amount from 20 to 2000 grams.');
    }
    await client.from('feed_commands').insert({
      'device_id': target.deviceId,
      'cage_id': cageId,
      'feeder_id': assignedId,
      'action': 'feed',
      'status': 'pending',
      'grams': grams,
      'duration_seconds': target.number == 1 ? 30 : durationSeconds,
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
      yield* repository.watchStatus(target);
    });
