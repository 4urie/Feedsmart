import 'package:feedsmart/features/cooling/domain/cooling_status.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime.utc(2026, 11, 6, 12);
  Map<String, dynamic> row(String state) => {
    'boot_id': 'test-boot',
    'reported_at': now.toIso8601String(),
    'state': state,
    'output_on': state == 'RUNNING',
    'commissioned': true,
    'hardware_ready': true,
  };
  test('all five states require a matching controller report', () {
    for (final state in CoolingState.values) {
      expect(
        CoolingStatus(row(state.name.toUpperCase()), now: now).state,
        state,
      );
    }
    final requested = row('OFF')
      ..['command'] = {
        'status': 'pending',
        'action': 'start',
        'expires_at': now.add(const Duration(seconds: 15)).toIso8601String(),
      };
    final snapshot = CoolingStatus(requested, now: now);
    expect(snapshot.state, CoolingState.off);
    expect(snapshot.canStart, false);
    expect(snapshot.detail, contains('waiting for controller'));
  });
  test('Wi-Fi loss / frozen reports become ERROR rather than OFF', () {
    final snapshot = CoolingStatus(
      row('RUNNING'),
      now: now.add(const Duration(seconds: 11)),
    );
    expect(snapshot.state, CoolingState.error);
    expect(snapshot.detail, contains('cannot be confirmed'));
    expect(snapshot.canStart, false);
  });
  test('expired and failed commands never pretend success', () {
    final expired = row('OFF')
      ..['command'] = {
        'status': 'pending',
        'action': 'start',
        'expires_at': now.toIso8601String(),
      };
    expect(CoolingStatus(expired, now: now).state, CoolingState.error);
    final failed = row('OFF')
      ..['command'] = {'status': 'rejected', 'result': 'controller_rebooted'};
    expect(
      CoolingStatus(failed, now: now).detail,
      contains('controller_rebooted'),
    );
  });
  test('commissioning, bad reports and future timestamps lock Start', () {
    final locked = row('OFF')..['commissioned'] = false;
    expect(CoolingStatus(locked, now: now).canStart, false);
    final broken = row('OFF')..['output_on'] = true;
    expect(CoolingStatus(broken, now: now).state, CoolingState.error);
    expect(
      CoolingStatus(
        row('OFF'),
        now: now.subtract(const Duration(seconds: 1)),
      ).canStart,
      false,
    );
  });
}
