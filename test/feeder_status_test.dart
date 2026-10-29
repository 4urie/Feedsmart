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
}
