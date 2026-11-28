import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:feedsmart/app/app_theme.dart';
import 'package:feedsmart/features/shell/main_shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

GoRouter createRouter() => GoRouter(
  initialLocation: '/app/dashboard',
  routes: [
    StatefulShellRoute.indexedStack(
      builder: (_, _, shell) =>
          ProviderScope(child: MainShell(navigationShell: shell)),
      branches: [
        for (final path in ['dashboard', 'pigs', 'cages', 'sensors', 'more'])
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/app/$path',
                builder: (_, _) => Scaffold(body: Text('Page: $path')),
                routes: [
                  GoRoute(
                    path: 'detail',
                    builder: (_, _) => const Scaffold(body: Text('Detail')),
                  ),
                  if (path == 'pigs')
                    GoRoute(
                      path: 'scan',
                      builder: (_, _) => const Scaffold(body: Text('Scanner')),
                    ),
                ],
              ),
            ],
          ),
      ],
    ),
  ],
);

void main() {
  for (final width in [320.0, 390.0, 800.0]) {
    for (final dark in [false, true]) {
      testWidgets('navigation fits ${width}px, dark=$dark', (tester) async {
        tester.view.physicalSize = Size(width, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final router = createRouter();
        addTearDown(router.dispose);
        await tester.pumpWidget(
          MaterialApp.router(
            theme: dark ? AppTheme.dark : AppTheme.light,
            routerConfig: router,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                padding: const EdgeInsets.only(bottom: 24),
                textScaler: TextScaler.linear(1.5),
              ),
              child: child!,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final scan = tester.getRect(find.byIcon(Icons.qr_code_scanner_rounded));
        final home = tester.getRect(find.byIcon(Icons.home_rounded));
        final more = tester.getRect(find.byIcon(Icons.apps_rounded));
        expect(scan.center.dx, greaterThan(more.center.dx));
        expect(scan.top, lessThan(home.top));
        expect(
          tester.getRect(find.text('Scan QR')).bottom,
          lessThanOrEqualTo(820),
        );
        for (final entry in {
          'Pigs': 'pigs',
          'Cages': 'cages',
          'Sensors': 'sensors',
          'More': 'more',
          'Home': 'dashboard',
        }.entries) {
          await tester.tap(find.text(entry.key));
          await tester.pumpAndSettle();
          expect(find.text('Page: ${entry.value}'), findsOneWidget);
          expect(tester.takeException(), isNull);
        }
        await tester.tap(find.byIcon(Icons.qr_code_scanner_rounded));
        await tester.pumpAndSettle();
        expect(find.text('Scanner'), findsOneWidget);
        await tester.tap(find.text('Pigs'));
        await tester.pumpAndSettle();
        expect(find.text('Page: pigs'), findsOneWidget);
      });
    }
  }

  testWidgets('switching tabs restores stacks and re-tapping resets the tab', (
    tester,
  ) async {
    final router = createRouter();
    addTearDown(router.dispose);
    await tester.pumpWidget(
      MaterialApp.router(theme: AppTheme.light, routerConfig: router),
    );
    await tester.pumpAndSettle();
    router.go('/app/cages/detail');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Home'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cages'));
    await tester.pumpAndSettle();
    expect(find.text('Detail'), findsOneWidget);
    await tester.tap(find.text('Cages'));
    await tester.pumpAndSettle();
    expect(find.text('Page: cages'), findsOneWidget);
  });
}
