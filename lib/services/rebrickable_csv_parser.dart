import 'package:lego_app/api/models/color.dart';
import 'package:lego_app/db/models/alt_build.dart';

/// Result of parsing a Rebrickable parts CSV export.
class RebrickableCsvParseResult {
  const RebrickableCsvParseResult({
    required this.parts,
    this.skippedSpareRows = 0,
    this.skippedInvalidRows = 0,
  });

  final List<AltBuildPart> parts;
  final int skippedSpareRows;
  final int skippedInvalidRows;

  int get totalPieces => parts.fold(0, (sum, part) => sum + part.quantity);
}

/// Builds the Rebrickable Alternate Builds URL for an official set.
String rebrickableAltBuildsUrl(String setNum) =>
    'https://rebrickable.com/sets/${Uri.encodeComponent(setNum)}/#alt_builds';

/// Extracts a Rebrickable MOC page URL when a filename contains a MOC ID (e.g. `rebrickable_parts_moc-12345-car.csv`).
String? detectRebrickableMocUrlFromFileName(String fileName) {
  final match = RegExp(r'moc[-_ ]?(\d+)', caseSensitive: false).firstMatch(fileName);
  if (match == null) return null;
  return 'https://rebrickable.com/mocs/MOC-${match.group(1)}/';
}

/// Produces a clean display name from an exported Rebrickable CSV filename.
String suggestAltBuildNameFromFileName(String fileName) {
  var base = fileName.trim();
  final lastSlash = base.lastIndexOf(RegExp(r'[/\\]'));
  if (lastSlash != -1) base = base.substring(lastSlash + 1);
  base = base.replaceFirst(RegExp(r'\.[^.]+$'), '');
  base = base.replaceFirst(RegExp(r'^rebrickable[_-]?parts[_-]?', caseSensitive: false), '');

  final mocWithTitle = RegExp(r'^moc[-_ ]?(\d+)[-_ ]+(.+)$', caseSensitive: false).firstMatch(base);
  if (mocWithTitle != null) {
    final mocId = mocWithTitle.group(1)!;
    final title = _humanizeTokens(mocWithTitle.group(2)!);
    return title.isEmpty ? 'MOC-$mocId' : '$title (MOC-$mocId)';
  }

  final mocOnly = RegExp(r'^moc[-_ ]?(\d+)$', caseSensitive: false).firstMatch(base);
  if (mocOnly != null) return 'MOC-${mocOnly.group(1)!}';

  final cleaned = _humanizeTokens(base);
  return cleaned.isEmpty ? 'Alt build' : cleaned;
}

String _humanizeTokens(String raw) {
  final words = raw
      .replaceAll(RegExp(r'[_-]+'), ' ')
      .trim()
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty)
      .toList();
  return words
      .map((w) => w.length == 1 ? w.toUpperCase() : '${w[0].toUpperCase()}${w.substring(1)}')
      .join(' ');
}

