import 'package:feedsmart/features/pigs/data/pigs_repository.dart';
import 'package:feedsmart/features/pigs/presentation/pigs_screen.dart';
import 'package:feedsmart/models/pig.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const pig = Pig(
  rfid: 'pig-1',
  name: 'Nico',
  ageDays: 42,
  status: FeedingStatus.canEatNow,
  stage: PigStage.grower,
  weightKg: 20,
);

class RefreshingPigs extends PigsNotifier {
  RefreshingPigs(List<Pig> initial) : super(initial, null);

  int refreshCount = 0;

  @override
  Future<void> loadRemotePigs() async {
    refreshCount++;
    state = [];
  }
}

void main() {
  for (final initial in [
    <Pig>[pig],
    <Pig>[],
  ]) {
    testWidgets('pull to refresh works with ${initial.length} pigs', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final notifier = RefreshingPigs(initial);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [pigsNotifierProvider.overrideWith((ref) => notifier)],
          child: const MaterialApp(home: PigsScreen()),
        ),
      );
      await tester.pumpAndSettle();

      await tester.drag(find.byType(ListView).last, const Offset(0, 400));
      await tester.pumpAndSettle();

      expect(notifier.refreshCount, 1);
      expect(find.text('No pigs found'), findsOneWidget);
    });
  }
}
