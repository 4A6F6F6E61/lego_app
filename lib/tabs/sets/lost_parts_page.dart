import 'package:flutter/widgets.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:forui/forui.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:lego_app/api/models/color.dart';
import 'package:lego_app/components/export_missing_parts_dialog.dart';
import 'package:lego_app/components/ui/ui.dart';
import 'package:lego_app/db/models/lego_set.dart';
import 'package:lego_app/db/models/set_part.dart';
import 'package:lego_app/providers/db_providers.dart';
import 'package:lego_app/providers/rebrickable_providers.dart';
import 'package:lego_app/services/rebrickable_export.dart';
import 'package:lego_app/tabs/sets/details/part_detail_dialog.dart';
import 'package:lego_app/theme/app_theme.dart';
import 'package:lego_app/util.dart';

/// Lists every set that has parts marked "unable to find", grouped by set with quick actions to inspect, unmark, or
/// export missing parts to Rebrickable.
class LostPartsPage extends HookConsumerWidget {
  const LostPartsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lostAsync = ref.watch(lostPartsProvider);
    final setsAsync = ref.watch(setsStreamProvider);
    final colors = ref.watch(colorsProvider).value ?? const <int, LegoColor>{};
    final query = useState('');

    final allLost = lostAsync.value ?? const <SetPart>[];

    return FScaffold(
      header: FHeader.nested(
        title: const Text('Lost parts'),
        titleAlignment: AlignmentDirectional.centerStart,
        prefixes: [
          FHeaderAction.back(
            onPress: () => context.canPop() ? context.pop() : context.go('/sets'),
            semanticsLabel: 'Back',
          ),
        ],
        suffixes: [
          if (allLost.isNotEmpty)
            FHeaderAction(
              icon: const Icon(FLucideIcons.shoppingCart),
              semanticsLabel: 'Export all lost parts',
              onPress: () => showExportMissingParts(context, parts: allLost),
            ),
        ],
      ),
      child: switch ((lostAsync, setsAsync)) {
        (AsyncError(:final error), _) => ErrorView(
          error: error,
          title: 'Could not load lost parts',
          onRetry: () => ref.invalidate(lostPartsProvider),
        ),
        (_, AsyncError(:final error)) => ErrorView(
          error: error,
          title: 'Could not load your sets',
          onRetry: () => ref.invalidate(setsStreamProvider),
        ),
        (AsyncData(value: final lostParts), AsyncData(value: final sets)) => _LostPartsContent(
          lostParts: lostParts,
          sets: sets,
          colors: colors,
          query: query.value,
          onQueryChanged: (value) => query.value = value,
          onUnmarkLost: (part) async {
            await ref.read(lostPartsProvider.notifier).unmarkLost(part);
            if (context.mounted) showAppToast(context, 'Removed from lost parts');
          },
        ),
        _ => const LoadingView(),
      },
    );
  }
}

class _LostSetGroup {
  const _LostSetGroup({required this.setId, required this.set, required this.parts});

  final String setId;
  final LegoSet? set;
  final List<SetPart> parts;

  int get totalMissingPieces => parts.fold(0, (sum, p) => sum + missingQuantity(p));
}

class _LostPartsContent extends StatelessWidget {
  const _LostPartsContent({
    required this.lostParts,
    required this.sets,
    required this.colors,
    required this.query,
    required this.onQueryChanged,
    required this.onUnmarkLost,
  });

  final List<SetPart> lostParts;
  final List<LegoSet> sets;
  final Map<int, LegoColor> colors;
  final String query;
  final ValueChanged<String> onQueryChanged;
  final Future<void> Function(SetPart part) onUnmarkLost;

  @override
  Widget build(BuildContext context) {
    if (lostParts.isEmpty) {
      return const EmptyState(
        icon: FLucideIcons.circleCheck,
        color: AppPalette.success,
        title: 'No lost parts',
        message: 'Parts you mark as "Unable to find" in any set will appear here.',
      );
    }

    final setsById = {for (final s in sets) s.id: s};
    final grouped = <String, List<SetPart>>{};
    for (final part in lostParts) {
      grouped.putIfAbsent(part.setId, () => []).add(part);
    }

    final q = query.trim().toLowerCase();
    final groups = <_LostSetGroup>[];
    for (final MapEntry(key: setId, value: parts) in grouped.entries) {
      final set = setsById[setId];
      final setMatches =
          q.isNotEmpty &&
          set != null &&
          (set.name.toLowerCase().contains(q) || set.setNum.toLowerCase().contains(q));
      final matchingParts = q.isEmpty || setMatches
          ? List.of(parts)
          : parts.where((p) {
              final colorName = colors[p.colorId]?.name.toLowerCase() ?? '';
              return p.displayName.toLowerCase().contains(q) ||
                  p.partNum.toLowerCase().contains(q) ||
                  colorName.contains(q);
            }).toList();
      if (matchingParts.isEmpty) continue;
      matchingParts.sort((a, b) {
        final byColor = a.colorId.compareTo(b.colorId);
        return byColor != 0 ? byColor : compareNatural(a.displayName, b.displayName);
      });
      groups.add(_LostSetGroup(setId: setId, set: set, parts: matchingParts));
    }

    groups.sort((a, b) {
      final rankA = a.set?.status.sortRank ?? 99;
      final rankB = b.set?.status.sortRank ?? 99;
      if (rankA != rankB) return rankA.compareTo(rankB);
      return compareNatural(a.set?.name ?? a.setId, b.set?.name ?? b.setId);
    });

    final totalPieces = lostParts.fold(0, (sum, p) => sum + missingQuantity(p));
    final totalSets = grouped.length;

    return ListView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: .only(bottom: pageBottomPadding(context)),
      children: [
        PageDescription(
          '${lostParts.length} lost ${lostParts.length == 1 ? 'part' : 'parts'} '
          '($totalPieces ${totalPieces == 1 ? 'piece' : 'pieces'}) across '
          '$totalSets ${totalSets == 1 ? 'set' : 'sets'}.',
        ),
        FTextField(
          hint: 'Search by set, part name, number or color',
          control: FTextFieldControl.managed(onChange: (value) => onQueryChanged(value.text)),
          clearable: (value) => value.text.isNotEmpty,
          prefixBuilder: (context, style, variants) => FTextField.prefixIconBuilder(
            context,
            style,
            variants,
            const Icon(FLucideIcons.search),
          ),
        ),
        const SizedBox(height: 16),
        if (groups.isEmpty)
          const EmptyState(icon: FLucideIcons.searchX, title: 'No matching lost parts')
        else
          for (final group in groups) ...[
            _LostSetCard(group: group, colors: colors, onUnmarkLost: onUnmarkLost),
            const SizedBox(height: 12),
          ],
      ],
    );
  }
}

