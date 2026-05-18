import 'pig.dart';

class DispenseEvent {
  final String cageId;
  final String cageName;
  final PigStage feedType;
  final int grams;

  /// How long the full dispense took, in seconds. Target is <= 15s.
  final double durationSeconds;
  final DateTime timestamp;

  /// Whether the dispense decision was made locally (autonomous mode).
  final bool autonomous;

  const DispenseEvent({
    required this.cageId,
    required this.cageName,
    required this.feedType,
    required this.grams,
    required this.durationSeconds,
    required this.timestamp,
    this.autonomous = false,
  });

  bool get metSlaTime => durationSeconds <= 15;
}
