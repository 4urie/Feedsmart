import 'package:flutter/material.dart';

import 'pig.dart';

class FeedingSchedule {
  final String id;
  final String name;
  final int hour;
  final int minute;
  final int grams;
  final double durationSeconds;
  final PigStage feedType;
  final bool enabled;
  final DateTime? lastTriggeredAt;

  const FeedingSchedule({
    required this.id,
    required this.name,
    required this.hour,
    required this.minute,
    required this.grams,
    required this.durationSeconds,
    required this.feedType,
    required this.enabled,
    this.lastTriggeredAt,
  });

  TimeOfDay get timeOfDay => TimeOfDay(hour: hour, minute: minute);

  String get timeLabel =>
      '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';

  FeedingSchedule copyWith({
    String? id,
    String? name,
    int? hour,
    int? minute,
    int? grams,
    double? durationSeconds,
    PigStage? feedType,
    bool? enabled,
    DateTime? lastTriggeredAt,
    bool clearLastTriggeredAt = false,
  }) {
    return FeedingSchedule(
      id: id ?? this.id,
      name: name ?? this.name,
      hour: hour ?? this.hour,
      minute: minute ?? this.minute,
      grams: grams ?? this.grams,
      durationSeconds: durationSeconds ?? this.durationSeconds,
      feedType: feedType ?? this.feedType,
      enabled: enabled ?? this.enabled,
      lastTriggeredAt: clearLastTriggeredAt
          ? null
          : lastTriggeredAt ?? this.lastTriggeredAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'hour': hour,
        'minute': minute,
        'grams': grams,
        'durationSeconds': durationSeconds,
        'feedType': feedType.name,
        'enabled': enabled,
        'lastTriggeredAt': lastTriggeredAt?.toIso8601String(),
      };

  factory FeedingSchedule.fromJson(Map<String, dynamic> json) {
    return FeedingSchedule(
      id: json['id'] as String,
      name: json['name'] as String? ?? 'Scheduled Feed',
      hour: (json['hour'] as num?)?.toInt() ?? 8,
      minute: (json['minute'] as num?)?.toInt() ?? 0,
      grams: (json['grams'] as num?)?.toInt() ?? 400,
      durationSeconds: (json['durationSeconds'] as num?)?.toDouble() ?? 5,
      feedType: PigStage.values.byName(
        json['feedType'] as String? ?? PigStage.grower.name,
      ),
      enabled: json['enabled'] as bool? ?? true,
      lastTriggeredAt: json['lastTriggeredAt'] == null
          ? null
          : DateTime.parse(json['lastTriggeredAt'] as String),
    );
  }
}