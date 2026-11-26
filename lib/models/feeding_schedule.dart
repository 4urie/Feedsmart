import 'package:flutter/material.dart';

class FeedingSchedule {
  final String id;
  final String name;
  final String cageId;
  final int hour;
  final int minute;
  final int grams;
  final double durationSeconds;
  final bool enabled;
  final DateTime? lastTriggeredAt;
  final DateTime? lastAttemptedAt;
  final String? lastRunStatus;
  final String? lastRunReason;

  const FeedingSchedule({
    required this.id,
    required this.name,
    required this.cageId,
    required this.hour,
    required this.minute,
    required this.grams,
    required this.durationSeconds,
    required this.enabled,
    this.lastTriggeredAt,
    this.lastAttemptedAt,
    this.lastRunStatus,
    this.lastRunReason,
  });

  TimeOfDay get timeOfDay => TimeOfDay(hour: hour, minute: minute);

  String get timeLabel =>
      '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';

  FeedingSchedule copyWith({
    String? id,
    String? name,
    String? cageId,
    int? hour,
    int? minute,
    int? grams,
    double? durationSeconds,
    bool? enabled,
    DateTime? lastTriggeredAt,
    bool clearLastTriggeredAt = false,
  }) {
    return FeedingSchedule(
      id: id ?? this.id,
      name: name ?? this.name,
      cageId: cageId ?? this.cageId,
      hour: hour ?? this.hour,
      minute: minute ?? this.minute,
      grams: grams ?? this.grams,
      durationSeconds: durationSeconds ?? this.durationSeconds,
      enabled: enabled ?? this.enabled,
      lastTriggeredAt: clearLastTriggeredAt
          ? null
          : lastTriggeredAt ?? this.lastTriggeredAt,
      lastAttemptedAt: lastAttemptedAt,
      lastRunStatus: lastRunStatus,
      lastRunReason: lastRunReason,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'cageId': cageId,
    'hour': hour,
    'minute': minute,
    'grams': grams,
    'durationSeconds': durationSeconds,
    'enabled': enabled,
    'lastTriggeredAt': lastTriggeredAt?.toIso8601String(),
  };

  factory FeedingSchedule.fromJson(Map<String, dynamic> json) {
    return FeedingSchedule(
      id: json['id'] as String,
      name: json['name'] as String? ?? 'Scheduled Feed',
      cageId: json['cageId'] as String? ?? 'cage1',
      hour: (json['hour'] as num?)?.toInt() ?? 8,
      minute: (json['minute'] as num?)?.toInt() ?? 0,
      grams: (json['grams'] as num?)?.toInt() ?? 400,
      durationSeconds: (json['durationSeconds'] as num?)?.toDouble() ?? 5,
      enabled: json['enabled'] as bool? ?? true,
      lastTriggeredAt: json['lastTriggeredAt'] == null
          ? null
          : DateTime.parse(json['lastTriggeredAt'] as String),
    );
  }
}
