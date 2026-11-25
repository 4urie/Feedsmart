import 'dart:async';
import 'package:feedsmart/app/app_theme.dart';
import 'package:feedsmart/features/auth/domain/app_user.dart';
import 'package:feedsmart/features/auth/domain/user_permission.dart';
import 'package:feedsmart/features/auth/domain/user_role.dart';
import 'package:feedsmart/features/auth/presentation/auth_providers.dart';
import 'package:feedsmart/features/cooling/data/cooling_repository.dart';
import 'package:feedsmart/features/cooling/domain/cooling_status.dart';
import 'package:feedsmart/features/cooling/presentation/cooling_control_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _UnusedClient implements SupabaseClient {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _Repository extends CoolingRepository {
  _Repository() : super(_UnusedClient());
  String state = 'OFF';
  bool fail = false;
  Completer<int>? heldStart;
  Completer<void>? heldAutomatic;
  bool autoSupported = false, autoEnabled = false;
  int? runtimeRemainingMs;
  Duration reportAge = Duration.zero;
  final automaticRevisions = <int>[];
  final requests = <String>[];
  final actions = <bool>[];
  final durations = <int>[];
  @override
  Stream<CoolingStatus> watch() => Stream.value(
    CoolingStatus({
      'boot_id': 'test',
      'reported_at': DateTime.now()
          .toUtc()
          .subtract(reportAge)
          .toIso8601String(),
      'state': state,
      'output_on': state == 'RUNNING',
      'hardware_ready': true,
      'commissioned': true,
      'automatic_supported': autoSupported,
      'automatic_requested': autoEnabled,
      'automatic_enabled': autoEnabled,
      'automatic_revision': 12,
      'runtime_remaining_ms': runtimeRemainingMs,
    }),
  );
  @override
  Future<void> enableAutomatic({
    required int expectedRevision,
    required String expectedBootId,
  }) async {
    expect(expectedBootId, 'test');
    automaticRevisions.add(expectedRevision);
    if (heldAutomatic != null) await heldAutomatic!.future;
  }

  @override
  Future<int> request({
    required bool start,
    required String requestId,
    required int expectedAckId,
    required int durationSeconds,
  }) async {
    requests.add(requestId);
    actions.add(start);
    durations.add(durationSeconds);
    if (start && heldStart != null) return heldStart!.future;
    if (fail) throw TimeoutException('simulated lost response');
    return 1;
  }
}

