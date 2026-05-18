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
  final AlertType type;
  final String message;
  final AlertSeverity severity;
  final DateTime timestamp;

  const AlertItem({
    required this.type,
    required this.message,
    required this.severity,
    required this.timestamp,
  });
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
