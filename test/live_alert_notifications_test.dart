import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:feedsmart/features/notifications/data/live_alert_notifications.dart';
import 'package:feedsmart/features/reminders/data/reminder_notifications.dart';
import 'package:feedsmart/models/alert_item.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AlertNotificationsFake extends ReminderNotifications {
  final delivered = <String>[];
  bool permission = true, fail = false;
  int cancellations = 0;
  Completer<void>? held;
  @override
  bool get supported => true;
  @override
  Future<bool> requestPermission() async => permission;
  @override
  Future<void> initialize() async {}
  @override
  Future<void> showLiveAlert(AlertItem alert) async {
    if (fail) throw StateError('Notification unavailable');
    if (held != null) await held!.future;
    delivered.add(alert.deliveryKey);
  }

  @override
  Future<void> cancelLiveAlerts() async {
    cancellations++;
  }
}

AlertItem liveAlert({
  String id = 'first',
  AlertSeverity severity = AlertSeverity.warning,
  bool acked = false,
  bool resolved = false,
}) => AlertItem(
  id: id,
  type: AlertType.waterLow,
  severity: severity,
  message: 'Real low-water reading',
  timestamp: DateTime.utc(2026, 11, 11),
  acknowledged: acked,
  resolvedAt: resolved ? DateTime.utc(2026, 11, 11, 1) : null,
);
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  test(
    'opt-in, stable IDs, escalation, restart and account isolation',
    () async {
      final notifications = AlertNotificationsFake();
      final first = LiveAlertNotifications('account-a', notifications);
      await first.deliver([liveAlert()]);
      expect(notifications.delivered, isEmpty);
      await first.setEnabled(true);
      await Future.wait([
        first.deliver([liveAlert()]),
        first.deliver([liveAlert()]),
      ]);
      expect(notifications.delivered, ['first:warning']);
      await first.deliver([
        liveAlert(severity: AlertSeverity.critical),
        liveAlert(id: 'ack', acked: true),
        liveAlert(id: 'recovered', resolved: true),
      ]);
      expect(notifications.delivered, ['first:warning', 'first:critical']);
      await first.deliver([
        liveAlert(id: 'critical-first', severity: AlertSeverity.critical),
      ]);
      await first.deliver([liveAlert(id: 'critical-first')]);
      expect(notifications.delivered.last, 'critical-first:critical');
      first.dispose();
      final restored = LiveAlertNotifications('account-a', notifications);
      await restored.deliver([
        liveAlert(),
        liveAlert(severity: AlertSeverity.critical),
      ]);
      expect(notifications.delivered, hasLength(3));
      await restored.deliver([liveAlert(id: 'recurrence')]);
      expect(notifications.delivered.last, 'recurrence:warning');
      final other = LiveAlertNotifications('account-b', notifications);
      await other.deliver([liveAlert()]);
      expect(notifications.delivered, hasLength(4));
      await other.setEnabled(true);
      await other.deliver([liveAlert()]);
      expect(notifications.delivered, hasLength(5));
      restored.dispose();
      other.dispose();
    },
  );
  test(
    'disable during a pending delivery cancels the late notification',
    () async {
      final notifications = AlertNotificationsFake()..held = Completer<void>();
      final service = LiveAlertNotifications('account', notifications);
      await service.setEnabled(true);
      final sending = service.deliver([liveAlert()]);
      await Future<void>.delayed(Duration.zero);
      await service.setEnabled(false);
      notifications.held!.complete();
      await sending;
      expect(notifications.cancellations, 2);
      service.dispose();
    },
  );
  test('a failed platform delivery is visible and can be retried', () async {
    final notifications = AlertNotificationsFake()..fail = true;
    final service = LiveAlertNotifications('account', notifications);
    await service.setEnabled(true);
    await expectLater(service.deliver([liveAlert()]), throwsStateError);
    expect(service.state.hasError, true);
    notifications.fail = false;
    await service.setEnabled(true);
    await service.deliver([liveAlert()]);
    expect(notifications.delivered, ['first:warning']);
    service.dispose();
  });
}
