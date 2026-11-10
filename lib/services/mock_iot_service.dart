import 'dart:convert';
import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/alert_item.dart';
import '../models/analysis_result.dart';
import '../models/daily_consumption.dart';
import '../models/dispense_event.dart';
import '../models/feeding_schedule.dart';
import '../models/history_entry.dart';
import '../models/pig.dart';
import '../models/power_status.dart';
import '../models/sensor_reading.dart';
import '../models/vaccination_record.dart';
import '../models/weight_entry.dart';
import '../core/supabase_config.dart';
import '../features/feeding/data/feeder_repository.dart';
import '../features/pigs/domain/feeding_log_entry.dart';

/// Singleton service that simulates the full FeedSmart IoT backend.
///
/// Covers all 7 capstone objectives with mock data so the app can run
/// end-to-end without any hardware:
///   1. RFID identification + cage-level load-cell consumption
///   2. DHT11 + MQ135 readings every 3s (faster than 5min for demo)
///   3. Threshold analysis via [AnalysisResult.analyze]
///   4. Stage-aware feed + cooling signals (PigStage + coolingNeeded)
///   5. Autonomous dispense events within 15s (see [dispenses] stream)
///   6. Alerts + online/offline sync state for remote monitoring
///   7. Device battery / grid power status (see [power] stream)
///
/// TODO: expand Supabase sync beyond pigs     (objective 6 sync)
/// TODO: connect RFID reader data (ESP32)    (objective 1)
/// TODO: connect DHT11 + MQ135 sensors       (objective 2)
/// TODO: connect load cells                  (objective 1)
/// TODO: connect device power telemetry      (objective 7)
class MockIotService extends ChangeNotifier {
  MockIotService._() {
    _emitReading();
    _emitPower();
    _loadPersistedState();
    _readingTimer = Timer.periodic(
      const Duration(seconds: 3),
      (_) => _emitReading(),
    );
    _powerTimer = Timer.periodic(
      const Duration(seconds: 5),
      (_) => _emitPower(),
    );
    _scheduleTimer = Timer.periodic(
      const Duration(seconds: 10),
      (_) => _checkScheduledFeedings(),
    );
  }

  static final MockIotService instance = MockIotService._();

  final Random _rand = Random();

  final StreamController<SensorReading> _readingCtrl =
      StreamController<SensorReading>.broadcast();
  final StreamController<PowerStatus> _powerCtrl =
      StreamController<PowerStatus>.broadcast();
  final StreamController<DispenseEvent> _dispenseCtrl =
      StreamController<DispenseEvent>.broadcast();

  late final Timer _readingTimer;
  late final Timer _powerTimer;
  late final Timer _scheduleTimer;

  SensorReading? _lastReading;
  PowerStatus? _lastPower;
  final List<DispenseEvent> _recentDispenses = [];
  final List<FeedingSchedule> _feedingSchedules = [];
  final List<FeedingLogEntry> _feedingLogs = [];

  bool _motorOn = false;
  bool _stateLoaded = false;
  bool _checkingSchedules = false;
  Timer? _motorOffTimer;

  Stream<SensorReading> get readings => _readingCtrl.stream;
  Stream<PowerStatus> get power => _powerCtrl.stream;
  Stream<DispenseEvent> get dispenses => _dispenseCtrl.stream;

  SensorReading? get lastReading => _lastReading;
  PowerStatus? get lastPower => _lastPower;
  bool get feederMotorOn => _motorOn;
  bool get isFeedingStateLoaded => _stateLoaded;

  /// Most recent dispense events, newest first.
  List<DispenseEvent> get recentDispenses =>
      List.unmodifiable(_recentDispenses);

  /// Configured feeding schedules, newest first by next run time.
  List<FeedingSchedule> get feedingSchedules => List.unmodifiable(
    [..._feedingSchedules]
      ..sort((a, b) => _compareScheduleTime(a, b, DateTime.now())),
  );

  /// Completed feeding logs, newest first.
  List<FeedingLogEntry> get feedingLogs => List.unmodifiable(_feedingLogs);

  static const _feedingSchedulesKey = 'feedsmart_feeding_schedules';
  static const _feedingLogsKey = 'feedsmart_feeding_logs';

