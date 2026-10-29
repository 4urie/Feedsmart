import 'package:feedsmart/features/reports/data/records_repository.dart';
import 'package:feedsmart/features/reports/presentation/saved_records_tabs.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _UnusedClient implements SupabaseClient {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _Repository extends RecordsRepository {
  bool fail = false;
  _Repository() : super(_UnusedClient());
  @override
  Future<List<MetricRecord>> history(String kind) async {
    if (fail) throw StateError('private backend diagnostic');
    return [
      MetricRecord.fromJson({
        'id': 1,
        'source_table': 'sensor_current',
        'source_key': 'esp32_1',
        'operation': 'insert',
        'source_time': '2026-10-29T02:00:00Z',
        'recorded_at': '2026-10-29T02:00:01Z',
        'clock_warning': true,
        'payload': {'ambient_c': 27, 'feed_weight_kg': 20},
      }),
    ];
  }

  @override
  Future<List<BackupRun>> backups() async => [];
}

void main() {
  testWidgets('saved readings show receipt time and clock warning on a phone', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [recordsRepositoryProvider.overrideWithValue(_Repository())],
        child: const MaterialApp(
          home: Scaffold(body: SavedMetricHistoryTab(kind: 'sensors')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('sensor current - esp32_1'), findsOneWidget);
    expect(find.textContaining('Recorded'), findsOneWidget);
    expect(find.textContaining('Source clock'), findsOneWidget);
    expect(find.text('Export displayed'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'cloud read failure does not display demo records or backend details',
    (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            recordsRepositoryProvider.overrideWithValue(
              _Repository()..fail = true,
            ),
          ],
          child: const MaterialApp(
            home: Scaffold(body: SavedMetricHistoryTab(kind: 'all')),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Saved history is unavailable'),
        findsOneWidget,
      );
      expect(find.textContaining('private backend'), findsNothing);
      expect(find.text('Export displayed'), findsNothing);
    },
  );

  testWidgets('no backup run is shown as setup required, not successful', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [recordsRepositoryProvider.overrideWithValue(_Repository())],
        child: const MaterialApp(home: Scaffold(body: BackupRecoveryTab())),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('No backup run recorded'), findsOneWidget);
    expect(find.textContaining('recent backup upload'), findsNothing);
  });
}
