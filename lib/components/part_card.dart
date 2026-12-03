import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:lego_app/components/ui/ui.dart';
import 'package:lego_app/db/models/set_part.dart';
import 'package:lego_app/providers/db_providers.dart';
import 'package:lego_app/providers/rebrickable_providers.dart';
import 'package:lego_app/tabs/sets/details/part_detail_dialog.dart';
import 'package:lego_app/theme/app_theme.dart';

const kPartCardHeight = 78.0;

/// Visual state of a part, from most to least important.
({Color color, String? label}) partState(SetPart part) {
  if (part.isLost) return (color: AppPalette.lost, label: 'Lost');
  if (part.isFinished) return (color: AppPalette.success, label: null);
  if (part.isSpare) return (color: AppPalette.spare, label: 'Spare');
  if (part.quantityFound > 0) return (color: AppPalette.warning, label: null);
  return (color: const Color(0x00000000), label: null);
}

class PartCard extends ConsumerWidget {
  const PartCard({super.key, required this.part});

  final SetPart part;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = context.theme;
    final colors = theme.colors;
    final legoColor = ref.watch(colorsProvider.select((c) => c.value?[part.colorId]));
    final state = partState(part);
    final tinted = state.color.a > 0;

    return Surface(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      color: tinted ? Color.alphaBlend(state.color.withValues(alpha: 0.08), colors.card) : null,
      borderColor: tinted ? state.color.withValues(alpha: 0.45) : null,
      semanticsLabel: '${part.displayName}, ${part.quantityFound} of ${part.quantityNeeded} found',
      onPress: () => showPartDetails(context, part),
      child: Row(
        children: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              ItemImage(url: part.imgUrl, size: 54, padding: 4),
              if (legoColor != null)
                Positioned(right: -3, bottom: -3, child: ColorDot(color: legoColor.color, size: 15)),
            ],
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  part.displayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.typography.body.sm.copyWith(fontWeight: FontWeight.w600, color: colors.foreground),
                ),
                const SizedBox(height: 3),
                Row(
                  children: [
                    if (state.label != null) ...[
                      Pill(label: state.label!, color: state.color),
                      const SizedBox(width: 6),
                    ],
                    Flexible(
                      child: Text(
                        [legoColor?.name, part.partNum].nonNulls.join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.typography.body.xs.copyWith(color: colors.mutedForeground),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          QuantityStepper(
            compact: true,
            value: part.quantityFound,
            max: part.quantityNeeded,
            onChanged: (value) => ref.read(setPartsNotifierProvider(part.setId).notifier).updateQuantity(part.id, value),
          ),
        ],
      ),
    );
  }
}
