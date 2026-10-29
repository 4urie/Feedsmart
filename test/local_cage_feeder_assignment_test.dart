import 'package:feedsmart/features/cages/data/cages_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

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
