enum AlertSeverity { info, warning, critical }

enum AlertType {
  feedLow,
  waterLow,
  highTemperature,
  feedingMissed,
  airQualityBad,
  powerFallback,
  offlineAutonomous,
}

class AlertItem {
  final String? id, deviceId, sourceKey;
  final bool acknowledged;
  final DateTime? resolvedAt;
  final AlertType type;
  final String message;
  final AlertSeverity severity;
  final DateTime timestamp;

  const AlertItem({
    this.id,
    this.deviceId,
    this.sourceKey,
    this.acknowledged = false,
    this.resolvedAt,
    required this.type,
    required this.message,
    required this.severity,
    required this.timestamp,
  });

  bool get needsAttention => !acknowledged && resolvedAt == null;
  String get deliveryKey => '${id ?? ''}:${severity.key}';

  static AlertItem? fromRow(Map<String, dynamic> row) {
    final types = AlertType.values.where((v) => v.key == row['type']);
    final severities = AlertSeverity.values.where(
      (v) => v.key == row['severity'],
    );
    final timestamp = DateTime.tryParse('${row['timestamp']}');
    if (row['id'] == null ||
        types.isEmpty ||
        severities.isEmpty ||
        timestamp == null) {
      return null;
    }
    return AlertItem(
      id: '${row['id']}',
      type: types.first,
      message: '${row['message'] ?? ''}',
      severity: severities.first,
      timestamp: timestamp,
      acknowledged: row['acknowledged'] == true,
      deviceId: row['device_id']?.toString(),
      sourceKey: row['source_key']?.toString(),
      resolvedAt: DateTime.tryParse('${row['resolved_at']}'),
    );
  }
}

/// Stable string keys for storage / CSV (do not use [Enum.name] — not
/// available on all Flutter/Dart embedders the app may run on).
extension AlertSeverityKey on AlertSeverity {
  String get key => switch (this) {
    AlertSeverity.info => 'info',
    AlertSeverity.warning => 'warning',
    AlertSeverity.critical => 'critical',
  };

  String get badgeLabel => switch (this) {
    AlertSeverity.info => 'INFO',
    AlertSeverity.warning => 'WARNING',
    AlertSeverity.critical => 'CRITICAL',
  };
}

extension AlertTypeKey on AlertType {
  String get key => switch (this) {
    AlertType.feedLow => 'feedLow',
    AlertType.waterLow => 'waterLow',
    AlertType.highTemperature => 'highTemperature',
    AlertType.feedingMissed => 'feedingMissed',
    AlertType.airQualityBad => 'airQualityBad',
    AlertType.powerFallback => 'powerFallback',
    AlertType.offlineAutonomous => 'offlineAutonomous',
  };
}
