import 'package:feedsmart/features/sensors/presentation/water_tank_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('shows the estimated 60 litre tank volume', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: WaterTankCard(level: 50, demo: false)),
      ),
    );
    expect(find.text('50%'), findsOneWidget);
    expect(find.text('Estimated 30.0 / 60 L'), findsOneWidget);
  });

  testWidgets('does not present unavailable water as empty', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: WaterTankCard(level: null, demo: false)),
      ),
    );
    expect(find.text('Unavailable'), findsOneWidget);
    expect(find.text('0%'), findsNothing);
  });
}
