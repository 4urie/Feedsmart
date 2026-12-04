import 'dart:async';

import 'package:feedsmart/features/auth/domain/app_user.dart';
import 'package:feedsmart/features/auth/domain/user_permission.dart';
import 'package:feedsmart/features/auth/domain/user_role.dart';
import 'package:feedsmart/features/auth/presentation/auth_providers.dart';
import 'package:feedsmart/features/feeding/data/feeder_repository.dart';
import 'package:feedsmart/features/feeding/domain/feeder_target.dart';
import 'package:feedsmart/features/feeding/presentation/bulk_feeding_card.dart';
import 'package:feedsmart/features/iot/iot_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _UnusedClient implements SupabaseClient {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _Repository extends FeederRepository {
  _Repository() : super(_UnusedClient());
  final sent = <String>[];

  @override
  Future<void> enqueue({
    required String cageId,
    String? expectedFeederId,
    int grams = 50,
    double durationSeconds = 5,
  }) async {
    sent.add(expectedFeederId!);
  }
}

void main() {
  testWidgets('demo confirmation records a simulated Feeder 1 transaction', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer(
      overrides: [
        currentUserProvider.overrideWithValue(
          const AppUser(
            id: 'admin',
            username: 'admin',
            role: UserRole.admin,
            permissions: {UserPermission.manageFeeding},
          ),
        ),
        feederRepositoryProvider.overrideWithValue(null),
      ],
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: Scaffold(body: BulkFeedingCard())),
      ),
    );
    await tester.pump();
    await tester.tap(find.text('Dispense all feeders'));
    await tester.pumpAndSettle();
    final checkboxes = find.byType(Checkbox);
    await tester.tap(checkboxes.at(1));
    await tester.pump();
    await tester.tap(checkboxes.at(2));
    await tester.pump();
    await tester.enterText(find.byType(TextField).first, '250');
    await tester.ensureVisible(find.text('Review 1 simulated command'));
    await tester.tap(find.text('Review 1 simulated command'));
    await tester.pumpAndSettle();
    expect(find.text('Confirm simulated feeding'), findsOneWidget);
    expect(find.textContaining('Feeder 1'), findsWidgets);
    expect(find.textContaining('250 g'), findsOneWidget);
    await tester.tap(find.text('Run simulation'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(find.text('Simulation completed: 250 g'), findsOneWidget);
    final entry = container.read(mockIotServiceProvider).feedingLogs.first;
    expect(entry.cageId, 'cage3');
    expect(entry.grams, 250);
    await tester.pumpWidget(const SizedBox.shrink());
    container.dispose();
  });

  testWidgets('review sheet selects feeders when their status becomes ready', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final repository = _Repository();
    final streams = List.generate(
      3,
      (_) => StreamController<FeederSnapshot>.broadcast(),
    );
    addTearDown(() async {
      for (final stream in streams) {
        await stream.close();
      }
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserProvider.overrideWithValue(
            const AppUser(
              id: 'admin',
              username: 'admin',
              role: UserRole.admin,
              permissions: {UserPermission.manageFeeding},
            ),
          ),
          feederRepositoryProvider.overrideWithValue(repository),
          for (var i = 0; i < 3; i++)
            feederStatusProvider(
              i + 1,
            ).overrideWith((ref) => streams[i].stream),
        ],
        child: const MaterialApp(home: Scaffold(body: BulkFeedingCard())),
      ),
    );
    await tester.pump();
    await tester.tap(find.text('Review feeder status'));
    await tester.pumpAndSettle();
    expect(find.text('Review 3 commands'), findsNothing);
    for (var i = 0; i < 3; i++) {
      streams[i].add(
        FeederSnapshot(
          firmwareVersion: i == 0
              ? 'feedsmart-time-1.0'
              : 'single-feeder-cloud-1.4',
          lastSeenAt: DateTime.now(),
          armed: i != 2,
          calibrated: false,
        ),
      );
    }
    await tester.pump();
    await tester.pump();
    expect(find.text('Review 2 commands'), findsOneWidget);
    expect(
      find.text('Enable feeding on this controller first.'),
      findsOneWidget,
    );
    streams[2].add(
      FeederSnapshot(
        firmwareVersion: 'single-feeder-cloud-1.4',
        lastSeenAt: DateTime.now(),
        armed: true,
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.text('Review 3 commands'), findsOneWidget);
    final checkboxes = tester
        .widgetList<Checkbox>(find.byType(Checkbox))
        .toList();
    expect(checkboxes, hasLength(3));
    expect(
      checkboxes.every(
        (checkbox) => checkbox.value == true && checkbox.onChanged != null,
      ),
      isTrue,
    );
    await tester.ensureVisible(find.text('Review 3 commands'));
    await tester.tap(find.text('Review 3 commands'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm dispense'));
    await tester.pumpAndSettle();
    expect(repository.sent.toSet(), {'feeder1', 'feeder_2', 'feeder_3'});
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
