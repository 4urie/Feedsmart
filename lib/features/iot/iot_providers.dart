import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../models/sensor_reading.dart';
import '../../models/power_status.dart';
import '../../models/dispense_event.dart';
import '../../services/mock_iot_service.dart';
import '../../api_service.dart';

/// Exposes MockIotService singleton as a provider so screens can
/// be tested by overriding this provider with a stub.
final mockIotServiceProvider =
  ChangeNotifierProvider<MockIotService>((_) => MockIotService.instance);

/// Live sensor readings stream (feed, water, temp, humidity, air quality).
/// Updates every ~3 seconds from the mock ESP32 simulation.
final sensorReadingProvider = StreamProvider<SensorReading>((ref) {
  return ref.watch(mockIotServiceProvider).readings;
});

/// Power status stream (solar, battery, grid, online flag).
final powerStatusProvider = StreamProvider<PowerStatus>((ref) {
  return ref.watch(mockIotServiceProvider).power;
});

/// Stream of autonomous dispense events.
final dispenseEventProvider = StreamProvider<DispenseEvent>((ref) {
  return ref.watch(mockIotServiceProvider).dispenses;
});

/// Polls the hardware REST endpoint every 5 seconds.
/// Returns null and stays silent when the API is unreachable.
///
/// TODO: replace StreamProvider polling with a WebSocket listener once
/// the ESP32 firmware exposes a /ws endpoint.
final apiDataStreamProvider = StreamProvider.autoDispose<TempData?>((ref) {
  return Stream.periodic(const Duration(seconds: 5)).asyncMap((_) async {
    try {
      return await ApiService.fetchTemp();
    } catch (_) {
      return null;
    }
  });
});
