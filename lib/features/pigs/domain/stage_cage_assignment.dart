import '../../../models/pig.dart';
import '../../cages/domain/cage.dart';
import '../../feeding/domain/feeder_target.dart';

int? feederNumberForStage(PigStage stage) => switch (stage) {
  PigStage.finisher => 1,
  PigStage.grower => 2,
  PigStage.starter => 3,
  PigStage.lactating => null,
};

/// Finds the active cage physically configured for a stage's feeder.
/// Duplicate assignments fail closed; no arbitrary feeder or cage is selected.
Cage? cageForStage(PigStage stage, Iterable<Cage> cages) {
  final number = feederNumberForStage(stage);
  if (number == null) return null;
  final matches = cages
      .where(
        (cage) =>
            !cage.isArchived &&
            FeederTarget.fromId(cage.feederId)?.number == number,
      )
      .toList();
  return matches.length == 1 ? matches.single : null;
}

bool cageHasRoomFor(Cage cage, String pigId, {String? currentCageId}) =>
    !cage.isFull ||
    cage.assignedPigIds.contains(pigId) ||
    currentCageId == cage.id;
