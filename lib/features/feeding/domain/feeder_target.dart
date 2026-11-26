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
  static const hopperCapacityKg = 8.0;
  double get feedCapacityKg => hopperCapacityKg;

  /// Feeders 2 and 3 publish hopper-level readings through managed telemetry.
  /// This describes level reporting only; time-based feeding does not require it.
  bool get hasManagedScaleTelemetry => number == 2 || number == 3;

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
  static const offlineAfter = Duration(seconds: 30);
  final bool refreshFailed;
  final DateTime? evaluatedAt;
  final String? firmwareVersion;
  final double? dispensedGrams;
  final double? lastSettledGrams;
  final double? requestedGrams;
  final String? resultReason;
  final String? deviceName;
  final int? wifiRssi;
  final DateTime? lastSeenAt;
  final bool? armed;
  final bool? calibrated;
  final String? scaleMode;
  final String? commandStatus;
  final DateTime? commandAt;
  final String? controlBootId;
  final String? controlStatus;
  final bool? requestedEnabled;
  final DateTime? controlExpiresAt;

  const FeederSnapshot({
    this.refreshFailed = false,
    this.evaluatedAt,
    this.firmwareVersion,
    this.dispensedGrams,
    this.lastSettledGrams,
    this.requestedGrams,
    this.resultReason,
    this.deviceName,
    this.wifiRssi,
    this.lastSeenAt,
    this.armed,
    this.calibrated,
    this.scaleMode,
    this.commandStatus,
    this.commandAt,
    this.controlBootId,
    this.controlStatus,
    this.requestedEnabled,
    this.controlExpiresAt,
  });

  bool get isOnline =>
      !refreshFailed && isOnlineAt(evaluatedAt ?? DateTime.now());

  String get connectionLabel {
    final seen = lastSeenAt;
    if (seen == null) return 'Offline';
    final age = (evaluatedAt ?? DateTime.now()).difference(seen);
    if (age >= const Duration(seconds: 60)) return 'Offline';
    if (age >= offlineAfter) return 'Reconnecting';
    return 'Online';
  }

  FeederSnapshot atTime(DateTime now, {bool? refreshFailed}) => FeederSnapshot(
    refreshFailed: refreshFailed ?? this.refreshFailed,
    evaluatedAt: now,
    firmwareVersion: firmwareVersion,
    dispensedGrams: dispensedGrams,
    lastSettledGrams: lastSettledGrams,
    requestedGrams: requestedGrams,
    resultReason: resultReason,
    deviceName: deviceName,
    wifiRssi: wifiRssi,
    lastSeenAt: lastSeenAt,
    armed: armed,
    calibrated: calibrated,
    scaleMode: scaleMode,
    commandStatus: commandStatus,
    commandAt: commandAt,
    controlBootId: controlBootId,
    controlStatus: controlStatus,
    requestedEnabled: requestedEnabled,
    controlExpiresAt: controlExpiresAt,
  );

  bool isOnlineAt(DateTime now) {
    final seen = lastSeenAt;
    if (seen == null) return false;
    return now.difference(seen) < offlineAfter;
  }

  bool get isBusy =>
      commandStatus == 'pending' || commandStatus == 'processing';

  bool get controlPending =>
      (controlStatus == 'pending' ||
          controlStatus == 'claimed' ||
          (controlStatus == 'done' && requestedEnabled != armed)) &&
      controlExpiresAt != null &&
      controlExpiresAt!.isAfter(evaluatedAt ?? DateTime.now());

  bool get controlTimedOut =>
      (controlStatus == 'pending' ||
          controlStatus == 'claimed' ||
          (controlStatus == 'done' && requestedEnabled != armed)) &&
      controlExpiresAt != null &&
      !controlPending;

  String? unavailableReason(FeederTarget target) {
    if (controlPending) return 'Waiting for the feeder state change.';
    if (isBusy) return 'A feeding is already waiting or running.';
    if (!isOnline) return 'Feeder offline. Check its power and Wi-Fi.';
    final expectedFirmware = target.number == 1
        ? 'feedsmart-time-1.0'
        : 'single-feeder-cloud-1.4';
    final managedGrams = firmwareVersion == 'managed-grams-1.0';
    if (!managedGrams && firmwareVersion != expectedFirmware) {
      return 'Update ${target.label} firmware before feeding.';
    }
    if (managedGrams && calibrated != true)
      return 'Calibrate and tare the hopper first.';
    if (armed != true) return 'Enable feeding on this controller first.';
    return null;
  }

  /// A quantity result is separate from execution faults and unavailable readings.
  String? get quantityResult {
    if (commandStatus != 'done' && commandStatus != 'failed') return null;
    final requested = requestedGrams;
    final actual = dispensedGrams;
    if (requested == null ||
        !requested.isFinite ||
        requested <= 0 ||
        actual == null ||
        !actual.isFinite ||
        actual < 0) {
      return null;
    }
    if (actual <= 0 || actual < requested - 20) return 'Underfed';
    if (actual > requested + 20) return 'Overfed';
    return commandStatus == 'done' ? 'Success' : null;
  }

  bool get isPartial {
    final requested = requestedGrams;
    final dispensed = dispensedGrams;
    return commandStatus == 'failed' &&
        (resultReason == 'no feed flow' ||
            resultReason == 'time limit reached') &&
        requested != null &&
        requested.isFinite &&
        requested > 0 &&
        dispensed != null &&
        dispensed.isFinite &&
        dispensed > 0 &&
        dispensed < requested;
  }

  String get commandLabel => isPartial
      ? 'Partially dispensed'
      : switch (commandStatus) {
          'pending' => 'Waiting for feeder',
          'processing' => 'Feeding',
          'done' => 'Last feeding completed',
          'failed' => 'Last feeding failed — check feed supply and controller',
          _ => 'No feeding command yet',
        };
}
