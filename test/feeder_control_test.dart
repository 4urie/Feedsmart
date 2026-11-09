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
  int fetchCount = 0;
  _WidgetRepository() : super(_UnusedClient());

  @override
  Stream<void> watchChanges(FeederTarget target) => const Stream.empty();

  @override
  Future<FeederSnapshot> fetchStatus(FeederTarget target) async {
    fetchCount++;
    if (failStatus) throw StateError('Network unavailable');
    return FeederSnapshot(
      firmwareVersion: 'feedsmart-weight-1.0',
      lastSeenAt: DateTime.now(),
      armed: true,
      calibrated: true,
      scaleMode: 'hopper',
      commandStatus: status,
    );
  }

  @override
  Future<void> enqueue({
    required String cageId,
    String? expectedFeederId,
    int grams = 50,
    double durationSeconds = 5,
  }) async {
    sent.add({
      'cage_id': cageId,
      'feeder_id': expectedFeederId,
      'grams': grams,
    });
    status = 'pending';
  }
}

void main() {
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
        await tester.ensureVisible(find.text('Refresh status'));
        await tester.tap(find.text('Refresh status'));
        await tester.pumpAndSettle();
        expect(find.text('Last feeding completed'), findsOneWidget);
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
