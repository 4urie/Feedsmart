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
    expect(snapshot.waitingForReport, true);
    expect(snapshot.detail, contains('cannot be confirmed'));
    expect(snapshot.canStart, false);
    final fault = CoolingStatus(
      row('ERROR'),
      now: now.add(const Duration(seconds: 11)),
    );
    expect(fault.waitingForReport, false);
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
  test('water faults explain low, invalid and stale readings', () {
    const messages = {
      'water_low': '10% or lower',
      'water_sensor_invalid': 'no valid reading after retries',
      'water_stale': 'no fresh water reading for 15 seconds',
      'water_unavailable': 'first water reading',
      'water_low_or_stale': 'displayed water level may be older',
    };
    for (final entry in messages.entries) {
      final report = row('ERROR')..['reason'] = entry.key;
      var status = CoolingStatus(report, now: now);
      expect(status.detail, contains(entry.value));
      expect(status.canStart, false);
      report['command'] = {'status': 'rejected', 'result': entry.key};
      status = CoolingStatus(report, now: now);
      expect(status.detail, contains(entry.value));
      expect(status.detail, contains('Stop'));
    }
  });
  test('server clock handles device skew and snapshots still expire', () {
    final report = row('OFF')..['server_now'] = now.toIso8601String();
    expect(CoolingStatus(report).fresh, true);
    expect(
      CoolingStatus(report, sinceFetch: const Duration(seconds: 11)).fresh,
      false,
    );
    report['reported_at'] = now
        .subtract(const Duration(seconds: 11))
        .toIso8601String();
    expect(CoolingStatus(report).fresh, false);
    report['reported_at'] = now
        .add(const Duration(seconds: 1))
        .toIso8601String();
    expect(CoolingStatus(report).fresh, false);
  });
  test('MOSFET-only mode still requires readiness and database enable', () {
    final report = row('OFF')..['control_mode'] = 'mosfet_only';
    expect(CoolingStatus(report, now: now).canStart, true);
    report['commissioned'] = false;
    expect(CoolingStatus(report, now: now).canStart, false);
    expect(CoolingStatus(report, now: now).detail, contains('database'));
    report['commissioned'] = true;
    report['hardware_ready'] = false;
    expect(CoolingStatus(report, now: now).canStart, false);
  });
  test(
    'automatic configuration waits for acknowledgement and locks manual Start',
    () {
      final report = row('OFF')
        ..['automatic_supported'] = true
        ..['automatic_revision'] = 1;
      expect(CoolingStatus(report, now: now).canEnableAutomatic, true);
      report['automatic_requested'] = true;
      var status = CoolingStatus(report, now: now);
      expect(status.canStart, false);
      expect(status.detail, contains('waiting for controller acknowledgement'));
      report['automatic_enabled'] = true;
      report['reason'] = 'automatic_rest';
      expect(CoolingStatus(report, now: now).detail, contains('60 seconds'));
      report['state'] = 'RUNNING';
      report['output_on'] = true;
      report['automatic_running'] = true;
      expect(
        CoolingStatus(report, now: now).detail,
        contains('Automatic cooling'),
      );
      report['automatic_requested'] = false;
      expect(
        CoolingStatus(report, now: now).detail,
        contains('disable requested'),
      );
      report['state'] = 'ERROR';
      report['output_on'] = false;
      report['reason'] = 'temperature_stale';
      expect(
        CoolingStatus(report, now: now).detail,
        contains('less than 25 seconds old'),
      );
    },
  );
  test('old firmware and stale reports cannot enable automatic mode', () {
    expect(CoolingStatus(row('OFF'), now: now).canEnableAutomatic, false);
    final report = row('OFF')
      ..['automatic_supported'] = true
      ..['automatic_revision'] = 1;
    expect(
      CoolingStatus(
        report,
        now: now.add(const Duration(seconds: 11)),
      ).canEnableAutomatic,
      false,
    );
  });
}