/// Parses a Rebrickable Parts CSV (standard headers: `Part,Color,Quantity[,Is Spare]`).
///
/// Accepts comma, semicolon, or tab-delimited CSVs, strips UTF-8 BOMs, aggregates duplicate `(part, color)` rows,
/// skips spare rows (`Is Spare = True`), and optionally resolves color names using [colorsById] if a CSV supplies
/// color names instead of numeric Rebrickable color IDs.
RebrickableCsvParseResult parseRebrickableCsv(
  String rawCsv, {
  Map<int, LegoColor> colorsById = const {},
}) {
  final text = rawCsv.startsWith('\uFEFF') ? rawCsv.substring(1) : rawCsv;
  final trimmed = text.trim();
  if (trimmed.isEmpty) {
    throw const FormatException('The CSV file is empty.');
  }

  final delimiter = _detectDelimiter(trimmed);
  final rows = _parseCsvRows(trimmed, delimiter);
  if (rows.isEmpty) {
    throw const FormatException('The CSV file contains no rows.');
  }

  final headers = rows.first.map(_normalizeHeader).toList();
  final partIdx = _findHeaderIndex(headers, const ['part', 'part_num', 'part num', 'part number', 'part_id', 'part id']);
  final colorIdx = _findHeaderIndex(headers, const ['color', 'color_id', 'color id', 'colour', 'colour_id']);
  final qtyIdx = _findHeaderIndex(headers, const ['quantity', 'qty', 'count']);
  final spareIdx = _findHeaderIndex(headers, const ['is spare', 'is_spare', 'spare']);

  if (partIdx == null || colorIdx == null || qtyIdx == null) {
    throw const FormatException(
      'Missing required columns. Expected a Rebrickable CSV with Part, Color, and Quantity headers.',
    );
  }

  final colorIdsByName = <String, int>{
    for (final color in colorsById.values) color.name.trim().toLowerCase(): color.id,
  };

  final aggregated = <String, AltBuildPart>{};
  var skippedSpares = 0;
  var skippedInvalid = 0;

  for (var i = 1; i < rows.length; i++) {
    final row = rows[i];
    if (row.every((cell) => cell.trim().isEmpty)) continue;

    final maxRequired = [partIdx, colorIdx, qtyIdx].reduce((a, b) => a > b ? a : b);
    if (row.length <= maxRequired) {
      skippedInvalid++;
      continue;
    }

    if (spareIdx != null && spareIdx < row.length && _isTruthy(row[spareIdx])) {
      skippedSpares++;
      continue;
    }

    final partNum = row[partIdx].trim();
    final colorRaw = row[colorIdx].trim();
    final qty = int.tryParse(row[qtyIdx].trim());
    final colorId = int.tryParse(colorRaw) ?? colorIdsByName[colorRaw.toLowerCase()];

    if (partNum.isEmpty || colorId == null || qty == null || qty <= 0) {
      skippedInvalid++;
      continue;
    }

    final key = altBuildLotKey(partNum, colorId);
    final existing = aggregated[key];
    if (existing == null) {
      aggregated[key] = AltBuildPart(partNum: partNum, colorId: colorId, quantity: qty);
    } else {
      aggregated[key] = AltBuildPart(
        partNum: existing.partNum,
        colorId: existing.colorId,
        quantity: existing.quantity + qty,
      );
    }
  }

  if (aggregated.isEmpty) {
    throw const FormatException('No valid parts were found in the CSV file.');
  }

  return RebrickableCsvParseResult(
    parts: aggregated.values.toList(),
    skippedSpareRows: skippedSpares,
    skippedInvalidRows: skippedInvalid,
  );
}

String _normalizeHeader(String raw) => raw.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

int? _findHeaderIndex(List<String> headers, List<String> candidates) {
  for (final candidate in candidates) {
    final index = headers.indexOf(candidate);
    if (index != -1) return index;
  }
  return null;
}

bool _isTruthy(String raw) {
  final normalized = raw.trim().toLowerCase();
  return normalized == 'true' || normalized == 't' || normalized == '1' || normalized == 'yes';
}

String _detectDelimiter(String text) {
  final firstLineEnd = text.indexOf(RegExp(r'\r?\n'));
  final headerLine = firstLineEnd == -1 ? text : text.substring(0, firstLineEnd);
  final commas = ','.allMatches(headerLine).length;
  final semicolons = ';'.allMatches(headerLine).length;
  final tabs = '\t'.allMatches(headerLine).length;
  if (semicolons > commas && semicolons >= tabs) return ';';
  if (tabs > commas && tabs > semicolons) return '\t';
  return ',';
}

List<List<String>> _parseCsvRows(String input, String delimiter) {
  final rows = <List<String>>[];
  var row = <String>[];
  final cell = StringBuffer();
  var inQuotes = false;

  for (var i = 0; i < input.length; i++) {
    final ch = input[i];
    if (inQuotes) {
      if (ch == '"') {
        if (i + 1 < input.length && input[i + 1] == '"') {
          cell.write('"');
          i++;
        } else {
          inQuotes = false;
        }
      } else {
        cell.write(ch);
      }
      continue;
    }

    if (ch == '"' && cell.isEmpty) {
      inQuotes = true;
    } else if (ch == delimiter) {
      row.add(cell.toString());
      cell.clear();
    } else if (ch == '\r') {
      row.add(cell.toString());
      cell.clear();
      rows.add(row);
      row = <String>[];
      if (i + 1 < input.length && input[i + 1] == '\n') i++;
    } else if (ch == '\n') {
      row.add(cell.toString());
      cell.clear();
      rows.add(row);
      row = <String>[];
    } else {
      cell.write(ch);
    }
  }

  if (cell.isNotEmpty || row.isNotEmpty) {
    row.add(cell.toString());
    rows.add(row);
  }
  return rows;
}
