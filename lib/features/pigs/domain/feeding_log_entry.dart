import '../../../models/pig.dart';

enum FeedingTrigger { manual, automatic }

enum FeedingLogStatus { completed, failed }

extension FeedingTriggerLabel on FeedingTrigger {
  String get label => switch (this) {
        FeedingTrigger.manual => 'Manual',
        FeedingTrigger.automatic => 'Automatic',
      };
}

extension FeedingLogStatusLabel on FeedingLogStatus {
  String get label => switch (this) {
        FeedingLogStatus.completed => 'Completed',
        FeedingLogStatus.failed => 'Failed',
      };
}

/// A persisted feeding history record.
class FeedingLogEntry {
  final String id;
  final DateTime timestamp;
  final String cageId;
  final String cageName;
  final String scheduleName;
  final FeedingTrigger trigger;
  final FeedingLogStatus status;
  final int grams;
  final double durationSeconds;
  final PigStage feedType;
  final bool motorOn;

  const FeedingLogEntry({
    required this.id,
    required this.timestamp,
    required this.cageId,
    required this.cageName,
    required this.scheduleName,
    required this.trigger,
    required this.status,
    required this.grams,
    required this.durationSeconds,
    required this.feedType,
    this.motorOn = false,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'timestamp': timestamp.toUtc().toIso8601String(),
        'cageId': cageId,
        'cageName': cageName,
        'scheduleName': scheduleName,
        'trigger': trigger.name,
        'status': status.name,
        'grams': grams,
        'durationSeconds': durationSeconds,
        'feedType': feedType.name,
        'motorOn': motorOn,
      };

  factory FeedingLogEntry.fromJson(Map<String, dynamic> json) {
    return FeedingLogEntry(
      id: json['id'] as String,
      timestamp: DateTime.parse(json['timestamp'] as String).toLocal(),
      cageId: json['cageId'] as String? ?? 'cage1',
      cageName: json['cageName'] as String? ?? 'Cage 1',
      scheduleName: json['scheduleName'] as String? ?? 'Feeding',
      trigger: FeedingTrigger.values.byName(
        json['trigger'] as String? ?? FeedingTrigger.manual.name,
      ),
      status: FeedingLogStatus.values.byName(
        json['status'] as String? ?? FeedingLogStatus.completed.name,
      ),
      grams: (json['grams'] as num?)?.toInt() ?? 0,
      durationSeconds: (json['durationSeconds'] as num?)?.toDouble() ?? 0,
      feedType: PigStage.values.byName(
        json['feedType'] as String? ?? PigStage.grower.name,
      ),
      motorOn: json['motorOn'] as bool? ?? false,
    );
  }
}
