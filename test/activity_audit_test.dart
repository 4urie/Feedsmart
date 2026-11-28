import 'package:feedsmart/features/activity/data/activity_repository.dart';
import 'package:feedsmart/features/activity/presentation/activity_audit_view.dart';
import 'package:feedsmart/features/auth/domain/app_user.dart';
import 'package:feedsmart/features/auth/domain/user_role.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const admin = AppUser(
    id: 'admin',
    username: 'Admin',
    role: UserRole.admin,
    permissions: {},
  );
  const caretaker = AppUser(
    id: 'staff',
    username: 'Staff',
    role: UserRole.caretaker,
    permissions: {},
  );

  testWidgets('audit search and module filters show matching activity', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(390, 680);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final adminRepository = ActivityRepository(null, admin);
    final caretakerRepository = ActivityRepository(null, caretaker);
    await caretakerRepository.recordAudit(
      action: 'update_cage',
      entityType: 'cage',
      entityName: 'Finisher cage',
    );
    await adminRepository.recordAudit(
      action: 'update_pig',
      entityType: 'pig',
      entityName: 'Finisher pig',
    );
    await expectLater(
      caretakerRepository.fetchActivityLogs(),
      throwsStateError,
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          activityRepositoryProvider.overrideWithValue(adminRepository),
        ],
        child: const MaterialApp(home: Scaffold(body: ActivityAuditView())),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Finisher cage'), findsOneWidget);
    expect(find.textContaining('Finisher pig'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'staff');
    await tester.tap(find.byTooltip('Search'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Finisher cage'), findsOneWidget);
    expect(find.textContaining('Finisher pig'), findsNothing);

    await tester.tap(find.text('All modules'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pigs').last);
    await tester.pumpAndSettle();
    expect(find.text('No activity matches these filters.'), findsOneWidget);
  });
}
