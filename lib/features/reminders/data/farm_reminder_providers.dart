import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/supabase_config.dart';
import '../../../models/pig.dart';
import '../../auth/presentation/auth_providers.dart';
import '../../auth/domain/user_role.dart';
import '../../pigs/data/pigs_repository.dart';
import '../domain/farm_reminder.dart';
import 'farm_reminder_repository.dart';
import 'reminder_notifications.dart';

class FarmReminderState {
  const FarmReminderState({
    this.rules = const [],
    this.tasks = const [],
    this.allTasks = const [],
    this.loading = true,
    this.syncing = false,
    this.error,
    this.notificationError,
    this.pending = 0,
  });
  final List<ReminderRule> rules;
  final List<FarmReminder> tasks;

  /// Includes archived pigs' records and inactive rules for historical review.
  final List<FarmReminder> allTasks;
  final bool loading;
  final bool syncing;
  final String? error, notificationError;
  final int pending;
}

class FarmReminderController extends StateNotifier<FarmReminderState> {
  FarmReminderController(
    this.repository,
    this.notifications,
    this.getPigs,
    this.canManage, {
    this.canComplete,
  }) : super(const FarmReminderState()) {
    unawaited(refresh());
  }
  final FarmReminderRepository repository;
  final ReminderNotifications notifications;
  final List<Pig> Function() getPigs;
  final bool Function() canManage;
  final bool Function()? canComplete;
  Future<void> _queue = Future.value();
  bool _loaded = false;
  bool _syncing = false;
  Future<void> _serialize(Future<void> Function() action) {
    final next = _queue.then((_) async {
      if (!mounted) return;
      try {
        await action();
      } catch (_) {
        if (mounted) {
          _syncing = false;
          _publish(
            error:
                'Could not save or sync reminders. Check connectivity and database setup, then retry.',
          );
        }
      }
    });
    _queue = next;
    return next;
  }

  List<ReminderRule> get _rules => repository.rows.values
      .where((r) => r['kind'] == 'rule')
      .map(
        (r) => ReminderRule.fromJson(Map<String, dynamic>.from(r['payload'])),
      )
      .toList();
  List<FarmReminder> get _tasks => repository.rows.values
      .where((r) => r['kind'] == 'task')
      .map(
        (r) => FarmReminder.fromJson(Map<String, dynamic>.from(r['payload'])),
      )
      .toList();
  void _publish({String? error, String? notificationError}) {
    if (!mounted) return;
    final records = _tasks;
    final rules = _rules;
    state = FarmReminderState(
      rules: rules,
      tasks: visibleReminders(records, rules, getPigs()),
      allTasks: records,
      loading: false,
      syncing: _syncing,
      error: error,
      notificationError: notificationError,
      pending: repository.pending.length,
    );
  }

  Future<void> _finish({bool sync = true, String? syncError}) async {
    await repository.persist();
    String? error = syncError;
    _syncing = sync && repository.client != null;
    _publish(error: error);
    if (sync) {
      try {
        await repository.sync();
      } catch (_) {
        error = 'Saved on this device. Cloud sync pending; tap Retry.';
      }
    }
    if (!mounted) return;
    _syncing = false;
    _publish(error: error);
    try {
      await notifications.schedule(state.tasks);
    } catch (_) {
      _publish(
        error: error,
        notificationError:
            'Notifications could not be scheduled. Check device notification settings.',
      );
    }
  }

  Future<void> _generate() async {
    if (!canManage()) return;
    for (final rule in defaultReminderRules) {
      if (!_rules.any((r) => r.id == rule.id)) {
        await repository.put('rule', rule.toJson(), explicit: false);
      }
    }
    for (final task in generateReminders(
      pigs: getPigs(),
      rules: _rules,
      existing: _tasks,
      now: DateTime.now(),
    )) {
      await repository.put(
        'task',
        task.toJson(),
        explicit: repository.rows.containsKey('task:${task.id}'),
      );
    }
  }

  Future<void> refresh() => _serialize(() async {
    if (!_loaded) {
      await repository.load();
      _loaded = true;
    }
    _syncing = repository.client != null;
    _publish(); // Local care records must not wait for the network.
    String? error;
    try {
      await repository.sync();
    } catch (_) {
      error = 'Showing saved reminders. Cloud sync pending; tap Retry.';
    }
    await _generate();
    await _finish(sync: error == null, syncError: error);
  });
  Future<void> reconcile() => _serialize(() async {
    if (!_loaded) return;
    await _generate();
    await _finish();
  });
  Future<void> saveTask(FarmReminder task) => _serialize(() async {
    if (!canManage()) throw StateError('Not authorized');
    if (task.medication && task.approval.trim().isEmpty) {
      throw StateError('Protocol approval is required');
    }
    await repository.put('task', task.toJson());
    await _finish();
  });
  Future<void> completeTask(
    String id, {
    required DateTime date,
    String product = '',
    String dosage = '',
    String observations = '',
  }) => _serialize(() async {
    if (!(canComplete?.call() ?? canManage())) {
      throw StateError('Not authorized');
    }
    final task = state.tasks.where((t) => t.id == id).firstOrNull;
    if (task == null || !task.actionable || task.completedAt != null) {
      throw StateError('Task is not active');
    }
    if (day(date).isAfter(day(DateTime.now()))) {
      throw StateError('Future treatment date');
    }
    if (task.medication && (product.trim().isEmpty || dosage.trim().isEmpty)) {
      throw StateError('Actual product and dosage required');
    }
    await repository.put(
      'task',
      task
          .copyWith(
            completedAt: date,
            product: product.trim(),
            dosage: dosage.trim(),
            observations: observations.trim(),
          )
          .toJson(),
    );
    await _finish();
  });
  Future<void> deleteRule(ReminderRule rule) => saveRule(
    ReminderRule.fromJson({
      ...rule.toJson(),
      'deleted': true,
      'enabled': false,
    }),
  );
  Future<void> saveRule(ReminderRule rule) => _serialize(() async {
    if (!canManage()) throw StateError('Not authorized');
    await repository.put('rule', rule.toJson());
    await _generate();
    await _finish();
  });
}

final reminderNotificationsProvider = Provider(
  (ref) => ReminderNotifications(),
);
final farmReminderControllerProvider =
    StateNotifierProvider<FarmReminderController, FarmReminderState>((ref) {
      final user = ref.watch(currentUserProvider);
      final client = SupabaseConfig.client;
      final scope =
          '${client == null ? "local" : client.rest.url}:${user?.id ?? "signed_out"}';
      final controller = FarmReminderController(
        FarmReminderRepository(
          scope,
          client,
          completionOnly: user?.role != UserRole.admin,
        ),
        ref.watch(reminderNotificationsProvider),
        () => ref.read(pigsNotifierProvider),
        () => ref.read(currentUserProvider)?.role == UserRole.admin,
        canComplete: () => ref.read(currentUserProvider) != null,
      );
      ref.listen(pigsNotifierProvider, (_, _) {
        unawaited(controller.reconcile());
      });
      return controller;
    });
