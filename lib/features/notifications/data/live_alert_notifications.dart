import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../core/supabase_config.dart';
import '../../../models/alert_item.dart';
import '../../auth/presentation/auth_providers.dart';
import '../../reminders/data/farm_reminder_providers.dart';
import '../../reminders/data/reminder_notifications.dart';

class LiveAlertNotifications extends StateNotifier<AsyncValue<bool>> {
  LiveAlertNotifications(this.scope, this.notifications)
    : super(const AsyncLoading()) {
    unawaited(_load());
  }
  final String scope;
  final ReminderNotifications notifications;
  final Set<String> _delivered = {};
  final Completer<void> _ready = Completer();
  Future<void> _queue = Future.value();
  bool _active = true;
  String get _key => 'live_alert_notifications_v1_$scope';
  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _delivered.addAll(prefs.getStringList('$_key:delivered') ?? []);
      if (mounted) state = AsyncData(prefs.getBool(_key) ?? false);
    } catch (error, stack) {
      if (mounted) state = AsyncError(error, stack);
    } finally {
      _ready.complete();
    }
  }

  Future<void> setEnabled(bool value) async {
    await _ready.future;
    if (!_active) return;
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setBool(_key, value)) {
      throw StateError('Could not save notification preference');
    }
    if (mounted) state = AsyncData(value);
    if (!value) await notifications.cancelLiveAlerts();
  }

  Future<void> deliver(List<AlertItem> alerts) {
    final next = _queue.then((_) async {
      await _ready.future;
      if (!_active || state.valueOrNull != true) return;
      final prefs = await SharedPreferences.getInstance();
      for (final alert in alerts) {
        if (!_active || state.valueOrNull != true) return;
        if (!alert.needsAttention ||
            alert.id == null ||
            alert.severity == AlertSeverity.info ||
            _delivered.contains(alert.deliveryKey) ||
            (alert.severity == AlertSeverity.warning &&
                _delivered.contains('${alert.id}:critical'))) {
          continue;
        }
        await notifications.showLiveAlert(alert);
        if (!_active || state.valueOrNull != true) {
          await notifications.cancelLiveAlerts();
          return;
        }
        _delivered.add(alert.deliveryKey);
        // Keep a bounded account-scoped ledger across navigation/restarts.
        while (_delivered.length > 500) {
          _delivered.remove(_delivered.first);
        }
        if (!await prefs.setStringList(
          '$_key:delivered',
          _delivered.toList(),
        )) {
          throw StateError('Could not save notification delivery state');
        }
      }
    });
    _queue = next.catchError((Object error, StackTrace stack) {
      if (mounted) state = AsyncError(error, stack);
    });
    return next;
  }

  @override
  void dispose() {
    _active = false;
    super.dispose();
  }
}

final liveAlertNotificationsProvider =
    StateNotifierProvider<LiveAlertNotifications, AsyncValue<bool>>((ref) {
      final user = ref.watch(currentUserProvider);
      final client = SupabaseConfig.client;
      return LiveAlertNotifications(
        '${client?.rest.url ?? 'local'}:${user?.id ?? 'signed_out'}',
        ref.watch(reminderNotificationsProvider),
      );
    });
