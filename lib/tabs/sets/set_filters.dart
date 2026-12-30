import 'package:flutter/widgets.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:forui/forui.dart';
import 'package:lego_app/api/models/theme.dart';
import 'package:lego_app/components/ui/ui.dart';
import 'package:lego_app/db/models/lego_set.dart';
import 'package:lego_app/db/models/set_progress.dart';
import 'package:lego_app/util.dart';

enum SetProgressFilter {
  all('Any'),
  notStarted('Not started'),
  inProgress('In progress'),
  complete('Complete');

  const SetProgressFilter(this.label);

  final String label;

  bool matches(SetProgress? progress) => switch (this) {
    all => true,
    notStarted => (progress?.totalFound ?? 0) == 0,
    inProgress => progress != null && progress.totalFound > 0 && !progress.isComplete,
    complete => progress != null && progress.isComplete,
  };
}

enum SetSizeFilter {
  small('Under 250 pcs'),
  medium('250–999 pcs'),
  large('1,000+ pcs');

  const SetSizeFilter(this.label);

  final String label;

  bool matches(int totalNeeded) => switch (this) {
    small => totalNeeded > 0 && totalNeeded < 250,
    medium => totalNeeded >= 250 && totalNeeded < 1000,
    large => totalNeeded >= 1000,
  };
}

enum SetSortOption {
  setNum('Set number'),
  name('Name (A–Z)'),
  newest('Newest'),
  oldest('Oldest'),
  progressDesc('Progress'),
  partsDesc('Most pieces');

  const SetSortOption(this.label);

  final String label;
}

@immutable
class SetFilters {
  const SetFilters({
    this.themeIds = const {},
    this.years = const {},
    this.progress = SetProgressFilter.all,
    this.sizes = const {},
    this.onlyWithLostParts = false,
    this.sort = SetSortOption.setNum,
  });

  final Set<int> themeIds;
  final Set<int> years;
  final SetProgressFilter progress;
  final Set<SetSizeFilter> sizes;
  final bool onlyWithLostParts;
  final SetSortOption sort;

  bool get hasActiveFilters =>
      themeIds.isNotEmpty ||
      years.isNotEmpty ||
      progress != SetProgressFilter.all ||
      sizes.isNotEmpty ||
      onlyWithLostParts;

  bool get isDefault => !hasActiveFilters && sort == SetSortOption.setNum;

  int get activeCount =>
      themeIds.length +
      years.length +
      (progress != SetProgressFilter.all ? 1 : 0) +
      sizes.length +
      (onlyWithLostParts ? 1 : 0) +
      (sort != SetSortOption.setNum ? 1 : 0);

  SetFilters copyWith({
    Set<int>? themeIds,
    Set<int>? years,
    SetProgressFilter? progress,
    Set<SetSizeFilter>? sizes,
    bool? onlyWithLostParts,
    SetSortOption? sort,
  }) {
    return SetFilters(
      themeIds: themeIds ?? this.themeIds,
      years: years ?? this.years,
      progress: progress ?? this.progress,
      sizes: sizes ?? this.sizes,
      onlyWithLostParts: onlyWithLostParts ?? this.onlyWithLostParts,
      sort: sort ?? this.sort,
    );
  }

  bool matches(LegoSet set, {required SetProgress? progress, required Map<int, LegoTheme> themes}) {
    if (!themeMatchesSelection(set.themeId, themeIds, themes)) return false;
    if (years.isNotEmpty && (set.year == null || !years.contains(set.year))) return false;
    if (!this.progress.matches(progress)) return false;
    if (sizes.isNotEmpty) {
      final total = progress?.totalNeeded ?? 0;
      if (!sizes.any((size) => size.matches(total))) return false;
    }
    if (onlyWithLostParts && (progress?.lostLots ?? 0) == 0) return false;
    return true;
  }

  List<LegoSet> apply(
    List<LegoSet> sets, {
    required String query,
    required Map<String, SetProgress> progressBySet,
    required Map<int, LegoTheme> themes,
  }) {
    final q = query.trim().toLowerCase();
    final filtered = sets.where((set) {
      if (q.isNotEmpty) {
        final themeMatchesQuery =
            set.themeId != null &&
            themeChain(set.themeId!, themes).any((t) => t.name.toLowerCase().contains(q));
        final textMatches =
            set.name.toLowerCase().contains(q) ||
            set.setNum.toLowerCase().contains(q) ||
            (set.year?.toString().contains(q) ?? false) ||
            themeMatchesQuery;
        if (!textMatches) return false;
      }
      return matches(set, progress: progressBySet[set.id], themes: themes);
    }).toList();

    filtered.sort((a, b) => _compare(a, b, progressBySet));
    return filtered;
  }

