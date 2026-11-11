import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/supabase_config.dart';
import '../../../models/alert_item.dart';
import '../../auth/presentation/auth_providers.dart';

class AlertsRepository {
  AlertsRepository(this.client);
  final SupabaseClient client;
  static int _subscriptions = 0;
  Future<List<AlertItem>> fetch() async {
    await client.rpc('refresh_live_alerts').timeout(const Duration(seconds: 5));
    final rows = await client
        .from('alerts')
        .select()
        .order('resolved_at', nullsFirst: true)
        .order('acknowledged')
        .order('timestamp', ascending: false)
        .limit(100)
        .timeout(const Duration(seconds: 5));
    return rows.map(AlertItem.fromRow).whereType<AlertItem>().toList();
  }

  Future<void> acknowledge(String id, {required AlertSeverity severity}) async {
    await client
        .rpc(
          'acknowledge_live_alert',
          params: {'p_id': id, 'p_expected_severity': severity.key},
        )
        .timeout(const Duration(seconds: 5));
  }

  Stream<List<AlertItem>> watch() {
    late StreamController<List<AlertItem>> output;
    RealtimeChannel? channel;
    Timer? timer;
    bool closed = false, fetching = false, dirty = false;
    Future<void> refresh() async {
      if (closed) return;
      if (fetching) {
        dirty = true;
        return;
      }
      fetching = true;
      do {
        dirty = false;
        try {
          final rows = await fetch();
          if (!closed) output.add(rows);
        } catch (error, stack) {
          if (!closed) output.addError(error, stack);
        }
      } while (dirty && !closed);
      fetching = false;
    }

    output = StreamController<List<AlertItem>>(
      onListen: () {
        channel = client.channel('live-alerts-${_subscriptions++}');
        channel!
            .onPostgresChanges(
              event: PostgresChangeEvent.all,
              schema: 'public',
              table: 'alerts',
              callback: (_) => unawaited(refresh()),
            )
            .subscribe((_, _) => unawaited(refresh()));
        timer = Timer.periodic(
          const Duration(seconds: 15),
          (_) => unawaited(refresh()),
        );
        unawaited(refresh());
      },
      onCancel: () async {
        closed = true;
        timer?.cancel();
        if (channel != null) await client.removeChannel(channel!);
      },
    );
    return output.stream;
  }
}

final alertsDemoModeProvider = Provider<bool>(
  (ref) => SupabaseConfig.client == null,
);
final alertsRepositoryProvider = Provider<AlertsRepository?>((ref) {
  final user = ref.watch(currentUserProvider);
  final client = SupabaseConfig.client;
  return user == null || client == null ? null : AlertsRepository(client);
});
