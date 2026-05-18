enum HistoryType { sensorReading, feedingLog }

extension HistoryTypeKey on HistoryType {
  String get key => switch (this) {
        HistoryType.sensorReading => 'sensorReading',
        HistoryType.feedingLog => 'feedingLog',
      };
}

class HistoryEntry {
  final HistoryType type;
  final String message;
  final DateTime timestamp;

  const HistoryEntry({
    required this.type,
    required this.message,
    required this.timestamp,
  });
}