  int _compare(LegoSet a, LegoSet b, Map<String, SetProgress> progressBySet) {
    final primary = switch (sort) {
      SetSortOption.setNum => compareNatural(a.setNum, b.setNum),
      SetSortOption.name => compareNatural(a.name, b.name),
      SetSortOption.newest => (b.year ?? -1).compareTo(a.year ?? -1),
      SetSortOption.oldest => (a.year ?? 999999).compareTo(b.year ?? 999999),
      SetSortOption.progressDesc => (progressBySet[b.id]?.fraction ?? -1).compareTo(
        progressBySet[a.id]?.fraction ?? -1,
      ),
      SetSortOption.partsDesc => (progressBySet[b.id]?.totalNeeded ?? -1).compareTo(
        progressBySet[a.id]?.totalNeeded ?? -1,
      ),
    };
    return primary != 0 ? primary : compareNatural(a.setNum, b.setNum);
  }
}

class SubthemeOption {
  const SubthemeOption({required this.id, required this.name, required this.count});

  final int id;
  final String name;
  final int count;
}

class ThemeGroup {
  const ThemeGroup({
    required this.id,
    required this.label,
    required this.count,
    this.directCount = 0,
    this.subthemes = const [],
  });

  /// Theme ID that selects the whole group (root ID when sub-themes exist, otherwise the single leaf ID).
  final int id;
  final String label;
  final int count;

  /// Sets whose `themeId` is directly [id] rather than a narrower sub-theme.
  final int directCount;
  final List<SubthemeOption> subthemes;

  bool get hasSubthemes => subthemes.isNotEmpty;
}

/// Groups the themes present in [sets] by their top-level theme so the main filter list stays compact and themes with
/// multiple sub-themes open a dedicated sub-theme picker.
List<ThemeGroup> buildThemeGroups(List<LegoSet> sets, Map<int, LegoTheme> themes) {
  final setsWithTheme = sets.where((s) => s.themeId != null).toList();
  if (setsWithTheme.isEmpty) return const [];

  final grouped = <int, List<LegoSet>>{};
  for (final set in setsWithTheme) {
    final rootId = rootTheme(set.themeId!, themes)?.id ?? set.themeId!;
    grouped.putIfAbsent(rootId, () => []).add(set);
  }

  final sortedRoots = grouped.keys.toList()
    ..sort((a, b) {
      final nameA = themes[a]?.name;
      final nameB = themes[b]?.name;
      if (nameA != null && nameB != null) return compareNatural(nameA, nameB);
      if (nameA != null) return -1;
      if (nameB != null) return 1;
      return a.compareTo(b);
    });

  final result = <ThemeGroup>[];
  for (final rootId in sortedRoots) {
    final group = grouped[rootId]!;
    final leafCounts = <int, int>{};
    for (final set in group) {
      leafCounts[set.themeId!] = (leafCounts[set.themeId!] ?? 0) + 1;
    }

    if (leafCounts.length == 1) {
      final onlyId = leafCounts.keys.single;
      result.add(
        ThemeGroup(
          id: onlyId,
          label: _singleLeafLabel(rootId, onlyId, themes),
          count: group.length,
          directCount: group.length,
        ),
      );
      continue;
    }

    final subIds = leafCounts.keys.where((id) => id != rootId).toList()
      ..sort((a, b) => compareNatural(themeDisplayName(a, themes), themeDisplayName(b, themes)));
    result.add(
      ThemeGroup(
        id: rootId,
        label: themeDisplayName(rootId, themes),
        count: group.length,
        directCount: leafCounts[rootId] ?? 0,
        subthemes: [
          for (final subId in subIds)
            SubthemeOption(id: subId, name: themeDisplayName(subId, themes), count: leafCounts[subId]!),
        ],
      ),
    );
  }
  return result;
}

