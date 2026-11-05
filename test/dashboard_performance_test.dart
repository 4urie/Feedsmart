import 'dart:async';

import 'package:feedsmart/app/app_theme.dart';
import 'package:feedsmart/features/dashboard/presentation/dashboard_screen.dart';
import 'package:feedsmart/features/iot/iot_providers.dart';
import 'package:feedsmart/models/sensor_reading.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('live updates preserve dashboard shell and scroll position', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final readings = StreamController<SensorReading>();
    addTearDown(readings.close);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sensorReadingProvider.overrideWith((ref) => readings.stream),
          farmTemperatureProvider.overrideWith((ref) => const Stream.empty()),
          feedCurrentProvider.overrideWith((ref) => const Stream.empty()),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: const DashboardScreen(),
        ),
      ),
    );
    SensorReading reading(double feed) => SensorReading(
      feedLevel: feed,
      waterLevel: 70,
      temperature: 28,
      airQualityPpm: 0,
      timestamp: DateTime(2026),
    );

    readings.add(reading(80));
    await tester.pumpAndSettle();
    final shell = tester.widget<Scaffold>(find.byType(Scaffold));
    await tester.scrollUntilVisible(
      find.text('Live Sensors'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    final scroll = tester.state<ScrollableState>(find.byType(Scrollable).first);
    final offset = scroll.position.pixels;

    readings.add(reading(42));
    await tester.pumpAndSettle();
    expect(identical(tester.widget(find.byType(Scaffold)), shell), isTrue);
    expect(scroll.position.pixels, offset);
    expect(find.text('42% '), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
