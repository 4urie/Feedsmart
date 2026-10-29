import 'package:feedsmart/features/cages/presentation/cage_detail_screen.dart';
import 'package:feedsmart/features/cages/presentation/cages_screen.dart';
import 'package:feedsmart/features/iot/iot_providers.dart';
import 'package:feedsmart/features/sensors/presentation/sensors_hub_screen.dart';
import 'package:feedsmart/features/sensors/presentation/water_sensor_screen.dart';
import 'package:feedsmart/models/analysis_result.dart';
import 'package:feedsmart/models/sensor_reading.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

final reading = SensorReading(
  feedLevel: 80,
  waterLevel: 8,
  temperature: 25,
  humidity: 50,
  airQualityPpm: 0,
  timestamp: DateTime(2026, 1, 1),
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
    'unavailable water does not generate a demo-derived low-water alert',
    () {
      final result = AnalysisResult.analyze(reading, includeWater: false);
      expect(
        result.reasons.any((reason) => reason.contains('Water critically low')),
        isFalse,
      );
      expect(result.reasons.single, contains('water level unavailable'));
      expect(AnalysisResult.analyze(reading).condition, PenCondition.depleted);
    },
  );

  testWidgets('cage list shows one shared water container for all cages', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedWaterDemoModeProvider.overrideWithValue(true),
          sensorReadingProvider.overrideWith((ref) => Stream.value(reading)),
        ],
        child: const MaterialApp(home: CagesScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Shared water container'), findsOneWidget);
    expect(
      find.textContaining('One container supplies all cages'),
      findsOneWidget,
    );
    expect(find.textContaining('8% (demo)'), findsOneWidget);
    expect(find.textContaining('Water:'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('cage detail shows shared water without per-cage consumption', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedWaterDemoModeProvider.overrideWithValue(true),
          sensorReadingProvider.overrideWith((ref) => Stream.value(reading)),
        ],
        child: const MaterialApp(home: CageDetailScreen(cageId: 'cage1')),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Cage Feed Today'), findsOneWidget);
    expect(find.text('Shared water container'), findsOneWidget);
    expect(
      find.textContaining('Per-cage water use is not measured'),
      findsOneWidget,
    );
    expect(find.textContaining('5600 / 8000'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('cloud mode does not display simulated water values', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedWaterDemoModeProvider.overrideWithValue(false),
          sensorReadingProvider.overrideWith((ref) => Stream.value(reading)),
          feedCurrentProvider.overrideWith((ref) => Stream.value(null)),
          farmTemperatureProvider.overrideWith((ref) => Stream.value(null)),
        ],
        child: const MaterialApp(home: SensorsHubScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Shared Water'), findsOneWidget);
    expect(find.text('Unavailable'), findsOneWidget);
    expect(find.text('8%'), findsNothing);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(
      ProviderScope(
        overrides: [sharedWaterDemoModeProvider.overrideWithValue(false)],
        child: const MaterialApp(home: WaterSensorScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.textContaining(
        'Live water level and consumption data are not available yet',
      ),
      findsOneWidget,
    );
    expect(find.text('~12 L'), findsNothing);
  });
}
