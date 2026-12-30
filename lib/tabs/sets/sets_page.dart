import 'package:flutter/widgets.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:forui/forui.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:lego_app/api/models/theme.dart';
import 'package:lego_app/components/set_card.dart';
import 'package:lego_app/components/ui/ui.dart';
import 'package:lego_app/db/models/lego_set.dart';
import 'package:lego_app/db/models/set_progress.dart';
import 'package:lego_app/providers/db_providers.dart';
import 'package:lego_app/providers/rebrickable_providers.dart';
import 'package:lego_app/tabs/sets/set_filters.dart';
import 'package:lego_app/theme/app_theme.dart';

class SetsPage extends HookConsumerWidget {
  const SetsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final setsAsync = ref.watch(setsStreamProvider);
    final progressBySet = ref.watch(setsProgressProvider).value ?? const <String, SetProgress>{};
    final themesAsync = ref.watch(themesProvider);
    final themes = themesAsync.value ?? const <int, LegoTheme>{};

    final query = useState('');
    final statusFilter = useState<LegoSetStatus?>(null); // null = all
    final filters = useState(const SetFilters());

    return FScaffold(
      header: FHeader(
        title: const Text('Sets'),
        suffixes: [
          FHeaderAction(
            icon: const Icon(FLucideIcons.circleAlert),
            semanticsLabel: 'Lost parts',
            onPress: () => context.go('/sets/lost'),
          ),
          FHeaderAction(
            icon: const Icon(FLucideIcons.scanSearch),
            semanticsLabel: 'Identify a piece',
            onPress: () => context.go('/scanner'),
          ),
        ],
      ),
      child: switch (setsAsync) {
        AsyncData(value: final sets) when sets.isEmpty => EmptyState(
          icon: FLucideIcons.packageSearch,
          title: 'No sets yet',
          message: 'Connect Rebrickable in Settings and sync to import your collection.',
          action: FButton(
            mainAxisSize: MainAxisSize.min,
            onPress: () => context.go('/settings'),
            prefix: const Icon(FLucideIcons.refreshCw),
            child: const Text('Go to sync'),
          ),
        ),
        AsyncData(value: final sets) => _SetsContent(
          sets: sets,
          progressBySet: progressBySet,
          themes: themes,
          themesLoading: themesAsync.isLoading,
          query: query.value,
          onQueryChanged: (value) => query.value = value,
          statusFilter: statusFilter.value,
          onStatusFilterChanged: (value) => statusFilter.value = value,
          filters: filters.value,
          onFiltersChanged: (value) => filters.value = value,
        ),
        AsyncError(:final error) => ErrorView(
          error: error,
          title: 'Could not load your sets',
          onRetry: () => ref.invalidate(setsStreamProvider),
        ),
        _ => const LoadingView(),
      },
    );
  }
}

class _SetsContent extends StatelessWidget {
  const _SetsContent({
    required this.sets,
    required this.progressBySet,
    required this.themes,
    required this.themesLoading,
    required this.query,
    required this.onQueryChanged,
    required this.statusFilter,
    required this.onStatusFilterChanged,
    required this.filters,
    required this.onFiltersChanged,
  });

  final List<LegoSet> sets;
  final Map<String, SetProgress> progressBySet;
  final Map<int, LegoTheme> themes;
  final bool themesLoading;
  final String query;
  final ValueChanged<String> onQueryChanged;
  final LegoSetStatus? statusFilter;
  final ValueChanged<LegoSetStatus?> onStatusFilterChanged;
  final SetFilters filters;
  final ValueChanged<SetFilters> onFiltersChanged;

  Future<void> _openFilterSheet(BuildContext context) async {
    final updated = await showSetsFilterSheet(
      context,
      allSets: sets,
      query: query,
      statusFilter: statusFilter,
      progressBySet: progressBySet,
      themes: themes,
      themesLoading: themesLoading,
      initial: filters,
    );
    if (updated != null) onFiltersChanged(updated);
  }