/// Concise label when every set under [rootId] shares a single sub-theme [leafId].
String _singleLeafLabel(int rootId, int leafId, Map<int, LegoTheme> themes) {
  final leaf = themes[leafId];
  final root = themes[rootId];
  if (leaf == null) return 'Theme #$leafId';
  if (root == null || rootId == leafId) return leaf.name;
  final rootLower = root.name.toLowerCase();
  final leafLower = leaf.name.toLowerCase();
  // Avoid redundant labels like "Creator · Creator 3-in-1" or "The Hobbit and Lord of the Rings · The Lord of the Rings".
  if (leafLower.contains(rootLower) || rootLower.contains(leafLower)) return leaf.name;
  return '${root.name} · ${leaf.name}';
}

/// Opens the sets filter & sort sheet (bottom sheet on phones, dialog on larger screens).
Future<SetFilters?> showSetsFilterSheet(
  BuildContext context, {
  required List<LegoSet> allSets,
  required String query,
  required LegoSetStatus? statusFilter,
  required Map<String, SetProgress> progressBySet,
  required Map<int, LegoTheme> themes,
  required bool themesLoading,
  required SetFilters initial,
}) {
  return showAppSheet<SetFilters>(
    context: context,
    title: 'Filter & sort',
    size: const Size(480, 620),
    maxHeightRatio: 0.85,
    builder: (_) => SetsFilterSheet(
      allSets: allSets,
      query: query,
      statusFilter: statusFilter,
      progressBySet: progressBySet,
      themes: themes,
      themesLoading: themesLoading,
      initial: initial,
    ),
  );
}

class SetsFilterSheet extends HookWidget {
  const SetsFilterSheet({
    super.key,
    required this.allSets,
    required this.query,
    required this.statusFilter,
    required this.progressBySet,
    required this.themes,
    required this.themesLoading,
    required this.initial,
  });

  final List<LegoSet> allSets;
  final String query;
  final LegoSetStatus? statusFilter;
  final Map<String, SetProgress> progressBySet;
  final Map<int, LegoTheme> themes;
  final bool themesLoading;
  final SetFilters initial;

