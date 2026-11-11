import 'dart:async';
import 'dart:math';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/supabase_config.dart';
import '../domain/cooling_status.dart';

class CoolingRepository {
  CoolingRepository(this.client);
  final SupabaseClient client;
  static int _subscriptions = 0;

  static String requestId() {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 15) | 64;
    bytes[8] = (bytes[8] & 63) | 128;
    final hex = bytes.map((v) => v.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }

  Future<int> request({
    required bool start,
    required String requestId,
    required int expectedAckId,
    required int durationSeconds,
  }) async {
    if (durationSeconds < 1 || durationSeconds > 20) {
      throw ArgumentError.value(durationSeconds, 'durationSeconds');
    }
    if (client.auth.currentUser == null) {
      throw StateError('Sign in to control cooling.');
    }
    final result = await client
        .rpc(
          'request_cooling',
          params: {
            'p_action': start ? 'start' : 'stop',
            'p_request_id': requestId,
            'p_duration_ms': durationSeconds * 1000,
            'p_expected_ack_id': expectedAckId,
          },
        )
        .timeout(const Duration(seconds: 5));
    return (result as num).toInt();
  }

  Future<Map<String, dynamic>> fetch() async {
    final result = await client
        .rpc('get_cooling_status')
        .timeout(const Duration(seconds: 5));
    return Map<String, dynamic>.from(result as Map);
  }

  Future<void> enableAutomatic({
    required int expectedRevision,
    required String expectedBootId,
  }) async {
    if (client.auth.currentUser == null) {
      throw StateError('Sign in to control cooling.');
    }
    await client
        .rpc(
          'enable_automatic_cooling',
          params: {
            'p_expected_revision': expectedRevision,
            'p_expected_boot_id': expectedBootId,
          },
        )
        .timeout(const Duration(seconds: 5));
  }

  Stream<CoolingStatus> watch() {
    late StreamController<CoolingStatus> output;
    RealtimeChannel? channel;
    Timer? poll, clock;
    Map<String, dynamic>? latest;
    Stopwatch? snapshotAge;
    var closed = false, fetching = false, failed = false;
    void publish() {
      if (!closed && !failed && latest != null) {
        output.add(
          CoolingStatus(
            latest!,
            sinceFetch: snapshotAge?.elapsed ?? Duration.zero,
          ),
        );
      }
    }

    Future<void> refresh() async {
      if (closed || fetching) return;
      fetching = true;
      try {
        final requestAge = Stopwatch()..start();
        latest = await fetch();
        snapshotAge = requestAge; // Include request latency conservatively.
        failed = false;
        publish();
      } catch (error, stack) {
        failed = true;
        if (!closed) output.addError(error, stack);
      } finally {
        fetching = false;
      }
    }

    output = StreamController<CoolingStatus>(
      onListen: () {
        channel = client.channel('cooling-${_subscriptions++}');
        for (final table in ['cooling_status', 'cooling_commands']) {
          channel!.onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: table,
            callback: (_) => unawaited(refresh()),
          );
        }
        channel!.subscribe((_, _) => unawaited(refresh()));
        poll = Timer.periodic(
          const Duration(seconds: 2),
          (_) => unawaited(refresh()),
        );
        clock = Timer.periodic(const Duration(seconds: 1), (_) => publish());
        unawaited(refresh());
      },
      onCancel: () async {
        closed = true;
        poll?.cancel();
        clock?.cancel();
        if (channel != null) await client.removeChannel(channel!);
      },
    );
    return output.stream;
  }
}

final coolingRepositoryProvider = Provider<CoolingRepository?>((ref) {
  final client = SupabaseConfig.client;
  return client == null ? null : CoolingRepository(client);
});
final coolingStatusProvider = StreamProvider.autoDispose<CoolingStatus>((ref) {
  final repository = ref.watch(coolingRepositoryProvider);
  if (repository == null) {
    return Stream.error(StateError('Configure Supabase to control cooling.'));
  }
  return repository.watch();
});
