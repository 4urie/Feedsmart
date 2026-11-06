import 'package:feedsmart/features/iot/iot_providers.dart';
import 'package:feedsmart/features/sensors/presentation/water_sensor_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('an expired live heartbeat is shown as device offline', () {
    final container = ProviderContainer(
      overrides: [
        sharedWaterLevelProvider.overrideWithValue(const AsyncData(null)),
        sharedWaterDemoModeProvider.overrideWithValue(false),
        deviceConnectionStatusProvider.overrideWith(
          (ref) => AsyncData(
            DeviceConnectionStatus(
              lastSeenAt: DateTime.now().subtract(const Duration(minutes: 2)),
              wifiRssi: null,
              hasLiveSource: true,
            ),
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    expect(
      container.read(sharedWaterMessageProvider),
      SharedWaterMessage.deviceOffline,
    );
  });

  test(
    'missing, online, or failed heartbeat does not claim device offline',
    () {
      for (final connection in <AsyncValue<DeviceConnectionStatus>>[
        const AsyncData(
          DeviceConnectionStatus(
            lastSeenAt: null,
            wifiRssi: null,
            hasLiveSource: true,
          ),
        ),
        AsyncData(
          DeviceConnectionStatus(
            lastSeenAt: DateTime.now(),
            wifiRssi: null,
            hasLiveSource: true,
          ),
        ),
        AsyncError(Exception('connection failed'), StackTrace.current),
      ]) {
        final container = ProviderContainer(
          overrides: [
            sharedWaterLevelProvider.overrideWithValue(const AsyncData(null)),
            sharedWaterDemoModeProvider.overrideWithValue(false),
            deviceConnectionStatusProvider.overrideWith((ref) => connection),
          ],
        );
        expect(
          container.read(sharedWaterMessageProvider),
          SharedWaterMessage.noReading,
        );
        container.dispose();
      }
    },
  );

  testWidgets('water screen displays offline guidance on a narrow phone', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedWaterLevelProvider.overrideWithValue(const AsyncData(null)),
          sharedWaterDemoModeProvider.overrideWithValue(false),
          deviceConnectionStatusProvider.overrideWith(
            (ref) => AsyncData(
              DeviceConnectionStatus(
                lastSeenAt: DateTime.now().subtract(const Duration(minutes: 2)),
                wifiRssi: null,
                hasLiveSource: true,
              ),
            ),
          ),
        ],
        child: const MaterialApp(home: WaterSensorScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Device offline'), findsWidgets);
    expect(
      find.text('Check the device power and Wi-Fi connection.'),
      findsOneWidget,
    );
    expect(find.text('Unavailable'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
