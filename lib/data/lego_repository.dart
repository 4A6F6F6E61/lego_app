import 'package:lego_app/db/db.dart';
import 'package:lego_app/db/models/lego_set.dart';
import 'package:lego_app/db/models/set_part.dart';
import 'package:lego_app/db/models/set_progress.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Single place for every Supabase read/write the app does.
///
/// Widgets and providers never build queries themselves, which keeps the table/column names, pagination and error
/// handling consistent.
class LegoRepository {
  const LegoRepository();

  /// Supabase (PostgREST) silently caps every response at 1000 rows by default. Large sets (and anything that spans
  /// the whole collection) easily exceed that, so list queries are fetched page by page.
  static const _pageSize = 1000;

  String get _userId {
    final id = auth.currentUser?.id;
    if (id == null) throw StateError('Not signed in');
    return id;
  }

  Future<List<Map<String, dynamic>>> _fetchAll(
    PostgrestTransformBuilder<PostgrestList> Function() query,
  ) async {
    final rows = <Map<String, dynamic>>[];
    for (var from = 0; ; from += _pageSize) {
      final page = await query().range(from, from + _pageSize - 1);
      rows.addAll(page);
      if (page.length < _pageSize) return rows;
    }
  }

  // ---------------------------------------------------------------------------------------------------------------
  // Sets
  // ---------------------------------------------------------------------------------------------------------------

  Stream<List<LegoSet>> watchSets() => supabase
      .from('sets')
      .stream(primaryKey: ['id'])
      .eq('user_id', _userId)
      .order('set_num', ascending: true)
      .map((rows) => rows.map(LegoSet.fromJson).toList());

  Stream<LegoSet?> watchSet(String setId) => supabase
      .from('sets')
      .stream(primaryKey: ['id'])
      .eq('id', setId)
      .map((rows) => rows.isEmpty ? null : LegoSet.fromJson(rows.first));

  Future<void> updateSetStatus(String setId, LegoSetStatus status) =>
      supabase.from('sets').update({'status': status.index}).eq('id', setId);

  // ---------------------------------------------------------------------------------------------------------------
  // Parts
  // ---------------------------------------------------------------------------------------------------------------

  Future<List<SetPart>> fetchSetParts(String setId) async {
    final rows = await _fetchAll(
      () => supabase
          .from('set_parts')
          .select()
          .eq('set_id', setId)
          .order('color_id', ascending: true)
          .order('part_num', ascending: true)
          .order('id', ascending: true),
    );
    return rows.map(SetPart.fromJson).toList();
  }

  /// All parts flagged as "unable to find" across the whole collection.
  Future<List<SetPart>> fetchLostParts() async {
    final rows = await _fetchAll(
      () => supabase
          .from('set_parts')
          .select()
          .eq('user_id', _userId)
          .eq('is_lost', true)
          .order('color_id', ascending: true)
          .order('part_num', ascending: true)
          .order('id', ascending: true),
    );
    return rows.map(SetPart.fromJson).toList();
  }

  /// Progress of every set in one round trip (only the four columns needed), instead of every set card downloading
  /// its complete parts list.
  Future<Map<String, SetProgress>> fetchAllSetProgress() async {
    final rows = await _fetchAll(
      () => supabase
          .from('set_parts')
          .select('set_id, quantity_needed, quantity_found, is_spare, is_lost')
          .eq('user_id', _userId)
          .order('id', ascending: true),
    );

    final needed = <String, int>{};
    final found = <String, int>{};
    final lost = <String, int>{};
    for (final row in rows) {
      final setId = row['set_id'] as String;
      needed.putIfAbsent(setId, () => 0);
      found.putIfAbsent(setId, () => 0);
      if (row['is_lost'] == true) lost[setId] = (lost[setId] ?? 0) + 1;
      if (row['is_spare'] == true) continue;
      final qtyNeeded = row['quantity_needed'] as int;
      needed[setId] = needed[setId]! + qtyNeeded;
      found[setId] = found[setId]! + (row['quantity_found'] as int).clamp(0, qtyNeeded);
    }

    return {
      for (final id in needed.keys)
        id: SetProgress(totalNeeded: needed[id]!, totalFound: found[id]!, lostLots: lost[id] ?? 0),
    };
  }

