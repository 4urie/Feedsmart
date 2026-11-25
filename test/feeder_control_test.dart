import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:feedsmart/app/app_theme.dart';
import 'package:feedsmart/features/cages/domain/cage.dart';
import 'package:feedsmart/features/feeding/data/feeder_repository.dart';
import 'package:feedsmart/features/feeding/presentation/feeder_control_card.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:feedsmart/features/feeding/domain/feeder_target.dart';

class _UnusedClient implements SupabaseClient {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _WidgetRepository extends FeederRepository {
  final sent = <Map<String, dynamic>>[];
  String? status;
  bool failStatus = false;
  bool online = true;
  double? requestedGrams;
  double? dispensedGrams;
  double? lastSettledGrams;
  String? resultReason;
  int fetchCount = 0;
  Object? enqueueError;
  _WidgetRepository() : super(_UnusedClient());

  @override
  Stream<void> watchChanges(FeederTarget target) => const Stream.empty();

  @override
  Future<FeederSnapshot> fetchStatus(FeederTarget target) async {
    fetchCount++;
    if (failStatus) throw StateError('Network unavailable');
    return FeederSnapshot(
      firmwareVersion: target.number == 1
          ? 'feedsmart-time-1.0'
          : 'single-feeder-cloud-1.4',
      lastSeenAt: online
          ? DateTime.now()
          : DateTime.now().subtract(const Duration(minutes: 2)),
      armed: true,
      calibrated: true,
      scaleMode: 'hopper',
      commandStatus: status,
      requestedGrams: requestedGrams,
      dispensedGrams: dispensedGrams,
      lastSettledGrams: lastSettledGrams,
      resultReason: resultReason,
    );
  }

