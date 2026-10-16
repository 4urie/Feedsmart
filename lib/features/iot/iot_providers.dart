import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../models/sensor_reading.dart';
import '../../models/power_status.dart';
import '../../models/dispense_event.dart';
import '../../models/pig.dart';
import '../../models/feeding_schedule.dart';
import '../../services/mock_iot_service.dart';
import '../../api_service.dart';
import '../../models/farm_temperature.dart';
import '../../models/feed_weight.dart';
import '../../models/alert_item.dart';
import '../../core/supabase_config.dart';
import '../pigs/domain/feeding_log_entry.dart';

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

class DeviceConnectionStatus {
  static const offlineAfter = Duration(seconds: 60);

  final String deviceName;
  final DateTime? lastSeenAt;
  final int? wifiRssi;
  final bool hasLiveSource;

  const DeviceConnectionStatus({
    this.deviceName = 'FeedSmart Feeder 1',
    required this.lastSeenAt,
    this.wifiRssi,
    required this.hasLiveSource,
  });

  bool get isOnline {
    final seen = lastSeenAt;
    if (seen == null) return false;
    return DateTime.now().difference(seen) <= offlineAfter;
  }

  String get label => isOnline ? 'Online' : 'Offline / Autonomous Mode';

  String get lastSeenLabel {
    final seen = lastSeenAt;
    if (seen == null) return 'No device update yet';

    final diff = DateTime.now().difference(seen);
    if (diff.inSeconds < 30) return 'Last update just now';
    if (diff.inMinutes < 1) return 'Last update ${diff.inSeconds}s ago';
    if (diff.inMinutes < 60) return 'Last update ${diff.inMinutes}m ago';
    if (diff.inHours < 24) return 'Last update ${diff.inHours}h ago';
    return 'Last update ${diff.inDays}d ago';
  }

  String get offlineMessage =>
      'ESP32 is offline. Feeding will continue using saved local schedule.';

