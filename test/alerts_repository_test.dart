import 'dart:convert';
import 'package:feedsmart/features/notifications/data/alerts_repository.dart';
import 'package:feedsmart/models/alert_item.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  test(
    'server identity, acknowledgement and recovery survive a new fetch',
    () async {
      var acked = false;
      final client = SupabaseClient(
        'https://example.supabase.co',
        'test',
        httpClient: MockClient((request) async {
          if (request.url.path.endsWith('acknowledge_live_alert')) {
            expect(jsonDecode(request.body), {
              'p_id': 'stable-id',
              'p_expected_severity': 'critical',
            });
            acked = true;
            return http.Response('', 204, request: request);
          }
          if (request.url.path.endsWith('refresh_live_alerts')) {
            return http.Response('', 204, request: request);
          }
          return http.Response(
            jsonEncode([
              {
                'id': 'stable-id',
                'type': 'waterLow',
                'severity': 'critical',
                'message': 'Tank low',
                'timestamp': '2026-11-11T01:00:00Z',
                'acknowledged': acked,
                'resolved_at': null,
              },
            ]),
            200,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }),
      );
      final repository = AlertsRepository(client);
      expect((await repository.fetch()).single.needsAttention, true);
      await repository.acknowledge(
        'stable-id',
        severity: AlertSeverity.critical,
      );
      final restored = (await AlertsRepository(client).fetch()).single;
      expect(restored.id, 'stable-id');
      expect(restored.acknowledged, true);
      expect(restored.needsAttention, false);
      await client.dispose();
    },
  );
  test(
    'network and database errors cannot become a healthy empty list',
    () async {
      final client = SupabaseClient(
        'https://example.supabase.co',
        'test',
        httpClient: MockClient(
          (request) async => http.Response(
            '{"message":"unavailable"}',
            503,
            headers: {'content-type': 'application/json'},
            request: request,
          ),
        ),
      );
      await expectLater(
        AlertsRepository(client).fetch(),
        throwsA(isA<PostgrestException>()),
      );
      await client.dispose();
    },
  );
}
