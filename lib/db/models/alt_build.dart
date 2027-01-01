import 'dart:math' as math;

import 'package:lego_app/db/models/set_part.dart';
import 'package:lego_app/util.dart';

/// Normalized key identifying a part + color pair across a set and an alt build.
String altBuildLotKey(String partNum, int colorId) => '${partNum.trim().toLowerCase()}#$colorId';

/// Stable key identifying a leftover lot (separating regular and spare lots).
String leftoverPartKey(String partNum, int colorId, {required bool isSpare}) =>
    '${altBuildLotKey(partNum, colorId)}#${isSpare ? 's' : 'r'}';

/// A single part + color quantity required by an alt build.
class AltBuildPart {
  const AltBuildPart({
    required this.partNum,
    required this.colorId,
    required this.quantity,
  });

  final String partNum;
  final int colorId;
  final int quantity;

  String get lotKey => altBuildLotKey(partNum, colorId);

  factory AltBuildPart.fromJson(Map<String, dynamic> json) => AltBuildPart(
    partNum: json['part_num'] as String,
    colorId: (json['color_id'] as num).toInt(),
    quantity: (json['quantity'] as num).toInt(),
  );

  Map<String, dynamic> toJson() => {
    'part_num': partNum,
    'color_id': colorId,
    'quantity': quantity,
  };
}

/// A saved alternate build for a LEGO set, with its imported parts list and leftover check-off state.
class AltBuild {
  const AltBuild({
    required this.id,
    required this.setId,
    required this.name,
    required this.parts,
    required this.createdAt,
    required this.updatedAt,
    this.rebrickableUrl,
    this.instructionPdfPath,
    this.instructionFileName,
    this.takenByKey = const {},
  });

  final String id;
  final String setId;
  final String name;
  final String? rebrickableUrl;
  final String? instructionPdfPath;
  final String? instructionFileName;
  final List<AltBuildPart> parts;

  /// Map of [leftoverPartKey] -> how many pieces the user has checked off / taken from the leftovers.
  final Map<String, int> takenByKey;
  final DateTime createdAt;
  final DateTime updatedAt;

  int get totalPartsUsed => parts.fold(0, (sum, part) => sum + part.quantity);

  bool get hasInstructionPdf => instructionPdfPath != null && instructionPdfPath!.trim().isNotEmpty;

  bool get hasRebrickableUrl => rebrickableUrl != null && rebrickableUrl!.trim().isNotEmpty;

  int takenFor(String key, int max) => (takenByKey[key] ?? 0).clamp(0, max);