  String get wifiSignalLabel {
    final rssi = wifiRssi;
    if (rssi == null) return 'WiFi signal unavailable';
    if (rssi >= -60) return 'WiFi signal good ($rssi dBm)';
    if (rssi >= -75) return 'WiFi signal fair ($rssi dBm)';
    return 'WiFi signal weak ($rssi dBm)';
  }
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

/// Power status stream (battery, grid, online flag).
final powerStatusProvider = StreamProvider<PowerStatus>((ref) {
  return ref.watch(mockIotServiceProvider).power;
});

DateTime? _lastOfflineAlertInsertedAt;

/// ESP32 cloud connection freshness based on Supabase timestamps.
///
/// The dedicated devices heartbeat is the primary source. If it is not
/// available yet, sensor_current or power_statuses can still prove the ESP32
/// is alive. After 60 seconds without an update, the app reports
/// Offline / Autonomous Mode and records a reassuring alert.
final deviceConnectionStatusProvider =
    StreamProvider.autoDispose<DeviceConnectionStatus>((ref) {
      return _pollDeviceConnectionStatus();
    });

Stream<DeviceConnectionStatus> _pollDeviceConnectionStatus() async* {
  yield await _fetchDeviceConnectionStatus();
  yield* Stream.periodic(
    const Duration(seconds: 10),
  ).asyncMap((_) => _fetchDeviceConnectionStatus());
}

Future<DeviceConnectionStatus> _fetchDeviceConnectionStatus() async {
  final client = SupabaseConfig.client;
  if (client == null) {
    return const DeviceConnectionStatus(lastSeenAt: null, hasLiveSource: false);
  }

  DateTime? latest;
  String deviceName = 'FeedSmart Feeder 1';
  int? wifiRssi;

  try {
    final List<dynamic> deviceRows = await client
        .from('devices')
        .select('name, last_seen_at, wifi_rssi')
        .eq('device_id', 'esp32_1')
        .limit(1);

    if (deviceRows.isNotEmpty) {
      final row = Map<String, dynamic>.from(deviceRows.first as Map);
      final name = row['name']?.toString().trim();
      if (name != null && name.isNotEmpty) {
        deviceName = name;
      }
      latest = _parseDate(row['last_seen_at']);
      wifiRssi = _toInt(row['wifi_rssi']);
    }
  } catch (_) {
    // Fall back to sensor/power freshness for older schemas.
  }

  try {
    final List<dynamic> sensorRows = await client
        .from('sensor_current')
        .select('updated_at')
        .eq('device_id', 'esp32_1')
        .limit(1);

    if (sensorRows.isNotEmpty) {
      final row = Map<String, dynamic>.from(sensorRows.first as Map);
      latest = _latestDate(latest, _parseDate(row['updated_at']));
    }
  } catch (_) {
    // Fall back to power status below.
  }

  try {
    final List<dynamic> powerRows = await client
        .from('power_statuses')
        .select('timestamp')
        .order('timestamp', ascending: false)
        .limit(1);

    if (powerRows.isNotEmpty) {
      final row = Map<String, dynamic>.from(powerRows.first as Map);
      latest = _latestDate(latest, _parseDate(row['timestamp']));
    }
  } catch (_) {
    // The newest available timestamp remains the source of truth.
  }

  final status = DeviceConnectionStatus(
    deviceName: deviceName,
    lastSeenAt: latest,
    wifiRssi: wifiRssi,
    hasLiveSource: latest != null,
  );

  if (!status.isOnline) {
    await _insertOfflineAlertIfNeeded(status);
  }

  return status;
}

Future<void> _insertOfflineAlertIfNeeded(DeviceConnectionStatus status) async {
  final now = DateTime.now();
  final lastInserted = _lastOfflineAlertInsertedAt;
  if (lastInserted != null && now.difference(lastInserted).inMinutes < 15) {
    return;
  }

  final client = SupabaseConfig.client;
  if (client == null) return;

  try {
    await client.from('alerts').insert({
      'type': AlertType.offlineAutonomous.key,
      'message': status.offlineMessage,
      'severity': AlertSeverity.warning.key,
      'timestamp': now.toIso8601String(),
    });
    _lastOfflineAlertInsertedAt = now;
  } catch (_) {
    // Offline status is still shown in-app even if alert persistence fails.
  }
}

/// Latest persisted alerts from Supabase.
final alertsProvider = StreamProvider.autoDispose<List<AlertItem>>((ref) {
  return _pollAlerts();
});

Stream<List<AlertItem>> _pollAlerts() async* {
  yield await _fetchAlerts();
  yield* Stream.periodic(
    const Duration(seconds: 20),
  ).asyncMap((_) => _fetchAlerts());
}

Future<List<AlertItem>> _fetchAlerts() async {
  final client = SupabaseConfig.client;
  if (client == null) return const <AlertItem>[];

  try {
    final List<dynamic> rows = await client
        .from('alerts')
        .select('type, message, severity, timestamp')
        .order('timestamp', ascending: false)
        .limit(50);

    return rows
        .map((row) => Map<String, dynamic>.from(row as Map))
        .map(
          (row) => AlertItem(
            type: _alertTypeFromKey(row['type']?.toString()),
            message: row['message']?.toString() ?? '',
            severity: _alertSeverityFromKey(row['severity']?.toString()),
            timestamp: _parseDate(row['timestamp']) ?? DateTime.now(),
          ),
        )
        .toList();
  } catch (_) {
    return const <AlertItem>[];
  }
}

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

/// Latest feeding schedules from Supabase.
final feedingSchedulesProvider =
    StreamProvider.autoDispose<List<FeedingSchedule>>((ref) {
      return Stream.periodic(const Duration(seconds: 30)).asyncMap((_) async {
        final client = SupabaseConfig.client;
        if (client == null) return const [];

        try {
          final List<dynamic> rows = await client
              .from('feeding_schedules')
              .select(
                'id, name, cage_id, hour, minute, grams, duration_seconds, enabled, last_triggered_at',
              )
              .order('created_at', ascending: false)
              .limit(100);

          return rows.map((row) => Map<String, dynamic>.from(row as Map)).map((
            row,
          ) {
            return FeedingSchedule(
              id: row['id'].toString(),
              name: row['name']?.toString() ?? 'Scheduled Feed',
              cageId: row['cage_id']?.toString() ?? 'cage1',
              hour: _toDouble(row['hour']).toInt(),
              minute: _toDouble(row['minute']).toInt(),
              grams: _toDouble(row['grams']).toInt(),
              durationSeconds: _toDouble(row['duration_seconds']),
              enabled: row['enabled'] as bool? ?? true,
              lastTriggeredAt: _parseDate(row['last_triggered_at']),
            );
          }).toList();
        } catch (_) {
          return const [];
        }
      });
    });

/// Latest feeding logs from Supabase.
final feedingLogsProvider =
    StreamProvider.autoDispose<List<FeedingLogEntry>>((ref) {
      return Stream.periodic(const Duration(seconds: 30)).asyncMap((_) async {
        final client = SupabaseConfig.client;
        if (client == null) return const [];

        try {
          final List<dynamic> rows = await client
              .from('feeding_logs')
              .select(
                'id, timestamp, cage_id, cage_name, schedule_name, trigger, status, grams, duration_seconds, feed_type, motor_on',
              )
              .order('timestamp', ascending: false)
              .limit(100);

          return rows.map((row) => Map<String, dynamic>.from(row as Map)).map((
            row,
          ) {
            return FeedingLogEntry(
              id: row['id'].toString(),
              timestamp: _parseDate(row['timestamp']) ?? DateTime.now(),
              cageId: row['cage_id']?.toString() ?? 'cage1',
              cageName: row['cage_name']?.toString() ?? 'Cage 1',
              scheduleName: row['schedule_name']?.toString() ?? 'Feeding',
              trigger: FeedingTrigger.values.byName(
                row['trigger']?.toString() ?? FeedingTrigger.manual.name,
              ),
              status: FeedingLogStatus.values.byName(
                row['status']?.toString() ?? FeedingLogStatus.completed.name,
              ),
              grams: _toDouble(row['grams']).toInt(),
              durationSeconds: _toDouble(row['duration_seconds']),
              feedType: PigStage.values.byName(
                row['feed_type']?.toString() ?? PigStage.grower.name,
              ),
              motorOn: row['motor_on'] as bool? ?? false,
            );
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

int? _toInt(dynamic value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value);
  return null;
}

DateTime? _parseDate(dynamic value) {
  final raw = value?.toString();
  if (raw == null || raw.isEmpty) return null;
  return DateTime.tryParse(raw)?.toLocal();
}

DateTime? _latestDate(DateTime? current, DateTime? candidate) {
  if (candidate == null) return current;
  if (current == null || candidate.isAfter(current)) return candidate;
  return current;
}

AlertType _alertTypeFromKey(String? key) {
  return AlertType.values.firstWhere(
    (type) => type.key == key,
    orElse: () => AlertType.offlineAutonomous,
  );
}

AlertSeverity _alertSeverityFromKey(String? key) {
  return AlertSeverity.values.firstWhere(
    (severity) => severity.key == key,
    orElse: () => AlertSeverity.info,
  );
}
