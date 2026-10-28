import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:feedsmart/features/cages/data/supabase_cages_repository.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  test('moves a feeder from its previous cage', () async {
    final requests = <http.Request>[];
    final client = SupabaseClient(
      'https://test.invalid',
      'test-anon',
      httpClient: MockClient((request) async {
        requests.add(request);
        final body = switch (requests.length) {
          1 => '[{"id":"cage1"}]',
          2 => '[{"id":"cage1"}]',
          _ => '[{"id":"cage2"}]',
        };
        return http.Response(
          body,
          200,
          request: request,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
    addTearDown(client.dispose);

    await SupabaseCagesRepository(client).assignFeeder('cage2', 'feeder1');

    expect(requests.map((request) => request.method), [
      'GET',
      'PATCH',
      'PATCH',
    ]);
    expect(requests[1].url.queryParameters['id'], 'eq.cage1');
    expect(jsonDecode(requests[1].body), {'feeder_id': null});
    expect(requests[2].url.queryParameters['id'], 'eq.cage2');
    expect(jsonDecode(requests[2].body), {'feeder_id': 'feeder1'});
  });

  test(
    'assignment updates only the selected field of the requested cage',
    () async {
      late http.Request captured;
      final client = SupabaseClient(
        'https://test.invalid',
        'test-anon',
        httpClient: MockClient((request) async {
          captured = request;
          return http.Response(
            '[{"id":"cage2"}]',
            200,
            request: request,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
      addTearDown(client.dispose);
      await SupabaseCagesRepository(client).assignFeeder('cage2', 'feeder_2');
      expect(captured.method, 'PATCH');
      expect(captured.url.queryParameters['id'], 'eq.cage2');
      expect(jsonDecode(captured.body), {'feeder_id': 'feeder_2'});
    },
  );

  test('an update with no visible rows is not reported as success', () async {
    final client = SupabaseClient(
      'https://test.invalid',
      'test-anon',
      httpClient: MockClient(
        (request) async => http.Response(
          '[]',
          200,
          request: request,
          headers: {'content-type': 'application/json'},
        ),
      ),
    );
    addTearDown(client.dispose);
    await expectLater(
      SupabaseCagesRepository(client).assignFeeder('cage2', 'feeder_2'),
      throwsStateError,
    );
  });
}