  AltBuild copyWith({
    String? id,
    String? setId,
    String? name,
    String? rebrickableUrl,
    bool clearRebrickableUrl = false,
    String? instructionPdfPath,
    String? instructionFileName,
    bool clearInstructionPdf = false,
    List<AltBuildPart>? parts,
    Map<String, int>? takenByKey,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) => AltBuild(
    id: id ?? this.id,
    setId: setId ?? this.setId,
    name: name ?? this.name,
    rebrickableUrl: clearRebrickableUrl ? null : (rebrickableUrl ?? this.rebrickableUrl),
    instructionPdfPath: clearInstructionPdf ? null : (instructionPdfPath ?? this.instructionPdfPath),
    instructionFileName: clearInstructionPdf ? null : (instructionFileName ?? this.instructionFileName),
    parts: parts ?? this.parts,
    takenByKey: takenByKey ?? this.takenByKey,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );

  factory AltBuild.fromJson(Map<String, dynamic> json) {
    final rawParts = (json['parts'] as List<dynamic>? ?? const []);
    final rawTaken = (json['taken_by_key'] as Map<String, dynamic>? ?? const {});
    return AltBuild(
      id: json['id'] as String,
      setId: json['set_id'] as String,
      name: json['name'] as String,
      rebrickableUrl: json['rebrickable_url'] as String?,
      instructionPdfPath: json['instruction_pdf_path'] as String?,
      instructionFileName: json['instruction_file_name'] as String?,
      parts: rawParts.map((item) => AltBuildPart.fromJson((item as Map).cast<String, dynamic>())).toList(),
      takenByKey: {
        for (final entry in rawTaken.entries)
          if (entry.value is num && (entry.value as num).toInt() > 0) entry.key: (entry.value as num).toInt(),
      },
      createdAt: DateTime.tryParse(json['created_at'] as String? ?? '') ?? DateTime.now(),
      updatedAt: DateTime.tryParse(json['updated_at'] as String? ?? '') ?? DateTime.now(),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'set_id': setId,
    'name': name,
    'rebrickable_url': rebrickableUrl,
    'instruction_pdf_path': instructionPdfPath,
    'instruction_file_name': instructionFileName,
    'parts': [for (final part in parts) part.toJson()],
    'taken_by_key': takenByKey,
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
  };
}

/// One lot of pieces left over from the set after subtracting an alt build's parts.
class LeftoverPart {
  const LeftoverPart({
    required this.key,
    required this.partNum,
    required this.colorId,
    required this.quantityInSet,
    required this.quantityUsed,
    required this.quantityLeftover,
    required this.quantityTaken,
    required this.isSpare,
    required this.isLostInSet,
    this.name,
    this.imgUrl,
  });

  final String key;
  final String partNum;
  final int colorId;
  final String? name;
  final String? imgUrl;
  final int quantityInSet;
  final int quantityUsed;
  final int quantityLeftover;
  final int quantityTaken;
  final bool isSpare;
  final bool isLostInSet;

  bool get isFinished => quantityTaken >= quantityLeftover;

  int get remaining => (quantityLeftover - quantityTaken).clamp(0, quantityLeftover);

  String get displayName => (name?.trim().isNotEmpty ?? false) ? name!.trim() : 'Part $partNum';
}

/// A part required by the imported CSV that exceeds the parent set's inventory.
class ExtraAltBuildPart {
  const ExtraAltBuildPart({
    required this.partNum,
    required this.colorId,
    required this.quantityNeeded,
    required this.quantityMissing,
  });

  final String partNum;
  final int colorId;
  final int quantityNeeded;
  final int quantityMissing;
}

/// Result of subtracting an alt build's inventory from a set's inventory.
class AltBuildDiff {
  const AltBuildDiff({
    required this.leftovers,
    required this.extraParts,
    required this.totalSetParts,
    required this.totalAltBuildParts,
    required this.totalLeftoverParts,
    required this.totalLeftoverSpares,
    required this.totalTakenParts,
    required this.totalExtraParts,
  });

  final List<LeftoverPart> leftovers;
  final List<ExtraAltBuildPart> extraParts;
  final int totalSetParts;
  final int totalAltBuildParts;
  final int totalLeftoverParts;
  final int totalLeftoverSpares;
  final int totalTakenParts;
  final int totalExtraParts;

  double get takenFraction => totalLeftoverParts == 0 ? 1.0 : (totalTakenParts / totalLeftoverParts).clamp(0.0, 1.0);

  int get takenPercent => (takenFraction * 100).round();

  int get remainingParts => (totalLeftoverParts - totalTakenParts).clamp(0, totalLeftoverParts);

  int get totalLeftoverLots => leftovers.where((part) => !part.isSpare).length;
}

class _AggregatedSetLot {
  _AggregatedSetLot({
    required this.partNum,
    required this.colorId,
    required this.isSpare,
    required this.quantity,
    required this.isLost,
    this.name,
    this.imgUrl,
  });

  final String partNum;
  final int colorId;
  final bool isSpare;
  int quantity;
  bool isLost;
  String? name;
  String? imgUrl;
}

/// Computes the leftover pieces for [altBuild] given the parent set's [setParts].
AltBuildDiff computeAltBuildDiff(List<SetPart> setParts, AltBuild altBuild) =>
    computeAltBuildDiffFromParts(setParts, altBuild.parts, takenByKey: altBuild.takenByKey);

/// Computes leftover pieces from raw [altParts] and optional [takenByKey] progress.
///
/// Alt build usage consumes regular set pieces first and spills over into spare pieces only if the alt build needs
/// more than the regular count. Any demand beyond regular + spare pieces is reported in [AltBuildDiff.extraParts].
AltBuildDiff computeAltBuildDiffFromParts(
  List<SetPart> setParts,
  List<AltBuildPart> altParts, {
  Map<String, int> takenByKey = const {},
}) {
  final regularLots = <String, _AggregatedSetLot>{};
  final spareLots = <String, _AggregatedSetLot>{};
  var totalSetParts = 0;

  for (final part in setParts) {
    final lotKey = altBuildLotKey(part.partNum, part.colorId);
    final target = part.isSpare ? spareLots : regularLots;
    if (!part.isSpare) totalSetParts += part.quantityNeeded;

    final existing = target[lotKey];
    if (existing == null) {
      target[lotKey] = _AggregatedSetLot(
        partNum: part.partNum,
        colorId: part.colorId,
        isSpare: part.isSpare,
        quantity: part.quantityNeeded,
        isLost: part.isLost,
        name: part.name,
        imgUrl: part.imgUrl,
      );
    } else {
      existing.quantity += part.quantityNeeded;
      existing.isLost = existing.isLost || part.isLost;
      existing.name ??= part.name;
      existing.imgUrl ??= part.imgUrl;
    }
  }

  final altByLot = <String, AltBuildPart>{};
  var totalAltBuildParts = 0;
  for (final part in altParts) {
    if (part.quantity <= 0) continue;
    totalAltBuildParts += part.quantity;
    final key = part.lotKey;
    final existing = altByLot[key];
    if (existing == null) {
      altByLot[key] = part;
    } else {
      altByLot[key] = AltBuildPart(
        partNum: existing.partNum,
        colorId: existing.colorId,
        quantity: existing.quantity + part.quantity,
      );
    }
  }

  final leftovers = <LeftoverPart>[];
  final extraParts = <ExtraAltBuildPart>[];
  final allSetLotKeys = {...regularLots.keys, ...spareLots.keys};

  var totalLeftoverParts = 0;
  var totalLeftoverSpares = 0;
  var totalTakenParts = 0;
  var totalExtraParts = 0;

  for (final lotKey in allSetLotKeys) {
    final reg = regularLots[lotKey];
    final spare = spareLots[lotKey];
    final alt = altByLot[lotKey];
    final altQty = alt?.quantity ?? 0;

    final regQty = reg?.quantity ?? 0;
    final spareQty = spare?.quantity ?? 0;

    final usedFromReg = math.min(regQty, altQty);
    final overflow = altQty - usedFromReg;
    final usedFromSpare = math.min(spareQty, overflow);
    final missing = overflow - usedFromSpare;

    if (reg != null) {
      final leftoverQty = regQty - usedFromReg;
      if (leftoverQty > 0) {
        final key = leftoverPartKey(reg.partNum, reg.colorId, isSpare: false);
        final taken = (takenByKey[key] ?? 0).clamp(0, leftoverQty);
        leftovers.add(
          LeftoverPart(
            key: key,
            partNum: reg.partNum,
            colorId: reg.colorId,
            name: reg.name,
            imgUrl: reg.imgUrl,
            quantityInSet: regQty,
            quantityUsed: usedFromReg,
            quantityLeftover: leftoverQty,
            quantityTaken: taken,
            isSpare: false,
            isLostInSet: reg.isLost,
          ),
        );
        totalLeftoverParts += leftoverQty;
        totalTakenParts += taken;
      }
    }

    if (spare != null) {
      final leftoverSpareQty = spareQty - usedFromSpare;
      if (leftoverSpareQty > 0) {
        final key = leftoverPartKey(spare.partNum, spare.colorId, isSpare: true);
        final taken = (takenByKey[key] ?? 0).clamp(0, leftoverSpareQty);
        leftovers.add(
          LeftoverPart(
            key: key,
            partNum: spare.partNum,
            colorId: spare.colorId,
            name: spare.name,
            imgUrl: spare.imgUrl,
            quantityInSet: spareQty,
            quantityUsed: usedFromSpare,
            quantityLeftover: leftoverSpareQty,
            quantityTaken: taken,
            isSpare: true,
            isLostInSet: spare.isLost,
          ),
        );
        totalLeftoverSpares += leftoverSpareQty;
      }
    }

    if (missing > 0) {
      extraParts.add(
        ExtraAltBuildPart(
          partNum: alt?.partNum ?? reg?.partNum ?? spare!.partNum,
          colorId: alt?.colorId ?? reg?.colorId ?? spare!.colorId,
          quantityNeeded: altQty,
          quantityMissing: missing,
        ),
      );
      totalExtraParts += missing;
    }
  }

  for (final entry in altByLot.entries) {
    if (allSetLotKeys.contains(entry.key)) continue;
    final alt = entry.value;
    extraParts.add(
      ExtraAltBuildPart(
        partNum: alt.partNum,
        colorId: alt.colorId,
        quantityNeeded: alt.quantity,
        quantityMissing: alt.quantity,
      ),
    );
    totalExtraParts += alt.quantity;
  }

  extraParts.sort((a, b) {
    final byColor = a.colorId.compareTo(b.colorId);
    return byColor != 0 ? byColor : compareNatural(a.partNum, b.partNum);
  });

  return AltBuildDiff(
    leftovers: sortLeftoverParts(leftovers, PartSortOption.color),
    extraParts: extraParts,
    totalSetParts: totalSetParts,
    totalAltBuildParts: totalAltBuildParts,
    totalLeftoverParts: totalLeftoverParts,
    totalLeftoverSpares: totalLeftoverSpares,
    totalTakenParts: totalTakenParts,
    totalExtraParts: totalExtraParts,
  );
}

List<LeftoverPart> sortLeftoverParts(List<LeftoverPart> parts, PartSortOption sortOption) {
  int byType(LeftoverPart a, LeftoverPart b) {
    final byName = compareNatural(a.displayName, b.displayName);
    if (byName != 0) return byName;
    final byNum = compareNatural(a.partNum, b.partNum);
    return byNum != 0 ? byNum : (a.isSpare == b.isSpare ? 0 : (a.isSpare ? 1 : -1));
  }

  return List.of(parts)..sort((a, b) {
    switch (sortOption) {
      case PartSortOption.type:
        final result = byType(a, b);
        return result != 0 ? result : a.colorId.compareTo(b.colorId);
      case PartSortOption.color:
        final result = a.colorId.compareTo(b.colorId);
        return result != 0 ? result : byType(a, b);
    }
  });
}
