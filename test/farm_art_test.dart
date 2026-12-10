  import 'package:feedsmart/features/iot/iot_providers.dart';
import 'package:feedsmart/features/sensors/presentation/sensors_hub_screen.dart';
import 'package:feedsmart/models/feed_weight.dart';
import 'package:feedsmart/models/sensor_reading.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'dart:ui' as ui;

import 'package:feedsmart/app/app_theme.dart';
import 'package:feedsmart/shared/widgets/farm_art.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('illustrated sensor tiles retain readings at 320px', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final reading = SensorReading(
      feedLevel: 17,
      waterLevel: 8,
      temperature: 25,
      airQualityPpm: 0,
      timestamp: DateTime(2026, 1, 1),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedWaterDemoModeProvider.overrideWithValue(false),
          sensorReadingProvider.overrideWith((ref) => Stream.value(reading)),
          sharedWaterLevelProvider.overrideWithValue(const AsyncData(null)),
          feedCurrentProvider.overrideWith(
            (ref) => Stream.value(
              FeedWeight(weightKg: 6.4, timestamp: DateTime.now()),
            ),
          ),
          farmTemperatureProvider.overrideWith((ref) => Stream.value(null)),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: const SensorsHubScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('No water reading').hitTestable(), findsOneWidget);
    expect(find.text('25.0 C').hitTestable(), findsOneWidget);
    final hopperLabel = find.text('6.40 / 8 kg  (80%)');
    await tester.ensureVisible(hopperLabel);
    await tester.pumpAndSettle();
    expect(hopperLabel.hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('bundled artwork matches the atlas coordinates', (tester) async {
    await tester.runAsync(() async {
      final data = await rootBundle.load(FarmAsset.sheet);
      final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
      final frame = await codec.getNextFrame();
      expect(frame.image.width, 1672);
      expect(frame.image.height, 941);
      frame.image.dispose();
      codec.dispose();
    });
  });

  for (final dark in [false, true]) {
    testWidgets(
      'artwork fits narrow layouts in ${dark ? 'dark' : 'light'} mode',
      (tester) async {
        tester.view.physicalSize = const Size(320, 1400);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(
          MaterialApp(
            theme: dark ? AppTheme.dark : AppTheme.light,
            home: Scaffold(
              body: SingleChildScrollView(
                child: Wrap(
                  children: [
                    for (final asset in FarmAsset.values)
                      SizedBox(
                        width: 160,
                        child: Column(
                          children: [
                            FarmArt(asset, width: 150, height: 110),
                            Text(asset.name),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.runAsync(
          () => precacheImage(
            const AssetImage(FarmAsset.sheet),
            tester.element(find.byType(Scaffold)),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(FarmArt), findsNWidgets(FarmAsset.values.length));
        expect(tester.takeException(), isNull);
      },
    );
  }
}
