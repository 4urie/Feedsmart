import 'dart:async';

import 'package:feedsmart/features/cages/data/cages_repository.dart';
import 'package:feedsmart/features/cages/presentation/cage_detail_screen.dart';
import 'package:feedsmart/features/cages/presentation/cages_screen.dart';
import 'package:feedsmart/features/cages/presentation/feeder1_level.dart';
import 'package:feedsmart/features/iot/iot_providers.dart';
import 'package:feedsmart/models/feed_weight.dart';
import 'package:feedsmart/models/sensor_reading.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  final demoReading = SensorReading(
    feedLevel: 80,
    waterLevel: 50,
    temperature: 25,
    airQualityPpm: 0,
    timestamp: DateTime(2026),
  );

  test('missing, invalid and stale weights are unavailable', () {
    final now = DateTime(2026, 11, 9);
    expect(currentFeeder1Weight(null, now), isNull);
    expect(currentFeeder1Weight(const FeedWeight(weightKg: 0), now), isNull);
    expect(
      currentFeeder1Weight(FeedWeight(weightKg: -1, timestamp: now), now),
      isNull,
    );
    expect(
      currentFeeder1Weight(
        FeedWeight(weightKg: double.nan, timestamp: now),
        now,
      ),
      isNull,
    );
    expect(
      currentFeeder1Weight(
        FeedWeight(
          weightKg: 4.5,
          timestamp: now.subtract(const Duration(seconds: 61)),
        ),
        now,
      ),
      isNull,
    );
    expect(
      currentFeeder1Weight(FeedWeight(weightKg: 0, timestamp: now), now),
      0,
    );
  });

  testWidgets('cage card uses live hopper weight and updates', (tester) async {
    final weights = StreamController<FeedWeight?>();
    addTearDown(weights.close);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sensorReadingProvider.overrideWith(
            (ref) => Stream.value(demoReading),
          ),
          feedCurrentProvider.overrideWith((ref) => weights.stream),
        ],
        child: const MaterialApp(home: CagesScreen()),
      ),
    );
    await tester.pump();
    weights.add(FeedWeight(weightKg: 4.5, timestamp: DateTime.now()));
    await tester.pumpAndSettle();
    expect(find.text('Feed: 4.50 / 9 kg (50%)'), findsOneWidget);
    weights.add(FeedWeight(weightKg: 9, timestamp: DateTime.now()));
    await tester.pumpAndSettle();
    expect(find.text('Feed: 9.00 / 9 kg (100%)'), findsOneWidget);
    weights.add(
      FeedWeight(
        weightKg: 2,
        timestamp: DateTime.now().subtract(const Duration(minutes: 2)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Feed: Unavailable'), findsOneWidget);
  });

  testWidgets('detail shows real weight and flags readings over capacity', (
    tester,
  ) async {
    final container = ProviderContainer(
      overrides: [
        feedCurrentProvider.overrideWith(
          (ref) =>
              Stream.value(FeedWeight(weightKg: 10, timestamp: DateTime.now())),
        ),
      ],
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: CageDetailScreen(cageId: 'cage1')),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Feeder 1 feed level'), findsOneWidget);
    expect(find.text('10.00 / 9 kg  (100%)'), findsOneWidget);
    expect(find.text('Reading exceeds the 9 kg capacity.'), findsOneWidget);
    final notifier = container.read(cagesNotifierProvider.notifier);
    await notifier.assignFeeder(notifier.findById('cage2')!, 'feeder1');
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: CageDetailScreen(cageId: 'cage2')),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('10.00 / 9 kg  (100%)'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    container.dispose();
  });
}
