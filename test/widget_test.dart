import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:feedsmart/app/app_theme.dart';
import 'package:feedsmart/app/feed_smart_app.dart';
import 'package:feedsmart/features/pigs/data/pigs_repository.dart';
import 'package:feedsmart/features/pigs/presentation/pig_detail_screen.dart';
import 'package:feedsmart/features/auth/domain/app_user.dart';
import 'package:feedsmart/features/auth/domain/user_permission.dart';
import 'package:feedsmart/features/auth/domain/user_role.dart';
import 'package:feedsmart/features/auth/presentation/auth_providers.dart';
import 'package:feedsmart/models/pig.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('FeedSmart app boots without crashing', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const ProviderScope(child: FeedSmartApp()));
    // Allow the splash screen to render.
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(MaterialApp), findsOneWidget);
  });

  testWidgets('pig profile renders on a phone-sized screen', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    const pig = Pig(
      rfid: 'RF/ID #1',
      name: 'Long Named Grower Pig With RFID Characters',
      ageDays: 42,
      status: FeedingStatus.canEatNow,
      stage: PigStage.grower,
      weightKg: 24.5,
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserProvider.overrideWithValue(
            const AppUser(
              id: 'operator',
              username: 'Operator',
              role: UserRole.caretaker,
              permissions: {UserPermission.viewHealthGuide},
            ),
          ),
          pigsNotifierProvider.overrideWith(
            (ref) => PigsNotifier(const [pig], null),
          ),
        ],
        child: MaterialApp(
          // Use the real app theme: it forces FilledButtons to an infinite
          // minimum width, which crashes layout when a button sits in a Row.
          theme: AppTheme.light,
          home: const PigDetailScreen(rfid: 'RF/ID #1'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.text('Long Named Grower Pig With RFID Characters'),
      findsWidgets,
    );
    expect(tester.takeException(), isNull);

    await tester.scrollUntilVisible(
      find.text('Health Guide'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    expect(find.text('Health Guide'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
