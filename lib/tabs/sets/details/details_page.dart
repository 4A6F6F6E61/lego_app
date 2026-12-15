import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:forui/forui.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:lego_app/api/models/color.dart';
import 'package:lego_app/components/image_viewer.dart';
import 'package:lego_app/components/part_card.dart';
import 'package:lego_app/components/ui/ui.dart';
import 'package:lego_app/db/models/lego_set.dart';
import 'package:lego_app/db/models/set_part.dart';
import 'package:lego_app/db/models/set_progress.dart';
import 'package:lego_app/providers/db_providers.dart';
import 'package:lego_app/providers/rebrickable_providers.dart';
import 'package:lego_app/providers/settings.dart';
import 'package:lego_app/tabs/sets/details/instructions_dialog.dart';
import 'package:lego_app/tabs/sets/details/set_actions.dart';
import 'package:lego_app/theme/app_theme.dart';
import 'package:lego_app/util.dart';

enum _PartFilter {
  all('All', FLucideIcons.layers),
  missing('Missing', FLucideIcons.circleDashed),
  found('Found', FLucideIcons.circleCheck),
  lost('Lost', FLucideIcons.circleAlert),
  spares('Spares', FLucideIcons.shapes);

  const _PartFilter(this.label, this.icon);

  final String label;
  final IconData icon;

  bool matches(SetPart part) => switch (this) {
    all => true,
    missing => !part.isFinished && !part.isSpare,
    found => part.isFinished && !part.isSpare,
    lost => part.isLost,
    spares => part.isSpare,
  };
}

class DetailsPage extends ConsumerWidget {
  const DetailsPage({super.key, required this.setId});

  final String setId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return switch (ref.watch(setStreamProvider(setId))) {
      AsyncData(value: final set?) => _SetDetails(set: set),
      AsyncData() => const _Missing(),
      AsyncError(:final error) => ErrorView(
        error: error,
        title: 'Could not load this set',
        onRetry: () => ref.invalidate(setStreamProvider(setId)),
      ),
      _ => const LoadingView(),
    };
  }
}

class _Missing extends StatelessWidget {
  const _Missing();

  @override
  Widget build(BuildContext context) => EmptyState(
    icon: FLucideIcons.searchX,
    title: 'Set not found',
    message: 'It may have been removed from your collection.',
    action: FButton(
      mainAxisSize: MainAxisSize.min,
      onPress: () => context.go('/sets'),
      child: const Text('Back to sets'),
    ),
  );
}

class _SetDetails extends HookConsumerWidget {
  const _SetDetails({required this.set});

  final LegoSet set;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = context.theme;
    final partsAsync = ref.watch(setPartsNotifierProvider(set.id));
    final sortOption = ref.watch(partSortProvider);
    final colorsById = ref.watch(colorsProvider).value ?? const <int, LegoColor>{};

    final query = useState('');
    final filter = useState(_PartFilter.all);
    final searchFocus = useFocusNode();

    final allParts = partsAsync.value ?? const <SetPart>[];
    final progress = useMemoized(() => SetProgress.fromParts(allParts), [allParts]);
    final counts = useMemoized(
      () => {for (final f in _PartFilter.values) f: allParts.where(f.matches).length},
      [allParts],
    );
    final visible = useMemoized(() {
      final q = query.value.trim().toLowerCase();
      final filtered = allParts.where((part) {
        if (!filter.value.matches(part)) return false;
        if (q.isEmpty) return true;
        return part.displayName.toLowerCase().contains(q) ||
            part.partNum.toLowerCase().contains(q) ||
            (colorsById[part.colorId]?.name.toLowerCase().contains(q) ?? false);
      }).toList();
      return sortParts(filtered, sortOption);
    }, [allParts, query.value, filter.value, sortOption, colorsById]);

