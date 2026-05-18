import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:feedsmart/app/feed_smart_app.dart';

void main() {
  testWidgets('FeedSmart app boots without crashing', (WidgetTester tester) async {
    await tester.pumpWidget(
      const ProviderScope(child: FeedSmartApp()),
    );
    // Allow the splash screen to render.
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(MaterialApp), findsOneWidget);
  });
}
