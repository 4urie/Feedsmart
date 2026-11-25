import 'package:feedsmart/shared/widgets/feeder_level_visual.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('shows feed level and distinguishes unavailable readings', (
    tester,
  ) async {
    for (final (fraction, offline, value, label) in [
      (0.42, false, 0.42, '42%'),
      (1.2, false, 1.0, '100%'),
      (0.0, false, 0.0, '0%'),
      (null, false, 0.0, 'Unavailable'),
      (0.42, true, 0.0, 'Device offline'),
    ]) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: FeederLevelVisual(fraction: fraction, offline: offline),
          ),
        ),
      );
      if (fraction == null || offline) {
        expect(
          find.bySemanticsLabel(offline ? label : 'Feed level unavailable'),
          findsOneWidget,
        );
        expect(find.byType(LinearProgressIndicator), findsNothing);
        continue;
      }
      final bar = tester.widget<LinearProgressIndicator>(
        find.byType(LinearProgressIndicator),
      );
      expect(bar.value, value);
    }
  });
}
