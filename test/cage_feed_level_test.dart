import 'dart:async';

import 'package:feedsmart/features/cages/data/cages_repository.dart';
import 'package:feedsmart/features/cages/presentation/cage_detail_screen.dart';
import 'package:feedsmart/features/cages/presentation/cages_screen.dart';
import 'package:feedsmart/features/cages/presentation/feeder1_level.dart';
import 'package:feedsmart/features/iot/iot_providers.dart';
import 'package:feedsmart/features/feeding/domain/feeder_target.dart';
import 'package:feedsmart/features/feeding/data/feeder_repository.dart';
import 'package:feedsmart/models/feed_weight.dart';
import 'package:feedsmart/models/sensor_reading.dart';
import 'package:feedsmart/shared/widgets/feeder_level_visual.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  // Explicit feeder layout for these display tests, independent of demo defaults.
  setUp(
    () => SharedPreferences.setMockInitialValues({
      'feedsmart_cage_feeder_assignments':
          '{"cage1":"feeder1","cage2":null,"cage3":null}',
    }),
  );

  final demoReading = SensorReading(
    feedLevel: 80,
    waterLevel: 50,
    temperature: 25,
    airQualityPpm: 0,
    timestamp: DateTime(2026),
  );

  testWidgets(
    'offline feeder hides cached weight and recovers on its heartbeat',
    (tester) async {
      final statuses = StreamController<FeederSnapshot>();
      addTearDown(statuses.close);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            feederStatusProvider(2).overrideWith((ref) => statuses.stream),
            managedFeederWeightProvider(2).overrideWith(
              (ref) => Stream.value(
                FeedWeight(weightKg: 4.5, timestamp: DateTime.now()),
              ),
            ),
          ],
          child: const MaterialApp(
            home: Scaffold(
              body: FeederLevelCard(
                target: FeederTarget(2, 'feeder_2', 'esp32_2'),
              ),
            ),
          ),
        ),
      );
      statuses.add(
        FeederSnapshot(
          lastSeenAt: DateTime.now().subtract(const Duration(minutes: 2)),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Device offline'), findsOneWidget);
      expect(
        find.text('Check the device power and Wi-Fi connection.'),
        findsOneWidget,
      );
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(
        tester
            .widget<FeederLevelVisual>(find.byType(FeederLevelVisual))
            .offline,
        isTrue,
      );
      expect(
        tester
            .widget<FeederLevelVisual>(find.byType(FeederLevelVisual))
            .fraction,
        isNull,
      );
      expect(find.textContaining('4.50 / 8 kg'), findsNothing);
      statuses.add(FeederSnapshot(lastSeenAt: DateTime.now()));
      await tester.pumpAndSettle();
      expect(find.text('Device offline'), findsNothing);
      expect(find.text('4.50 / 8 kg  (56%)'), findsOneWidget);
      expect(
        tester
            .widget<FeederLevelVisual>(find.byType(FeederLevelVisual))
            .offline,
        isFalse,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('online feeder with a missing reading is not labeled offline', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          feederStatusProvider(3).overrideWith(
            (ref) => Stream.value(FeederSnapshot(lastSeenAt: DateTime.now())),
          ),
          managedFeederWeightProvider(
            3,
          ).overrideWith((ref) => Stream.value(null)),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: FeederLevelCard(
              target: FeederTarget(3, 'feeder_3', 'esp32_3'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Feed level unavailable'), findsOneWidget);
    expect(find.text('Device offline'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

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

  test(
    'managed feeder levels require a calibrated hopper and a sample time',
    () {
      final now = DateTime.now().toUtc();
      final row = <String, dynamic>{
        'calibrated': true,
        'scale_mode': 'hopper',
        'feed_weight_kg': 2.5,
        'feed_weight_updated_at': now.toIso8601String(),
      };
      expect(managedFeederWeightFromRow(row)?.weightKg, 2.5);
      expect(
        managedFeederWeightFromRow({...row, 'scale_mode': 'tray'}),
        isNull,
      );
      expect(managedFeederWeightFromRow({...row, 'calibrated': false}), isNull);
      expect(
        managedFeederWeightFromRow({...row, 'feed_weight_updated_at': null}),
        isNull,
      );
      expect(
        managedFeederWeightFromRow({...row, 'feed_weight_kg': -1}),
        isNull,
      );
      expect(
        currentFeeder1Weight(
          FeedWeight(
            weightKg: 2.5,
            timestamp: now.subtract(const Duration(seconds: 61)),
          ),
          now,
        ),
        isNull,
      );
    },
  );

  testWidgets('each assigned feeder shows its own weight and capacity', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final container = ProviderContainer(
      overrides: [
        cagesNotifierProvider.overrideWith(
          (ref) => CagesNotifier(null, isFeeding: () => false),
        ),
        sensorReadingProvider.overrideWith((ref) => Stream.value(demoReading)),
        feedCurrentProvider.overrideWith(
          (ref) => Stream.value(
            FeedWeight(weightKg: 4.5, timestamp: DateTime.now()),
          ),
        ),
        managedFeederWeightProvider(2).overrideWith(
          (ref) => Stream.value(
            FeedWeight(weightKg: 2.25, timestamp: DateTime.now()),
          ),
        ),
        managedFeederWeightProvider(3).overrideWith(
          (ref) => Stream.value(
            FeedWeight(weightKg: 2.5, timestamp: DateTime.now()),
          ),
        ),
      ],
    );
    final notifier = container.read(cagesNotifierProvider.notifier);
    await notifier.assignFeeder(notifier.findById('cage2')!, 'feeder_2');
    await notifier.assignFeeder(notifier.findById('cage3')!, 'feeder_3');
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: CagesScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Feed: 4.50 / 8 kg (56%)'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Feed: 2.25 / 8 kg (28%)'), 250);
    expect(find.text('Feed: 2.25 / 8 kg (28%)'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Feed: 2.50 / 8 kg (31%)'), 250);
    expect(find.text('Feed: 2.50 / 8 kg (31%)'), findsOneWidget);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: Scaffold(
            body: FeederLevelCard(
              target: FeederTarget(3, 'feeder_3', 'esp32_3'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Feeder 3 feed level'), findsOneWidget);
    expect(find.text('2.50 / 8 kg  (31%)'), findsOneWidget);
    expect(
      tester.widget<FeederLevelVisual>(find.byType(FeederLevelVisual)).fraction,
      .3125,
    );
    await tester.pumpWidget(const SizedBox.shrink());
    container.dispose();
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
    expect(find.text('Feed: 4.50 / 8 kg (56%)'), findsOneWidget);
    weights.add(FeedWeight(weightKg: 8, timestamp: DateTime.now()));
    await tester.pumpAndSettle();
    expect(find.text('Feed: 8.00 / 8 kg (100%)'), findsOneWidget);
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
    expect(find.text('10.00 / 8 kg  (100%)'), findsOneWidget);
    expect(find.text('Reading exceeds the 8 kg capacity.'), findsOneWidget);
    final notifier = container.read(cagesNotifierProvider.notifier);
    await notifier.assignFeeder(notifier.findById('cage2')!, 'feeder1');
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: CageDetailScreen(cageId: 'cage2')),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('10.00 / 8 kg  (100%)'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    container.dispose();
  });
}
