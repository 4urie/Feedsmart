import 'package:flutter_test/flutter_test.dart';
import 'package:feedsmart/features/feeding/domain/feeder_target.dart';

void main() {
  final seen = DateTime.utc(2026, 10, 29);

  test('idle feeder expires at 30 seconds and recovers on heartbeat', () {
    final snapshot = FeederSnapshot(lastSeenAt: seen);
    expect(snapshot.isOnlineAt(seen.add(const Duration(seconds: 29))), isTrue);
    final now = seen.add(const Duration(seconds: 30));
    expect(snapshot.isOnlineAt(now), isFalse);
    expect(FeederSnapshot(lastSeenAt: now).isOnlineAt(now), isTrue);
    expect(const FeederSnapshot().isOnlineAt(now), isFalse);
  });

  test('pending command does not keep an unplugged feeder online', () {
    final snapshot = FeederSnapshot(lastSeenAt: seen, commandStatus: 'pending');
    expect(snapshot.isOnlineAt(seen.add(const Duration(seconds: 30))), isFalse);
  });

  test('active feeding cannot extend a stale heartbeat', () {
    final snapshot = FeederSnapshot(
      lastSeenAt: seen,
      commandStatus: 'processing',
    );
    expect(snapshot.isOnlineAt(seen.add(const Duration(seconds: 29))), isTrue);
    expect(snapshot.isOnlineAt(seen.add(const Duration(seconds: 30))), isFalse);
  });

  test(
    'control remains blocked until heartbeat confirms or request expires',
    () {
      final now = DateTime.now();
      final pending = FeederSnapshot(
        lastSeenAt: now,
        armed: false,
        controlStatus: 'done',
        requestedEnabled: true,
        controlExpiresAt: now.add(const Duration(seconds: 45)),
      );
      expect(pending.controlPending, isTrue);
      expect(
        pending.unavailableReason(FeederTarget.all[1]),
        contains('state change'),
      );
      expect(
        pending.atTime(now.add(const Duration(seconds: 46))).controlTimedOut,
        isTrue,
      );
      final confirmed = FeederSnapshot(
        lastSeenAt: now,
        armed: true,
        controlStatus: 'done',
        requestedEnabled: true,
        controlExpiresAt: now.add(const Duration(seconds: 45)),
      );
      expect(confirmed.controlPending, isFalse);
    },
  );
}
