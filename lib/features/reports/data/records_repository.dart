import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/supabase_config.dart';

class MetricRecord {
  final int id;
  final String source;
  final String sourceKey;
  final String operation;
  final DateTime recordedAt;
  final DateTime? sourceTime;
  final bool clockWarning;
  final Map<String, dynamic> payload;

  MetricRecord.fromJson(Map<String, dynamic> row)
    : id = (row['id'] as num).toInt(),
      source = row['source_table'] as String,
      sourceKey = row['source_key'] as String,
      operation = row['operation'] as String,
      recordedAt = DateTime.parse(row['recorded_at'] as String).toUtc(),
      sourceTime = DateTime.tryParse(
        row['source_time']?.toString() ?? '',
      )?.toUtc(),
      clockWarning = row['clock_warning'] as bool,
      payload = Map<String, dynamic>.from(row['payload'] as Map);

  String get title => '${source.replaceAll('_', ' ')} - $sourceKey';

  String get summary {
    final metrics = <String>[
      for (final field in const {
        'ambient_c': 'Ambient °C',
        'object_c': 'Object °C',
        'temperature': 'Temperature °C',
        'humidity': 'Humidity %',
        'feed_weight_kg': 'Feed kg',
        'feed_level': 'Feed %',
        'water_level': 'Water %',
        'air_quality_ppm': 'Air ppm',
        'mq135_voltage': 'MQ135 V',
        'battery_percent': 'Battery %',
        'solar_watts': 'Solar W',
        'wifi_rssi': 'Wi-Fi dBm',
        'feed_grams': 'Feed g',
        'water_ml': 'Water ml',
        'grams': 'Portion g',
        'duration_seconds': 'Duration s',
        'weight_kg': 'Pig kg',
        'status': 'Status',
        'uid': 'RFID',
      }.entries)
        if (payload[field.key] != null) '${field.value}: ${payload[field.key]}',
    ];
    return metrics.isEmpty ? operation : metrics.join(' · ');
  }
}

class BackupRun {
  final String id;
  final String status;
  final DateTime startedAt;
  final DateTime? completedAt;
  final DateTime? expiresAt;
  final String? artifactName;

  BackupRun.fromJson(Map<String, dynamic> row)
    : id = row['id'] as String,
      status = row['status'] as String,
      startedAt = DateTime.parse(row['started_at'] as String).toUtc(),
      completedAt = DateTime.tryParse(
        row['completed_at']?.toString() ?? '',
      )?.toUtc(),
      expiresAt = DateTime.tryParse(
        row['expires_at']?.toString() ?? '',
      )?.toUtc(),
      artifactName = row['artifact_name'] as String?;

  bool isCurrentAt(DateTime now) =>
      status == 'completed' &&
      completedAt != null &&
      expiresAt != null &&
      expiresAt!.isAfter(now) &&
      !completedAt!.isAfter(now) &&
      now.difference(completedAt!) <= const Duration(hours: 26);
}

class RecordsRepository {
  final SupabaseClient client;
  RecordsRepository(this.client);

  Future<List<MetricRecord>> history(String kind) async {
    var query = client.from('metric_history').select();
    if (kind == 'feeding') {
      query = query.inFilter('source_table', ['feeding_logs', 'feed_commands']);
    } else if (kind == 'pigs') {
      query = query.inFilter('source_table', ['pigs', 'cages']);
    } else if (kind == 'sensors') {
      query = query.inFilter('source_table', [
        'sensor_current',
        'sensor_readings',
        'power_statuses',
        'daily_consumption',
      ]);
    }
    final rows = await query.order('id', ascending: false).limit(200);
    return rows.map(MetricRecord.fromJson).toList();
  }

  Future<List<BackupRun>> backups() async {
    final rows = await client
        .from('backup_runs')
        .select()
        .order('started_at', ascending: false)
        .limit(30);
    return rows.map(BackupRun.fromJson).toList();
  }
}

final recordsRepositoryProvider = Provider<RecordsRepository?>((ref) {
  final client = SupabaseConfig.client;
  return client == null ? null : RecordsRepository(client);
});

final metricHistoryProvider = FutureProvider.autoDispose
    .family<List<MetricRecord>, String>((ref, kind) async {
      final repository = ref.watch(recordsRepositoryProvider);
      if (repository == null) return [];
      return repository.history(kind);
    });

final backupRunsProvider = FutureProvider.autoDispose<List<BackupRun>>((
  ref,
) async {
  final repository = ref.watch(recordsRepositoryProvider);
  if (repository == null) return [];
  return repository.backups();
});

String _csvCell(String value) {
  // Prevent formulas when exported text is opened in a spreadsheet.
  if (RegExp(r'^[\s]*[=+@\-]').hasMatch(value) ||
      value.startsWith('\t') ||
      value.startsWith('\r')) {
    value = "'$value";
  }
  return '"${value.replaceAll('"', '""')}"';
}

String metricsCsv(List<MetricRecord> records) {
  final lines = [
    'Id,Source,SourceKey,Operation,SourceTimeUTC,RecordedAtUTC,ClockWarning,Payload',
  ];
  for (final row in records) {
    lines.add(
      [
        row.id.toString(),
        row.source,
        row.sourceKey,
        row.operation,
        row.sourceTime?.toIso8601String() ?? '',
        row.recordedAt.toIso8601String(),
        row.clockWarning.toString(),
        jsonEncode(row.payload),
      ].map(_csvCell).join(','),
    );
  }
  return '${lines.join('\r\n')}\r\n';
}
