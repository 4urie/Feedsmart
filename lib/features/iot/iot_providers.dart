import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../models/sensor_reading.dart';
import '../../models/power_status.dart';
import '../../models/dispense_event.dart';
import '../../services/mock_iot_service.dart';
import '../../api_service.dart';
import '../../models/farm_temperature.dart';
import '../../models/feed_weight.dart';
import '../../core/supabase_config.dart';

class AirQualityReading {
  final double value;
  final double voltage;
  final DateTime? timestamp;

  const AirQualityReading({
    required this.value,
    required this.voltage,
    this.timestamp,
  });
}

/// Exposes MockIotService singleton as a provider so screens can
/// be tested by overriding this provider with a stub.
final mockIotServiceProvider = ChangeNotifierProvider<MockIotService>(
  (_) => MockIotService.instance,
);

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

/// Latest ambient/object temperature from Supabase sensor_current.
/// Falls back to null when Supabase is not configured or unavailable.
final farmTemperatureProvider = StreamProvider.autoDispose<FarmTemperature?>((
  ref,
) {
  return Stream.periodic(const Duration(seconds: 10)).asyncMap((_) async {
    final client = SupabaseConfig.client;
    if (client == null) return null;

    try {
      final List<dynamic> rows = await client
          .from('sensor_current')
          .select('ambient_c, object_c, updated_at')
          .eq('device_id', 'esp32_1')
          .limit(1);

      if (rows.isEmpty) return null;

      final row = Map<String, dynamic>.from(rows.first as Map);
      final ambient = _toDouble(row['ambient_c']);
      final object = _toDouble(row['object_c']);
      final updatedAt = row['updated_at']?.toString();
      final ts = updatedAt == null ? null : DateTime.tryParse(updatedAt);

      return FarmTemperature(ambientC: ambient, objectC: object, timestamp: ts);
    } catch (_) {
      return null;
    }
  });
});

/// Latest feed weight from Supabase sensor_current.
final feedCurrentProvider = StreamProvider.autoDispose<FeedWeight?>((ref) {
  return Stream.periodic(const Duration(seconds: 10)).asyncMap((_) async {
    final client = SupabaseConfig.client;
    if (client == null) return null;

    try {
      final List<dynamic> rows = await client
          .from('sensor_current')
          .select('feed_weight_kg, updated_at')
          .eq('device_id', 'esp32_1')
          .limit(1);

      if (rows.isEmpty) return null;

      final row = Map<String, dynamic>.from(rows.first as Map);
      final weight = _toDouble(row['feed_weight_kg']);
      final updatedAt = row['updated_at']?.toString();
      final ts = updatedAt == null ? null : DateTime.tryParse(updatedAt);

      return FeedWeight(weightKg: weight, timestamp: ts);
    } catch (_) {
      return null;
    }
  });
});

/// Latest MQ135 air quality from Supabase sensor_current.
final airQualityCurrentProvider =
    StreamProvider.autoDispose<AirQualityReading?>((ref) {
      return _pollAirQualityCurrent();
    });

/// MQ135 history for the air-quality chart (most recent rows reversed for display).
final airQualityHistoryProvider =
    StreamProvider.autoDispose<List<AirQualityReading>>((ref) {
      return _pollAirQualityHistory();
    });

Stream<AirQualityReading?> _pollAirQualityCurrent() async* {
  yield await _fetchAirQualityCurrent();
  yield* Stream.periodic(
    const Duration(seconds: 10),
  ).asyncMap((_) => _fetchAirQualityCurrent());
}

Future<AirQualityReading?> _fetchAirQualityCurrent() async {
  final client = SupabaseConfig.client;
  if (client == null) return null;

  try {
    final List<dynamic> rows = await client
        .from('sensor_current')
        .select('air_quality_ppm, mq135_voltage, updated_at')
        .eq('device_id', 'esp32_1')
        .limit(1);

    if (rows.isEmpty) return null;

    final row = Map<String, dynamic>.from(rows.first as Map);
    final updatedAt = row['updated_at']?.toString();
    final ts = updatedAt == null ? null : DateTime.tryParse(updatedAt);

    return AirQualityReading(
      value: _toDouble(row['air_quality_ppm']),
      voltage: _toDouble(row['mq135_voltage']),
      timestamp: ts,
    );
  } catch (_) {
    return null;
  }
}

Stream<List<AirQualityReading>> _pollAirQualityHistory() async* {
  yield await _fetchAirQualityHistory();
  yield* Stream.periodic(
    const Duration(seconds: 30),
  ).asyncMap((_) => _fetchAirQualityHistory());
}

Future<List<AirQualityReading>> _fetchAirQualityHistory() async {
  final client = SupabaseConfig.client;
  if (client == null) return const [];

  try {
    final List<dynamic> rows = await client
        .from('sensor_readings')
        .select('air_quality_ppm, mq135_voltage, created_at, timestamp')
        .eq('device_id', 'esp32_1')
        .order('created_at', ascending: false)
        .limit(500);

    return rows
        .map((row) => Map<String, dynamic>.from(row as Map))
        .map((row) {
          final createdAt = (row['created_at'] ?? row['timestamp'])?.toString();
          final ts = createdAt == null ? null : DateTime.tryParse(createdAt);

          return AirQualityReading(
            value: _toDouble(row['air_quality_ppm']),
            voltage: _toDouble(row['mq135_voltage']),
            timestamp: ts,
          );
        })
        .toList()
        .reversed
        .toList();
  } catch (_) {
    return const [];
  }
}

/// Feed weight history for analytics (most recent first).
final feedHistoryProvider = StreamProvider.autoDispose<List<FeedWeight>>((ref) {
  return Stream.periodic(const Duration(seconds: 30)).asyncMap((_) async {
    final client = SupabaseConfig.client;
    if (client == null) return const [];

    try {
      final List<dynamic> rows = await client
          .from('sensor_readings')
          .select('feed_weight_kg, created_at')
          .eq('device_id', 'esp32_1')
          .order('created_at', ascending: false)
          .limit(500);

      return rows.map((row) => Map<String, dynamic>.from(row as Map)).map((
        row,
      ) {
        final weight = _toDouble(row['feed_weight_kg']);
        final createdAt = row['created_at']?.toString();
        final ts = createdAt == null ? null : DateTime.tryParse(createdAt);
        return FeedWeight(weightKg: weight, timestamp: ts);
      }).toList();
    } catch (_) {
      return const [];
    }
  });
});

double _toDouble(dynamic value) {
  if (value is num) return value.toDouble();
  if (value is String) return double.tryParse(value) ?? 0;
  return 0;
}