void main() {
  testWidgets(
    'automatic toggle waits for confirmation and Stop stays available',
    (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repository = _Repository()
        ..autoSupported = true
        ..heldAutomatic = Completer<void>();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            coolingRepositoryProvider.overrideWithValue(repository),
            currentUserProvider.overrideWithValue(
              const AppUser(
                id: 'operator',
                username: 'Operator',
                role: UserRole.caretaker,
                permissions: {UserPermission.manageCooling},
              ),
            ),
          ],
          child: const MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(child: CoolingControlCard()),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byType(SwitchListTile));
      await tester.pumpAndSettle();
      expect(repository.automaticRevisions, [12]);
      expect(
        tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
        false,
      );
      await tester.ensureVisible(find.text('Stop Cooling'));
      await tester.tap(find.text('Stop Cooling'));
      await tester.pumpAndSettle();
      expect(repository.actions, [false]);
      repository.heldAutomatic!.complete();
      await tester.pumpAndSettle();
      expect(
        tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
        false,
      );
      repository.autoEnabled = true;
      await tester.ensureVisible(find.text('Refresh cooling status'));
      await tester.tap(find.text('Refresh cooling status'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNull,
      );
      await tester.ensureVisible(find.byType(SwitchListTile));
      await tester.tap(find.byType(SwitchListTile));
      await tester.pumpAndSettle();
      expect(repository.actions, [false, false]);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('Stop remains usable while a Start response is blocked', (
    tester,
  ) async {
    final repository = _Repository()..heldStart = Completer<int>();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          coolingRepositoryProvider.overrideWithValue(repository),
          currentUserProvider.overrideWithValue(
            const AppUser(
              id: 'operator',
              username: 'Operator',
              role: UserRole.caretaker,
              permissions: {UserPermission.manageCooling},
            ),
          ),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(child: CoolingControlCard()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Start Cooling'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<OutlinedButton>(find.byType(OutlinedButton)).onPressed,
      isNotNull,
    );
    await tester.tap(find.text('Stop Cooling'));
    await tester.pumpAndSettle();
    expect(repository.actions, [true, false]);
    repository.heldStart!.complete(1);
    await tester.pumpAndSettle();
    expect(find.text('Ready'), findsOneWidget);
    expect(find.text('Running'), findsNothing);
  });
  testWidgets('unsigned users cannot issue Start or Stop', (tester) async {
    final repository = _Repository()..autoSupported = true;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          coolingRepositoryProvider.overrideWithValue(repository),
          currentUserProvider.overrideWithValue(null),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(child: CoolingControlCard()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNull,
    );
    expect(
      tester.widget<OutlinedButton>(find.byType(OutlinedButton)).onPressed,
      isNull,
    );
    expect(repository.requests, isEmpty);
    expect(
      tester.widget<SwitchListTile>(find.byType(SwitchListTile)).onChanged,
      isNull,
    );
    expect(repository.automaticRevisions, isEmpty);
  });
  testWidgets(
    'phone UI waits for acknowledgement and retries the same command',
    (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repository = _Repository();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            coolingRepositoryProvider.overrideWithValue(repository),
            currentUserProvider.overrideWithValue(
              const AppUser(
                id: 'test',
                username: 'Operator',
                role: UserRole.caretaker,
                permissions: {UserPermission.manageCooling},
              ),
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            home: const Scaffold(
              body: SingleChildScrollView(child: CoolingControlCard()),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Ready'), findsOneWidget);
      expect(find.text('5 seconds'), findsOneWidget);
      final slider = tester.widget<Slider>(find.byType(Slider));
      expect(slider.max, 5);
      expect(slider.value, 5);
      repository.runtimeRemainingMs = 0;
      await tester.tap(find.text('Refresh cooling status'));
      await tester.pumpAndSettle();
      final updatedSlider = tester.widget<Slider>(find.byType(Slider));
      expect(updatedSlider.min, 1);
      expect(updatedSlider.max, 20);
      expect(updatedSlider.divisions, 19);
      updatedSlider.onChanged!(19);
      await tester.pumpAndSettle();
      expect(find.text('19 seconds'), findsOneWidget);
      repository.fail = true;
      await tester.ensureVisible(find.text('Start Cooling'));
      await tester.tap(find.text('Start Cooling'));
      await tester.pumpAndSettle();
      expect(find.text('Ready'), findsOneWidget);
      expect(find.text('Running'), findsNothing);
      repository.fail = false;
      await tester.ensureVisible(find.text('Retry same request'));
      await tester.tap(find.text('Retry same request'));
      await tester.pumpAndSettle();
      expect(repository.requests, hasLength(2));
      expect(repository.requests[0], repository.requests[1]);
      expect(repository.durations, [19, 19]);
      repository.state = 'RUNNING';
      repository.runtimeRemainingMs = 18500;
      await tester.tap(find.text('Refresh cooling status'));
      await tester.pumpAndSettle();
      expect(find.text('Running'), findsOneWidget);
      expect(find.text('19 seconds left'), findsOneWidget);
      repository.reportAge = const Duration(seconds: 2);
      await tester.tap(find.text('Refresh cooling status'));
      await tester.pumpAndSettle();
      expect(find.text('17 seconds left'), findsOneWidget);
      await tester.tap(find.text('Stop Cooling'));
      await tester.pumpAndSettle();
      expect(
        find.text('Running'),
        findsOneWidget,
        reason: 'sending Stop is not an OFF acknowledgement',
      );
      repository.runtimeRemainingMs = 1000;
      await tester.tap(find.text('Refresh cooling status'));
      await tester.pumpAndSettle();
      expect(
        find.text('Waiting for controller to confirm stop'),
        findsOneWidget,
      );
      repository.state = 'OFF';
      await tester.tap(find.text('Refresh cooling status'));
      await tester.pumpAndSettle();
      expect(find.text('Ready'), findsOneWidget);
      expect(find.text('Manual cooling countdown'), findsNothing);
      repository.reportAge = const Duration(seconds: 11);
      await tester.tap(find.text('Refresh cooling status'));
      await tester.pumpAndSettle();
      expect(find.text('Reconnecting'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Start Cooling'),
            )
            .onPressed,
        isNull,
      );
      expect(
        tester
            .widget<OutlinedButton>(
              find.widgetWithText(OutlinedButton, 'Stop Cooling'),
            )
            .onPressed,
        isNotNull,
      );
      repository.reportAge = Duration.zero;
      await tester.tap(find.text('Refresh cooling status'));
      await tester.pumpAndSettle();
      expect(find.text('Ready'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
