import 'package:lego_app/db/models/set_part.dart';

enum LegoSetStatus {
  backlog,
  currentlyBuilding,
  built;

  /// Statuses are persisted by index; unknown values fall back to [backlog].
  static LegoSetStatus fromIndex(int? index) =>
      index != null && index >= 0 && index < values.length ? values[index] : backlog;

  /// Ordering used when listing sets: active builds first.
  int get sortRank => switch (this) {
    currentlyBuilding => 0,
    backlog => 1,
    built => 2,
  };
}

class LegoSet {
  final String id;
  final String userId;
  final String setNum;
  final String name;
  final int? year;
  final int? themeId;
  final String? imgUrl;
  final DateTime createdAt;
  final LegoSetStatus status;

  LegoSet({
    required this.id,
    required this.userId,
    required this.setNum,
    required this.name,
    this.year,
    this.themeId,
    this.imgUrl,
    required this.createdAt,
    required this.status,
  });

  factory LegoSet.fromJson(Map<String, dynamic> json) {
    return LegoSet(
      id: json['id'] as String,
      userId: json['user_id'] as String,
      setNum: json['set_num'] as String,
      name: json['name'] as String,
      year: json['year'] as int?,
      themeId: json['theme_id'] as int?,
      imgUrl: json['img_url'] as String?,
      createdAt: DateTime.parse(json['created_at'] as String),
      status: LegoSetStatus.fromIndex(json['status'] as int?),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'user_id': userId,
      'set_num': setNum,
      'name': name,
      'year': year,
      'theme_id': themeId,
      'img_url': imgUrl,
      'created_at': createdAt.toIso8601String(),
      'status': status.index,
    };
  }
}

/// A set from the user's collection together with the inventory rows that matched a part query.
class PartSetMatch {
  final LegoSet set;
  final List<SetPart> parts;

  const PartSetMatch({required this.set, required this.parts});

  PartSetMatch copyWith({List<SetPart>? parts}) => PartSetMatch(set: set, parts: parts ?? this.parts);

  int get totalQuantityNeeded => parts.fold(0, (sum, p) => sum + p.quantityNeeded);
  int get totalQuantityFound => parts.fold(0, (sum, p) => sum + p.quantityFound);

  /// True when every matching part of this set has been found (the piece in hand isn't needed here).
  bool get isFullyFound => parts.isNotEmpty && parts.every((p) => p.isFinished);
}
