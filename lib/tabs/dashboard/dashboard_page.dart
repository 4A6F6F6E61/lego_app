import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:go_router/go_router.dart';
import 'package:lego_app/components/set_card.dart';
import 'package:lego_app/components/ui/ui.dart';
import 'package:lego_app/db/models/lego_set.dart';
import 'package:lego_app/db/models/set_progress.dart';
import 'package:lego_app/providers/db_providers.dart';
import 'package:lego_app/theme/app_theme.dart';

class DashboardPage extends ConsumerWidget {
  const DashboardPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final setsAsync = ref.watch(setsStreamProvider);
    final greeting = _greeting(ref.watch(accountProvider)?.name);

    return FScaffold(
      header: FHeader(title: const Text('Dashboard')),
      child: switch (setsAsync) {
        AsyncData(value: final sets) => _DashboardContent(sets: sets, greeting: greeting),
        AsyncError(:final error) => ErrorView(
          error: error,
          title: 'Could not load your collection',
          onRetry: () => ref.invalidate(setsStreamProvider),
        ),
        _ => const LoadingView(),
      },
    );
  }

  static String _greeting(String? name) {
    final hour = DateTime.now().hour;
    final part = hour < 12 ? 'morning' : (hour < 18 ? 'afternoon' : 'evening');
    final firstName = name?.split(' ').first;
    return 'Good $part${firstName == null ? '' : ', $firstName'}. Here is how your rebuilds are going.';
  }
}

class _DashboardContent extends ConsumerWidget {
  const _DashboardContent({required this.sets, required this.greeting});

  final List<LegoSet> sets;
  final String greeting;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final progress = ref.watch(setsProgressProvider).value ?? const <String, SetProgress>{};
    final count = {for (final status in LegoSetStatus.values) status: sets.where((s) => s.status == status).length};
    final building = sets.where((s) => s.status == LegoSetStatus.currentlyBuilding).toList()
      ..sort((a, b) => (progress[b.id]?.fraction ?? 0).compareTo(progress[a.id]?.fraction ?? 0));

    final lostLots = progress.values.fold(0, (sum, p) => sum + p.lostLots);

    return ListView(
      padding: .only(bottom: pageBottomPadding(context)),
      children: [
        PageDescription(greeting),
        _OverviewCard(
          builtSets: count[LegoSetStatus.built]!,
          totalSets: sets.length,
          backlogSets: count[LegoSetStatus.backlog]!,
          buildingSets: count[LegoSetStatus.currentlyBuilding]!,
          lostLots: lostLots,
        ),
        const SizedBox(height: 24),
        const SectionTitle(title: 'Quick actions'),
        ResponsiveWrap(
          minItemWidth: 230,
          children: [
            _ActionTile(
              icon: FLucideIcons.scanSearch,
              color: context.theme.colors.primary,
              title: 'Identify a part',
              subtitle: 'Photo or part number lookup',
              onPress: () => context.go('/scanner'),
            ),
            _ActionTile(
              icon: FLucideIcons.boxes,
              color: AppPalette.success,
              title: 'Browse sets',
              subtitle: 'Pick something to rebuild',
              onPress: () => context.go('/sets'),
            ),
            _ActionTile(
              icon: FLucideIcons.circleAlert,
              color: AppPalette.lost,
              title: 'Lost parts',
              subtitle: lostLots == 0
                  ? 'View & export missing pieces'
                  : '$lostLots lost ${lostLots == 1 ? 'part' : 'parts'} across sets',
              onPress: () => context.go('/sets/lost'),
            ),
            _ActionTile(
              icon: FLucideIcons.refreshCw,
              color: AppPalette.spare,
              title: 'Sync collection',
              subtitle: 'Import sets from Rebrickable',
              onPress: () => context.go('/settings'),
            ),
          ],
        ),
        const SizedBox(height: 28),
        SectionTitle(
          title: 'Continue building',
          count: building.isEmpty ? null : building.length,
          color: AppPalette.warning,
          trailing: FButton(
            variant: FButtonVariant.ghost,
            size: FButtonSizeVariant.sm,
            mainAxisSize: MainAxisSize.min,
            suffix: const Icon(FLucideIcons.arrowRight),
            onPress: () => context.go('/sets'),
            child: const Text('All sets'),
          ),
        ),
        if (building.isEmpty)
          Surface(
            child: EmptyState(
              icon: FLucideIcons.hammer,
              title: 'No active builds',
              message: 'Open a set from your backlog and set its status to "Building" to see it here.',
              action: FButton(
                variant: FButtonVariant.outline,
                mainAxisSize: MainAxisSize.min,
                onPress: () => context.go('/sets'),
                child: const Text('Pick a set'),
              ),
            ),
          )
        else
          SizedBox(
            height: kSetCardHeight,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: building.length,
              separatorBuilder: (_, _) => const SizedBox(width: 14),
              itemBuilder: (context, index) => SizedBox(width: 280, child: SetCard(set: building[index])),
            ),
          ),
      ],
    );
  }
}

