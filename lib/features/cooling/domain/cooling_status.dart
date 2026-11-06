enum CoolingState { off, starting, running, stopping, error }

class CoolingStatus {
  final Map<String, dynamic> row;
  final DateTime now;
  CoolingStatus(this.row, {DateTime? now}) : now = now ?? DateTime.now();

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

  bool get canStart =>
      fresh &&
      state == CoolingState.off &&
      !pending &&
      command?['status'] != 'accepted' &&
      row['commissioned'] == true &&
      row['hardware_ready'] == true;

  String get detail {
    if (!fresh) {
      return 'Controller status is stale or unavailable. Pump output cannot be confirmed.';
    }
    if (commandExpired || command?['status'] == 'expired') {
      return 'Command expired without confirmation. Send Stop or refresh.';
    }
    if (command?['status'] == 'rejected') {
      return 'Controller rejected the command: ${command?['result'] ?? 'unknown reason'}';
    }
    if (pending) {
      return '${command?['action'] == 'stop' ? 'Stop' : 'Start'} requested; waiting for controller acknowledgement.';
    }
    if (row['commissioned'] != true || row['hardware_ready'] != true) {
      return 'Start locked: independent hardware shutoff must be commissioned and armed.';
    }
    return switch (state) {
      CoolingState.off => 'Controller reports output OFF.',
      CoolingState.starting =>
        'Controller accepted Start; output is still OFF.',
      CoolingState.running =>
        'Controller reports output ON. Water flow is not measured.',
      CoolingState.stopping => 'Controller reports output OFF; finishing Stop.',
      CoolingState.error =>
        'Controller fault: ${row['reason'] ?? 'invalid report'}',
    };
  }
}