  @override
  Future<void> enqueue({
    required String cageId,
    String? expectedFeederId,
    int grams = 50,
    double durationSeconds = 5,
  }) async {
    if (enqueueError != null) throw enqueueError!;
    sent.add({
      'cage_id': cageId,
      'feeder_id': expectedFeederId,
      'grams': grams,
    });
    status = 'pending';
  }
}

void main() {
  testWidgets(
    'Feeder 1 displays the database rejection instead of silently returning idle',
    (tester) async {
      final repository = _WidgetRepository()
        ..enqueueError = const PostgrestException(
          message: 'Enable feeding on this controller first',
        );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [feederRepositoryProvider.overrideWithValue(repository)],
          child: const MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: FeederControlCard(
                  cage: Cage(
                    id: 'cage',
                    name: 'Cage',
                    feederId: 'feeder1',
                    capacity: 5,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Dispense feed'));
      await tester.tap(find.text('Dispense feed'));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(SnackBar),
          matching: find.text(
            'Command rejected: Enable feeding on this controller first',
          ),
        ),
        findsOneWidget,
      );
      expect(repository.sent, isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets(
    'failed feeder shows last settled progress with unknown final amount',
    (tester) async {
      final repository = _WidgetRepository()
        ..status = 'failed'
        ..requestedGrams = 300
        ..lastSettledGrams = 148.6
        ..resultReason = 'no feed flow';
      await tester.pumpWidget(
        ProviderScope(
          overrides: [feederRepositoryProvider.overrideWithValue(repository)],
          child: const MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: FeederControlCard(
                  cage: Cage(
                    id: '2',
                    name: 'Cage',
                    feederId: 'feeder_2',
                    capacity: 5,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Failed'), findsOneWidget);
      expect(find.text('148.6'), findsOneWidget);
      expect(
        find.text('Last settled reading: 148.6 g. Final amount unknown.'),
        findsOneWidget,
      );
      expect(
        find.text('Remaining based on last reading: 151.4 g'),
        findsOneWidget,
      );
      expect(find.text('Underfed'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'failed feeder without a settled reading leaves progress unknown',
    (tester) async {
      final repository = _WidgetRepository()
        ..status = 'failed'
        ..requestedGrams = 300
        ..resultReason = 'no feed flow';
      await tester.pumpWidget(
        ProviderScope(
          overrides: [feederRepositoryProvider.overrideWithValue(repository)],
          child: const MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: FeederControlCard(
                  cage: Cage(
                    id: '2',
                    name: 'Cage',
                    feederId: 'feeder_2',
                    capacity: 5,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text(
          'The feeder stops after the requested weight leaves the hopper.',
        ),
        findsOneWidget,
      );
      expect(
        find.textContaining('Remaining based on last reading'),
        findsNothing,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  for (final feederId in ['feeder_2', 'feeder_3']) {
    testWidgets('$feederId displays the measured overfed result', (
      tester,
    ) async {
      final repository = _WidgetRepository()
        ..status = 'failed'
        ..requestedGrams = 300
        ..dispensedGrams = 321
        ..resultReason = 'amount exceeded tolerance';
      await tester.pumpWidget(
        ProviderScope(
          overrides: [feederRepositoryProvider.overrideWithValue(repository)],
          child: MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: FeederControlCard(
                  cage: Cage(
                    id: 'cage',
                    name: 'Cage',
                    feederId: feederId,
                    capacity: 5,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Overfed'), findsOneWidget);
      expect(find.text('321'), findsOneWidget);
      expect(find.text('/ 300 g'), findsOneWidget);
      expect(
        find.text('The measured portion exceeded the tolerance.'),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('shows a measured partial result and keeps the button usable', (
    tester,
  ) async {
    final repository = _WidgetRepository()
      ..status = 'failed'
      ..requestedGrams = 300
      ..dispensedGrams = 267.4
      ..resultReason = 'no feed flow';
    await tester.pumpWidget(
      ProviderScope(
        overrides: [feederRepositoryProvider.overrideWithValue(repository)],
        child: const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: FeederControlCard(
                cage: Cage(
                  id: '1',
                  name: 'Cage',
                  feederId: 'feeder1',
                  capacity: 5,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Partially dispensed'), findsOneWidget);
    expect(find.text('Underfed'), findsOneWidget);
    expect(find.text('/ 300 g'), findsOneWidget);
    expect(find.text('267'), findsOneWidget);
    expect(find.text('Remaining: 33 g'), findsOneWidget);
    expect(find.text('Feed flow stopped before the target.'), findsOneWidget);
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNotNull,
    );
    await tester.tap(find.text('View details'));
    await tester.pumpAndSettle();
    expect(find.text('no feed flow'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'offline feeder remains disabled and acknowledged is not completion',
    (tester) async {
      final repository = _WidgetRepository()
        ..online = false
        ..status = 'processing'
        ..requestedGrams = 200;
      tester.view.physicalSize = const Size(320, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [feederRepositoryProvider.overrideWithValue(repository)],
          child: const MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: FeederControlCard(
                  cage: Cage(
                    id: '1',
                    name: 'Cage',
                    feederId: 'feeder1',
                    capacity: 5,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Offline'), findsOneWidget);
      expect(find.text('Acknowledged'), findsOneWidget);
      expect(find.text('Last feeding completed'), findsNothing);
      expect(
        find.text('The feeder is measuring how much feed leaves the hopper.'),
        findsOneWidget,
      );
      expect(
        tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNull,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  test('partial result requires a reliable measured shortfall', () {
    expect(
      const FeederSnapshot(
        commandStatus: 'failed',
        requestedGrams: 300,
        dispensedGrams: 267,
        resultReason: 'time limit reached',
      ).isPartial,
      isTrue,
    );
    expect(
      const FeederSnapshot(
        commandStatus: 'failed',
        requestedGrams: 300,
        dispensedGrams: 267,
        resultReason: 'scale unavailable or unstable',
      ).isPartial,
      isFalse,
    );
    expect(
      const FeederSnapshot(
        commandStatus: 'failed',
        requestedGrams: 300,
        resultReason: 'no feed flow',
      ).isPartial,
      isFalse,
    );
    expect(
      const FeederSnapshot(
        commandStatus: 'failed',
        requestedGrams: 300,
        dispensedGrams: 320,
        resultReason: 'time limit reached',
      ).isPartial,
      isFalse,
    );
    expect(
      const FeederSnapshot(
        commandStatus: 'processing',
        requestedGrams: 300,
        dispensedGrams: 267,
        resultReason: 'no feed flow',
      ).isPartial,
      isFalse,
    );
  });

  testWidgets('fallback status polling runs every 15 seconds', (tester) async {
    final repository = _WidgetRepository();
    final subscription = repository
        .watchStatus(FeederTarget.all.first)
        .listen((_) {});
    await tester.pump();
    expect(repository.fetchCount, 1);
    await tester.pump(const Duration(seconds: 14));
    expect(repository.fetchCount, 1);
    await tester.pump(const Duration(seconds: 1));
    expect(repository.fetchCount, 2);
    subscription.cancel();
    await tester.pump();
  });

  testWidgets('status clock only emits when the online state changes', (
    tester,
  ) async {
    final repository = _WidgetRepository();
    final base = DateTime.now();
    var now = base;
    final statuses = <FeederSnapshot>[];
    final subscription = repository
        .watchStatus(FeederTarget.all.first, now: () => now)
        .listen(statuses.add);
    await tester.pump();
    expect(statuses, hasLength(1));
    now = base.add(const Duration(seconds: 5));
    await tester.pump(const Duration(seconds: 5));
    expect(statuses, hasLength(1));
    now = base.add(const Duration(seconds: 31));
    await tester.pump(const Duration(seconds: 1));
    expect(statuses, hasLength(2));
    expect(statuses.last.isOnline, isFalse);
    subscription.cancel();
    await tester.pump();
  });

  for (final feederId in ['feeder1', 'feeder_3']) {
    testWidgets(
      '$feederId sends grams and waits for real completion on a phone',
      (tester) async {
        final repository = _WidgetRepository();
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [feederRepositoryProvider.overrideWithValue(repository)],
            child: MaterialApp(
              theme: AppTheme.light,
              home: Scaffold(
                body: SingleChildScrollView(
                  child: FeederControlCard(
                    cage: Cage(
                      id: 'cage3',
                      name: 'Cage 3',
                      feederId: feederId,
                      capacity: 5,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Feed amount (g)'), findsOneWidget);
        expect(find.text('Online'), findsOneWidget);
        if (feederId == 'feeder1') {
          await tester.tap(find.text('500 g'));
          await tester.pump();
        }
        await tester.ensureVisible(find.text('Dispense feed'));
        await tester.tap(find.text('Dispense feed'));
        await tester.pumpAndSettle();
        expect(repository.sent.single['feeder_id'], feederId);
        expect(repository.sent.single['cage_id'], 'cage3');
        expect(
          repository.sent.single['grams'],
          feederId == 'feeder1' ? 500 : 50,
        );
        expect(find.text('Waiting for feeder'), findsOneWidget);
        await tester.pump(const Duration(seconds: 35));
        await tester.pumpAndSettle();
        expect(find.text('Last feeding completed'), findsNothing);
        expect(repository.sent, hasLength(1));
        repository.status = 'done';
        repository.requestedGrams = feederId == 'feeder1' ? 500 : 400;
        repository.dispensedGrams = repository.requestedGrams;
        await tester.ensureVisible(find.text('Refresh status'));
        await tester.tap(find.text('Refresh status'));
        await tester.pumpAndSettle();
        expect(find.text('Last feeding completed'), findsOneWidget);
        expect(
          find.text(feederId == 'feeder1' ? '530' : '450'),
          findsOneWidget,
        );
        expect(
          find.text(
            feederId == 'feeder1'
                ? 'Estimated excess: 30 g'
                : 'Estimated excess: 50 g',
          ),
          findsOneWidget,
        );
        expect(
          find.textContaining(
            feederId == 'feeder1'
                ? 'Actual weight: 500 g'
                : 'Actual weight: 400 g',
          ),
          findsOneWidget,
        );
        repository.failStatus = true;
        await tester.ensureVisible(find.text('Refresh status'));
        await tester.tap(find.text('Refresh status'));
        await tester.pumpAndSettle();
        expect(
          find.text(
            'Unable to check this feeder. Check your connection and retry.',
          ),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }
}
