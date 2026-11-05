import 'package:supabase_flutter/supabase_flutter.dart';

import '../domain/cage.dart';
import '../../feeding/domain/feeder_target.dart';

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
        isArchived: data['is_archived'] == true,
        archiveReason: data['archive_reason'] as String?,
        archivedAt: DateTime.tryParse(data['archived_at']?.toString() ?? ''),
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

  Future<Cage> setArchived(Cage cage, bool archived, String reason) async {
    final rows = await _client
        .from(tableName)
        .update({
          'is_archived': archived,
          if (archived) 'archive_reason': reason,
        })
        .eq('id', cage.id)
        .select('is_archived, archive_reason, archived_at');
    if (rows.length != 1 || rows.first['is_archived'] != archived) {
      throw StateError(
        'Cage not found or update denied. Refresh and check your permissions.',
      );
    }
    final row = rows.first;
    return cage.copyWith(
      isArchived: archived,
      archiveReason: row['archive_reason'] as String?,
      archivedAt: DateTime.tryParse(row['archived_at']?.toString() ?? ''),
    );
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
    String? previousFeederId;
    if (feederId != null) {
      final aliases = FeederTarget.fromId(feederId)?.number == 1
          ? ['feeder1', 'feeder_1']
          : [feederId];
      final owners = await _client
          .from(tableName)
          .select('id, feeder_id')
          .inFilter('feeder_id', aliases);
      final otherOwners = owners.where((row) => row['id'] != cageId).toList();
      if (otherOwners.length > 1) {
        throw StateError(
          'Multiple cages have this feeder. Resolve duplicate assignments first.',
        );
      }
      if (otherOwners.isNotEmpty) {
        previousCageId = otherOwners.first['id'] as String;
        previousFeederId =
            otherOwners.first['feeder_id'] as String? ?? feederId;
        final cleared = await _client
            .from(tableName)
            .update({'feeder_id': null})
            .eq('id', previousCageId)
            .eq('feeder_id', previousFeederId)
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
            .update({'feeder_id': previousFeederId})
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
