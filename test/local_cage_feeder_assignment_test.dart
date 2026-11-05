import 'package:feedsmart/features/cages/data/cages_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('moving legacy Feeder 1 clears its previous local cage', () async {
    SharedPreferences.setMockInitialValues({
      'feedsmart_cage_feeder_assignments': '{"cage1":"feeder_1"}',
    });
    final notifier = CagesNotifier(null);
    addTearDown(notifier.dispose);
    await notifier.assignFeeder(notifier.findById('cage2')!, 'feeder1');
    expect(notifier.findById('cage1')!.feederId, isNull);
    expect(notifier.findById('cage2')!.feederId, 'feeder1');
  });

  test('demo feeder assignment survives a notifier restart', () async {
    SharedPreferences.setMockInitialValues({});
    final first = CagesNotifier(null);
    addTearDown(first.dispose);
    final cage2 = first.findById('cage2')!;
    await first.assignFeeder(cage2, 'feeder_3');
    expect(first.findById('cage2')!.feederId, 'feeder_3');

    final restarted = CagesNotifier(null);
    addTearDown(restarted.dispose);
    await restarted.assignFeeder(restarted.findById('cage4')!, 'feeder_2');
    expect(restarted.findById('cage2')!.feederId, 'feeder_3');
  });
}
