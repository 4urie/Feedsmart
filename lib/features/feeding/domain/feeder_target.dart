/// The three independently wired controllers on this farm.
class FeederTarget {
  final int number;
  final String feederId;
  final String deviceId;

  const FeederTarget(this.number, this.feederId, this.deviceId);

  static const all = [
    FeederTarget(1, 'feeder1', 'esp32_1'),
    FeederTarget(2, 'feeder_2', 'esp32_2'),
    FeederTarget(3, 'feeder_3', 'esp32_3'),
  ];

  String get label => 'Feeder $number';
  bool get usesWeight => number != 1;

  static FeederTarget? fromId(String? id) {
    final normalized = id?.trim();
    if (normalized == 'feeder_1') return all.first;
    for (final target in all) {
      if (target.feederId == normalized) return target;
    }
    return null; // An unknown ID must never fall back to another motor.
  }
}

class FeederSnapshot {
  final DateTime? lastSeenAt;
  final bool? armed;
  final bool? calibrated;
  final String? scaleMode;
  final String? commandStatus;
  final DateTime? commandAt;

  const FeederSnapshot({
    this.lastSeenAt,
    this.armed,
    this.calibrated,
    this.scaleMode,
    this.commandStatus,
    this.commandAt,
  });

  // Firmware may spend up to 90 seconds feeding without a network request.
  bool get isOnline =>
      lastSeenAt != null &&
      DateTime.now().difference(lastSeenAt!) <= const Duration(seconds: 120);
  bool get isBusy =>
      commandStatus == 'pending' || commandStatus == 'processing';

  String? unavailableReason(FeederTarget target) {
    if (isBusy) return 'A feeding is already waiting or running.';
    if (!isOnline) return 'Feeder offline. Check its power and Wi-Fi.';
    if (target.usesWeight) {
      if (target.number != 2 && calibrated != true) {
        return 'Calibrate this feeder before dispensing.';
      }
      if (calibrated == true && scaleMode != 'hopper' && scaleMode != 'tray') {
        return 'Choose the scale position during feeder setup.';
      }
      if (armed != true) return 'Enable feeding on this controller first.';
    }
    return null;
  }

  String get commandLabel => switch (commandStatus) {
    'pending' => 'Waiting for feeder',
    'processing' => 'Feeding',
    'done' => 'Last feeding completed',
    'failed' => 'Last feeding failed — check feed supply and scale',
    _ => 'No feeding command yet',
  };
}
