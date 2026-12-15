import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:go_router/go_router.dart';
import 'package:lego_app/components/export_missing_parts_dialog.dart';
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
    final count = {
      for (final status in LegoSetStatus.values)
        status: sets.where((s) => s.status == status).length,
    };
    final building = sets.where((s) => s.status == LegoSetStatus.currentlyBuilding).toList()
      ..sort((a, b) => (progress[b.id]?.fraction ?? 0).compareTo(progress[a.id]?.fraction ?? 0));

    final totalNeeded = progress.values.fold(0, (sum, p) => sum + p.totalNeeded);
    final totalFound = progress.values.fold(0, (sum, p) => sum + p.totalFound);
    final lostLots = progress.values.fold(0, (sum, p) => sum + p.lostLots);

    return ListView(
      padding: .only(bottom: pageBottomPadding(context)),
      children: [
        PageDescription(greeting),
        _OverviewCard(
          builtSets: count[LegoSetStatus.built]!,
          totalSets: sets.length,
          piecesFound: totalFound,
          piecesNeeded: totalNeeded,
        ),
        const SizedBox(height: 14),
        ResponsiveWrap(
          minItemWidth: 160,
          children: [
            _StatTile(
              label: 'Total sets',
              value: sets.length,
              icon: FLucideIcons.boxes,
              color: AppPalette.info,
            ),
            _StatTile(
              label: 'Building',
              value: count[LegoSetStatus.currentlyBuilding]!,
              icon: FLucideIcons.hammer,
              color: AppPalette.warning,
            ),
            _StatTile(
              label: 'Built',
              value: count[LegoSetStatus.built]!,
              icon: FLucideIcons.circleCheck,
              color: AppPalette.success,
            ),
            _StatTile(
              label: 'Lost lots',
              value: lostLots,
              icon: FLucideIcons.circleAlert,
              color: AppPalette.lost,
            ),
          ],
        ),
        const SizedBox(height: 28),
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
              icon: FLucideIcons.shoppingCart,
              color: AppPalette.lost,
              title: 'Order missing parts',
              subtitle: 'Export to Rebrickable',
              onPress: () => showExportMissingParts(context),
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
              message:
                  'Open a set from your backlog and set its status to "Building" to see it here.',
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
              itemBuilder: (context, index) =>
                  SizedBox(width: 280, child: SetCard(set: building[index])),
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
    required this.piecesFound,
    required this.piecesNeeded,
  });

  final int builtSets;
  final int totalSets;
  final int piecesFound;
  final int piecesNeeded;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final colors = theme.colors;
    final setFraction = totalSets == 0 ? 0.0 : builtSets / totalSets;
    final pieceFraction = piecesNeeded == 0 ? 0.0 : piecesFound / piecesNeeded;

    Widget metric(String label, String value, double fraction, String caption) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: theme.typography.body.xs.copyWith(color: colors.mutedForeground)),
        const SizedBox(height: 4),
        Text(
          value,
          style: theme.typography.display.xl3.copyWith(
            fontWeight: FontWeight.w800,
            letterSpacing: -1,
            color: colors.foreground,
          ),
        ),
        const SizedBox(height: 10),
        ProgressBar(value: fraction, color: AppPalette.progress(fraction), height: 7),
        const SizedBox(height: 6),
        Text(caption, style: theme.typography.body.xs.copyWith(color: colors.mutedForeground)),
      ],
    );

    return Surface(
      padding: const EdgeInsets.all(20),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final sets = metric(
            'Sets completed',
            '${(setFraction * 100).round()}%',
            setFraction,
            totalSets == 0 ? 'No sets added yet' : '$builtSets of $totalSets sets fully built',
          );
          final pieces = metric(
            'Pieces found',
            '${(pieceFraction * 100).floor()}%',
            pieceFraction,
            '$piecesFound of $piecesNeeded pieces across all sets',
          );
          if (constraints.maxWidth < 520) {
            return Column(children: [sets, const SizedBox(height: 20), pieces]);
          }
          return Row(
            children: [
              Expanded(child: sets),
              const SizedBox(width: 32),
              Expanded(child: pieces),
            ],
          );
        },
      ),
    );
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile({
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
  });

  final String label;
  final int value;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return Surface(
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          IconBadge(icon: icon, color: color),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$value',
                  style: theme.typography.display.xl.copyWith(
                    fontWeight: FontWeight.w800,
                    color: theme.colors.foreground,
                  ),
                ),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.typography.body.xs.copyWith(color: theme.colors.mutedForeground),
                ),
              ],
            ),
          ),
        ],
      ),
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
    // Every tile reserves one title line and two subtitle lines, so all tiles have the same size no matter how
    // their text wraps (longer text is cut off with "…").
    final painter = TextPainter(
      text: TextSpan(text: 'A\nA', style: subtitleStyle),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final twoLines = painter.height;
    painter.dispose();

    return Surface(
      padding: const EdgeInsets.all(14),
      onPress: onPress,
      child: Row(
        children: [
          IconBadge(icon: icon, color: color),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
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
                SizedBox(
                  height: twoLines,
                  child: Text(
                    subtitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: subtitleStyle,
                  ),
                ),
              ],
            ),
          ),
          Icon(FLucideIcons.chevronRight, size: 16, color: theme.colors.mutedForeground),
        ],
      ),
    );
  }
}
