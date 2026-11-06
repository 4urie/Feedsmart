import 'package:feedsmart/features/auth/domain/app_user.dart';
import 'package:feedsmart/features/auth/domain/user_permission.dart';
import 'package:feedsmart/features/auth/domain/user_role.dart';
import 'package:feedsmart/features/auth/presentation/auth_providers.dart';
import 'package:feedsmart/features/notifications/presentation/temperature_notifications_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('notification UI explains threshold and keeps cooling manual', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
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
          home: Scaffold(body: TemperatureNotificationsCard()),
        ),
      ),
    );
    expect(find.textContaining('3 minutes at 34°C'), findsOneWidget);
    expect(find.textContaining('Alerts do not start cooling'), findsOneWidget);
    expect(
      tester.widget<OutlinedButton>(find.byType(OutlinedButton)).onPressed,
      isNotNull,
    );
  });
  testWidgets('notification registration requires an operator', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [currentUserProvider.overrideWithValue(null)],
        child: const MaterialApp(
          home: Scaffold(body: TemperatureNotificationsCard()),
        ),
      ),
    );
    expect(
      tester.widget<OutlinedButton>(find.byType(OutlinedButton)).onPressed,
      isNull,
    );
  });
}
