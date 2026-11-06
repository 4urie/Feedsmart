import 'dart:async';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../core/supabase_config.dart';

/// Push is optional until the user enables it on an authenticated Android phone.
class TemperaturePushService {
  TemperaturePushService._();
  static final instance = TemperaturePushService._();
  bool _ready = false;
  Future<void>? _initializing;
  StreamSubscription<String>? _tokenSubscription;
  StreamSubscription<RemoteMessage>? _messageSubscription, _openedSubscription;
  void Function(RemoteMessage)? onMessage;
  VoidCallback? onOpen;
  bool _pendingOpen = false;
  bool get supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Future<void> initialize() {
    if (_ready || !supported) return Future.value();
    return _initializing ??= _initialize().whenComplete(
      () => _initializing = null,
    );
  }

  Future<void> _initialize() async {
    if (Firebase.apps.isEmpty) await Firebase.initializeApp();
    _ready = true;
    _tokenSubscription = FirebaseMessaging.instance.onTokenRefresh.listen((
      token,
    ) {
      unawaited(_registerIfOptedIn(token).catchError((Object _) {}));
    });
    _messageSubscription = FirebaseMessaging.onMessage.listen((message) {
      if (message.data['type'] == 'temperature_alert') onMessage?.call(message);
    });
    _openedSubscription = FirebaseMessaging.onMessageOpenedApp.listen(_open);
    final initial = await FirebaseMessaging.instance.getInitialMessage();
    if (initial != null) _open(initial);
  }

  void _open(RemoteMessage message) {
    if (message.data['type'] != 'temperature_alert') return;
    if (onOpen == null) {
      _pendingOpen = true;
    } else {
      onOpen!();
    }
  }

  void deliverPendingOpen() {
    if (_pendingOpen && onOpen != null) {
      _pendingOpen = false;
      onOpen!();
    }
  }

  Future<void> _register(String token) async {
    final client = SupabaseConfig.client;
    if (client?.auth.currentUser == null) {
      throw StateError('Sign in to enable temperature alerts.');
    }
    await client!
        .rpc('register_temperature_push', params: {'p_token': token})
        .timeout(const Duration(seconds: 5));
  }

  Future<bool> _isOptedIn() async {
    final id = SupabaseConfig.client?.auth.currentUser?.id;
    if (id == null) return false;
    return (await SharedPreferences.getInstance()).getBool(
          'temperature_push_$id',
        ) ??
        false;
  }

  Future<void> _registerIfOptedIn(String token) async {
    if (await _isOptedIn()) {
      await _register(token);
    }
  }

  Future<void> _createChannel() async {
    await FlutterLocalNotificationsPlugin()
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.createNotificationChannel(
          const AndroidNotificationChannel(
            'temperature_alerts',
            'Temperature alerts',
            description: 'High temperature and sensor availability alerts',
            importance: Importance.high,
          ),
        );
  }

  Future<bool> enable() async {
    if (!supported) {
      throw StateError(
        'Temperature push notifications currently support Android phones.',
      );
    }
    await initialize();
    final settings = await FirebaseMessaging.instance.requestPermission(
      alert: true,
      badge: true,
      sound: true,
    );
    if (settings.authorizationStatus != AuthorizationStatus.authorized &&
        settings.authorizationStatus != AuthorizationStatus.provisional) {
      return false;
    }
    final token = await FirebaseMessaging.instance.getToken();
    if (token == null) {
      throw StateError(
        'Phone registration is unavailable. Check Google Play services.',
      );
    }
    await _createChannel();
    await _register(token);
    final id = SupabaseConfig.client!.auth.currentUser!.id;
    await (await SharedPreferences.getInstance()).setBool(
      'temperature_push_$id',
      true,
    );
    return true;
  }

  Future<bool> refreshIfEnabled() async {
    if (!supported ||
        SupabaseConfig.client?.auth.currentUser == null ||
        !await _isOptedIn()) {
      return false;
    }
    await initialize();
    final settings = await FirebaseMessaging.instance.getNotificationSettings();
    if (settings.authorizationStatus != AuthorizationStatus.authorized &&
        settings.authorizationStatus != AuthorizationStatus.provisional) {
      return false;
    }
    final token = await FirebaseMessaging.instance.getToken();
    if (token == null) return false;
    await _createChannel();
    await _register(token);
    return true;
  }

  Future<void> signOut() async {
    final id = SupabaseConfig.client?.auth.currentUser?.id;
    if (id != null) {
      await (await SharedPreferences.getInstance()).remove(
        'temperature_push_$id',
      );
    }
    if (!_ready) return;
    try {
      final token = await FirebaseMessaging.instance.getToken();
      if (token != null && SupabaseConfig.client?.auth.currentUser != null) {
        await SupabaseConfig.client!
            .rpc('unregister_temperature_push', params: {'p_token': token})
            .timeout(const Duration(seconds: 3));
      }
    } catch (_) {
      // Delete the local token even if the network is unavailable.
    }
    try {
      await FirebaseMessaging.instance.deleteToken().timeout(
        const Duration(seconds: 3),
      );
    } catch (_) {}
  }

  Future<void> dispose() async {
    await _tokenSubscription?.cancel();
    await _messageSubscription?.cancel();
    await _openedSubscription?.cancel();
    _ready = false;
  }
}