  /// Finds where a part is used in the collection.
  ///
  /// With [exact] the [query] must be a part number (used by the scanner). Otherwise it matches part numbers by prefix
  /// and part names by substring, for typing in a number printed on a brick or a description like "2x4 plate".
  Future<List<PartSetMatch>> findPartInCollection(String query, {bool exact = false}) async {
    final cleaned = query.trim();
    if (cleaned.isEmpty) return const [];

    final base = supabase.from('set_parts').select().eq('user_id', _userId);
    final PostgrestList partRows;
    if (exact) {
      partRows = await base.ilike('part_num', _escapeLike(cleaned)).order('color_id').limit(500);
    } else {
      // Characters with special meaning in PostgREST's `or` filter syntax are dropped.
      final safe = _escapeLike(cleaned.replaceAll(RegExp(r'[,()"\\]'), ' ').trim());
      if (safe.isEmpty) return const [];
      partRows = await base.or('part_num.ilike.$safe%,name.ilike.%$safe%').order('part_num').limit(300);
    }

    final parts = partRows.map(SetPart.fromJson).toList();
    if (parts.isEmpty) return const [];

    final partsBySet = <String, List<SetPart>>{};
    for (final part in parts) {
      partsBySet.putIfAbsent(part.setId, () => []).add(part);
    }

    final setRows = await supabase.from('sets').select().inFilter('id', partsBySet.keys.toList());
    final matches = setRows
        .map(LegoSet.fromJson)
        .map((set) => PartSetMatch(set: set, parts: partsBySet[set.id] ?? const []))
        .toList();

    matches.sort((a, b) {
      final byStatus = a.set.status.sortRank.compareTo(b.set.status.sortRank);
      return byStatus != 0 ? byStatus : a.set.name.compareTo(b.set.name);
    });
    return matches;
  }

  String _escapeLike(String value) => value.replaceAll('%', r'\%').replaceAll('_', r'\_');

  Future<void> updatePart(int partId, {int? quantityFound, bool? isSpare, bool? isLost}) {
    final values = <String, dynamic>{
      'quantity_found': ?quantityFound,
      'is_spare': ?isSpare,
      'is_lost': ?isLost,
    };
    assert(values.isNotEmpty, 'Nothing to update');
    return supabase.from('set_parts').update(values).eq('id', partId);
  }

  /// Marks every part of a set as found (or resets the set when [found] is false) server-side.
  Future<void> setAllPartsFound(String setId, {required bool found}) =>
      _invoke('set-all-parts-found', {'setId': setId, 'found': found});

  /// Imports the user's Rebrickable collection (sets and their inventories).
  Future<Map<String, dynamic>> syncRebrickable({required String apiKey, required String userToken}) {
    _userId; // Throws when signed out.
    return _invoke('sync-rebrickable', {'apiKey': apiKey, 'userToken': userToken});
  }

  Future<Map<String, dynamic>> _invoke(String function, Map<String, dynamic> body) async {
    final FunctionResponse response;
    try {
      response = await supabase.functions.invoke(function, body: body);
    } on FunctionException catch (e) {
      throw RepositoryException(_errorMessage(e.details) ?? 'Request failed (status ${e.status})');
    }
    if (response.status < 200 || response.status >= 300) {
      throw RepositoryException(_errorMessage(response.data) ?? 'Request failed (status ${response.status})');
    }
    final data = response.data;
    return data is Map ? data.cast<String, dynamic>() : const {};
  }

  String? _errorMessage(Object? data) => switch (data) {
    {'error': final String error} => error,
    {'message': final String message} => message,
    final String text when text.isNotEmpty => text,
    _ => null,
  };
}

class RepositoryException implements Exception {
  const RepositoryException(this.message);
  final String message;

  @override
  String toString() => message;
}

const legoRepository = LegoRepository();
