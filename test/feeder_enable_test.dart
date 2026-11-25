import 'package:feedsmart/features/auth/domain/app_user.dart';
import 'package:feedsmart/features/auth/domain/user_permission.dart';
import 'package:feedsmart/features/auth/domain/user_role.dart';
import 'package:feedsmart/features/auth/presentation/auth_providers.dart';
import 'package:feedsmart/features/cages/domain/cage.dart';
import 'package:feedsmart/features/feeding/data/feeder_repository.dart';
import 'package:feedsmart/features/feeding/domain/feeder_target.dart';
import 'package:feedsmart/features/feeding/presentation/feeder_control_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _UnusedClient implements SupabaseClient {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _ControlRepository extends FeederRepository {
  final calls = <bool>[];
  final emptyCalls = <bool>[];
  Map<String, dynamic>? maintenance;
  bool busy = false;
  bool pending = false;
  bool armed = false;
  int feederNumber = 2;
  _ControlRepository() : super(_UnusedClient());

  @override
  Future<Map<String, dynamic>?> emptyStatus(String deviceId) async =>
      maintenance;

  @override
  Future<void> requestEmpty(String cageId, String deviceId, bool start) async {
    expect(cageId, 'cage2');
    expect(deviceId, 'esp32_$feederNumber');
    emptyCalls.add(start);
    maintenance = start
        ? {'state': 'started', 'seconds': 2}
        : {'state': 'stopping'};
  }

  @override
  Stream<FeederSnapshot> watchStatus(
    FeederTarget target, {
    DateTime Function()? now,
  }) => Stream.value(
    FeederSnapshot(
      lastSeenAt: DateTime.now(),
      armed: armed,
      calibrated: true,
      scaleMode: 'hopper',
      controlBootId: '1234567890abcdef',
      commandStatus: busy ? 'processing' : null,
      controlStatus: pending ? 'pending' : null,
      requestedEnabled: pending ? true : null,
      controlExpiresAt: pending
          ? DateTime.now().add(const Duration(seconds: 45))
          : null,
    ),
  );

  @override
  Future<void> setEnabled({
    required String cageId,
    required FeederTarget target,
    required bool enabled,
  }) async {
    expect(cageId, 'cage2');
    expect(target.deviceId, 'esp32_$feederNumber');
    calls.add(enabled);
    pending = true;
  }
}

const manager = AppUser(
  id: '1',
  username: 'keeper',
  role: UserRole.caretaker,
  permissions: {UserPermission.manageFeeding},
);
const viewer = AppUser(id: '2', username: 'viewer', role: UserRole.caretaker);

Future<void> _render(
  WidgetTester tester,
  _ControlRepository repository,
  AppUser user,
) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        feederRepositoryProvider.overrideWithValue(repository),
        currentUserProvider.overrideWithValue(user),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: FeederControlCard(
              cage: Cage(
                id: 'cage2',
                name: 'Cage 2',
                feederId: repository.feederNumber == 1 ? 'feeder1' : 'feeder_2',
                capacity: 5,
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Empty Feeder confirms start and sends stop', (tester) async {
    final repository = _ControlRepository();
    await _render(tester, repository, manager);
    final empty = find.widgetWithText(TextButton, 'Empty Feeder');
    await tester.ensureVisible(empty);
    await tester.tap(empty);
    await tester.pumpAndSettle();
    expect(repository.emptyCalls, isEmpty);
    await tester.tap(find.text('Start Emptying'));
    await tester.pumpAndSettle();
    expect(repository.emptyCalls, [true]);
    expect(find.text('2 s left'), findsOneWidget);
    final stop = find.widgetWithText(TextButton, 'Stop Emptying');
    await tester.ensureVisible(stop);
    await tester.tap(stop);
    await tester.pumpAndSettle();
    expect(repository.emptyCalls, [true, false]);
    expect(find.text('Stop requested.'), findsOneWidget);
  });

  testWidgets('Feeder 1 can request disabling and waits for confirmation', (
    tester,
  ) async {
    final repo = _ControlRepository()
      ..feederNumber = 1
      ..armed = true;
    await _render(tester, repo, manager);
    expect(find.text('Feeding enabled'), findsOneWidget);
    await tester.tap(find.text('Disable feeding'));
    await tester.pumpAndSettle();
    expect(repo.calls, [false]);
    expect(find.text('Feeding enabled'), findsOneWidget);
    expect(find.textContaining('Waiting for the controller'), findsOneWidget);
  });

  testWidgets(
    'enabling sends only a state request and waits for confirmation',
    (tester) async {
      final repo = _ControlRepository();
      await _render(tester, repo, manager);
      expect(find.text('Feeding disabled'), findsOneWidget);
      await tester.tap(find.text('Enable feeding'));
      await tester.pumpAndSettle();
      expect(repo.calls, [true]);
      expect(find.text('Feeding disabled'), findsOneWidget);
      expect(find.textContaining('Waiting for the controller'), findsOneWidget);
      expect(
        tester.widget<OutlinedButton>(find.byType(OutlinedButton)).onPressed,
        isNull,
      );
    },
  );

  testWidgets('unauthorized users cannot change state', (tester) async {
    final repo = _ControlRepository();
    await _render(tester, repo, viewer);
    expect(
      tester.widget<OutlinedButton>(find.byType(OutlinedButton)).onPressed,
      isNull,
    );
    expect(find.textContaining('cannot change feeder state'), findsOneWidget);
    expect(repo.calls, isEmpty);
  });

  testWidgets('disabling sends a state request while idle', (tester) async {
    final repo = _ControlRepository()..armed = true;
    await _render(tester, repo, manager);
    await tester.tap(find.text('Disable feeding'));
    await tester.pumpAndSettle();
    expect(repo.calls, [false]);
    expect(find.textContaining('Waiting for the controller'), findsOneWidget);
  });

  testWidgets('a running feed blocks disable until it completes', (
    tester,
  ) async {
    final repo = _ControlRepository()
      ..armed = true
      ..busy = true;
    await _render(tester, repo, manager);
    expect(find.text('Disable feeding'), findsOneWidget);
    expect(
      tester.widget<OutlinedButton>(find.byType(OutlinedButton)).onPressed,
      isNull,
    );
    expect(repo.calls, isEmpty);
  });
}
