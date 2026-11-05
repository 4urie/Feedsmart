import 'dart:convert';

import 'package:feedsmart/features/cages/data/cages_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<CagesNotifier> loadedCages() async {
    final notifier = CagesNotifier(null);
    addTearDown(notifier.dispose);
    // Wait for saved assignments to load without changing cage membership.
    await notifier.assignFeeder(notifier.findById('cage4')!, null);
    return notifier;
  }

  setUp(
    () => SharedPreferences.setMockInitialValues({
      'feedsmart_cage_pig_assignments': jsonEncode({
        'cage1': ['PIG-OTHER'],
        'cage4': ['PIG-MOVE'],
      }),
    }),
  );

  test(
    'Cage 4 to Cage 1 transfer updates both lists and survives reload',
    () async {
      final notifier = await loadedCages();
      notifier.assignPig('cage1', 'PIG-MOVE', persist: false);
      expect(notifier.findById('cage4')!.assignedPigIds, isEmpty);
      expect(notifier.findById('cage4')!.occupancy, 0);
      expect(notifier.findById('cage1')!.assignedPigIds, [
        'PIG-OTHER',
        'PIG-MOVE',
      ]);
      expect(notifier.findById('cage1')!.occupancy, 2);
      await pumpEventQueue();
      final restarted = await loadedCages();
      expect(restarted.findById('cage4')!.assignedPigIds, isEmpty);
      expect(restarted.findById('cage1')!.assignedPigIds, [
        'PIG-OTHER',
        'PIG-MOVE',
      ]);
    },
  );

  test(
    'reassignment repairs duplicate membership without duplicating target',
    () async {
      SharedPreferences.setMockInitialValues({
        'feedsmart_cage_pig_assignments': jsonEncode({
          'cage1': ['PIG-MOVE', 'PIG-MOVE'],
          'cage4': ['PIG-MOVE'],
        }),
      });
      final notifier = await loadedCages();
      notifier.assignPig('cage1', 'PIG-MOVE');
      notifier.assignPig('cage1', 'PIG-MOVE');
      expect(notifier.findById('cage1')!.assignedPigIds, ['PIG-MOVE']);
      expect(notifier.findById('cage4')!.assignedPigIds, isEmpty);
      await pumpEventQueue();
    },
  );

  test(
    'unassigned clears membership and invalid destination preserves old cage',
    () async {
      final notifier = await loadedCages();
      expect(() => notifier.assignPig('missing', 'PIG-MOVE'), throwsStateError);
      expect(notifier.findById('cage4')!.assignedPigIds, ['PIG-MOVE']);
      notifier.unassignPig('PIG-MOVE', persist: false);
      expect(
        notifier.state.every((c) => !c.assignedPigIds.contains('PIG-MOVE')),
        isTrue,
      );
      await pumpEventQueue();
      final restarted = await loadedCages();
      expect(restarted.findById('cage4')!.assignedPigIds, isEmpty);
    },
  );
}
