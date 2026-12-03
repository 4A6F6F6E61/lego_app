import 'package:flutter/foundation.dart';
import 'package:lego_app/db/models/set_part.dart';

/// Rebrickable's CDN does not send CORS headers, so images are proxied on web.
String proxiedImageUrl(String url) => kIsWeb ? 'https://corsproxy.io/?${Uri.encodeComponent(url)}' : url;

enum PartSortOption {
  color,
  type;

  String get label => switch (this) {
    PartSortOption.color => 'Color',
    PartSortOption.type => 'Type',
  };
}

final _naturalTokens = RegExp(r'(\d+)|(\D+)');

/// Compares strings so that embedded numbers sort numerically ("Plate 2 x 4" before "Plate 10 x 10").
int compareNatural(String a, String b) {
  final tokensA = _naturalTokens.allMatches(a.toLowerCase()).map((m) => m.group(0)!).toList();
  final tokensB = _naturalTokens.allMatches(b.toLowerCase()).map((m) => m.group(0)!).toList();

  for (var i = 0; i < tokensA.length && i < tokensB.length; i++) {
    final numA = int.tryParse(tokensA[i]);
    final numB = int.tryParse(tokensB[i]);
    final result = numA != null && numB != null ? numA.compareTo(numB) : tokensA[i].compareTo(tokensB[i]);
    if (result != 0) return result;
  }
  return tokensA.length.compareTo(tokensB.length);
}

List<SetPart> sortParts(List<SetPart> parts, PartSortOption sortOption) {
  int byType(SetPart a, SetPart b) {
    final byName = compareNatural(a.displayName, b.displayName);
    return byName != 0 ? byName : compareNatural(a.partNum, b.partNum);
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