  @override
  Widget build(BuildContext context) {
    final matching = filters.apply(
      sets,
      query: query,
      progressBySet: progressBySet,
      themes: themes,
    );
    final byStatus = {
      for (final status in LegoSetStatus.values)
        status: matching.where((s) => s.status == status).toList(),
    };
    const order = [LegoSetStatus.currentlyBuilding, LegoSetStatus.backlog, LegoSetStatus.built];
    final sections = statusFilter == null ? order : [statusFilter!];
    final visibleCount = sections.fold(0, (sum, status) => sum + byStatus[status]!.length);

    final isFiltered = query.trim().isNotEmpty || filters.hasActiveFilters;
    final subtitle = isFiltered
        ? 'Showing ${matching.length} of ${sets.length} sets'
        : '${sets.length} sets in your collection';

    return CustomScrollView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        SliverToBoxAdapter(child: PageDescription(subtitle)),
        SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: FTextField(
                      hint: 'Search name, number or theme',
                      control: FTextFieldControl.managed(
                        onChange: (value) => onQueryChanged(value.text),
                      ),
                      clearable: (value) => value.text.isNotEmpty,
                      prefixBuilder: (context, style, variants) => FTextField.prefixIconBuilder(
                        context,
                        style,
                        variants,
                        const Icon(FLucideIcons.search),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FButton(
                    variant: filters.isDefault ? FButtonVariant.outline : FButtonVariant.primary,
                    mainAxisSize: MainAxisSize.min,
                    prefix: const Icon(FLucideIcons.slidersHorizontal),
                    onPress: () => _openFilterSheet(context),
                    child: Text(
                      filters.activeCount == 0 ? 'Filter' : 'Filter (${filters.activeCount})',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              SegmentedControl<LegoSetStatus?>(
                scrollable: MediaQuery.sizeOf(context).width < 700,
                value: statusFilter,
                onChange: onStatusFilterChanged,
                segments: [
                  Segment(
                    value: null,
                    label: 'All',
                    icon: FLucideIcons.layers,
                    count: matching.length,
                  ),
                  for (final status in order)
                    Segment(
                      value: status,
                      label: status.label,
                      icon: status.icon,
                      count: byStatus[status]!.length,
                    ),
                ],
              ),
              if (!filters.isDefault) ...[
                const SizedBox(height: 10),
                _ActiveFiltersBar(
                  filters: filters,
                  themes: themes,
                  onChanged: onFiltersChanged,
                ),
              ],
            ],
          ),
        ),
        if (visibleCount == 0)
          SliverFillRemaining(
            hasScrollBody: false,
            child: EmptyState(
              icon: FLucideIcons.searchX,
              title: 'No matching sets',
              message: filters.hasActiveFilters
                  ? 'Try adjusting or clearing your active filters.'
                  : null,
              action: filters.hasActiveFilters
                  ? FButton(
                      variant: FButtonVariant.outline,
                      mainAxisSize: MainAxisSize.min,
                      prefix: const Icon(FLucideIcons.x),
                      onPress: () => onFiltersChanged(const SetFilters()),
                      child: const Text('Clear filters'),
                    )
                  : null,
            ),
          )
        else
          for (final status in sections)
            if (byStatus[status]!.isNotEmpty) ...[
              if (statusFilter == null)
                SliverPadding(
                  padding: const .only(top: 16),
                  sliver: SliverToBoxAdapter(
                    child: SectionTitle(
                      title: status.label,
                      count: byStatus[status]!.length,
                      color: status.color,
                    ),
                  ),
                ),
              SliverPadding(
                padding: .only(top: statusFilter == null ? 0 : 12),
                sliver: SliverGrid(
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 320,
                    mainAxisExtent: kSetCardHeight,
                    crossAxisSpacing: 14,
                    mainAxisSpacing: 14,
                  ),
                  delegate: SliverChildBuilderDelegate(
                    (context, index) => SetCard(set: byStatus[status]![index]),
                    childCount: byStatus[status]!.length,
                  ),
                ),
              ),
            ],
        SliverPadding(padding: .only(bottom: pageBottomPadding(context))),
      ],
    );
  }
}

class _ActiveFiltersBar extends StatelessWidget {
  const _ActiveFiltersBar({
    required this.filters,
    required this.themes,
    required this.onChanged,
  });

  final SetFilters filters;
  final Map<int, LegoTheme> themes;
  final ValueChanged<SetFilters> onChanged;

  @override
  Widget build(BuildContext context) {
    final sortedYears = filters.years.toList()..sort((a, b) => b.compareTo(a));
    final sortedThemes = filters.themeIds.toList()
      ..sort((a, b) => themeDisplayName(a, themes).compareTo(themeDisplayName(b, themes)));

    return Wrap(
      spacing: 6,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (final themeId in sortedThemes)
          FilterChipButton(
            label: themeDisplayName(themeId, themes, includeRoot: true),
            selected: true,
            removable: true,
            onPress: () => onChanged(
              filters.copyWith(themeIds: {...filters.themeIds}..remove(themeId)),
            ),
          ),
        for (final year in sortedYears)
          FilterChipButton(
            label: '$year',
            selected: true,
            removable: true,
            onPress: () => onChanged(filters.copyWith(years: {...filters.years}..remove(year))),
          ),
        if (filters.progress != SetProgressFilter.all)
          FilterChipButton(
            label: filters.progress.label,
            selected: true,
            removable: true,
            onPress: () => onChanged(filters.copyWith(progress: SetProgressFilter.all)),
          ),
        for (final size in SetSizeFilter.values.where(filters.sizes.contains))
          FilterChipButton(
            label: size.label,
            selected: true,
            removable: true,
            onPress: () => onChanged(filters.copyWith(sizes: {...filters.sizes}..remove(size))),
          ),
        if (filters.onlyWithLostParts)
          FilterChipButton(
            label: 'Lost parts',
            selected: true,
            removable: true,
            onPress: () => onChanged(filters.copyWith(onlyWithLostParts: false)),
          ),
        if (filters.sort != SetSortOption.setNum)
          FilterChipButton(
            label: 'Sort: ${filters.sort.label}',
            selected: false,
            removable: true,
            onPress: () => onChanged(filters.copyWith(sort: SetSortOption.setNum)),
          ),
        FButton(
          variant: FButtonVariant.ghost,
          size: FButtonSizeVariant.xs,
          mainAxisSize: MainAxisSize.min,
          onPress: () => onChanged(const SetFilters()),
          child: const Text('Clear all'),
        ),
      ],
    );
  }
}
