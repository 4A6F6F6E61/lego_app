import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:go_router/go_router.dart';
import 'package:lego_app/components/ui/ui.dart';
import 'package:lego_app/db/models/lego_set.dart';
import 'package:lego_app/providers/db_providers.dart';
import 'package:lego_app/providers/rebrickable_providers.dart';
import 'package:lego_app/theme/app_theme.dart';

/// Height of a [SetCard]; grids use it as their fixed main-axis extent.
const kSetCardHeight = 268.0;

class SetCard extends ConsumerWidget {
  const SetCard({super.key, required this.set});

  final LegoSet set;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = context.theme;
    final colors = theme.colors;
    // Only rebuilds when *this* set's progress or theme changes.
    final progress = ref.watch(setsProgressProvider.select((all) => all.value?[set.id]));
    final themeName = set.themeId == null
        ? null
        : ref.watch(themesProvider.select((all) => all.value?[set.themeId!]?.name));

    return Surface(
      padding: EdgeInsets.zero,
      clip: true,
      semanticsLabel: '${set.name}, ${set.status.label}',
      onPress: () => context.go('/sets/details/${set.id}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                ItemImage(url: set.imgUrl, padding: 18, radius: 0),
                Positioned(
                  top: 10,
                  right: 10,
                  child: Pill(label: set.status.label, icon: set.status.icon, color: set.status.color, solid: true),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  set.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.typography.body.md.copyWith(fontWeight: FontWeight.w600, color: colors.foreground),
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        ['#${set.setNum}', if (set.year != null) '${set.year}', ?themeName].join(
                          ' · ',
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.typography.body.xs.copyWith(color: colors.mutedForeground),
                      ),
                    ),
                    if (progress != null && progress.lostLots > 0) ...[
                      const SizedBox(width: 8),
                      Pill(label: '${progress.lostLots} lost', color: AppPalette.lost),
                    ],
                    const SizedBox(width: 8),
                    if (progress != null)
                      Text(
                        progress.totalNeeded == 0 ? 'No parts' : '${progress.percent}%',
                        style: theme.typography.body.xs.copyWith(
                          color: AppPalette.progress(progress.fraction),
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                ProgressBar(
                  value: progress?.fraction ?? 0,
                  color: progress == null ? colors.mutedForeground : AppPalette.progress(progress.fraction),
                  height: 5,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
