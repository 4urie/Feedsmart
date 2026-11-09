import 'package:feedsmart/features/pigs/data/pigs_repository.dart';
import 'farm_reminders_test.dart' show pig;
import 'package:feedsmart/features/auth/domain/app_user.dart';
import 'package:feedsmart/features/auth/domain/user_permission.dart';
import 'package:feedsmart/features/auth/domain/user_role.dart';
import 'package:feedsmart/features/auth/presentation/auth_providers.dart';
import 'package:feedsmart/features/health/presentation/health_reminder_editor_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets(
    'health reminder editor fits a narrow phone with long guide names',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            pigsNotifierProvider.overrideWith(
              (ref) => PigsNotifier([pig(null)], null),
            ),
            currentUserProvider.overrideWithValue(
              const AppUser(
                id: 'admin',
                username: 'admin',
                role: UserRole.admin,
                permissions: UserPermission.all,
              ),
            ),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: Consumer(
                builder: (context, ref, _) => TextButton(
                  onPressed: () => showHealthReminderEditor(context, ref),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(find.text('Guide item'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Group'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
    },
  );
}
