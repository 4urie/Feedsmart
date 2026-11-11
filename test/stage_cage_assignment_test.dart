import 'package:feedsmart/features/cages/domain/cage.dart';
import 'package:feedsmart/features/pigs/data/pigs_repository.dart';
import 'package:feedsmart/features/pigs/data/supabase_pigs_repository.dart';
import 'package:feedsmart/features/pigs/domain/stage_cage_assignment.dart';
import 'package:feedsmart/models/pig.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const cages = [
    Cage(id: 'a', name: 'Finisher pen', feederId: 'feeder_1', capacity: 1),
    Cage(id: 'b', name: 'Grower pen', feederId: 'feeder_2', capacity: 1),
    Cage(id: 'c', name: 'Starter pen', feederId: 'feeder_3', capacity: 1),
  ];
  const pig = Pig(
    rfid: 'TEST',
    name: 'Test',
    ageDays: 40,
    weightKg: 10,
    status: FeedingStatus.canEatNow,
    stage: PigStage.grower,
  );
  test('routes all stages by feeder, independent of cage names and order', () {
    expect(cageForStage(PigStage.finisher, cages.reversed)?.id, 'a');
    expect(cageForStage(PigStage.grower, cages)?.id, 'b');
    expect(cageForStage(PigStage.starter, cages)?.id, 'c');
    expect(cageForStage(PigStage.lactating, cages), isNull);
    expect(feederNumberForStage(PigStage.finisher), 1);
    expect(selectablePigStages, [
      PigStage.starter,
      PigStage.grower,
      PigStage.finisher,
    ]);
  });
  test('missing, archived, unknown or duplicate feeders never pick a cage', () {
    expect(cageForStage(PigStage.starter, cages.take(2)), isNull);
    expect(
      cageForStage(PigStage.grower, [cages[1].copyWith(isArchived: true)]),
      isNull,
    );
    expect(
      cageForStage(PigStage.finisher, [
        cages[0],
        cages[0].copyWith(id: 'd', feederId: 'feeder1'),
      ]),
      isNull,
    );
    expect(
      cageForStage(PigStage.finisher, [cages[0].copyWith(feederId: 'unknown')]),
      isNull,
    );
  });
  test('full cage permits its current pig, but rejects another', () {
    final full = cages[1].copyWith(assignedPigIds: ['EXISTING']);
    expect(cageHasRoomFor(full, 'NEW'), isFalse);
    expect(cageHasRoomFor(full, 'EXISTING'), isTrue);
    expect(cageHasRoomFor(full, 'EXISTING', currentCageId: 'b'), isTrue);
  });
  test(
    'legacy stage and new finisher survive serialization without relabeling',
    () {
      final legacy = pig.copyWith(stage: PigStage.lactating);
      final loaded = SupabasePigsRepository.pigFromRow(
        SupabasePigsRepository.pigToRow(legacy),
      );
      expect(loaded.stage, PigStage.lactating);
      expect(
        SupabasePigsRepository.pigToRow(
          pig.copyWith(stage: PigStage.finisher),
        )['stage'],
        'finisher',
      );
      expect(PigStage.finisher.dispenseGrams, isNull);
    },
  );
  test('stage-based save persists the pig and cage locally', () async {
    SharedPreferences.setMockInitialValues({});
    final first = PigsNotifier([], null);
    await Future<void>.delayed(Duration.zero);
    final assigned = pig.copyWith(
      stage: PigStage.finisher,
      cageId: cageForStage(PigStage.finisher, cages)!.id,
    );
    await first.savePig(assigned, editing: false);
    first.dispose();
    final reloaded = PigsNotifier([], null);
    await Future<void>.delayed(Duration.zero);
    expect(reloaded.state.single.stage, PigStage.finisher);
    expect(reloaded.state.single.cageId, 'a');
    reloaded.dispose();
  });
}