  Future<void> _loadPersistedState() async {
    final prefs = await SharedPreferences.getInstance();

    final scheduleRaw = prefs.getString(_feedingSchedulesKey);
    if (scheduleRaw != null) {
      try {
        final decoded = jsonDecode(scheduleRaw) as List<dynamic>;
        _feedingSchedules
          ..clear()
          ..addAll(
            decoded.map(
              (e) => FeedingSchedule.fromJson(e as Map<String, dynamic>),
            ),
          );
      } catch (_) {
        _feedingSchedules.clear();
      }
    }

    final logRaw = prefs.getString(_feedingLogsKey);
    if (logRaw != null) {
      try {
        final decoded = jsonDecode(logRaw) as List<dynamic>;
        _feedingLogs
          ..clear()
          ..addAll(
            decoded.map(
              (e) => FeedingLogEntry.fromJson(e as Map<String, dynamic>),
            ),
          );
      } catch (_) {
        _feedingLogs.clear();
      }
    }

    _stateLoaded = true;
    notifyListeners();
  }

  Future<void> _persistFeedingState() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _feedingSchedulesKey,
      jsonEncode(_feedingSchedules.map((e) => e.toJson()).toList()),
    );
    await prefs.setString(
      _feedingLogsKey,
      jsonEncode(_feedingLogs.map((e) => e.toJson()).toList()),
    );
  }

  int _compareScheduleTime(FeedingSchedule a, FeedingSchedule b, DateTime now) {
    final aNext = _nextScheduledOccurrence(a, now);
    final bNext = _nextScheduledOccurrence(b, now);
    return aNext.compareTo(bNext);
  }

  DateTime _nextScheduledOccurrence(FeedingSchedule schedule, DateTime now) {
    final scheduled = DateTime(
      now.year,
      now.month,
      now.day,
      schedule.hour,
      schedule.minute,
    );
    return scheduled.isBefore(now)
        ? scheduled.add(const Duration(days: 1))
        : scheduled;
  }

  bool _shouldFireSchedule(FeedingSchedule schedule, DateTime now) {
    if (!schedule.enabled) return false;
    final scheduled = DateTime(
      now.year,
      now.month,
      now.day,
      schedule.hour,
      schedule.minute,
    );
    final lastTriggered = schedule.lastTriggeredAt;
    if (lastTriggered != null &&
        lastTriggered.year == now.year &&
        lastTriggered.month == now.month &&
        lastTriggered.day == now.day) {
      return false;
    }
    final diff = now.difference(scheduled);
    return !diff.isNegative && diff.inSeconds <= 60;
  }

  Future<void> _checkScheduledFeedings() async {
    // Cloud schedules belong to the database worker, never a phone timer.
    if (SupabaseConfig.client != null) return;
    if (_checkingSchedules || _motorOn || _feedingSchedules.isEmpty) return;
    _checkingSchedules = true;
    try {
      final now = DateTime.now();
      for (final schedule in List<FeedingSchedule>.of(_feedingSchedules)) {
        if (!_shouldFireSchedule(schedule, now)) continue;
        final error = await publishFeedCommand(
          cageId: schedule.cageId,
          grams: schedule.grams,
          durationSeconds: schedule.durationSeconds,
        );
        if (error != null) continue;
        if (SupabaseConfig.client == null) {
          _startFeeding(schedule: schedule, trigger: FeedingTrigger.automatic);
          break;
        }
        // Queueing is not proof of dispensing. Only firmware reports completion.
        final index = _feedingSchedules.indexWhere((s) => s.id == schedule.id);
        if (index != -1) {
          _feedingSchedules[index] = _feedingSchedules[index].copyWith(
            lastTriggeredAt: now,
          );
        }
        await _persistFeedingState();
        notifyListeners();
      }
    } finally {
      _checkingSchedules = false;
    }
  }

  Future<void> upsertFeedingSchedule(FeedingSchedule schedule) async {
    if (SupabaseConfig.client == null &&
        schedule.enabled &&
        await _isCageArchived(schedule.cageId)) {
      throw StateError('Restore this cage before scheduling feeding.');
    }
    final index = _feedingSchedules.indexWhere((s) => s.id == schedule.id);
    if (index == -1) {
      _feedingSchedules.insert(0, schedule);
    } else {
      _feedingSchedules[index] = schedule;
    }
    await _persistFeedingState();
    notifyListeners();
  }

  Future<void> deleteFeedingSchedule(String scheduleId) async {
    _feedingSchedules.removeWhere((s) => s.id == scheduleId);
    await _persistFeedingState();
    notifyListeners();
  }

  Future<String?> publishFeedCommand({
    String? cageId,
    String? feederId,
    int grams = 400,
    double durationSeconds = 5,
  }) async {
    final client = SupabaseConfig.client;
    if (client == null) {
      if (cageId != null && await _isCageArchived(cageId)) {
        return 'Restore this cage before feeding.';
      }
      return _motorOn ? 'Feeder is already running.' : null;
    }
    if (cageId == null) return 'Choose a cage before feeding.';
    try {
      await FeederRepository(client).enqueue(
        cageId: cageId,
        expectedFeederId: feederId,
        grams: grams,
        durationSeconds: durationSeconds,
      );
      return null;
    } on FormatException catch (e) {
      return e.message;
    } catch (_) {
      return 'Could not confirm the command. Refresh feeder status before retrying.';
    }
  }

  Future<bool> _isCageArchived(String cageId) async {
    final prefs = await SharedPreferences.getInstance();
    final records =
        jsonDecode(prefs.getString('feedsmart_cage_archives') ?? '{}') as Map;
    return records[cageId] is Map && records[cageId]['isArchived'] == true;
  }

  void feedNow({
    String cageId = 'cage1',
    String cageName = 'Cage 1',
    String scheduleName = 'Manual Feed',
    PigStage feedType = PigStage.grower,
    String? feederId,
    int grams = 400,
    double durationSeconds = 5,
  }) {
    _startFeeding(
      cageId: cageId,
      cageName: cageName,
      scheduleName: scheduleName,
      feedType: feedType,
      feederId: feederId,
      grams: grams,
      durationSeconds: durationSeconds,
      trigger: FeedingTrigger.manual,
    );
  }

  void _startFeeding({
    FeedingSchedule? schedule,
    String cageId = 'cage1',
    String cageName = 'Cage 1',
    String? scheduleName,
    PigStage? feedType,
    String? feederId,
    int? grams,
    double? durationSeconds,
    required FeedingTrigger trigger,
  }) {
    if (_motorOn) return;

    final now = DateTime.now();
    final resolvedScheduleName =
        scheduleName ?? schedule?.name ?? 'Scheduled Feed';
    final resolvedCageId = schedule?.cageId ?? cageId;
    final resolvedFeedType = feedType ?? PigStage.grower;
    final resolvedGrams = grams ?? schedule?.grams ?? 400;
    final resolvedDuration = durationSeconds ?? schedule?.durationSeconds ?? 5;
    final scheduleId = schedule?.id;

    final event = DispenseEvent(
      cageId: resolvedCageId,
      cageName: cageName,
      feedType: resolvedFeedType,
      grams: resolvedGrams,
      durationSeconds: resolvedDuration,
      timestamp: now,
      autonomous: trigger == FeedingTrigger.automatic,
    );

    _motorOn = true;
    _recentDispenses.insert(0, event);
    if (_recentDispenses.length > 20) {
      _recentDispenses.removeLast();
    }
    _dispenseCtrl.add(event);

    if (scheduleId != null) {
      final index = _feedingSchedules.indexWhere((s) => s.id == scheduleId);
      if (index != -1) {
        _feedingSchedules[index] = _feedingSchedules[index].copyWith(
          lastTriggeredAt: now,
        );
      }
    }

    notifyListeners();

    _motorOffTimer?.cancel();
    _motorOffTimer = Timer(
      Duration(milliseconds: (resolvedDuration * 1000).round()),
      () async {
        _motorOn = false;
        _feedingLogs.insert(
          0,
          FeedingLogEntry(
            id: 'feed_${now.millisecondsSinceEpoch}',
            timestamp: now,
            cageId: resolvedCageId,
            cageName: cageName,
            scheduleName: resolvedScheduleName,
            trigger: trigger,
            status: FeedingLogStatus.completed,
            grams: resolvedGrams,
            durationSeconds: resolvedDuration,
            feedType: resolvedFeedType,
            motorOn: false,
          ),
        );
        if (_feedingLogs.length > 100) {
          _feedingLogs.removeLast();
        }
        await _persistFeedingState();
        notifyListeners();
      },
    );
  }

  void _emitReading() {
    final ambient = 20 + _rand.nextDouble() * 20;
    final objectTemp = ambient + _rand.nextDouble() * 2.5;
    final reading = SensorReading(
      feedLevel: _rand.nextInt(101).toDouble(),
      waterLevel: _rand.nextInt(101).toDouble(),
      temperature: ambient,
      objectTemperature: objectTemp,
      airQualityPpm: _rand.nextDouble() * 260,
      timestamp: DateTime.now(),
    );
    _lastReading = reading;
    _readingCtrl.add(reading);
  }

  void _emitPower() {
    final battery = 35 + _rand.nextInt(65); // 35–99
    // 10% chance of grid fallback, 5% chance of offline.
    final roll = _rand.nextInt(100);
    final source = roll < 5 ? PowerSource.grid : PowerSource.battery;
    final online = roll >= 5; // offline when grid fallback triggered here

    final status = PowerStatus(
      source: source,
      batteryPercent: battery,
      online: online,
      timestamp: DateTime.now(),
    );
    _lastPower = status;
    _powerCtrl.add(status);
  }

  /// Convenience: run threshold analysis on the latest reading.
  AnalysisResult? analyzeLatest() {
    final r = _lastReading;
    if (r == null) return null;
    return AnalysisResult.analyze(r);
  }

  /// Look up a pig by its RFID tag. Returns null if not found.
  Pig? pigById(String rfid) {
    try {
      return pigs.firstWhere((p) => p.rfid == rfid);
    } catch (_) {
      return null;
    }
  }

  @override
  void dispose() {
    _readingTimer.cancel();
    _powerTimer.cancel();
    _scheduleTimer.cancel();
    _motorOffTimer?.cancel();
    _readingCtrl.close();
    _powerCtrl.close();
    _dispenseCtrl.close();
    super.dispose();
  }

  // ---------------------------------------------------------------------------
  // Helper to build a 7-day weight history relative to today
  // ---------------------------------------------------------------------------
  static List<WeightEntry> _weightHistory({
    required double currentKg,
    required double dailyGain,
  }) {
    final now = DateTime.now();
    return List.generate(7, (i) {
      final dayOffset = 6 - i; // index 0 = 6 days ago, index 6 = today
      return WeightEntry(
        date: now.subtract(Duration(days: dayOffset)),
        weightKg: currentKg - (dailyGain * dayOffset),
      );
    });
  }

  /// Mock list of 5 pigs with varied stages, feeding statuses, and profiles.
  List<Pig> get pigs => [
    Pig(
      rfid: 'RFID001',
      name: 'Bruno',
      breed: 'Landrace',
      cageId: 'cage1',
      ageDays: 45,
      stage: PigStage.grower,
      status: FeedingStatus.canEatNow,
      weightKg: 28.4,
      weightHistory: _weightHistory(currentKg: 28.4, dailyGain: 0.35),
      lastFedAt: DateTime.now().subtract(const Duration(hours: 5)),
      notes:
          'Energetic and healthy. Gained well this week. Watch for signs of heat stress in summer.',
      vaccinations: [
        VaccinationRecord(
          vaccine: 'Porcine Circovirus (PCV2)',
          dateGiven: DateTime.now().subtract(const Duration(days: 30)),
          nextDueDate: DateTime.now().add(const Duration(days: 150)),
        ),
        VaccinationRecord(
          vaccine: 'Erysipelas',
          dateGiven: DateTime.now().subtract(const Duration(days: 14)),
          nextDueDate: DateTime.now().add(const Duration(days: 5)),
        ),
      ],
    ),
    Pig(
      rfid: 'RFID002',
      name: 'Pippa',
      breed: 'Yorkshire',
      cageId: 'cage2',
      ageDays: 30,
      stage: PigStage.starter,
      status: FeedingStatus.nextFeeding,
      hoursUntilNextFeeding: 2,
      weightKg: 9.1,
      weightHistory: _weightHistory(currentKg: 9.1, dailyGain: 0.18),
      lastFedAt: DateTime.now().subtract(const Duration(hours: 2)),
      notes: 'Recently transitioned from milk. Appetite is moderate.',
      vaccinations: [
        VaccinationRecord(
          vaccine: 'Mycoplasma Hyopneumoniae',
          dateGiven: DateTime.now().subtract(const Duration(days: 7)),
          nextDueDate: DateTime.now().add(const Duration(days: 14)),
        ),
      ],
    ),
    Pig(
      rfid: 'RFID003',
      name: 'Max',
      breed: 'Duroc',
      cageId: 'cage1',
      ageDays: 60,
      stage: PigStage.grower,
      status: FeedingStatus.alreadyFed,
      weightKg: 35.7,
      weightHistory: _weightHistory(currentKg: 35.7, dailyGain: 0.40),
      lastFedAt: DateTime.now().subtract(const Duration(minutes: 45)),
      notes: 'Top performer. Consistent feed conversion rate.',
      vaccinations: [
        VaccinationRecord(
          vaccine: 'Porcine Circovirus (PCV2)',
          dateGiven: DateTime.now().subtract(const Duration(days: 45)),
          nextDueDate: DateTime.now().add(const Duration(days: 135)),
        ),
        VaccinationRecord(
          vaccine: 'PRRS Virus',
          dateGiven: DateTime.now().subtract(const Duration(days: 20)),
          nextDueDate: DateTime.now().subtract(const Duration(days: 2)),
        ),
      ],
    ),
    Pig(
      rfid: 'RFID004',
      name: 'Tiny',
      breed: 'Pietrain',
      cageId: 'cage2',
      ageDays: 25,
      stage: PigStage.starter,
      status: FeedingStatus.canEatNow,
      weightKg: 7.2,
      weightHistory: _weightHistory(currentKg: 7.2, dailyGain: 0.15),
      lastFedAt: DateTime.now().subtract(const Duration(hours: 6)),
      notes: 'Smallest in the batch. Needs close monitoring.',
      vaccinations: [
        VaccinationRecord(
          vaccine: 'Swine Influenza (SIV)',
          dateGiven: DateTime.now().subtract(const Duration(days: 5)),
          nextDueDate: DateTime.now().add(const Duration(days: 3)),
        ),
      ],
    ),
    Pig(
      rfid: 'RFID005',
      name: 'Mama Rose',
      breed: 'Large White',
      cageId: 'cage3',
      ageDays: 180,
      stage: PigStage.lactating,
      status: FeedingStatus.nextFeeding,
      hoursUntilNextFeeding: 5,
      weightKg: 142.5,
      weightHistory: _weightHistory(currentKg: 142.5, dailyGain: 0.20),
      lastFedAt: DateTime.now().subtract(const Duration(hours: 4)),
      notes:
          'Currently nursing 9 piglets. High water intake is expected. Increase ration by 10% next week.',
      vaccinations: [
        VaccinationRecord(
          vaccine: 'Erysipelas',
          dateGiven: DateTime.now().subtract(const Duration(days: 60)),
          nextDueDate: DateTime.now().add(const Duration(days: 120)),
        ),
        VaccinationRecord(
          vaccine: 'E. Coli (Sow Vaccination)',
          dateGiven: DateTime.now().subtract(const Duration(days: 21)),
          nextDueDate: null,
        ),
      ],
    ),
  ];

  // ---------------------------------------------------------------------------
  // Mock alerts shown on the Alerts screen.
  // ---------------------------------------------------------------------------
  List<AlertItem> get alerts => [
    AlertItem(
      type: AlertType.feedLow,
      message: 'Feed level is below 20%. Refill silo soon.',
      severity: AlertSeverity.warning,
      timestamp: DateTime.now().subtract(const Duration(minutes: 10)),
    ),
    AlertItem(
      type: AlertType.waterLow,
      message: 'Water level is below 15%.',
      severity: AlertSeverity.warning,
      timestamp: DateTime.now().subtract(const Duration(minutes: 25)),
    ),
    AlertItem(
      type: AlertType.highTemperature,
      message: 'Temperature exceeded 35°C — activate cooling.',
      severity: AlertSeverity.critical,
      timestamp: DateTime.now().subtract(const Duration(hours: 1)),
    ),
    AlertItem(
      type: AlertType.airQualityBad,
      message: 'Air quality value is poor - ventilate pen.',
      severity: AlertSeverity.critical,
      timestamp: DateTime.now().subtract(const Duration(minutes: 40)),
    ),
    AlertItem(
      type: AlertType.feedingMissed,
      message: 'Cage 2 missed scheduled feeding window.',
      severity: AlertSeverity.critical,
      timestamp: DateTime.now().subtract(const Duration(hours: 2)),
    ),
    AlertItem(
      type: AlertType.powerFallback,
      message: 'Device power switched to grid fallback.',
      severity: AlertSeverity.warning,
      timestamp: DateTime.now().subtract(const Duration(hours: 3)),
    ),
    AlertItem(
      type: AlertType.offlineAutonomous,
      message: 'Network unreachable — running in autonomous dispense mode.',
      severity: AlertSeverity.info,
      timestamp: DateTime.now().subtract(const Duration(hours: 4)),
    ),
  ];

  // ---------------------------------------------------------------------------
  // Mock history: 5-minute consumption logs + dispense events + readings.
  // ---------------------------------------------------------------------------
  List<HistoryEntry> get history {
    final now = DateTime.now();
    final feedingEntries = _feedingLogs.map((log) {
      final mode = log.trigger.label.toLowerCase();
      return HistoryEntry(
        type: HistoryType.feedingLog,
        message:
            '${log.cageName} ${log.scheduleName} $mode feed ${log.grams}g ${log.feedType.label} (${log.status.label}, duration ${log.durationSeconds.toStringAsFixed(1)}s)',
        timestamp: log.timestamp,
      );
    });

    final entries = [
      HistoryEntry(
        type: HistoryType.sensorReading,
        message: 'Feed 82% | Shared water 74% | Temp 27.4°C | Air Quality 210',
        timestamp: now.subtract(const Duration(minutes: 5)),
      ),
      HistoryEntry(
        type: HistoryType.feedingLog,
        message: 'Cage 1 dispensed 400g Grower (duration 9.2s)',
        timestamp: now.subtract(const Duration(minutes: 8)),
      ),
      HistoryEntry(
        type: HistoryType.sensorReading,
        message: 'Cage 1 feed consumption: 220g',
        timestamp: now.subtract(const Duration(minutes: 10)),
      ),
      HistoryEntry(
        type: HistoryType.feedingLog,
        message: 'Cage 1 dispensed 400g Grower (duration 11.0s)',
        timestamp: now.subtract(const Duration(minutes: 18)),
      ),
      HistoryEntry(
        type: HistoryType.sensorReading,
        message: 'Cage 2 feed consumption: 180g',
        timestamp: now.subtract(const Duration(minutes: 20)),
      ),
      HistoryEntry(
        type: HistoryType.sensorReading,
        message: 'Feed 90% | Shared water 82% | Temp 26.1°C | Air Quality 82',
        timestamp: now.subtract(const Duration(hours: 2)),
      ),
      HistoryEntry(
        type: HistoryType.feedingLog,
        message: 'Cage 3 dispensed 650g Lactating (autonomous, duration 13.4s)',
        timestamp: now.subtract(const Duration(hours: 3)),
      ),
      HistoryEntry(
        type: HistoryType.sensorReading,
        message: 'Feed 95% | Water 88% | Temp 25.6°C | Air Quality 35',
        timestamp: now.subtract(const Duration(hours: 4)),
      ),
      HistoryEntry(
        type: HistoryType.feedingLog,
        message: 'Cage 2 dispensed 150g Starter (duration 7.8s)',
        timestamp: now.subtract(const Duration(hours: 5)),
      ),
      ...feedingEntries,
    ];

    entries.sort((a, b) => b.timestamp.compareTo(a.timestamp));
    return entries;
  }

  // ---------------------------------------------------------------------------
  // 7-day pen-wide consumption history for InsightsScreen charts.
  // ---------------------------------------------------------------------------
  List<DailyConsumption> get penConsumptionHistory {
    final now = DateTime.now();
    // Realistic mock values: slight variation per day
    const feedBase = [4800, 5100, 4950, 5300, 5050, 4900, 4960];
    const waterBase = [12000, 12800, 11900, 13200, 12600, 12100, 12400];
    return List.generate(7, (i) {
      final dayOffset = 6 - i;
      return DailyConsumption(
        date: now.subtract(Duration(days: dayOffset)),
        feedGrams: feedBase[i],
        waterMl: waterBase[i],
      );
    });
  }

  // ---------------------------------------------------------------------------
  // 7-day sensor snapshots for temperature trend chart.
  // ---------------------------------------------------------------------------
  List<SensorReading> get sensorHistory {
    final now = DateTime.now();
    const temps = [26.2, 27.5, 28.1, 29.4, 27.8, 26.9, 27.3];
    const objectOffsets = [1.4, 1.1, 1.8, 2.2, 1.3, 1.0, 1.6];
    return List.generate(7, (i) {
      final dayOffset = 6 - i;
      return SensorReading(
        feedLevel: 90 - i * 4.0,
        waterLevel: 88 - i * 3.5,
        temperature: temps[i],
        objectTemperature: temps[i] + objectOffsets[i],
        airQualityPpm: 35 + i * 22.0,
        timestamp: now.subtract(Duration(days: dayOffset)),
      );
    });
  }
}
