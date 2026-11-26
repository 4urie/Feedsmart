import 'package:feedsmart/app/app_theme.dart';
import 'package:feedsmart/features/auth/domain/app_user.dart';
import 'package:feedsmart/features/auth/domain/user_permission.dart';
import 'package:feedsmart/features/auth/domain/user_role.dart';
import 'package:feedsmart/features/auth/presentation/auth_providers.dart';
import 'package:feedsmart/features/feeding/data/feeding_schedule_repository.dart';
import 'package:feedsmart/features/feeding/presentation/feeding_analytics_screen.dart';
import 'package:feedsmart/features/iot/iot_providers.dart';
import 'package:feedsmart/models/feeding_schedule.dart';
import 'package:feedsmart/models/sensor_reading.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _UnusedClient implements SupabaseClient {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _Schedules extends FeedingScheduleRepository {
  _Schedules() : super(_UnusedClient());
  final schedules = <FeedingSchedule>[];
  bool failAfterSave = false;
  @override
  Future<List<FeedingSchedule>> fetch() async => List.of(schedules);
  @override
  Future<void> save(FeedingSchedule schedule) async {
    schedules.removeWhere((s) => s.id == schedule.id);
    schedules.add(schedule);
    if (failAfterSave) {
      failAfterSave = false;
      throw StateError('Response lost after saving');
    }
  }

  @override
  Future<void> delete(String id) async {
    schedules.removeWhere((s) => s.id == id);
  }
}

void main() {
  testWidgets(
    'cloud schedule editor validates grams and supports add, pause, edit and delete',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(320, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repository = _Schedules();
      final actor = StateProvider<AppUser?>(
        (ref) => const AppUser(
          id: 'operator',
          username: 'Operator',
          role: UserRole.caretaker,
          permissions: {UserPermission.manageFeeding},
        ),
      );
      final container = ProviderContainer(
        overrides: [
          currentUserProvider.overrideWith((ref) => ref.watch(actor)),
          feedingScheduleRepositoryProvider.overrideWithValue(repository),
          feedCurrentProvider.overrideWith((ref) => Stream.value(null)),
          feedHistoryProvider.overrideWith((ref) => Stream.value([])),
          feedingLogsProvider.overrideWith((ref) => Stream.value([])),
          sensorReadingProvider.overrideWith(
            (ref) => Stream.value(
              SensorReading(
                feedLevel: 50,
                waterLevel: 50,
                temperature: 25,
                airQualityPpm: 0,
                timestamp: DateTime.now(),
              ),
            ),
          ),
        ],
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.light,
            home: const FeedingAnalyticsScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('7-Day Feed Consumption'), findsNothing);
      await tester.scrollUntilVisible(
        find.text('Feeding Schedules'),
        350,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Add'));
      await tester.pumpAndSettle();
      expect(find.text('Motor run duration (seconds)'), findsNothing);
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Schedule name'),
        'Morning feed',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Feed amount (g)'),
        '19',
      );
      await tester.ensureVisible(find.widgetWithText(FilledButton, 'Add'));
      await tester.tap(find.widgetWithText(FilledButton, 'Add'));
      await tester.pumpAndSettle();
      expect(find.text('Enter at least 20 grams'), findsOneWidget);
      expect(repository.schedules, isEmpty);
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Feed amount (g)'),
        '300',
      );
      repository.failAfterSave = true;
      await tester.tap(find.widgetWithText(FilledButton, 'Add'));
      await tester.pumpAndSettle();
      final savedId = repository.schedules.single.id;
      expect(
        find.text('Could not save. Refresh cages and try again.'),
        findsOneWidget,
      );
      await tester.ensureVisible(find.widgetWithText(FilledButton, 'Add'));
      await tester.tap(find.widgetWithText(FilledButton, 'Add'));
      await tester.pumpAndSettle();
      expect(repository.schedules.single.id, savedId);
      expect(repository.schedules.single.grams, 300);
      await tester.scrollUntilVisible(
        find.text('Morning feed'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.byType(Switch).last);
      await tester.tap(find.byType(Switch).last);
      await tester.pumpAndSettle();
      expect(repository.schedules.single.enabled, isFalse);
      await tester.ensureVisible(find.byTooltip('Edit schedule'));
      await tester.tap(find.byTooltip('Edit schedule'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Feed amount (g)'),
        '500',
      );
      await tester.ensureVisible(find.text('Save'));
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(repository.schedules.single.grams, 500);
      await tester.scrollUntilVisible(
        find.byTooltip('Delete schedule'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.byTooltip('Delete schedule'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      expect(repository.schedules, isEmpty);
      container.read(actor.notifier).state = const AppUser(
        id: 'viewer',
        username: 'Viewer',
        role: UserRole.caretaker,
        permissions: {},
      );
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TextButton>(find.widgetWithText(TextButton, 'Add'))
            .onPressed,
        isNull,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
    },
  );
}