    final topBar = Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 16, 8),
      child: Row(
        children: [
          FButton.icon(
            variant: FButtonVariant.ghost,
            semanticsLabel: 'Back to sets',
            onPress: () => context.go('/sets'),
            child: const Icon(FLucideIcons.chevronLeft),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              set.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.typography.body.lg.copyWith(
                fontWeight: FontWeight.w700,
                color: theme.colors.foreground,
              ),
            ),
          ),
          const SizedBox(width: 8),
          // Icon-only on phones so the set name keeps its room.
          if (MediaQuery.sizeOf(context).width < 600)
            FButton.icon(
              variant: FButtonVariant.outline,
              semanticsLabel: 'Instructions',
              onPress: () => openInstructions(context, ref, set),
              child: const Icon(FLucideIcons.bookOpen),
            )
          else
            FButton(
              variant: FButtonVariant.outline,
              mainAxisSize: MainAxisSize.min,
              prefix: const Icon(FLucideIcons.bookOpen),
              onPress: () => openInstructions(context, ref, set),
              child: const Text('Instructions'),
            ),
          const SizedBox(width: 8),
          FButton.icon(
            variant: FButtonVariant.outline,
            semanticsLabel: 'Set actions',
            onPress: () => showSetActions(context, ref, set),
            child: const Icon(FLucideIcons.ellipsis),
          ),
        ],
      ),
    );

    final overview = _SetOverview(set: set, progress: progress, partsLoaded: partsAsync.hasValue);

    final toolbar = _PartsToolbar(
      searchFocus: searchFocus,
      onQueryChanged: (value) => query.value = value,
      filter: filter.value,
      counts: counts,
      onFilterChanged: (value) => filter.value = value,
      sort: sortOption,
      onSortChanged: (value) => ref.read(partSortProvider.notifier).set(value),
    );

    final partSlivers = <Widget>[
      switch (partsAsync) {
        AsyncError(:final error) when !partsAsync.hasValue => SliverFillRemaining(
          hasScrollBody: false,
          child: ErrorView(
            error: error,
            title: 'Could not load parts',
            onRetry: () => ref.invalidate(setPartsNotifierProvider(set.id)),
          ),
        ),
        _ when !partsAsync.hasValue => const SliverFillRemaining(
          hasScrollBody: false,
          child: LoadingView(),
        ),
        _ when visible.isEmpty => SliverFillRemaining(
          hasScrollBody: false,
          child: EmptyState(
            icon: allParts.isEmpty ? FLucideIcons.package : FLucideIcons.searchX,
            title: allParts.isEmpty ? 'No parts synced for this set' : 'No parts match',
            message: allParts.isEmpty
                ? 'Sync your collection in Settings to import the inventory.'
                : null,
          ),
        ),
        _ => SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          sliver: SliverGrid(
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 480,
              mainAxisExtent: kPartCardHeight,
              crossAxisSpacing: 12,
              mainAxisSpacing: 10,
            ),
            delegate: SliverChildBuilderDelegate(
              (context, index) => PartCard(key: ValueKey(visible[index].id), part: visible[index]),
              childCount: visible.length,
            ),
          ),
        ),
      },
      SliverPadding(padding: .only(bottom: pageBottomPadding(context))),
    ];

    final content = LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 1100) {
          return Column(
            children: [
              topBar,
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 360,
                      child: ListView(
                        padding: .only(bottom: pageBottomPadding(context)),
                        children: [overview],
                      ),
                    ),
                    Expanded(
                      child: CustomScrollView(
                        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                        slivers: [
                          SliverToBoxAdapter(child: toolbar),
                          ...partSlivers,
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
        }
        return Column(
          children: [
            topBar,
            Expanded(
              child: CustomScrollView(
                keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                slivers: [
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                    sliver: SliverToBoxAdapter(child: overview),
                  ),
                  SliverToBoxAdapter(child: toolbar),
                  ...partSlivers,
                ],
              ),
            ),
          ],
        );
      },
    );

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyF, control: true): searchFocus.requestFocus,
        const SingleActivator(LogicalKeyboardKey.keyF, meta: true): searchFocus.requestFocus,
      },
      child: Focus(autofocus: true, child: content),
    );
  }
}

class _SetOverview extends ConsumerWidget {
  const _SetOverview({required this.set, required this.progress, required this.partsLoaded});

  final LegoSet set;
  final SetProgress progress;
  final bool partsLoaded;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = context.theme;
    final colors = theme.colors;
    final progressColor = AppPalette.progress(progress.fraction);

