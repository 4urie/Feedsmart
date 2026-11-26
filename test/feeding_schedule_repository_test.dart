import 'dart:convert';

import 'package:feedsmart/features/feeding/data/feeding_schedule_repository.dart';
import 'package:feedsmart/features/iot/iot_providers.dart';
import 'package:feedsmart/models/feeding_schedule.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  late SupabaseClient client;
  late FeedingScheduleRepository repository;
  late List<http.Request> requests;
  setUp(() {
    requests = [];
    client = SupabaseClient(
      'https://test.invalid',
      'test-key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((request) async {
        requests.add(request);
        return http.Response(
          request.method == 'GET'
              ? jsonEncode([
                  {
                    'id': 'morning',
                    'name': 'Morning feed',
                    'cage_id': 'c2',
                    'hour': 8,
                    'minute': 30,
                    'grams': 300,
                    'enabled': true,
                    'last_attempted_at': '2026-11-26T00:30:00Z',
                    'last_run_status': 'skipped',
                    'last_run_reason': 'Feeder offline',
                  },
                ])
              : '',
          request.method == 'GET' ? 200 : 204,
          headers: {'content-type': 'application/json'},
          request: request,
        );
      }),
    );
    repository = FeedingScheduleRepository(client);
  });
  tearDown(() async {
    await client.dispose();
  });
  const schedule = FeedingSchedule(
    id: 'morning',
    name: 'Morning feed',
    cageId: 'c2',
    hour: 8,
    minute: 30,
    grams: 300,
    durationSeconds: 30,
    enabled: true,
  );

  test('add/edit/toggle/delete use the authenticated schedule RPCs', () async {
    await repository.save(schedule);
    expect(requests.last.url.path, endsWith('/rpc/save_feeding_schedule'));
    expect(jsonDecode(requests.last.body), containsPair('p_grams', 300));
    await repository.save(schedule.copyWith(grams: 500, enabled: false));
    final body = jsonDecode(requests.last.body) as Map;
    expect(body['p_id'], 'morning');
    expect(body['p_enabled'], false);
    expect(body['p_grams'], 500);
    await repository.delete('morning');
    expect(requests.last.url.path, endsWith('/rpc/delete_feeding_schedule'));
  });
  test('rejects invalid portions without writing', () async {
    for (final grams in [0, 19]) {
      await expectLater(
        repository.save(schedule.copyWith(grams: grams)),
        throwsFormatException,
      );
    }
    expect(requests, isEmpty);
  });
  test(
    'cloud schedules load immediately and include skipped-run reasons',
    () async {
      final container = ProviderContainer(
        overrides: [
          feedingScheduleRepositoryProvider.overrideWithValue(repository),
        ],
      );
      addTearDown(container.dispose);
      final schedules = await container.read(feedingSchedulesProvider.future);
      expect(
        schedules.single.lastAttemptedAt,
        DateTime.utc(2026, 11, 26, 0, 30),
      );
      expect(schedules.single.lastRunStatus, 'skipped');
      expect(schedules.single.lastRunReason, 'Feeder offline');
      expect(requests, hasLength(1));
    },
  );
  test(
    'cloud failures are surfaced rather than reported as an empty schedule list',
    () async {
      final failedClient = SupabaseClient(
        'https://test.invalid',
        'test-key',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
        httpClient: MockClient(
          (_) async => http.Response(
            '{"message":"offline"}',
            503,
            headers: {'content-type': 'application/json'},
          ),
        ),
      );
      await expectLater(
        FeedingScheduleRepository(failedClient).fetch(),
        throwsA(anything),
      );
      await failedClient.dispose();
    },
  );
}
