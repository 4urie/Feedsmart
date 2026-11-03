import 'dart:convert';
import 'package:feedsmart/api_service.dart';
import 'package:feedsmart/features/settings/presentation/wifi_setup_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  testWidgets('setup screen selects the right feeder on a phone', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const MaterialApp(home: WifiSetupPage()));
    await tester.tap(find.byType(DropdownButtonFormField<int>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Feeder 3').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('SwineSense-Feeder-3'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('verifies selected feeder before sending credentials', () async {
    final calls = <String>[];
    final client = MockClient((request) async {
      calls.add('${request.method} ${request.url.path}');
      if (request.url.path == '/info') {
        return http.Response('{"protocol":1,"feeder":2}', 200);
      }
      expect(request.bodyFields, {
        'ssid': 'School hotspot',
        'password': 'test-password',
      });
      return http.Response('{"saved":true}', 200);
    });
    await ApiService.configureWifi(
      feederNumber: 2,
      ssid: 'School hotspot',
      password: 'test-password',
      client: client,
      baseUrl: 'http://test',
    );
    expect(calls, ['GET /info', 'POST /wifi']);
  });

  test('does not send a password to the wrong feeder', () async {
    var calls = 0;
    final client = MockClient((request) async {
      calls++;
      return http.Response(jsonEncode({'protocol': 1, 'feeder': 1}), 200);
    });
    await expectLater(
      ApiService.configureWifi(
        feederNumber: 3,
        ssid: 'school',
        password: 'test-password',
        client: client,
        baseUrl: 'http://test',
      ),
      throwsA(isA<FormatException>()),
    );
    expect(calls, 1);
  });

  test('reports failed connection without claiming it was saved', () async {
    final client = MockClient(
      (request) async => request.url.path == '/info'
          ? http.Response('{"protocol":1,"feeder":1}', 200)
          : http.Response('Connection failed', 422),
    );
    await expectLater(
      ApiService.configureWifi(
        feederNumber: 1,
        ssid: 'school',
        password: 'test-password',
        client: client,
        baseUrl: 'http://test',
      ),
      throwsA(
        isA<FormatException>().having(
          (e) => e.message,
          'message',
          contains('previous settings were kept'),
        ),
      ),
    );
  });
}
