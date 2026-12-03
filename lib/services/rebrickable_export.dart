import 'dart:developer' as dev;

import 'package:lego_app/api.dart';
import 'package:lego_app/db/models/set_part.dart';

/// Where missing parts are exported to on Rebrickable.
enum ExportDestination { lostParts, customList }

class MissingPartsExportResult {
  final String listName;
  final int uniquePartsCount;
  final int totalQuantity;
  final String webUrl;
  final ExportDestination destination;

  const MissingPartsExportResult({
    required this.listName,
    required this.uniquePartsCount,
    required this.totalQuantity,
    required this.webUrl,
    required this.destination,
  });
}

/// How many pieces of [part] still have to be bought. Parts flagged lost always count at least once.
int missingQuantity(SetPart part) => part.remaining > 0 ? part.remaining : 1;

const _chunkSize = 50;

Iterable<List<T>> _chunks<T>(List<T> items) sync* {
  for (var i = 0; i < items.length; i += _chunkSize) {
    yield items.sublist(i, (i + _chunkSize).clamp(0, items.length));
  }
}

/// Rows for a Rebrickable part list: the same part/color missing from several sets becomes one row.
Map<(String partNum, int colorId), int> aggregateByPartAndColor(Iterable<SetPart> parts) {
  final quantities = <(String, int), int>{};
  for (final part in parts) {
    final key = (part.partNum, part.colorId);
    quantities[key] = (quantities[key] ?? 0) + missingQuantity(part);
  }
  return quantities;
}

/// Rows for Rebrickable's lost parts, which reference the inventory part (the id of the synced set part).
Map<int, int> aggregateByInventoryPart(Iterable<SetPart> parts) {
  final quantities = <int, int>{};
  for (final part in parts) {
    quantities[part.id] = (quantities[part.id] ?? 0) + missingQuantity(part);
  }
  return quantities;
}

Future<String?> _username(String apiKey, String userToken) async {
  try {
    final profile = await userApi.getUserProfile(apiKey: apiKey, userToken: userToken);
    final username = profile['username'] as String?;
    return (username?.isNotEmpty ?? false) ? username : null;
  } catch (e) {
    dev.log('Could not fetch Rebrickable profile: $e');
    return null;
  }
}

/// Creates a new buildable Rebrickable part list containing [missingParts].
Future<MissingPartsExportResult> exportMissingPartsToRebrickable({
  required String apiKey,
  required String userToken,
  required String listName,
  required List<SetPart> missingParts,
}) async {
  if (missingParts.isEmpty) throw StateError('No missing parts to export.');

  final quantities = aggregateByPartAndColor(missingParts);

  final created = await userApi.createPartList(
    apiKey: apiKey,
    userToken: userToken,
    name: listName,
    isBuildable: true,
  );
  final listId = created['id'] as int;

  final payload = [
    for (final MapEntry(key: (partNum, colorId), value: quantity) in quantities.entries)
      {'part_num': partNum, 'color_id': colorId, 'quantity': quantity},
  ];
  for (final chunk in _chunks(payload)) {
    await userApi.addPartsToPartList(apiKey: apiKey, userToken: userToken, listId: listId, parts: chunk);
  }

  final username = await _username(apiKey, userToken);
  return MissingPartsExportResult(
    listName: listName,
    uniquePartsCount: quantities.length,
    totalQuantity: quantities.values.fold(0, (sum, q) => sum + q),
    webUrl: username != null
        ? 'https://rebrickable.com/users/$username/partlists/$listId/'
        : 'https://rebrickable.com/users/',
    destination: ExportDestination.customList,
  );
}

/// Adds [missingParts] to the user's Rebrickable "Lost Parts", optionally clearing it first.
Future<MissingPartsExportResult> exportToLostParts({
  required String apiKey,
  required String userToken,
  required List<SetPart> missingParts,
  bool clearExisting = false,
}) async {
  if (missingParts.isEmpty) throw StateError('No missing parts to export.');

  if (clearExisting) await _clearLostParts(apiKey: apiKey, userToken: userToken);

  final quantities = aggregateByInventoryPart(missingParts);

  final payload = [
    for (final MapEntry(key: inventoryPartId, value: quantity) in quantities.entries)
      {'inv_part_id': inventoryPartId, 'lost_quantity': quantity},
  ];
  for (final chunk in _chunks(payload)) {
    await userApi.addLostParts(apiKey: apiKey, userToken: userToken, parts: chunk);
  }

  final username = await _username(apiKey, userToken);
  return MissingPartsExportResult(
    listName: 'My Lost Parts',
    uniquePartsCount: quantities.length,
    totalQuantity: quantities.values.fold(0, (sum, q) => sum + q),
    webUrl: username != null ? 'https://rebrickable.com/users/$username/lostparts/' : 'https://rebrickable.com/users/',
    destination: ExportDestination.lostParts,
  );
}

Future<void> _clearLostParts({required String apiKey, required String userToken}) async {
  // Deleting shifts the remaining entries onto page 1, so page 1 is re-read until it is empty. The pass limit guards
  // against looping forever if Rebrickable ever returns entries that cannot be deleted.
  for (var pass = 0; pass < 100; pass++) {
    final res = await userApi.getLostParts(apiKey: apiKey, userToken: userToken, page: 1, pageSize: 100);
    final ids = [
      for (final item in res['results'] as List<dynamic>? ?? const [])
        if ((item['id'] ?? item['lost_part_id']) case final int id) id,
    ];
    if (ids.isEmpty) return;
    for (final id in ids) {
      await userApi.deleteLostPart(apiKey: apiKey, userToken: userToken, id: id);
    }
  }
  throw StateError('Could not clear the existing Rebrickable lost parts list.');
}
