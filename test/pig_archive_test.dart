import 'package:feedsmart/features/pigs/data/pigs_repository.dart';
import 'package:feedsmart/models/pig.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const pig = Pig(
    rfid: 'archive-test',
    name: 'Penny',
    ageDays: 42,
    status: FeedingStatus.canEatNow,
    stage: PigStage.grower,
    weightKg: 20,
    cageId: 'cage1',
  );

  test('archive, restore and deletion survive local reload', () async {
    SharedPreferences.setMockInitialValues({});
    final first = PigsNotifier([pig], null);
    await Future<void>.delayed(Duration.zero);
    await first.setArchive(
      pig,
      reason: PigArchiveReason.sold,
      date: DateTime(2026, 3, 1),
      notes: 'Sold at market',
    );
    expect(first.state.single.isArchived, isTrue);
    expect(first.state.single.cageId, isNull);
    first.dispose();

    final second = PigsNotifier([pig], null);
    await Future<void>.delayed(Duration.zero);
    expect(second.state.single.archiveReason, PigArchiveReason.sold);
    expect(second.state.single.archiveNotes, 'Sold at market');
    await second.setArchive(second.state.single);
    expect(second.state.single.isArchived, isFalse);
    expect(second.state.single.cageId, isNull);
    await second.deletePigPermanently(pig.rfid);
    second.dispose();

    final third = PigsNotifier([pig], null);
    await Future<void>.delayed(Duration.zero);
    expect(third.state, isEmpty);
    third.dispose();
  });

  test('a pig with an empty QR ID can be deleted without deleting others', () async {
    SharedPreferences.setMockInitialValues({});
    final missingQrPig = pig.copyWith(rfid: '', name: 'Nico');
    final notifier = PigsNotifier([missingQrPig, pig], null);
    await Future<void>.delayed(Duration.zero);

    await notifier.deletePigPermanently('');
    expect(notifier.state.map((p) => p.name), ['Penny']);
    notifier.dispose();

    final reloaded = PigsNotifier([missingQrPig, pig], null);
    await Future<void>.delayed(Duration.zero);
    expect(reloaded.state.map((p) => p.name), ['Penny']);
    reloaded.dispose();
  });
}
