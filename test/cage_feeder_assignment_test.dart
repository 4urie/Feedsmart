import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:feedsmart/features/cages/data/cages_repository.dart';
import 'package:feedsmart/features/cages/data/supabase_cages_repository.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  for (final failSave in [false, true]) {
    test('moves legacy Feeder 1 alias; failed save=$failSave', () async {
      final requests = <http.Request>[];
      final client = SupabaseClient(
        'https://test.invalid',
        'test-anon',
        httpClient: MockClient((request) async {
          requests.add(request);
          final body = switch (requests.length) {
            1 => '[{"id":"old-cage","feeder_id":"feeder_1"}]',
            2 => '[{"id":"old-cage"}]',
            3 => failSave ? '[]' : '[{"id":"new-cage","feeder_id":"feeder1"}]',
            _ => '[]',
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
      final result = SupabaseCagesRepository(
        client,
      ).assignFeeder('new-cage', 'feeder1');
      if (failSave) {
        await expectLater(result, throwsStateError);
        expect(jsonDecode(requests.last.body), {'feeder_id': 'feeder_1'});
        expect(requests.last.url.queryParameters['id'], 'eq.old-cage');
      } else {
        await result;
        expect(jsonDecode(requests.last.body), {'feeder_id': 'feeder1'});
      }
      expect(
        requests.first.url.queryParameters['feeder_id'],
        'in.("feeder1","feeder_1")',
      );
      expect(requests[1].url.queryParameters['feeder_id'], 'eq.feeder_1');
    });
  }

  test('loads cages and pig assignments without a database relationship', () async {
    final client = SupabaseClient(
      'https://test.invalid',
      'test-anon',
      httpClient: MockClient((request) async {
        final isCages = request.url.path.endsWith('/cages');
        expect(
          request.url.queryParameters['select'],
          isCages ? '*' : 'rfid,cage_id',
        );
        return http.Response(
          isCages
              ? '[{"id":"cage1","name":"Cage 1","feeder_id":"feeder1","capacity":4},{"id":"cage2","name":"Cage 2","feeder_id":"feeder_2","capacity":4}]'
              : '[{"rfid":"pig1","cage_id":"cage2"},{"rfid":"pig2","cage_id":null}]',
          200,
          request: request,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
    addTearDown(client.dispose);
    final cages = await SupabaseCagesRepository(client).fetchCages();
    expect(cages.first.feederId, 'feeder1');
    expect(cages.first.assignedPigIds, isEmpty);
    expect(cages.last.feederId, 'feeder_2');
    expect(cages.last.assignedPigIds, ['pig1']);
  });

  test(
    'configured startup does not replace empty cloud data with demo cages',
    () async {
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
      final notifier = CagesNotifier(SupabaseCagesRepository(client));
      addTearDown(notifier.dispose);
      await notifier.loadRemoteCages();
      expect(notifier.state, isEmpty);
    },
  );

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
          _ => '[{"id":"cage2","feeder_id":"feeder1"}]',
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
            '[{"id":"cage2","feeder_id":"feeder_2"}]',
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

  test('a mismatched saved feeder is not reported as success', () async {
    final client = SupabaseClient(
      'https://test.invalid',
      'test-anon',
      httpClient: MockClient(
        (request) async => http.Response(
          request.method == 'GET' ? '[]' : '[{"id":"cage2","feeder_id":null}]',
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
