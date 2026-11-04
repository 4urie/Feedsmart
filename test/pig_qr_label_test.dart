import 'dart:io';
import 'dart:ui' as ui;

import 'package:feedsmart/app/app_theme.dart';
import 'package:feedsmart/features/pigs/data/pigs_repository.dart';
import 'package:feedsmart/features/pigs/domain/pig_qr_label.dart';
import 'package:feedsmart/features/pigs/domain/pig_qr_id.dart';
import 'package:feedsmart/features/pigs/presentation/pig_detail_screen.dart';
import 'package:feedsmart/models/pig.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('QR payload preserves custom IDs and accepts older labels', () {
    const id = 'PIG/10% #1';
    expect(pigQrIdFromPayload(pigQrPayload(id)), id);
    expect(pigQrIdFromPayload('feedsmart://pig/PIG/10%'), 'PIG/10%');
    expect(pigQrIdFromPayload('PIG-123'), 'PIG-123');
  });

  testWidgets('label is a high-resolution PNG and expands for long IDs', (
    tester,
  ) async {
    final font = FontLoader('Poppins')
      ..addFont(rootBundle.load('assets/fonts/Poppins-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Poppins-Bold.ttf'));
    await font.load();
    final short = (await tester.runAsync(
      () => createPigQrLabel('PIG-TEST-123'),
    ))!;
    final long = (await tester.runAsync(
      () => createPigQrLabel(List.filled(12, 'LONG-PIG-ID-').join()),
    ))!;
    await tester.runAsync(() async {
      final shortCodec = await ui.instantiateImageCodec(short);
      final longCodec = await ui.instantiateImageCodec(long);
      final shortFrame = await shortCodec.getNextFrame();
      final longFrame = await longCodec.getNextFrame();
      expect(short.take(8), [137, 80, 78, 71, 13, 10, 26, 10]);
      expect(shortFrame.image.width, 1200);
      expect(longFrame.image.height, greaterThan(shortFrame.image.height));
      shortFrame.image.dispose();
      longFrame.image.dispose();
      shortCodec.dispose();
      longCodec.dispose();
      if (const bool.fromEnvironment('EXPORT_QR_TEST_IMAGE')) {
        await File(
          '${Directory.systemTemp.path}/feedsmart-test-qr.png',
        ).writeAsBytes(short);
      }
    });
  });

  for (final denied in [false, true]) {
    testWidgets(
      'save QR image ${denied ? 'reports denied access' : 'saves PNG'}',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        const channel = MethodChannel('gal');
        Uint8List? saved;
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, (call) async {
              if (call.method == 'requestAccess') return true;
              if (call.method == 'putImageBytes') {
                if (denied) throw PlatformException(code: 'ACCESS_DENIED');
                saved = call.arguments['bytes'] as Uint8List;
              }
              return null;
            });
        addTearDown(
          () => TestDefaultBinaryMessengerBinding
              .instance
              .defaultBinaryMessenger
              .setMockMethodCallHandler(channel, null),
        );
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        const pig = Pig(
          rfid: 'PIG-TEST-123',
          name: 'Test Pig',
          ageDays: 42,
          status: FeedingStatus.canEatNow,
          stage: PigStage.grower,
          weightKg: 24.5,
        );
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              pigsNotifierProvider.overrideWith(
                (ref) => PigsNotifier(const [pig], null),
              ),
              pigQrLabelGeneratorProvider.overrideWithValue(
                (_) async =>
                    Uint8List.fromList([137, 80, 78, 71, 13, 10, 26, 10]),
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.light,
              home: const PigDetailScreen(rfid: 'PIG-TEST-123'),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.text('Save QR Image'),
          250,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(find.text('Save QR Image'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Save QR Image'));
        await tester.pumpAndSettle();
        if (denied) {
          expect(
            find.textContaining('Photo access was denied'),
            findsOneWidget,
          );
          expect(saved, isNull);
        } else {
          expect(find.textContaining('QR image saved'), findsOneWidget);
          expect(saved, isNotNull);
          expect(saved!.take(8), [137, 80, 78, 71, 13, 10, 26, 10]);
        }
      },
    );
  }
}