  @override
  Widget build(BuildContext context) {
    final draft = useState(initial);

    final themeGroups = useMemoized(() => buildThemeGroups(allSets, themes), [allSets, themes]);
    final yearCounts = useMemoized(() {
      final counts = <int, int>{};
      for (final set in allSets) {
        if (set.year != null) counts[set.year!] = (counts[set.year!] ?? 0) + 1;
      }
      final years = counts.keys.toList()..sort((a, b) => b.compareTo(a));
      return [for (final y in years) (year: y, count: counts[y]!)];
    }, [allSets]);
    final hasPieceCounts = useMemoized(
      () => allSets.any((s) => (progressBySet[s.id]?.totalNeeded ?? 0) > 0),
      [allSets, progressBySet],
    );

    final matchingCount = useMemoized(() {
      final matched = draft.value.apply(
        allSets,
        query: query,
        progressBySet: progressBySet,
        themes: themes,
      );
      if (statusFilter == null) return matched.length;
      return matched.where((s) => s.status == statusFilter).length;
    }, [draft.value, allSets, query, statusFilter, progressBySet, themes]);

    void toggleTheme(int id) {
      final next = Set<int>.of(draft.value.themeIds);
      if (!next.add(id)) next.remove(id);
      draft.value = draft.value.copyWith(themeIds: next);
    }

    Future<void> openSubthemePicker(ThemeGroup group) async {
      final groupIds = {group.id, for (final sub in group.subthemes) sub.id};
      final currentForGroup = draft.value.themeIds.intersection(groupIds);
      final picked = await showAppSheet<Set<int>>(
        context: context,
        title: group.label,
        size: const Size(440, 520),
        maxHeightRatio: 0.78,
        builder: (_) => _SubthemePickerDialog(group: group, initialSelected: currentForGroup),
      );
      if (picked == null) return;
      final next = Set<int>.of(draft.value.themeIds)
        ..removeAll(groupIds)
        ..addAll(picked);
      draft.value = draft.value.copyWith(themeIds: next);
    }

    void toggleYear(int year) {
      final next = Set<int>.of(draft.value.years);
      if (!next.add(year)) next.remove(year);
      draft.value = draft.value.copyWith(years: next);
    }

    void toggleSize(SetSizeFilter size) {
      final next = Set<SetSizeFilter>.of(draft.value.sizes);
      if (!next.add(size)) next.remove(size);
      draft.value = draft.value.copyWith(sizes: next);
    }

    return AppDialog(
      title: 'Filter & sort',
      icon: FLucideIcons.slidersHorizontal,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (themeGroups.isNotEmpty) ...[
            _FilterSectionHeader(
              title: 'Theme',
              trailing: themesLoading
                  ? const FCircularProgress(size: FCircularProgressSizeVariant.xs)
                  : null,
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final group in themeGroups) _buildThemeChip(group, draft.value.themeIds, toggleTheme, openSubthemePicker),
              ],
            ),
            const SizedBox(height: 16),
          ],
          if (yearCounts.isNotEmpty) ...[
            const _FilterSectionHeader(title: 'Year'),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final entry in yearCounts)
                  FilterChipButton(
                    label: '${entry.year}',
                    count: entry.count,
                    selected: draft.value.years.contains(entry.year),
                    onPress: () => toggleYear(entry.year),
                  ),
              ],
            ),
            const SizedBox(height: 16),
          ],
          const _FilterSectionHeader(title: 'Progress'),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final option in SetProgressFilter.values)
                FilterChipButton(
                  label: option.label,
                  selected: draft.value.progress == option,
                  onPress: () => draft.value = draft.value.copyWith(progress: option),
                ),
            ],
          ),
          if (hasPieceCounts) ...[
            const SizedBox(height: 16),
            const _FilterSectionHeader(title: 'Piece count'),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final size in SetSizeFilter.values)
                  FilterChipButton(
                    label: size.label,
                    selected: draft.value.sizes.contains(size),
                    onPress: () => toggleSize(size),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 16),
          FSwitch(
            label: const Text('Only sets with lost parts'),
            description: const Text('Show sets that have parts marked unable to find.'),
            value: draft.value.onlyWithLostParts,
            onChange: (value) => draft.value = draft.value.copyWith(onlyWithLostParts: value),
          ),
          const SizedBox(height: 16),
          const FDivider(),
          const SizedBox(height: 12),
          const _FilterSectionHeader(title: 'Sort by'),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final option in SetSortOption.values)
                FilterChipButton(
                  label: option.label,
                  selected: draft.value.sort == option,
                  onPress: () => draft.value = draft.value.copyWith(sort: option),
                ),
            ],
          ),
        ],
      ),
      actions: [
        FButton(
          variant: FButtonVariant.outline,
          mainAxisSize: MainAxisSize.min,
          onPress: draft.value.isDefault ? null : () => draft.value = const SetFilters(),
          child: const Text('Reset'),
        ),
        FButton(
          mainAxisSize: MainAxisSize.min,
          onPress: () => closeDialog(context, draft.value),
          child: Text('Show $matchingCount ${matchingCount == 1 ? 'set' : 'sets'}'),
        ),
      ],
    );
  }

  Widget _buildThemeChip(
    ThemeGroup group,
    Set<int> selectedIds,
    ValueChanged<int> onToggle,
    ValueChanged<ThemeGroup> onOpenSubthemes,
  ) {
    if (!group.hasSubthemes) {
      return FilterChipButton(
        label: group.label,
        count: group.count,
        selected: selectedIds.contains(group.id),
        onPress: () => onToggle(group.id),
      );
    }

    final allSelected = selectedIds.contains(group.id);
    final selectedSubs = group.subthemes.where((s) => selectedIds.contains(s.id)).toList();
    final isSelected = allSelected || selectedSubs.isNotEmpty;

    final String label;
    final int count;
    if (allSelected) {
      label = group.label;
      count = group.count;
    } else if (selectedSubs.length == 1) {
      label = '${group.label} · ${selectedSubs.single.name}';
      count = selectedSubs.single.count;
    } else if (selectedSubs.length > 1) {
      label = '${group.label} (${selectedSubs.length})';
      count = selectedSubs.fold(0, (sum, s) => sum + s.count);
    } else {
      label = group.label;
      count = group.count;
    }

    return FilterChipButton(
      label: label,
      count: count,
      selected: isSelected,
      hasSubmenu: true,
      onPress: () => onOpenSubthemes(group),
    );
  }
}

class _SubthemePickerDialog extends HookWidget {
  const _SubthemePickerDialog({required this.group, required this.initialSelected});

  final ThemeGroup group;
  final Set<int> initialSelected;

