import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:feedsmart/features/reminders/data/farm_reminder_providers.dart';
import 'package:feedsmart/features/reminders/data/farm_reminder_repository.dart';
import 'package:feedsmart/features/reminders/data/reminder_notifications.dart';
import 'package:feedsmart/features/reminders/domain/farm_reminder.dart';
import 'package:feedsmart/models/pig.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Pig pig(DateTime? birth, {bool archived = false}) => Pig(
  rfid: 'p1',
  name: 'Luna',
  ageDays: 12,
  birthDate: birth,
  stage: PigStage.grower,
  status: FeedingStatus.canEatNow,
  weightKg: 10,
  archiveReason: archived ? PigArchiveReason.sold : null,
);

class FakeNotifications extends ReminderNotifications {
  List<FarmReminder> scheduled = [];
  @override
  Future<void> schedule(List<FarmReminder> tasks) async {
    scheduled = tasks;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  test(
    'Generated cloud insert preserves remote completion and JSON key ordering does not dirty rows',
    () async {
      final task = FarmReminder(
        id: 'shared',
        title: 'Check',
        dueDate: DateTime(2026, 11, 4),
        category: FarmTaskCategory.health,
      );
      final payload = task
          .copyWith(completedAt: DateTime(2026, 11, 4))
          .toJson();
      final reversed = Map<String, dynamic>.fromEntries(
        payload.entries.toList().reversed,
      );
      final client = SupabaseClient(
        'https://example.supabase.co',
        'test',
        httpClient: MockClient((request) async {
          if (request.method == 'POST') {
            expect(
              request.headers['prefer'],
              contains('resolution=ignore-duplicates'),
            );
            return http.Response('', 201, request: request);
          }
          return http.Response(
            jsonEncode([
              {
                'id': 'task:shared',
                'kind': 'task',
                'payload': reversed,
                'updated_at': '2026-11-04T00:00:00Z',
                'updated_by': null,
              },
            ]),
            200,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }),
      );
      final repo = FarmReminderRepository('remote', client);
      await repo.put('task', task.toJson(), explicit: false);
      await repo.persist();
      await repo.sync();
      expect(repo.rows['task:shared']!['payload']['completed_at'], isNotNull);
      await repo.put(
        'task',
        FarmReminder.fromJson(
          Map<String, dynamic>.from(repo.rows['task:shared']!['payload']),
        ).toJson(),
      );
      expect(repo.pending, isEmpty);
      await client.dispose();
    },
  );
  test('Failed cloud writes remain durable for retry', () async {
    final client = SupabaseClient(
      'https://example.supabase.co',
      'test',
      httpClient: MockClient(
        (request) async => http.Response(
          '{"message":"permission denied","code":"42501"}',
          403,
          headers: {'content-type': 'application/json'},
          request: request,
        ),
      ),
    );
    final repo = FarmReminderRepository('failed', client);
    await repo.put('rule', defaultReminderRules.first.toJson());
    await repo.persist();
    await expectLater(repo.sync(), throwsA(isA<PostgrestException>()));
    final restored = FarmReminderRepository('failed', null);
    await restored.load();
    expect(restored.pending, hasLength(1));
    await client.dispose();
  });
  final now = DateTime(2026, 11, 4);
  test('Age uses birth date and calendar days, including leap day', () {
    expect(pig(DateTime(2024, 2, 28)).ageDaysAt(DateTime(2024, 3, 1)), 2);
    expect(pig(null).ageDaysAt(now), 12);
    expect(pig(DateTime(2027)).ageDaysAt(now), 0);
  });
  test('All five feed stages use inclusive non-overlapping boundaries', () {
    for (final entry in {
      7: 'Booster',
      20: 'Booster',
      21: 'Pre-Starter',
      34: 'Pre-Starter',
      35: 'Starter',
      60: 'Starter',
      61: 'Grower',
      120: 'Grower',
      121: 'Finisher',
    }.entries) {
      final tasks = generateReminders(
        pigs: [pig(plusDays(now, -entry.key))],
        rules: defaultReminderRules,
        existing: [],
        now: now,
        horizon: 0,
      ).where((r) => r.category == FarmTaskCategory.feeding).toList();
      expect(tasks, hasLength(1));
      expect(tasks.single.title, '${entry.value} feeding check');
    }
  });
  test('Medical templates do not generate tasks without approval', () {
    final tasks = generateReminders(
      pigs: [pig(now)],
      rules: defaultReminderRules,
      existing: [],
      now: now,
    );
    expect(tasks.any((t) => t.medication), false);
    final approved = ReminderRule.fromJson(
      defaultReminderRules.firstWhere((r) => r.id == 'cholera').toJson()
        ..['approval'] = 'Dr Test / 2026-11-04 / plan 123',
    );
    final result = generateReminders(
      pigs: [pig(now)],
      rules: [approved],
      existing: [],
      now: now,
    );
    expect(result.single.dueDate, plusDays(now, 21));
    expect(result.single.approval, contains('Dr Test'));
  });
  test('Stable IDs preserve completion, custom edits and dismissed tasks', () {
    final rules = [defaultReminderRules.first];
    final pigs = [pig(plusDays(now, -7))];
    final initial = generateReminders(
      pigs: pigs,
      rules: rules,
      existing: [],
      now: now,
      horizon: 2,
    );
    final edited = FarmReminder.fromJson(
      initial[1].toJson()
        ..['customized'] = true
        ..['title'] = 'My task',
    );
    final saved = [
      initial[0].copyWith(completedAt: now),
      edited,
      initial[2].copyWith(dismissed: true),
    ];
    final again = generateReminders(
      pigs: pigs,
      rules: rules,
      existing: saved,
      now: now,
      horizon: 2,
    );
    expect(again, hasLength(3));
    expect(again.first.completedAt, now);
    expect(again[1].title, 'My task');
    expect(again.last.dismissed, true);
  });
  test('Birth date corrections rebase pending tasks and preserve history', () {
    const rule = ReminderRule(
      id: 'milestone',
      title: 'Check',
      category: FarmTaskCategory.health,
      startAge: 10,
    );
    final tasks = generateReminders(
      pigs: [pig(now)],
      rules: [rule],
      existing: [],
      now: now,
    );
    final moved = generateReminders(
      pigs: [pig(plusDays(now, -3))],
      rules: [rule],
      existing: tasks,
      now: now,
    );
    expect(moved.single.id, tasks.single.id);
    expect(moved.single.dueDate, plusDays(now, 7));
    final completed = generateReminders(
      pigs: [pig(plusDays(now, -3))],
      rules: [rule],
      existing: [tasks.single.copyWith(completedAt: now)],
      now: now,
    );
    expect(completed.single.dueDate, plusDays(now, 10));
  });
  test('Missing DOB and archived pigs never generate age tasks', () {
    const rule = ReminderRule(
      id: 'x',
      title: 'Check',
      category: FarmTaskCategory.health,
      repeatDays: 1,
    );
    expect(
      generateReminders(
        pigs: [pig(null), pig(now, archived: true)],
        rules: [rule],
        existing: [],
        now: now,
      ),
      isEmpty,
    );
  });
  test('Changed age windows and disabled rules hide pending tasks', () {
    final pigs = [pig(plusDays(now, -7))];
    final rule = defaultReminderRules.first;
    final tasks = generateReminders(
      pigs: pigs,
      rules: [rule],
      existing: [],
      now: now,
      horizon: 4,
    );
    final changed = ReminderRule.fromJson(rule.toJson()..['end_age'] = 8);
    expect(visibleReminders(tasks, [changed], pigs), hasLength(2));
    final disabled = ReminderRule.fromJson(rule.toJson()..['enabled'] = false);
    expect(visibleReminders(tasks, [disabled], pigs), isEmpty);
    expect(
      visibleReminders(tasks, [rule], [pig(now, archived: true)]),
      isEmpty,
    );
  });
  test('Overdue remains distinct from Due Today and Completed', () {
    final task = FarmReminder(
      id: 't',
      title: 'Check',
      dueDate: now,
      category: FarmTaskCategory.health,
    );
    expect(task.statusAt(now), 'Due Today');
    expect(task.statusAt(plusDays(now, 1)), 'Overdue');
    expect(task.statusAt(plusDays(now, -1)), 'Upcoming');
    expect(task.copyWith(completedAt: now).statusAt(now), 'Completed');
    expect(
      task.copyWith(completedAt: now).copyWith(reopen: true).completedAt,
      isNull,
    );
  });
  test('Offline outbox survives restart and is isolated by account', () async {
    final repo = FarmReminderRepository('user-a', null);
    await repo.load();
    await repo.put(
      'rule',
      defaultReminderRules.first.toJson(),
      explicit: false,
    );
    await repo.persist();
    final restored = FarmReminderRepository('user-a', null);
    await restored.load();
    expect(restored.rows, hasLength(1));
    expect(restored.pending.values.single, false);
    final other = FarmReminderRepository('user-b', null);
    await other.load();
    expect(other.rows, isEmpty);
  });
  test(
    'Controller persists completion and recomputes scheduled tasks',
    () async {
      final notifications = FakeNotifications();
      var pigs = [pig(plusDays(day(DateTime.now()), -7))];
      final repo = FarmReminderRepository('controller', null);
      final controller = FarmReminderController(
        repo,
        notifications,
        () => pigs,
        () => true,
      );
      await controller.refresh();
      final task = controller.state.tasks.first;
      await controller.saveTask(task.copyWith(completedAt: DateTime.now()));
      expect(
        controller.state.tasks.firstWhere((t) => t.id == task.id).completedAt,
        isNotNull,
      );
      pigs = [pig(now, archived: true)];
      await controller.reconcile();
      expect(notifications.scheduled.any((t) => t.pigId != null), false);
      controller.dispose();
      final restored = FarmReminderRepository('controller', null);
      await restored.load();
      expect(
        restored.rows['task:${task.id}']!['payload']['completed_at'],
        isNotNull,
      );
    },
  );
}
