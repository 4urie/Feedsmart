enum PowerSource { battery, grid }

extension PowerSourceLabel on PowerSource {
  String get label {
    switch (this) {
      case PowerSource.battery:
        return 'Battery';
      case PowerSource.grid:
        return 'Grid Fallback';
    }
  }
}

class PowerStatus {
  final PowerSource source;

  /// 0–100 battery percentage.
  final int batteryPercent;

  /// Cloud sync / backend reachability (objective 5/6).
  final bool online;

  final DateTime timestamp;

  const PowerStatus({
    required this.source,
    required this.batteryPercent,
    required this.online,
    required this.timestamp,
  });
}
