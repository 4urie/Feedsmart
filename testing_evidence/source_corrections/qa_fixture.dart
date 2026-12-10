import 'package:feedsmart/app/app_theme.dart';
import 'package:feedsmart/features/cages/presentation/cage_detail_screen.dart';
import 'package:feedsmart/features/cages/presentation/cages_screen.dart';
import 'package:feedsmart/features/cages/presentation/feeder1_level.dart';
import 'package:feedsmart/features/feeding/domain/feeder_target.dart';
import 'package:feedsmart/features/feeding/data/feeder_repository.dart';
import 'package:feedsmart/features/iot/iot_providers.dart';
import 'package:feedsmart/features/sensors/presentation/sensors_hub_screen.dart';
import 'package:feedsmart/models/feed_weight.dart';
import 'package:feedsmart/models/sensor_reading.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized().ensureSemantics();
  final scene = Uri.base.queryParameters['scene']!;
  final sensor = scene.startsWith('sensor');
  final multi = scene == 'B';
  SharedPreferences.setMockInitialValues({
    'feedsmart_cage_feeder_assignments': multi
        ? '{"cage1":"feeder1","cage2":"feeder_2","cage3":"feeder_3"}'
        : '{"cage1":"feeder1","cage2":null,"cage3":null}',
  });
  final now = DateTime.now();
  FeedWeight weight(double value) => FeedWeight(weightKg: value, timestamp: now);
  final sample = scene == 'sensor-null' ? null : weight(sensor ? 6.4 : scene == 'D' ? 10 : 4.5);
  runApp(ProviderScope(overrides: [
    sensorReadingProvider.overrideWith((ref) => Stream.value(SensorReading(
      feedLevel: scene == 'sensor-weight' ? 17 : 80, waterLevel: sensor ? 8 : 50,
      temperature: 25, airQualityPpm: 0, timestamp: DateTime(2026)))),
    feedCurrentProvider.overrideWith((ref) => Stream.value(sample)),
    for (final number in [1,2,3])
      feederStatusProvider(number).overrideWith((ref) => Stream.value(FeederSnapshot(lastSeenAt: now))),
    managedFeederWeightProvider(2).overrideWith((ref) => Stream.value(sensor ? null : weight(multi ? 2.25 : 4.5))),
    managedFeederWeightProvider(3).overrideWith((ref) => Stream.value(multi ? weight(2.5) : null)),
    sharedWaterDemoModeProvider.overrideWithValue(false),
    sharedWaterLevelProvider.overrideWithValue(const AsyncData(null)),
    farmTemperatureProvider.overrideWith((ref) => Stream.value(null)),
  ], child: MaterialApp(debugShowCheckedModeBanner: false, theme: sensor ? AppTheme.light : null,
    home: sensor ? const SensorsHubScreen() : scene == 'A'
      ? const Scaffold(body: FeederLevelCard(target: FeederTarget(2,'feeder_2','esp32_2')))
      : scene == 'D' ? const CageDetailScreen(cageId: 'cage1') : const CagesScreen())));
}
