/// A Rebrickable LEGO theme (sub-themes point to a parent via [parentId]).
class LegoTheme {
  final int id;
  final int? parentId;
  final String name;

  const LegoTheme({required this.id, this.parentId, required this.name});

  factory LegoTheme.fromJson(Map<String, dynamic> json) {
    return LegoTheme(
      id: json['id'] as int,
      parentId: json['parent_id'] as int?,
      name: json['name'] as String,
    );
  }
}

/// Returns the lineage of [themeId] from root theme to leaf theme (empty if unknown).
List<LegoTheme> themeChain(int themeId, Map<int, LegoTheme> themes) {
  final chain = <LegoTheme>[];
  final visited = <int>{};
  int? currentId = themeId;
  while (currentId != null && visited.add(currentId)) {
    final theme = themes[currentId];
    if (theme == null) break;
    chain.add(theme);
    currentId = theme.parentId;
  }
  return chain.reversed.toList();
}

/// Returns the top-level ancestor theme for [themeId], or null if unknown.
LegoTheme? rootTheme(int themeId, Map<int, LegoTheme> themes) {
  final chain = themeChain(themeId, themes);
  return chain.isEmpty ? null : chain.first;
}

/// Returns true when [setThemeId] is directly in [selectedThemeIds] or descends from one of them.
bool themeMatchesSelection(int? setThemeId, Set<int> selectedThemeIds, Map<int, LegoTheme> themes) {
  if (selectedThemeIds.isEmpty) return true;
  if (setThemeId == null) return false;
  if (selectedThemeIds.contains(setThemeId)) return true;
  return themeChain(setThemeId, themes).any((t) => selectedThemeIds.contains(t.id));
}

/// Human-readable label for [themeId], falling back to `Theme #<id>` when themes haven't loaded.
String themeDisplayName(int themeId, Map<int, LegoTheme> themes, {bool includeRoot = false}) {
  final chain = themeChain(themeId, themes);
  if (chain.isEmpty) return 'Theme #$themeId';
  if (!includeRoot || chain.length == 1) return chain.last.name;
  return '${chain.first.name} › ${chain.last.name}';
}
