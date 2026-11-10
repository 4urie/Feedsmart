import 'dart:async';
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
import '../feeding/domain/feeder_target.dart';
import '../feeding/data/feeder_repository.dart';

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
  static const offlineAfter = FeederSnapshot.offlineAfter;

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

  String get label => isOnline ? 'Online' : 'Offline';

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
      'ESP32 is offline. Check its power and Wi-Fi before sending a new feeding command.';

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

/// Live sensor readings stream (feed, water, temp, air quality).
/// Updates every ~3 seconds from the mock ESP32 simulation.
final sensorReadingProvider = StreamProvider<SensorReading>((ref) {
  return ref.watch(mockIotServiceProvider).readings;
});

/// Water comes from one shared 60 L container.
final sharedWaterDemoModeProvider = Provider<bool>(
  (ref) => SupabaseConfig.client == null,
);

final _liveWaterLevelProvider = StreamProvider.autoDispose<double?>((
  ref,
) async* {
  Future<double?> fetch() async {
    final client = SupabaseConfig.client;
    if (client == null) return null;
    try {
      final rows = await client
          .from('sensor_current')
          .select('water_level, updated_at')
          .eq('device_id', 'esp32_1')
          .limit(1)
          .timeout(const Duration(seconds: 5));
      if (rows.isEmpty) return null;
      final row = rows.first;
      final timestamp = DateTime.tryParse(row['updated_at']?.toString() ?? '');
      final rawLevel = row['water_level'];
      final level = rawLevel is num
          ? rawLevel.toDouble()
          : double.tryParse(rawLevel?.toString() ?? '');
      if (timestamp == null ||
          DateTime.now().difference(timestamp).abs() >
              const Duration(seconds: 60) ||
          level == null ||
          !level.isFinite ||
          level < 0 ||
          level > 100) {
        return null;
      }
      return level;
    } catch (_) {
      return null;
    }
  }

  yield await fetch();
  yield* Stream.periodic(const Duration(seconds: 5)).asyncMap((_) => fetch());
});

final sharedWaterLevelProvider = Provider<AsyncValue<double?>>((ref) {
  return ref.watch(_liveWaterLevelProvider);
});

enum SharedWaterMessage {
  checking,
  deviceOffline,
  noReading;

  String get title => switch (this) {
    checking => 'Checking...',
    deviceOffline => 'Device offline',
    noReading => 'No water reading',
  };

  String get guidance => switch (this) {
    checking => 'Checking the water sensor',
    deviceOffline => 'Check the device power and Wi-Fi connection.',
    noReading =>
      'Waiting for water sensor data. Check the sensor and connection.',
  };
}

final sharedWaterMessageProvider = Provider<SharedWaterMessage>((ref) {
  final water = ref.watch(sharedWaterLevelProvider);
  if (water.isLoading && water.valueOrNull == null) {
    return SharedWaterMessage.checking;
  }
  // A missing reading can also mean a sensor or network problem.
  if (!ref.watch(sharedWaterDemoModeProvider)) {
    final connection = ref.watch(deviceConnectionStatusProvider);
    final status = connection.hasError ? null : connection.valueOrNull;
    if (status != null &&
        status.hasLiveSource &&
        status.lastSeenAt != null &&
        !status.isOnline) {
      return SharedWaterMessage.deviceOffline;
    }
  }
  return SharedWaterMessage.noReading;
});

/// Power status stream (battery, grid, online flag).
final powerStatusProvider = StreamProvider<PowerStatus>((ref) {
  return ref.watch(mockIotServiceProvider).power;
});

DateTime? _lastOfflineAlertInsertedAt;

/// Dashboard and feeder controls share the same heartbeat and local expiry.
final deviceConnectionStatusProvider =
    Provider.autoDispose<AsyncValue<DeviceConnectionStatus>>((ref) {
      final live = ref.watch(feederRepositoryProvider) != null;
      final state = ref
          .watch(feederStatusProvider(1))
          .whenData(
            (snapshot) => DeviceConnectionStatus(
              deviceName: snapshot.deviceName ?? 'FeedSmart Feeder 1',
              lastSeenAt: snapshot.lastSeenAt,
              wifiRssi: snapshot.wifiRssi,
              hasLiveSource: live,
            ),
          );
      final status = state.valueOrNull;
      if (!state.hasError && status != null && live && !status.isOnline) {
        unawaited(_insertOfflineAlertIfNeeded(status));
      }
      return state;
    });

