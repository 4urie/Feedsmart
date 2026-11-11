import 'package:flutter_test/flutter_test.dart';
import 'package:feedsmart/features/feeding/domain/feeder_target.dart';

void main() {
  test('Feeder 1 and 2 accept feeding when scale calibration is unavailable', () {
    final now = DateTime.now();
    for (final target in FeederTarget.all.take(2)) {
      for (final calibrated in [false, null]) {
        final snapshot = FeederSnapshot(
          evaluatedAt: now,
          lastSeenAt: now,
          firmwareVersion: target.number == 1
              ? 'feedsmart-time-1.0'
              : 'single-feeder-cloud-1.4',
          armed: true,
          calibrated: calibrated,
        );
        expect(snapshot.unavailableReason(target), isNull);
      }
    }
  });
  test('Feeder 1 blocks dispensing when its controller confirms disabled', () {
    final now = DateTime.now();
    FeederSnapshot snapshot(bool enabled) => FeederSnapshot(
      evaluatedAt: now,
      lastSeenAt: now,
      firmwareVersion: 'feedsmart-time-1.0',
      calibrated: true,
      controlBootId: '1234567890abcdef',
      armed: enabled,
    );
    expect(
      snapshot(false).unavailableReason(FeederTarget.all.first),
      'Enable feeding on this controller first.',
    );
    expect(snapshot(true).unavailableReason(FeederTarget.all.first), isNull);
  });

  test(
    'quantity outcomes use inclusive 20 g tolerance and valid final weights',
    () {
      FeederSnapshot result(double? actual, {String status = 'done'}) =>
          FeederSnapshot(
            commandStatus: status,
            requestedGrams: 300,
            dispensedGrams: actual,
          );
      expect(result(279.9).quantityResult, 'Underfed');
      expect(result(280).quantityResult, 'Success');
      expect(result(320).quantityResult, 'Success');
      expect(result(320.1).quantityResult, 'Overfed');
      expect(result(100, status: 'failed').quantityResult, 'Underfed');
      expect(result(300, status: 'failed').quantityResult, isNull);
      expect(result(300, status: 'processing').quantityResult, isNull);
      expect(result(null, status: 'failed').quantityResult, isNull);
      expect(result(double.nan).quantityResult, isNull);
      expect(
        const FeederSnapshot(
          commandStatus: 'failed',
          requestedGrams: 20,
          dispensedGrams: 0,
        ).quantityResult,
        'Underfed',
      );
    },
  );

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
