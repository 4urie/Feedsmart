import 'package:feedsmart/features/pigs/data/pigs_repository.dart';
import 'package:feedsmart/features/pigs/presentation/add_edit_pig_screen.dart';
import 'package:feedsmart/models/pig.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('choosing Finisher saves the pig in the cage for Feeder 1', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer(
      overrides: [
        pigsNotifierProvider.overrideWith((ref) => PigsNotifier([], null)),
      ],
    );
    addTearDown(container.dispose);
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => Scaffold(
            body: TextButton(
              onPressed: () => context.push('/add'),
              child: const Text('Add'),
            ),
          ),
          routes: [
            GoRoute(
              path: 'add',
              builder: (context, state) => const AddEditPigScreen(),
            ),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).at(1), 'Finisher Test');
    await tester.ensureVisible(find.text('Life Stage'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Grower').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Finisher').last);
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView).first, const Offset(0, -250));
    await tester.pumpAndSettle();
    expect(find.textContaining('Feeder 1'), findsOneWidget);
    expect(find.textContaining('Cage 3 - Finishers'), findsOneWidget);
    await tester.tap(find.text('Save').first);
    await tester.pumpAndSettle();
    final pig = container
        .read(pigsNotifierProvider)
        .singleWhere((p) => p.name == 'Finisher Test');
    expect(pig.stage, PigStage.finisher);
    expect(pig.cageId, 'cage3');
  });
}
