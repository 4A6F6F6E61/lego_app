import 'package:flutter/widgets.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:forui/forui.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:lego_app/components/set_card.dart';
import 'package:lego_app/components/ui/ui.dart';
import 'package:lego_app/db/models/lego_set.dart';
import 'package:lego_app/providers/db_providers.dart';
import 'package:lego_app/theme/app_theme.dart';

class SetsPage extends HookConsumerWidget {
  const SetsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final setsAsync = ref.watch(setsStreamProvider);
    final query = useState('');
    final filter = useState<LegoSetStatus?>(null); // null = all

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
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
              subtitle: '${sets.length} sets in your collection',
              query: query.value,
              onQueryChanged: (value) => query.value = value,
              filter: filter.value,
              onFilterChanged: (value) => filter.value = value,
            ),
            AsyncError(:final error) => ErrorView(
              error: error,
              title: 'Could not load your sets',
              onRetry: () => ref.invalidate(setsStreamProvider),
            ),
            _ => const LoadingView(),
          },
        ),
      ],
    );
  }
}

class _SetsContent extends StatelessWidget {
  const _SetsContent({
    required this.sets,
    required this.subtitle,
    required this.query,
    required this.onQueryChanged,
    required this.filter,
    required this.onFilterChanged,
  });

  final List<LegoSet> sets;
  final String subtitle;
  final String query;
  final ValueChanged<String> onQueryChanged;
  final LegoSetStatus? filter;
  final ValueChanged<LegoSetStatus?> onFilterChanged;

  @override
  Widget build(BuildContext context) {
    final q = query.trim().toLowerCase();
    final matching = q.isEmpty
        ? sets
        : sets.where((s) => s.name.toLowerCase().contains(q) || s.setNum.toLowerCase().contains(q)).toList();
    final byStatus = {
      for (final status in LegoSetStatus.values) status: matching.where((s) => s.status == status).toList(),
    };
    const order = [LegoSetStatus.currentlyBuilding, LegoSetStatus.backlog, LegoSetStatus.built];
    final sections = filter == null ? order : [filter!];

    return CustomScrollView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        SliverToBoxAdapter(
          child: PageHeader(
            title: 'Sets',
            subtitle: subtitle,
            actions: [
              FButton(
                variant: FButtonVariant.outline,
                mainAxisSize: MainAxisSize.min,
                prefix: const Icon(FLucideIcons.scanSearch),
                onPress: () => context.go('/scanner'),
                child: const Text('Identify part'),
              ),
            ],
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FTextField(
                  hint: 'Search by name or set number',
                  control: FTextFieldControl.managed(onChange: (value) => onQueryChanged(value.text)),
                  clearable: (value) => value.text.isNotEmpty,
                  prefixBuilder: (context, style, variants) =>
                      FTextField.prefixIconBuilder(context, style, variants, const Icon(FLucideIcons.search)),
                ),
                const SizedBox(height: 12),
                SegmentedControl<LegoSetStatus?>(
                  scrollable: MediaQuery.sizeOf(context).width < 700,
                  value: filter,
                  onChange: onFilterChanged,
                  segments: [
                    Segment(value: null, label: 'All', icon: FLucideIcons.layers, count: matching.length),
                    for (final status in order)
                      Segment(value: status, label: status.label, icon: status.icon, count: byStatus[status]!.length),
                  ],
                ),
              ],
            ),
          ),
        ),
        if (matching.isEmpty)
          const SliverFillRemaining(
            hasScrollBody: false,
            child: EmptyState(icon: FLucideIcons.searchX, title: 'No matching sets'),
          )
        else
          for (final status in sections)
            if (byStatus[status]!.isNotEmpty) ...[
              if (filter == null)
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
                  sliver: SliverToBoxAdapter(
                    child: SectionTitle(title: status.label, count: byStatus[status]!.length, color: status.color),
                  ),
                ),
              SliverPadding(
                padding: EdgeInsets.fromLTRB(20, filter == null ? 0 : 12, 20, 8),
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
        SliverPadding(padding: EdgeInsets.only(bottom: pageBottomPadding(context))),
      ],
    );
  }
}