class _OverviewCard extends StatelessWidget {
  const _OverviewCard({
    required this.builtSets,
    required this.totalSets,
    required this.backlogSets,
    required this.buildingSets,
    required this.lostLots,
  });

  final int builtSets;
  final int totalSets;
  final int backlogSets;
  final int buildingSets;
  final int lostLots;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final colors = theme.colors;
    final completion = totalSets == 0 ? 0.0 : builtSets / totalSets;
    final progressColor = AppPalette.progress(completion);

    return Surface(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Collection overview',
                      style: theme.typography.body.sm.copyWith(
                        color: colors.mutedForeground,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '$totalSets sets',
                      style: theme.typography.display.xl2.copyWith(
                        fontWeight: FontWeight.w800,
                        color: colors.foreground,
                      ),
                    ),
                  ],
                ),
              ),
              Pill(
                label: '${(completion * 100).round()}% complete',
                color: progressColor,
                icon: FLucideIcons.circleCheck,
              ),
            ],
          ),
          const SizedBox(height: 12),
          ProgressBar(value: completion, color: progressColor, height: 8),
          const SizedBox(height: 8),
          Text(
            totalSets == 0
                ? 'Add a set to start tracking your collection.'
                : '$builtSets of $totalSets sets fully built',
            style: theme.typography.body.xs.copyWith(color: colors.mutedForeground),
          ),
          const SizedBox(height: 16),
          ResponsiveWrap(
            minItemWidth: 112,
            spacing: 8,
            children: [
              _OverviewMetric(label: 'Backlog', value: backlogSets, icon: FLucideIcons.archive, color: AppPalette.info),
              _OverviewMetric(
                label: 'Building',
                value: buildingSets,
                icon: FLucideIcons.hammer,
                color: AppPalette.warning,
              ),
              _OverviewMetric(
                label: 'Built',
                value: builtSets,
                icon: FLucideIcons.circleCheck,
                color: AppPalette.success,
              ),
              _OverviewMetric(
                label: 'Lost lots',
                value: lostLots,
                icon: FLucideIcons.circleAlert,
                color: AppPalette.lost,
                onPress: () => context.go('/sets/lost'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _OverviewMetric extends StatelessWidget {
  const _OverviewMetric({
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
    this.onPress,
  });

  final String label;
  final int value;
  final IconData icon;
  final Color color;
  final VoidCallback? onPress;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final colors = theme.colors;

    Widget content({bool hovered = false}) => AnimatedContainer(
      duration: const Duration(milliseconds: 140),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: hovered
            ? Color.alphaBlend(color.withValues(alpha: 0.08), colors.muted)
            : colors.muted.withValues(alpha: colors.brightness == Brightness.dark ? 0.55 : 0.7),
        borderRadius: theme.style.borderRadius.md,
        border: Border.all(color: hovered ? color.withValues(alpha: 0.45) : colors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(icon, size: 14, color: color),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.typography.body.xs.copyWith(color: colors.mutedForeground),
                ),
              ),
              if (onPress != null)
                Icon(FLucideIcons.chevronRight, size: 13, color: colors.mutedForeground),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '$value',
            style: theme.typography.body.lg.copyWith(fontWeight: FontWeight.w700, color: colors.foreground),
          ),
        ],
      ),
    );

    if (onPress == null) return content();
    return FTappable(
      semanticsLabel: '$label: $value',
      onPress: onPress,
      builder: (context, variants, _) => content(hovered: variants.contains(FTappableVariant.hovered)),
    );
  }
}

class _ActionTile extends StatelessWidget {
  const _ActionTile({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.onPress,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final VoidCallback onPress;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final subtitleStyle = theme.typography.body.xs.copyWith(color: theme.colors.mutedForeground);

    return Surface(
      padding: const EdgeInsets.all(14),
      onPress: onPress,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 68),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            IconBadge(icon: icon, color: color),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.typography.body.sm.copyWith(
                      fontWeight: FontWeight.w600,
                      color: theme.colors.foreground,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(subtitle, maxLines: 2, overflow: TextOverflow.ellipsis, style: subtitleStyle),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Icon(FLucideIcons.chevronRight, size: 16, color: theme.colors.mutedForeground),
          ],
        ),
      ),
    );
  }
}
