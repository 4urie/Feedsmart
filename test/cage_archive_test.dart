import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:feedsmart/features/cages/data/cages_repository.dart';
import 'package:feedsmart/features/cages/data/supabase_cages_repository.dart';
import 'package:feedsmart/features/cages/domain/cage.dart';
import 'package:feedsmart/features/cages/presentation/cage_archive_dialog.dart';
import 'package:feedsmart/features/cages/presentation/cages_screen.dart';
import 'package:feedsmart/features/iot/iot_providers.dart';
import 'package:feedsmart/features/auth/domain/app_user.dart';
import 'package:feedsmart/features/auth/domain/user_role.dart';
import 'package:feedsmart/features/auth/domain/user_permission.dart';
import 'package:feedsmart/features/auth/presentation/auth_providers.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
    'archive and restore persist, retain reason, and reject assignments',
    () async {
      final notifier = CagesNotifier(null);
      addTearDown(notifier.dispose);
      await notifier.setArchived(
        'cage4',
        archived: true,
        reason: '  Roof repairs  ',
      );
      final archived = notifier.findById('cage4')!;
      expect(archived.isArchived, isTrue);
      expect(archived.archiveReason, 'Roof repairs');
      expect(archived.archivedAt, isNotNull);
      await expectLater(
        notifier.assignFeeder(archived, 'feeder1'),
        throwsStateError,
      );
      expect(() => notifier.assignPig('cage4', 'pig'), throwsStateError);
      final restarted = CagesNotifier(null);
      addTearDown(restarted.dispose);
      await restarted.setArchived('cage4', archived: false);
      expect(restarted.findById('cage4')!.isArchived, isFalse);
      expect(restarted.findById('cage4')!.archiveReason, 'Roof repairs');
      final prefs = await SharedPreferences.getInstance();
      expect(
        jsonDecode(
          prefs.getString('feedsmart_cage_archives')!,
        )['cage4']['isArchived'],
        isFalse,
      );
    },
  );

  test(
    'requires reason, empty cage, no feeder, no schedules or running feed',
    () async {
      final notifier = CagesNotifier(null);
      addTearDown(notifier.dispose);
      await expectLater(
        notifier.setArchived('cage4', archived: true, reason: '  '),
        throwsStateError,
      );
      await expectLater(
        notifier.setArchived('cage2', archived: true, reason: 'Repairs'),
        throwsStateError,
      );
      await notifier.assignFeeder(notifier.findById('cage4')!, 'feeder_3');
      await expectLater(
        notifier.setArchived('cage4', archived: true, reason: 'Repairs'),
        throwsStateError,
      );
      await notifier.assignFeeder(notifier.findById('cage4')!, null);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        'feedsmart_feeding_schedules',
        '[{"cageId":"cage4","enabled":true}]',
      );
      await expectLater(
        notifier.setArchived('cage4', archived: true, reason: 'Repairs'),
        throwsStateError,
      );
      await prefs.setString('feedsmart_feeding_schedules', '[]');
      final running = CagesNotifier(null, isFeeding: () => true);
      addTearDown(running.dispose);
      await expectLater(
        running.setArchived('cage4', archived: true, reason: 'Repairs'),
        throwsStateError,
      );
      expect(notifier.findById('cage4')!.isArchived, isFalse);
    },
  );

  test(
    'remote archive uses returned server metadata and rejects denied update',
    () async {
      var denied = false;
      final client = SupabaseClient(
        'https://test.invalid',
        'test-anon',
        httpClient: MockClient((request) async {
          expect(request.method, 'PATCH');
          expect(jsonDecode(request.body), {
            'is_archived': true,
            'archive_reason': 'Cleaning',
          });
          expect(request.url.queryParameters['id'], 'eq.cage4');
          return http.Response(
            denied
                ? '[]'
                : '[{"is_archived":true,"archive_reason":"Cleaning","archived_at":"2026-11-05T00:00:00Z"}]',
            200,
            request: request,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
      addTearDown(client.dispose);
      final repository = SupabaseCagesRepository(client);
      const cage = Cage(id: 'cage4', name: 'Cage 4', capacity: 4);
      final result = await repository.setArchived(cage, true, 'Cleaning');
      expect(result.archivedAt, DateTime.utc(2026, 11, 5));
      denied = true;
      await expectLater(
        repository.setArchived(cage, true, 'Cleaning'),
        throwsStateError,
      );
    },
  );

  testWidgets('caretaker must enter reason before archiving on a phone', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final notifier = CagesNotifier(null);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          cagesNotifierProvider.overrideWith((ref) => notifier),
          currentUserProvider.overrideWithValue(
            const AppUser(
              id: 'caretaker',
              username: 'Caretaker',
              role: UserRole.caretaker,
              permissions: UserPermission.caretakerDefaults,
            ),
          ),
        ],
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (_) =>
                      CageArchiveDialog(cage: notifier.findById('cage4')!),
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Archive'));
    await tester.pumpAndSettle();
    expect(find.text('Enter a reason for archiving.'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField), 'Repairs');
    await tester.tap(find.text('Archive'));
    await tester.pumpAndSettle();
    expect(find.byType(CageArchiveDialog), findsNothing);
    expect(notifier.findById('cage4')!.isArchived, isTrue);
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.byType(TextFormField), findsNothing);
    await tester.tap(find.text('Restore'));
    await tester.pumpAndSettle();
    expect(notifier.findById('cage4')!.isArchived, isFalse);
    expect(notifier.findById('cage4')!.archiveReason, 'Repairs');
    expect(tester.takeException(), isNull);
  });

  testWidgets('archived list shows reason even while sensors are unavailable', (
    tester,
  ) async {
    final notifier = CagesNotifier(null);
    await notifier.setArchived('cage4', archived: true, reason: 'Roof repairs');
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          cagesNotifierProvider.overrideWith((ref) => notifier),
          sensorReadingProvider.overrideWith((ref) => const Stream.empty()),
        ],
        child: const MaterialApp(home: CagesScreen()),
      ),
    );
    await tester.tap(find.text('Archived cages'));
    await tester.pumpAndSettle();
    expect(find.text('Cage 4 - Quarantine'), findsOneWidget);
    expect(find.text('Roof repairs'), findsOneWidget);
    expect(find.text('Cage 1 - Growers'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
