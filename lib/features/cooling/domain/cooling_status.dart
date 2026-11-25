enum CoolingState { off, starting, running, stopping, error }

class CoolingStatus {
  final Map<String, dynamic> row;
  final DateTime now;
  CoolingStatus(this.row, {DateTime? now, Duration sinceFetch = Duration.zero})
    : now = now ?? _serverClock(row, sinceFetch);

  static DateTime _serverClock(Map<String, dynamic> row, Duration sinceFetch) {
    final server = DateTime.tryParse(row['server_now']?.toString() ?? '');
    return server?.add(sinceFetch) ?? DateTime.now();
  }

  bool get mosfetOnly => row['control_mode'] == 'mosfet_only';
  bool get automaticSupported => row['automatic_supported'] == true;
  bool get automaticEnabled => row['automatic_requested'] == true;
  bool get automaticApplied => row['automatic_enabled'] == true;
  bool get supportsLongPulses => row['runtime_remaining_ms'] is num;

  int? get remainingSeconds {
    if (state != CoolingState.running || !supportsLongPulses) return null;
    final remaining = (row['runtime_remaining_ms'] as num).toInt();
    final age = now.difference(reportedAt!).inMilliseconds;
    return ((remaining - age).clamp(0, 20000) / 1000).ceil();
  }

  bool get automaticRunning => row['automatic_running'] == true;

  Map<String, dynamic>? get command => row['command'] is Map
      ? Map<String, dynamic>.from(row['command'] as Map)
      : null;
  DateTime? get reportedAt =>
      DateTime.tryParse(row['reported_at']?.toString() ?? '');
  bool get fresh {
    final time = reportedAt;
    if (time == null || row['boot_id'] == null) return false;
    final age = now.difference(time);
    return !age.isNegative && age <= const Duration(seconds: 10);
  }

  bool get waitingForReport {
    final time = reportedAt;
    return time != null &&
        row['boot_id'] != null &&
        now.difference(time) > const Duration(seconds: 10) &&
        _reportedState != CoolingState.error &&
        !commandExpired &&
        command?['status'] != 'expired' &&
        command?['status'] != 'rejected';
  }

  bool get pending => command?['status'] == 'pending';
  bool get commandExpired {
    final expiry = DateTime.tryParse(command?['expires_at']?.toString() ?? '');
    return pending && (expiry == null || !expiry.isAfter(now));
  }

  CoolingState get state {
    if (!fresh ||
        commandExpired ||
        command?['status'] == 'expired' ||
        command?['status'] == 'rejected') {
      return CoolingState.error;
    }
    return _reportedState;
  }

  CoolingState get _reportedState {
    final raw = row['state'];
    final output = row['output_on'];
    if (output is! bool || output != (raw == 'RUNNING')) {
      return CoolingState.error;
    }
    return switch (raw) {
      'OFF' => CoolingState.off,
      'STARTING' => CoolingState.starting,
      'RUNNING' => CoolingState.running,
      'STOPPING' => CoolingState.stopping,
      _ => CoolingState.error,
    };
  }

  bool get _ready =>
      fresh &&
      state == CoolingState.off &&
      !pending &&
      command?['status'] != 'accepted' &&
      row['commissioned'] == true &&
      row['hardware_ready'] == true;

  bool get canStart => _ready && !automaticEnabled && !automaticApplied;
  bool get canEnableAutomatic =>
      canStart && automaticSupported && row['automatic_revision'] is num;

  static String? _waterFaultDetail(Object? reason) => switch (reason) {
    'water_low' =>
      'Cooling stopped: water level is 10% or lower. Refill the tank, then send Stop to clear the fault.',
    'water_sensor_invalid' =>
      'Cooling stopped: the water sensor returned no valid reading after retries. Check the sensor, then send Stop to clear the fault.',
    'water_stale' =>
      'Cooling stopped: no fresh water reading for 15 seconds. Check the controller, then send Stop to clear the fault.',
    'water_unavailable' =>
      'Cooling is waiting for its first water reading. Wait for the sensor, then send Stop to clear the fault.',
    'water_low_or_stale' =>
      'Cooling stopped: water is low, unavailable, or stale. The displayed water level may be older than the controller reading. Check the tank and sensor, then send Stop to clear the fault.',
    'temperature_unavailable' || 'temperature_invalid' || 'temperature_stale' =>
      'Automatic cooling needs a valid object temperature reading from ESP32 #3 less than 25 seconds old. Check the sensor; send Stop to clear a controller fault.',
    _ => null,
  };

  String get detail {
    if (waitingForReport) {
      return 'Waiting for a fresh controller report. Pump output cannot be confirmed.';
    }
    if (!fresh) {
      return 'Controller status is stale or unavailable. Pump output cannot be confirmed.';
    }
    if (commandExpired || command?['status'] == 'expired') {
      return 'Command expired without confirmation. Send Stop or refresh.';
    }
    if (command?['status'] == 'rejected') {
      return _waterFaultDetail(command?['result']) ??
          'Controller rejected the command: ${command?['result'] ?? 'unknown reason'}';
    }
    if (pending) {
      return '${command?['action'] == 'stop' ? 'Stop' : 'Start'} requested; waiting for controller acknowledgement.';
    }
    if (row['commissioned'] != true || row['hardware_ready'] != true) {
      return mosfetOnly
          ? 'Start locked: enable cooling in the device configuration and database.'
          : 'Start locked: independent hardware shutoff must be commissioned and armed.';
    }
    if (state != CoolingState.error && automaticEnabled != automaticApplied) {
      return 'Automatic cooling ${automaticEnabled ? 'enable' : 'disable'} requested; waiting for controller acknowledgement.';
    }
    if (automaticRunning && state == CoolingState.running) {
      return 'Automatic cooling: controller reports output ON for an automatic pulse. Water flow is not measured.';
    }
    if (automaticEnabled && state == CoolingState.off) {
      if (row['reason'] == 'automatic_rest') {
        return 'Automatic cooling: waiting at least 60 seconds between pulses.';
      }
      return _waterFaultDetail(row['reason']) ??
          'Automatic cooling armed: starts after object temperature stays above 34°C for 5 seconds; stops at 33°C.';
    }
    return switch (state) {
      CoolingState.off => 'Controller reports output OFF.',
      CoolingState.starting =>
        'Controller accepted Start; output is still OFF.',
      CoolingState.running =>
        'Controller reports output ON. Water flow is not measured.',
      CoolingState.stopping => 'Controller reports output OFF; finishing Stop.',
      CoolingState.error =>
        _waterFaultDetail(row['reason']) ??
            'Controller fault: ${row['reason'] ?? 'invalid report'}',
    };
  }
}
