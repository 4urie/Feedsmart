import 'package:supabase_flutter/supabase_flutter.dart';

import '../domain/cage.dart';

class SupabaseCagesRepository {
  SupabaseCagesRepository(this._client);

  final SupabaseClient _client;

  static const tableName = 'cages';

  Future<List<Cage>> fetchCages() async {
    final rows = await _client
        .from(tableName)
        .select()
        .order('name', ascending: true);
    if (rows.isEmpty) return [];

    final pigRows = await _client.from('pigs').select('rfid, cage_id');
    final pigIdsByCage = <String, List<String>>{};
    for (final pig in pigRows) {
      final cageId = pig['cage_id'];
      final rfid = pig['rfid'];
      if (cageId is String && rfid is String) {
        pigIdsByCage.putIfAbsent(cageId, () => []).add(rfid);
      }
    }

    return rows.map<Cage>((row) {
      final data = Map<String, dynamic>.from(row);
      final cageId = data['id'] as String;

      return Cage(
        id: cageId,
        name: data['name'] as String? ?? '',
        feederId: data['feeder_id'] as String?,
        capacity: data['capacity'] as int? ?? 0,
        assignedPigIds: pigIdsByCage[cageId] ?? const [],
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

  Future<void> assignFeeder(String cageId, String? feederId) async {
    String? previousCageId;
    if (feederId != null) {
      final owners = await _client
          .from(tableName)
          .select('id')
          .eq('feeder_id', feederId);
      if (owners.isNotEmpty && owners.first['id'] != cageId) {
        previousCageId = owners.first['id'] as String;
        final cleared = await _client
            .from(tableName)
            .update({'feeder_id': null})
            .eq('id', previousCageId)
            .eq('feeder_id', feederId)
            .select('id');
        if (cleared.isEmpty) {
          throw StateError(
            'Could not release the feeder from its previous cage.',
          );
        }
      }
    }
    try {
      final rows = await _client
          .from(tableName)
          .update({'feeder_id': feederId})
          .eq('id', cageId)
          .select('id, feeder_id');
      if (rows.isEmpty) {
        throw StateError('Cage not found or assignment update was denied.');
      }
      if (rows.first['feeder_id'] != feederId) {
        throw StateError(
          'The saved feeder assignment did not match the request.',
        );
      }
    } catch (_) {
      if (previousCageId != null) {
        await _client
            .from(tableName)
            .update({'feeder_id': feederId})
            .eq('id', previousCageId)
            .isFilter('feeder_id', null);
      }
      rethrow;
    }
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
