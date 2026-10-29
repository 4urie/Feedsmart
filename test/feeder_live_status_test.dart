import 'dart:async';
import 'package:fake_async/fake_async.dart';

import 'package:feedsmart/features/feeding/data/feeder_repository.dart';
import 'package:feedsmart/features/feeding/domain/feeder_target.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _UnusedClient implements SupabaseClient {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _Repository extends FeederRepository {
  final changes = StreamController<void>();
  FeederSnapshot snapshot;
  bool fail = false;
  int reads = 0;

  _Repository(this.snapshot) : super(_UnusedClient());

  @override
  Stream<void> watchChanges(FeederTarget target) => changes.stream;

  @override
  Future<FeederSnapshot> fetchStatus(FeederTarget target) async {
    reads++;
    if (fail) throw StateError('Network unavailable');
    return snapshot;
  }
}

void main() {
  test('local clock expires heartbeat; pushed change restores online', () {
    fakeAsync((clock) {
      var now = DateTime.utc(2026, 10, 29);
      final repository = _Repository(FeederSnapshot(lastSeenAt: now));
      final updates = <FeederSnapshot>[];
      final subscription = repository
          .watchStatus(FeederTarget.all[1], now: () => now)
          .listen(updates.add);
      clock.flushMicrotasks();
      expect(updates.last.isOnline, isTrue);
      final reads = repository.reads;
      now = now.add(const Duration(seconds: 30));
      clock.elapse(const Duration(seconds: 1));
      expect(updates.last.isOnline, isFalse);
      expect(repository.reads, reads);

      repository.snapshot = FeederSnapshot(
        lastSeenAt: now,
        commandStatus: 'processing',
      );
      repository.changes.add(null);
      clock.flushMicrotasks();
      expect(updates.last.isOnline, isTrue);
      expect(updates.last.commandStatus, 'processing');

      unawaited(subscription.cancel());
      clock.flushMicrotasks();
      expect(repository.changes.hasListener, isFalse);
      final stoppedReads = repository.reads;
      clock.elapse(const Duration(seconds: 30));
      expect(repository.reads, stoppedReads);
      expect(clock.periodicTimerCount, 0);
      unawaited(repository.changes.close());
      clock.flushMicrotasks();
    });
  });

  test('fallback recovers after initial failure without realtime', () {
    fakeAsync((clock) {
      final now = DateTime.utc(2026, 10, 29);
      final repository = _Repository(FeederSnapshot(lastSeenAt: now))
        ..fail = true;
      final updates = <FeederSnapshot>[];
      final errors = <Object>[];
      final subscription = repository
          .watchStatus(FeederTarget.all[2], now: () => now)
          .listen(updates.add, onError: errors.add);
      clock.flushMicrotasks();
      expect(errors, hasLength(1));
      expect(updates, isEmpty);
      repository.fail = false;
      clock.elapse(const Duration(seconds: 10));
      expect(updates.last.isOnline, isTrue);
      unawaited(subscription.cancel());
      clock.flushMicrotasks();
      unawaited(repository.changes.close());
      clock.flushMicrotasks();
      expect(clock.periodicTimerCount, 0);
    });
  });
}
