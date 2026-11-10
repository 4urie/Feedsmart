import 'dart:io';
import 'dart:ui' as ui;

import 'package:feedsmart/shared/widgets/feeder_level_visual.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('hopper clip excludes the frame, Wi-Fi panel and exterior', () {
    final path = const FeederHopperClipper().getClip(const Size(1000, 1000));
    expect(path.contains(const Offset(500, 650)), isTrue);
    expect(path.contains(const Offset(500, 900)), isFalse);
    expect(path.contains(const Offset(50, 650)), isFalse);
    expect(path.contains(const Offset(580, 350)), isFalse);
    expect(path.contains(const Offset(500, 200)), isFalse);
  });

  testWidgets('level changes animate and missing readings stay unavailable', (
    tester,
  ) async {
    Future<void> show(double? value) => tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(child: FeederLevelVisual(fraction: value)),
        ),
      ),
    );
    await show(.25);
    await tester.runAsync(
      () => precacheImage(
        const AssetImage(FeederLevelVisual.asset),
        tester.element(find.byType(FeederLevelVisual)),
      ),
    );
    await tester.pumpAndSettle();
    FeederPelletsPainter painter() => tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((widget) => widget.painter)
        .whereType<FeederPelletsPainter>()
        .single;
    expect(painter().fraction, .25);
    await show(1);
    await tester.pump(const Duration(milliseconds: 400));
    expect(painter().fraction, greaterThan(.25));
    expect(painter().fraction, lessThan(1));
    await tester.pumpAndSettle();
    expect(painter().fraction, 1);
    await show(null);
    await tester.pumpAndSettle();
    expect(
      tester
          .widgetList<CustomPaint>(find.byType(CustomPaint))
          .any((widget) => widget.painter is FeederPelletsPainter),
      isFalse,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('feeder artwork and fill render across the full level range', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1250, 340);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final capture = GlobalKey();
    await tester.runAsync(() async {
      final fonts = FontLoader('PreviewFont')
        ..addFont(rootBundle.load('assets/fonts/Poppins-Regular.ttf'));
      await fonts.load();
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RepaintBoundary(
            key: capture,
            child: ColoredBox(
              color: Colors.white,
              child: Row(
                children: [
                  for (final level in [0.0, .25, .5, .75, 1.0])
                    SizedBox(
                      width: 250,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          FeederLevelVisual(fraction: level, width: 250),
                          Text(
                            '${(level * 100).round()}%',
                            style: const TextStyle(fontFamily: 'PreviewFont'),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.runAsync(
      () => precacheImage(
        const AssetImage(FeederLevelVisual.asset),
        tester.element(find.byType(FeederLevelVisual).first),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final boundary =
        capture.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    await tester.runAsync(() async {
      final rendered = await boundary.toImage(pixelRatio: 1);
      expect(rendered.width, 1250);
      final output = Platform.environment['FEEDER_VISUAL_PREVIEW'];
      if (output != null) {
        final bytes = await rendered.toByteData(format: ui.ImageByteFormat.png);
        await File(output).writeAsBytes(bytes!.buffer.asUint8List());
      }
      rendered.dispose();
    });
  });
}