Future<void> _insertOfflineAlertIfNeeded(DeviceConnectionStatus status) async {
  final now = DateTime.now();
  final lastInserted = _lastOfflineAlertInsertedAt;
  if (lastInserted != null && now.difference(lastInserted).inMinutes < 15) {
    return;
  }

  final client = SupabaseConfig.client;
  if (client == null) return;

  _lastOfflineAlertInsertedAt = now;
  try {
    await client.from('alerts').insert({
      'type': AlertType.offlineAutonomous.key,
      'message': status.offlineMessage,
      'severity': AlertSeverity.warning.key,
      'timestamp': now.toUtc().toIso8601String(),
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
  return Stream<void>.multi((controller) {
    controller.add(null);
    final timer = Timer.periodic(
      const Duration(seconds: 5),
      (_) => controller.add(null),
    );
    controller.onCancel = timer.cancel;
  }).asyncMap((_) async {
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

/// Capacity for the esp32_1 load-cell displays only.
const feeder1FeedCapacityKg = 9.0;

/// Latest Feeder 1 feed weight from Supabase sensor_current.
final feedCurrentProvider = StreamProvider.autoDispose<FeedWeight?>((
  ref,
) async* {
  Future<FeedWeight?> fetch() async {
    final client = SupabaseConfig.client;
    if (client == null) return null;

    try {
      final List<dynamic> rows = await client
          .from('sensor_current')
          .select('feed_weight_kg, updated_at')
          .eq('device_id', 'esp32_1')
          .limit(1)
          .timeout(const Duration(seconds: 5));

      if (rows.isEmpty) return null;

      final row = Map<String, dynamic>.from(rows.first as Map);
      final rawWeight = row['feed_weight_kg'];
      final weight = rawWeight is num
          ? rawWeight.toDouble()
          : double.tryParse(rawWeight?.toString() ?? '');
      if (weight == null || !weight.isFinite || weight < 0) return null;
      final updatedAt = row['updated_at']?.toString();
      final ts = updatedAt == null ? null : DateTime.tryParse(updatedAt);

      return FeedWeight(weightKg: weight, timestamp: ts);
    } catch (_) {
      return null;
    }
  }

  yield await fetch();
  yield* Stream.periodic(const Duration(seconds: 10)).asyncMap((_) => fetch());
});

/// Each managed controller publishes its own calibrated hopper weight.
FeedWeight? managedFeederWeightFromRow(Map<String, dynamic>? row) {
  if (row == null ||
      row['calibrated'] != true ||
      row['scale_mode'] != 'hopper') {
    return null;
  }
  final raw = row['feed_weight_kg'];
  final weight = raw is num ? raw.toDouble() : double.tryParse('$raw');
  final timestamp = DateTime.tryParse('${row['feed_weight_updated_at']}');
  if (weight == null || !weight.isFinite || weight < 0 || timestamp == null) {
    return null;
  }
  return FeedWeight(weightKg: weight, timestamp: timestamp);
}

final managedFeederWeightProvider = StreamProvider.autoDispose
    .family<FeedWeight?, int>((ref, number) async* {
      Future<FeedWeight?> fetch() async {
        final client = SupabaseConfig.client;
        if (client == null || (number != 2 && number != 3)) return null;
        try {
          final row = await client
              .from('devices')
              .select()
              .eq('device_id', 'esp32_$number')
              .maybeSingle()
              .timeout(const Duration(seconds: 5));
          return managedFeederWeightFromRow(row);
        } catch (_) {
          return null;
        }
      }

      yield await fetch();
      yield* Stream.periodic(
        const Duration(seconds: 10),
      ).asyncMap((_) => fetch());
    });

final feederWeightProvider = Provider.autoDispose
    .family<AsyncValue<FeedWeight?>, int>((ref, number) {
      return number == 1
          ? ref.watch(feedCurrentProvider)
          : ref.watch(managedFeederWeightProvider(number));
    });

/// A missing sensor reading alone does not prove that a controller is offline.
final feederLevelOfflineProvider = Provider.autoDispose.family<bool, int>((
  ref,
  number,
) {
  final state = ref.watch(feederStatusProvider(number));
  final snapshot = state.hasError ? null : state.valueOrNull;
  return snapshot != null && snapshot.lastSeenAt != null && !snapshot.isOnline;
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
final feedingSchedulesProvider = StreamProvider.autoDispose<List<FeedingSchedule>>((
  ref,
) {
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
final feedingLogsProvider = StreamProvider.autoDispose<List<FeedingLogEntry>>((
  ref,
) {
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

DateTime? _parseDate(dynamic value) {
  final raw = value?.toString();
  if (raw == null || raw.isEmpty) return null;
  return DateTime.tryParse(raw)?.toLocal();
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
