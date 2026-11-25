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
  for (final target in FeederTarget.all) {
    test('${target.label} stays online on heartbeat and expires locally', () {
      fakeAsync((clock) {
        var now = DateTime.utc(2026, 10, 29);
        final repository = _Repository(FeederSnapshot(lastSeenAt: now));
        final updates = <FeederSnapshot>[];
        final subscription = repository
            .watchStatus(target, now: () => now)
            .listen(updates.add);
        clock.flushMicrotasks();
        expect(updates.last.isOnline, isTrue);
        final reads = repository.reads;
        now = now.add(const Duration(seconds: 10));
        repository.snapshot = FeederSnapshot(lastSeenAt: now);
        repository.changes.add(null);
        clock.flushMicrotasks();
        expect(updates, hasLength(1));

        now = now.add(const Duration(seconds: 20));
        clock.elapse(const Duration(seconds: 1));
        expect(updates.last.isOnline, isTrue);

        now = now.add(const Duration(seconds: 10));
        clock.elapse(const Duration(seconds: 1));
        expect(updates.last.isOnline, isFalse);
        expect(updates.last.connectionLabel, 'Reconnecting');
        expect(repository.reads, reads + 1);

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
  }

  test('fresh heartbeat stays visible through refresh failure and expires', () {
    fakeAsync((clock) {
      var now = DateTime.utc(2026, 10, 29);
      final repository = _Repository(FeederSnapshot(lastSeenAt: now));
      final updates = <FeederSnapshot>[];
      final subscription = repository
          .watchStatus(FeederTarget.all.first, now: () => now)
          .listen(updates.add);
      clock.flushMicrotasks();
      repository.fail = true;
      repository.changes.add(null);
      clock.flushMicrotasks();
      expect(updates.last.connectionLabel, 'Online');
      expect(updates.last.isOnline, isFalse);
      now = now.add(const Duration(seconds: 29));
      clock.elapse(const Duration(seconds: 1));
      expect(updates.last.connectionLabel, 'Online');
      now = now.add(const Duration(seconds: 1));
      clock.elapse(const Duration(seconds: 1));
      expect(updates.last.connectionLabel, 'Reconnecting');
      now = now.add(const Duration(seconds: 30));
      clock.elapse(const Duration(seconds: 1));
      expect(updates.last.connectionLabel, 'Offline');
      repository.fail = false;
      repository.snapshot = FeederSnapshot(lastSeenAt: now);
      repository.changes.add(null);
      clock.flushMicrotasks();
      expect(updates.last.connectionLabel, 'Online');
      unawaited(subscription.cancel());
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
      clock.elapse(const Duration(seconds: 15));
      expect(updates.last.isOnline, isTrue);
      unawaited(subscription.cancel());
      clock.flushMicrotasks();
      unawaited(repository.changes.close());
      clock.flushMicrotasks();
      expect(clock.periodicTimerCount, 0);
    });
  });
}
