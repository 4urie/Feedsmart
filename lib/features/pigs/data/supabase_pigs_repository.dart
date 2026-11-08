import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../models/pig.dart';
import '../../../models/vaccination_record.dart';
import '../../../models/weight_entry.dart';

class SupabasePigsRepository {
  SupabasePigsRepository(this._client);

  final SupabaseClient _client;

  static const tableName = 'pigs';

  Future<List<Pig>> fetchPigs() async {
    final rows = await _client
        .from(tableName)
        .select()
        .order('name', ascending: true);

    return rows
        .map<Pig>((row) => pigFromRow(Map<String, dynamic>.from(row)))
        .toList();
  }

  Future<void> upsertPig(Pig pig) async {
    await _client
        .from(tableName)
        .upsert(pigToRow(pig), onConflict: 'rfid')
        .select('rfid')
        .single();
  }

  Future<void> deletePig(String rfid) async {
    await _client
        .from(tableName)
        .delete()
        .eq('rfid', rfid)
        .select('rfid')
        .single();
  }

  static Pig pigFromRow(Map<String, dynamic> row) {
    return Pig(
      rfid: row['rfid'] as String,
      name: row['name'] as String? ?? '',
      archiveReason: PigArchiveReason.values
          .where((r) => r.name == row['archive_reason'])
          .firstOrNull,
      archivedAt: _dateTimeOrNull(row['archived_at']),
      archiveNotes: row['archive_notes'] as String? ?? '',
      breed: row['breed'] as String? ?? '',
      ageDays: row['age_days'] as int? ?? 0,
      birthDate: _dateTimeOrNull(row['birth_date']),
      healthGroup: row['health_group'] as String?,
      status: _enumByName(
        FeedingStatus.values,
        row['feeding_status'] as String?,
        FeedingStatus.canEatNow,
      ),
      stage: _enumByName(
        PigStage.values,
        row['stage'] as String?,
        PigStage.grower,
      ),
      weightKg: (row['weight_kg'] as num?)?.toDouble() ?? 0,
      cageId: row['cage_id'] as String?,
      weightHistory: _weightHistoryFromJson(row['weight_history']),
      vaccinations: _vaccinationsFromJson(row['vaccinations']),
      notes: row['notes'] as String? ?? '',
      lastFedAt: _dateTimeOrNull(row['last_fed_at']),
      hoursUntilNextFeeding: row['hours_until_next_feeding'] as int?,
    );
  }

  static Map<String, dynamic> pigToRow(Pig pig) {
    return {
      'rfid': pig.rfid,
      'name': pig.name,
      'archive_reason': pig.archiveReason?.name,
      'archived_at': pig.archivedAt?.toIso8601String().split('T').first,
      'archive_notes': pig.archiveNotes,
      'breed': pig.breed,
      'age_days': pig.ageDays,
      'birth_date': pig.birthDate?.toIso8601String().split('T').first,
      'feeding_status': pig.status.name,
      'stage': pig.stage.name,
      'health_group': pig.healthGroup,
      'weight_kg': pig.weightKg,
      'cage_id': pig.cageId,
      'weight_history': pig.weightHistory
          .map(
            (entry) => {
              'date': entry.date.toIso8601String(),
              'weightKg': entry.weightKg,
              'notes': entry.notes,
            },
          )
          .toList(),
      'vaccinations': pig.vaccinations
          .map(
            (record) => {
              'vaccine': record.vaccine,
              'dateGiven': record.dateGiven.toIso8601String(),
              'nextDueDate': record.nextDueDate?.toIso8601String(),
            },
          )
          .toList(),
      'notes': pig.notes,
      'last_fed_at': pig.lastFedAt?.toUtc().toIso8601String(),
      'hours_until_next_feeding': pig.hoursUntilNextFeeding,
    };
  }

  static T _enumByName<T extends Enum>(
    List<T> values,
    String? name,
    T fallback,
  ) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return fallback;
  }

  static DateTime? _dateTimeOrNull(Object? value) {
    if (value is String && value.isNotEmpty) {
      return DateTime.tryParse(value);
    }
    return null;
  }

  static List<WeightEntry> _weightHistoryFromJson(Object? value) {
    if (value is! List) return const [];

    return value.whereType<Map>().map((entry) {
      final date = _dateTimeOrNull(entry['date']) ?? DateTime.now();
      final weightKg =
          (entry['weightKg'] as num?)?.toDouble() ??
          (entry['weight_kg'] as num?)?.toDouble() ??
          0;
      return WeightEntry(
        date: date,
        weightKg: weightKg,
        notes: entry['notes'] as String? ?? '',
      );
    }).toList();
  }

  static List<VaccinationRecord> _vaccinationsFromJson(Object? value) {
    if (value is! List) return const [];

    return value.whereType<Map>().map((record) {
      final dateGiven = _dateTimeOrNull(record['dateGiven']) ?? DateTime.now();
      return VaccinationRecord(
        vaccine: record['vaccine'] as String? ?? '',
        dateGiven: dateGiven,
        nextDueDate: _dateTimeOrNull(record['nextDueDate']),
      );
    }).toList();
  }
}