    return Surface(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              FTappable(
                semanticsLabel: 'Enlarge set image',
                onPress: set.imgUrl == null
                    ? null
                    : () => openImageViewer(
                        context,
                        imageUrl: set.imgUrl!,
                        title: '${set.setNum} · ${set.name}',
                      ),
                builder: (context, _, _) =>
                    ItemImage(url: set.imgUrl, size: 104, padding: 8, radius: 14),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      set.name,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: theme.typography.body.lg.copyWith(
                        fontWeight: FontWeight.w700,
                        color: colors.foreground,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        Pill(label: '#${set.setNum}', color: colors.primary),
                        if (set.year != null)
                          Pill(label: '${set.year}', color: colors.mutedForeground),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Text(
            'Build status',
            style: theme.typography.body.xs.copyWith(color: colors.mutedForeground),
          ),
          const SizedBox(height: 6),
          SegmentedControl<LegoSetStatus>(
            value: set.status,
            onChange: (status) async {
              try {
                await ref.read(repositoryProvider).updateSetStatus(set.id, status);
              } catch (e) {
                ref.read(saveErrorsProvider.notifier).report(e);
              }
            },
            // Labels only: the side column on wide screens is too narrow for icons as well.
            segments: [
              for (final status in LegoSetStatus.values)
                Segment(value: status, label: status.label),
            ],
          ),
          const SizedBox(height: 18),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Text(
                  partsLoaded
                      ? '${progress.totalFound} of ${progress.totalNeeded} pieces found'
                      : 'Loading parts…',
                  style: theme.typography.body.sm.copyWith(color: colors.mutedForeground),
                ),
              ),
              Text(
                '${progress.percent}%',
                style: theme.typography.body.lg.copyWith(
                  fontWeight: FontWeight.w800,
                  color: progressColor,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ProgressBar(value: progress.fraction, color: progressColor, height: 8),
          if (progress.lostLots > 0) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                const Icon(FLucideIcons.circleAlert, size: 14, color: AppPalette.lost),
                const SizedBox(width: 6),
                Text(
                  '${progress.lostLots} ${progress.lostLots == 1 ? 'part' : 'parts'} marked as lost',
                  style: theme.typography.body.xs.copyWith(color: AppPalette.lost),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _PartsToolbar extends StatelessWidget {
  const _PartsToolbar({
    required this.searchFocus,
    required this.onQueryChanged,
    required this.filter,
    required this.counts,
    required this.onFilterChanged,
    required this.sort,
    required this.onSortChanged,
  });

  final FocusNode searchFocus;
  final ValueChanged<String> onQueryChanged;
  final _PartFilter filter;
  final Map<_PartFilter, int> counts;
  final ValueChanged<_PartFilter> onFilterChanged;
  final PartSortOption sort;
  final ValueChanged<PartSortOption> onSortChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final search = FTextField(
                focusNode: searchFocus,
                hint: 'Search name, part number or color',
                control: FTextFieldControl.managed(onChange: (value) => onQueryChanged(value.text)),
                clearable: (value) => value.text.isNotEmpty,
                prefixBuilder: (context, style, variants) => FTextField.prefixIconBuilder(
                  context,
                  style,
                  variants,
                  const Icon(FLucideIcons.search),
                ),
              );
              final sortControl = SegmentedControl<PartSortOption>(
                semanticsLabel: 'Sort parts by',
                value: sort,
                onChange: onSortChanged,
                segments: const [
                  Segment(value: PartSortOption.color, label: 'Color', icon: FLucideIcons.palette),
                  Segment(value: PartSortOption.type, label: 'Type', icon: FLucideIcons.shapes),
                ],
              );
              // Stacked on narrow screens so the search field keeps a usable width.
              if (constraints.maxWidth < 520) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [search, const SizedBox(height: 10), sortControl],
                );
              }
              return Row(
                children: [
                  Expanded(child: search),
                  const SizedBox(width: 10),
                  SizedBox(width: 190, child: sortControl),
                ],
              );
            },
          ),
          const SizedBox(height: 10),
          SegmentedControl<_PartFilter>(
            scrollable: true,
            value: filter,
            onChange: onFilterChanged,
            segments: [
              for (final f in _PartFilter.values)
                Segment(value: f, label: f.label, icon: f.icon, count: counts[f]),
            ],
          ),
        ],
      ),
    );
  }
}
