import 'package:feedsmart/features/reports/data/records_repository.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'history preserves event and receipt instants and exports UTC safely',
    () {
      final row = MetricRecord.fromJson({
        'id': 1,
        'source_table': 'sensor_current',
        'source_key': '=formula',
        'operation': 'insert',
        'recorded_at': '2026-10-29T10:00:02+08:00',
        'source_time': '2026-10-29T10:00:00+08:00',
        'clock_warning': false,
        'payload': {
          'ambient_c': 25,
          'water_level': 0,
          'note': 'contains "quotes", comma\nand newline',
        },
      });
      expect(row.recordedAt, DateTime.utc(2026, 10, 29, 2, 0, 2));
      expect(row.sourceTime, DateTime.utc(2026, 10, 29, 2));
      final csv = metricsCsv([row]);
      expect(csv, contains('2026-10-29T02:00:02.000Z'));
      expect(csv, contains("'=formula"));
      expect(csv, contains('""ambient_c""'));
      expect(row.summary, contains('25'));
      expect(row.summary, isNot(contains('Water %')));
      expect(csv, contains('water_level'));
    },
  );

  test('backup freshness rejects failed, overdue and expired archives', () {
    final now = DateTime.utc(2026, 10, 29, 2);
    Map<String, dynamic> data = {
      'id': 'run',
      'status': 'completed',
      'started_at': '2026-10-29T01:00:00Z',
      'completed_at': '2026-10-29T01:05:00Z',
      'expires_at': '2026-11-05T01:05:00Z',
      'artifact_name': 'backup',
    };
    expect(BackupRun.fromJson(data).isCurrentAt(now), isTrue);
    expect(
      BackupRun.fromJson({...data, 'status': 'failed'}).isCurrentAt(now),
      isFalse,
    );
    expect(
      BackupRun.fromJson({
        ...data,
        'completed_at': '2026-10-27T01:05:00Z',
      }).isCurrentAt(now),
      isFalse,
    );
    expect(
      BackupRun.fromJson({
        ...data,
        'expires_at': '2026-10-29T01:30:00Z',
      }).isCurrentAt(now),
      isFalse,
    );
  });
}
