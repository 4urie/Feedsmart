import 'package:supabase_flutter/supabase_flutter.dart';

import '../domain/cage.dart';

class SupabaseCagesRepository {
  SupabaseCagesRepository(this._client);

  final SupabaseClient _client;

  static const tableName = 'cages';

  Future<List<Cage>> fetchCages() async {
    final rows = await _client
        .from(tableName)
        .select('*, pigs(rfid)')
        .order('name', ascending: true);

    return rows.map<Cage>((row) {
      final data = Map<String, dynamic>.from(row);
      final pigs = data['pigs'] as List<dynamic>? ?? const [];

      return Cage(
        id: data['id'] as String,
        name: data['name'] as String? ?? '',
        feederId: data['feeder_id'] as String?,
        capacity: data['capacity'] as int? ?? 0,
        assignedPigIds: pigs
            .whereType<Map>()
            .map((pig) => pig['rfid'] as String?)
            .whereType<String>()
            .toList(),
        feedConsumedGrams: data['feed_consumed_grams'] as int? ?? 0,
        waterConsumedMl: data['water_consumed_ml'] as int? ?? 0,
        dailyFeedTargetGrams: data['daily_feed_target_grams'] as int? ?? 0,
        dailyWaterTargetMl: data['daily_water_target_ml'] as int? ?? 0,
      );
    }).toList();
  }

  Future<void> upsertCage(Cage cage) async {
    await _client.from(tableName).upsert({
      'id': cage.id,
      'name': cage.name,
      'feeder_id': cage.feederId,
      'capacity': cage.capacity,
      'feed_consumed_grams': cage.feedConsumedGrams,
      'water_consumed_ml': cage.waterConsumedMl,
      'daily_feed_target_grams': cage.dailyFeedTargetGrams,
      'daily_water_target_ml': cage.dailyWaterTargetMl,
    });
  }

  Future<void> deleteCage(String id) async {
    await _client.from(tableName).delete().eq('id', id);
  }

  Future<void> assignPig(String cageId, String pigRfid) async {
    await _client.from('pigs').update({'cage_id': cageId}).eq('rfid', pigRfid);
  }

  Future<void> unassignPig(String pigRfid) async {
    await _client.from('pigs').update({'cage_id': null}).eq('rfid', pigRfid);
  }
}
