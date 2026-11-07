import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;
import '../domain/farm_reminder.dart';
import '../../health/domain/health_reminder.dart';

int healthRemindersDueOn(List<HealthReminder> reminders, DateTime date) =>
    reminders
        .where(
          (r) =>
              r.status == HealthReminderStatus.upcoming &&
              !day(r.reminderDate).isAfter(day(date)),
        )
        .length;

/// One daily digest avoids exceeding iOS's 64 pending notification limit.
class ReminderNotifications {
  final _plugin = FlutterLocalNotificationsPlugin();
  bool _ready = false;
  Future<void> _queue = Future.value();
  List<FarmReminder> _farmTasks = [];
  List<HealthReminder> _healthReminders = [];
  Future<void> _serialize(Future<void> Function() action) {
    final next = _queue.then((_) => action());
    _queue = next.catchError((Object _) {});
    return next;
  }

  VoidCallback? onTap;
  VoidCallback? onTemperatureTap;
  VoidCallback? onHealthTap;

  void _handleTap(String? payload) {
    if (payload == "/app/sensors/temperature") {
      onTemperatureTap?.call();
    } else if (payload == '/app/more/health?tab=reminders') {
      onHealthTap?.call();
    } else {
      onTap?.call();
    }
  }

  bool get supported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);
  Future<void> initialize() async {
    if (_ready || !supported) return;
    tzdata.initializeTimeZones();
    final zone = await FlutterTimezone.getLocalTimezone();
    tz.setLocalLocation(tz.getLocation(zone.identifier));
    await _plugin.initialize(
      const InitializationSettings(
        android: AndroidInitializationSettings('ic_reminder'),
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
      ),
      onDidReceiveNotificationResponse: (response) =>
          _handleTap(response.payload),
    );
    _ready = true;
    final launch = await _plugin.getNotificationAppLaunchDetails();
    if (launch?.didNotificationLaunchApp == true) {
      _handleTap(launch?.notificationResponse?.payload);
    }
  }

  Future<bool> requestPermission() async {
    if (!supported) return false;
    await initialize();
    if (defaultTargetPlatform == TargetPlatform.android) {
      return await _plugin
              .resolvePlatformSpecificImplementation<
                AndroidFlutterLocalNotificationsPlugin
              >()
              ?.requestNotificationsPermission() ??
          false;
    }
    return await _plugin
            .resolvePlatformSpecificImplementation<
              IOSFlutterLocalNotificationsPlugin
            >()
            ?.requestPermissions(alert: true, badge: true, sound: true) ??
        false;
  }

  Future<void> showTemperature({
    required String title,
    required String body,
  }) async {
    if (!supported) return;
    await initialize();
    await _plugin.show(
      720000,
      title,
      body,
      const NotificationDetails(
        android: AndroidNotificationDetails(
          'temperature_alerts',
          'Temperature alerts',
          channelDescription: 'High temperature and sensor availability alerts',
          importance: Importance.high,
          priority: Priority.high,
        ),
        iOS: DarwinNotificationDetails(),
      ),
      payload: '/app/sensors/temperature',
    );
  }

  Future<void> cancel() => _serialize(() async {
    _farmTasks = [];
    _healthReminders = [];
    await _cancel();
  });
  Future<void> _cancel() async {
    if (!supported) return;
    await initialize();
    for (var i = 0; i < 60; i++) {
      await _plugin.cancel(710000 + i);
    }
  }

  Future<void> schedule(List<FarmReminder> tasks) => _serialize(() async {
    _farmTasks = List.of(tasks);
    await _schedule();
  });
  Future<void> scheduleHealth(List<HealthReminder> reminders) =>
      _serialize(() async {
        _healthReminders = List.of(reminders);
        await _schedule();
      });
  Future<void> _schedule() async {
    if (!supported) return;
    await initialize();
    final zone = await FlutterTimezone.getLocalTimezone();
    tz.setLocalLocation(tz.getLocation(zone.identifier));
    await _cancel();
    final now = tz.TZDateTime.now(tz.local);
    for (var i = 0; i < 60; i++) {
      final date = tz.TZDateTime(tz.local, now.year, now.month, now.day + i, 8);
      final due = _farmTasks
          .where(
            (r) =>
                r.completedAt == null &&
                r.actionable &&
                !day(r.dueDate).isAfter(day(date)),
          )
          .length;
      final healthDue = healthRemindersDueOn(_healthReminders, date);
      if ((due == 0 && healthDue == 0) || !date.isAfter(now)) continue;
      final parts = <String>[
        if (due > 0) '$due farm task${due == 1 ? "" : "s"}',
        if (healthDue > 0)
          '$healthDue health reminder${healthDue == 1 ? "" : "s"}',
      ];
      await _plugin.zonedSchedule(
        710000 + i,
        'Farm Reminders',
        '${parts.join(' and ')} due. Open SwineSense to review.',
        date,
        const NotificationDetails(
          android: AndroidNotificationDetails(
            'farm_reminders',
            'Farm Reminders',
            channelDescription: 'Daily farm task digest',
            importance: Importance.high,
            priority: Priority.high,
          ),
          iOS: DarwinNotificationDetails(),
        ),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        payload: healthDue > 0
            ? '/app/more/health?tab=reminders'
            : '/app/more/reminders',
      );
    }
  }
}
