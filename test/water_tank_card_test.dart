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
    expect(find.text('No water reading'), findsWidgets);
    expect(find.text('0%'), findsNothing);
  });

  testWidgets('displays a valid zero reading as low water', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: WaterTankCard(level: 0, demo: false)),
      ),
    );
    expect(find.text('0%'), findsOneWidget);
    expect(find.text('Low level'), findsOneWidget);
  });
  testWidgets('water fill animates when the reading changes', (tester) async {
    Widget card(double level) => MaterialApp(
      home: Scaffold(body: WaterTankCard(level: level, demo: false)),
    );
    await tester.pumpWidget(card(25));
    await tester.pumpAndSettle();
    double fill() => tester
        .widget<FractionallySizedBox>(find.byType(FractionallySizedBox))
        .heightFactor!;
    final before = fill();
    await tester.pumpWidget(card(75));
    await tester.pump(const Duration(milliseconds: 450));
    expect(fill(), greaterThan(before));
    expect(fill(), lessThan(0.84 * 0.75));
    await tester.pumpAndSettle();
    expect(fill(), closeTo(0.84 * 0.75, 0.001));
    expect(find.text('75%'), findsOneWidget);
  });
}