  @override
  Widget build(BuildContext context) {
    final selected = useState(Set<int>.of(initialSelected));
    final colors = context.theme.colors;
    final allSelected = selected.value.contains(group.id);

    void toggleAll() {
      selected.value = allSelected ? <int>{} : {group.id};
    }

    void toggleSub(int subId) {
      final next = Set<int>.of(selected.value)..remove(group.id);
      if (!next.add(subId)) next.remove(subId);
      selected.value = next;
    }

    Widget checkIcon(bool checked) => Icon(
      checked ? FLucideIcons.circleCheck : FLucideIcons.circle,
      size: 18,
      color: checked ? colors.primary : colors.mutedForeground.withValues(alpha: 0.45),
    );

    return AppDialog(
      title: group.label,
      subtitle: '${group.count} ${group.count == 1 ? 'set' : 'sets'} · pick all or narrow by sub-theme',
      icon: FLucideIcons.layers,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FTileGroup(
            children: [
              FTile(
                title: Text('All ${group.label}'),
                subtitle: Text('Includes all ${group.count} sets in this theme'),
                suffix: checkIcon(allSelected),
                onPress: toggleAll,
              ),
            ],
          ),
          const SizedBox(height: 14),
          const _FilterSectionHeader(title: 'Sub-themes'),
          FTileGroup(
            children: [
              for (final sub in group.subthemes)
                FTile(
                  title: Text(sub.name),
                  details: Text('${sub.count} ${sub.count == 1 ? 'set' : 'sets'}'),
                  suffix: checkIcon(selected.value.contains(sub.id)),
                  onPress: () => toggleSub(sub.id),
                ),
            ],
          ),
        ],
      ),
      actions: [
        FButton(
          variant: FButtonVariant.outline,
          mainAxisSize: MainAxisSize.min,
          onPress: selected.value.isEmpty ? null : () => selected.value = <int>{},
          child: const Text('Clear'),
        ),
        FButton(
          mainAxisSize: MainAxisSize.min,
          onPress: () => closeDialog(context, selected.value),
          child: const Text('Done'),
        ),
      ],
    );
  }
}

class _FilterSectionHeader extends StatelessWidget {
  const _FilterSectionHeader({required this.title, this.trailing});

  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Text(
            title,
            style: theme.typography.body.xs.copyWith(
              fontWeight: FontWeight.w600,
              color: theme.colors.mutedForeground,
            ),
          ),
          if (trailing != null) ...[const SizedBox(width: 8), trailing!],
        ],
      ),
    );
  }
}

/// Selectable or removable pill-shaped filter chip styled with the app's forui theme.
class FilterChipButton extends StatelessWidget {
  const FilterChipButton({
    super.key,
    required this.label,
    required this.selected,
    required this.onPress,
    this.count,
    this.removable = false,
    this.hasSubmenu = false,
  });

  final String label;
  final bool selected;
  final VoidCallback onPress;
  final int? count;
  final bool removable;
  final bool hasSubmenu;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final colors = theme.colors;

    return FTappable(
      onPress: onPress,
      selected: selected,
      builder: (context, variants, _) {
        final hovered = variants.contains(FTappableVariant.hovered);
        final background = selected
            ? (hovered ? colors.hover(colors.primary) : colors.primary)
            : (hovered
                  ? colors.foreground.withValues(alpha: 0.06)
                  : colors.muted.withValues(alpha: 0.75));
        final foreground = selected ? colors.primaryForeground : colors.foreground;
        final muted = selected
            ? colors.primaryForeground.withValues(alpha: 0.75)
            : colors.mutedForeground;

        return AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: background,
            borderRadius: BorderRadius.circular(100),
            border: Border.all(color: selected ? colors.primary : colors.border),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.typography.body.xs.copyWith(
                    color: foreground,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  ),
                ),
              ),
              if (count != null) ...[
                const SizedBox(width: 5),
                Text(
                  '$count',
                  style: theme.typography.body.xs.copyWith(
                    color: muted,
                    fontWeight: FontWeight.w600,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
              if (hasSubmenu) ...[
                const SizedBox(width: 4),
                Icon(FLucideIcons.chevronDown, size: 12, color: muted),
              ],
              if (removable) ...[
                const SizedBox(width: 4),
                Icon(FLucideIcons.x, size: 12, color: foreground),
              ],
            ],
          ),
        );
      },
    );
  }
}