class _LostSetCard extends StatelessWidget {
  const _LostSetCard({required this.group, required this.colors, required this.onUnmarkLost});

  final _LostSetGroup group;
  final Map<int, LegoColor> colors;
  final Future<void> Function(SetPart part) onUnmarkLost;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final set = group.set;

    return Surface(
      padding: const EdgeInsets.all(14),
      borderColor: AppPalette.lost.withValues(alpha: 0.35),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              ItemImage(url: set?.imgUrl, size: 52, padding: 4),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      set?.name ?? 'Unknown set',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.typography.body.sm.copyWith(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        if (set != null) ...[
                          Pill(label: set.status.label, icon: set.status.icon, color: set.status.color),
                          Pill(label: '#${set.setNum}', color: theme.colors.mutedForeground),
                        ],
                        Pill(
                          label: '${group.parts.length} lost (${group.totalMissingPieces} pcs)',
                          color: AppPalette.lost,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              FButton.icon(
                variant: FButtonVariant.ghost,
                semanticsLabel: 'Export lost parts for ${set?.name ?? 'set'}',
                onPress: () => showExportMissingParts(
                  context,
                  parts: group.parts,
                  defaultTitle: set == null ? null : 'Missing parts - ${set.setNum} ${set.name}',
                ),
                child: const Icon(FLucideIcons.shoppingCart),
              ),
              if (set != null)
                FButton.icon(
                  variant: FButtonVariant.ghost,
                  semanticsLabel: 'Open set',
                  onPress: () => context.go('/sets/details/${set.id}'),
                  child: const Icon(FLucideIcons.arrowRight),
                ),
            ],
          ),
          const SizedBox(height: 10),
          for (final part in group.parts) ...[
            _LostPartRow(
              part: part,
              color: colors[part.colorId],
              onUnmarkLost: () => onUnmarkLost(part),
            ),
            if (part != group.parts.last) const SizedBox(height: 6),
          ],
        ],
      ),
    );
  }
}

class _LostPartRow extends StatelessWidget {
  const _LostPartRow({required this.part, required this.color, required this.onUnmarkLost});

  final SetPart part;
  final LegoColor? color;
  final VoidCallback onUnmarkLost;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final colors = theme.colors;
    final missing = missingQuantity(part);

    return FTappable(
      semanticsLabel: '${part.displayName}, $missing missing',
      onPress: () => showPartDetails(context, part),
      builder: (context, variants, _) {
        final hovered = variants.contains(FTappableVariant.hovered);
        return AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          padding: const EdgeInsets.fromLTRB(10, 8, 6, 8),
          decoration: BoxDecoration(
            color: hovered
                ? AppPalette.lost.withValues(alpha: 0.12)
                : AppPalette.lost.withValues(alpha: 0.06),
            borderRadius: theme.style.borderRadius.md,
            border: Border.all(color: AppPalette.lost.withValues(alpha: 0.3)),
          ),
          child: Row(
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  ItemImage(url: part.imgUrl, size: 42, padding: 3, radius: 8),
                  if (color != null)
                    Positioned(right: -3, bottom: -3, child: ColorDot(color: color!.color, size: 13)),
                ],
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      part.displayName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.typography.body.sm.copyWith(fontWeight: FontWeight.w600),
                    ),
                    Text(
                      [
                        color?.name ?? 'Color #${part.colorId}',
                        part.partNum,
                        '$missing missing',
                      ].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.typography.body.xs.copyWith(color: colors.mutedForeground),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              FTooltip(
                tipBuilder: (_, _) => const Text('Mark as no longer lost'),
                child: FButton.icon(
                  variant: FButtonVariant.ghost,
                  size: FButtonSizeVariant.sm,
                  semanticsLabel: 'Mark ${part.displayName} as no longer lost',
                  onPress: onUnmarkLost,
                  child: const Icon(FLucideIcons.circleCheck),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
