import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// A local HTTP double. No test requests reach Supabase or physical devices.
class FeederTestBackend {
  String? assignedId = 'feeder_3';
  String? firmwareVersion;
  bool online = true;
  bool calibrated = true;
  bool armed = true;
  String mode = 'hopper';
  String? status;
  int? requestedGrams;
  double? dispensedGrams;
  double? lastSettledGrams;
  String? resultReason;
  bool statusFails = false;
  final inserts = <Map<String, dynamic>>[];
  final queriedDevices = <String>[];
  late final SupabaseClient client;

  FeederTestBackend() {
    client = SupabaseClient(
      'https://test.invalid',
      'test-anon',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient(_handle),
    );
  }

  Future<void> signIn() => client.auth
      .signInWithPassword(email: 'test@example.com', password: 'test-password')
      .then((_) {});

  Future<http.Response> _handle(http.Request request) async {
    http.Response json(Object body, [int code = 200]) => http.Response(
      jsonEncode(body),
      code,
      request: request,
      headers: {'content-type': 'application/json'},
    );
    if (request.url.path == '/auth/v1/token') {
      final expires =
          DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch ~/
          1000;
      String part(Object value) =>
          base64Url.encode(utf8.encode(jsonEncode(value))).replaceAll('=', '');
      return json({
        'access_token':
            '${part({'alg': 'HS256'})}.${part({'exp': expires, 'sub': 'test-user', 'role': 'authenticated'})}.signature',
        'refresh_token': 'test-refresh',
        'expires_in': 3600,
        'token_type': 'bearer',
        'user': {
          'id': 'test-user',
          'aud': 'authenticated',
          'role': 'authenticated',
          'email': 'test@example.com',
          'created_at': '2026-01-01T00:00:00Z',
          'app_metadata': <String, dynamic>{},
          'user_metadata': <String, dynamic>{},
        },
      });
    }
    if (request.url.path.endsWith('/cages')) {
      return json({'feeder_id': assignedId});
    }
    if (request.url.path.endsWith('/devices')) {
      queriedDevices.add(request.url.queryParameters['device_id']!);
      if (statusFails) return json({'message': 'not available'}, 500);
      return json([
        {
          'last_seen_at': DateTime.now()
              .subtract(Duration(minutes: online ? 0 : 10))
              .toUtc()
              .toIso8601String(),
          'firmware_version':
              firmwareVersion ??
              (assignedId == 'feeder1' || assignedId == 'feeder_1'
                  ? 'feedsmart-weight-1.0'
                  : 'single-feeder-cloud-1.3'),
          'armed': armed,
          'calibrated': calibrated,
          'scale_mode': mode,
        },
      ]);
    }
    if (request.url.path.endsWith('/feed_commands')) {
      if (request.method == 'POST') {
        inserts.add(Map<String, dynamic>.from(jsonDecode(request.body) as Map));
        status = 'pending';
        return http.Response('', 201, request: request);
      }
      final activeQuery = request.url.queryParameters.containsKey('status');
      if (status == null ||
          (activeQuery && status != 'pending' && status != 'processing')) {
        return json([]);
      }
      return json([
        {
          'status': status,
          'grams': requestedGrams,
          'dispensed_grams': dispensedGrams,
          'last_settled_grams': lastSettledGrams,
          'result_reason': resultReason,
          'created_at': DateTime.now().toUtc().toIso8601String(),
        },
      ]);
    }
    return json({'message': 'Unexpected test request'}, 404);
  }
}
