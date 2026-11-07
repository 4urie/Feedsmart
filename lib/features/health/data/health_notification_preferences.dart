import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Device-local opt-in, separate from farm and temperature notifications.
class HealthNotificationPreferences extends StateNotifier<bool?> {
  HealthNotificationPreferences() : super(null) {
    unawaited(_load());
  }

  static const _key = 'health_reminder_notifications_enabled';
  int _revision = 0;

  Future<void> _load() async {
    final revision = _revision;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (mounted && revision == _revision) {
        state = prefs.getBool(_key) ?? false;
      }
    } catch (_) {
      if (mounted && revision == _revision) state = false;
    }
  }

  Future<void> setEnabled(bool enabled) async {
    ++_revision;
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setBool(_key, enabled)) {
      throw StateError('Could not save notification preference');
    }
    if (mounted) state = enabled;
  }
}

final healthNotificationPreferencesProvider =
    StateNotifierProvider<HealthNotificationPreferences, bool?>(
      (ref) => HealthNotificationPreferences(),
    );
