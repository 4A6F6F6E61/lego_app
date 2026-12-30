import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:go_router/go_router.dart';
import 'package:lego_app/components/image_viewer.dart';
import 'package:lego_app/components/ui/ui.dart';
import 'package:lego_app/db/models/set_part.dart';
import 'package:lego_app/providers/db_providers.dart';
import 'package:lego_app/providers/rebrickable_providers.dart';
import 'package:lego_app/router.dart';
import 'package:lego_app/theme/app_theme.dart';
import 'package:url_launcher/url_launcher.dart';

Future<void> showPartDetails(BuildContext context, SetPart part) {
  FocusScope.of(context).unfocus();
  return showAppSheet<void>(
    context: context,
    title: part.displayName,
    size: const Size(440, 640),
    maxHeightRatio: 0.9,
    builder: (_) => PartDetailDialog(setId: part.setId, partId: part.id, initial: part),
  );
}

/// Details of one part. Watches the live part (it used to show a stale snapshot taken when the dialog opened).
class PartDetailDialog extends ConsumerWidget {
  const PartDetailDialog({
    super.key,
    required this.setId,
    required this.partId,
    required this.initial,
  });

  final String setId;
  final int partId;
  final SetPart initial;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = context.theme;
    final colors = theme.colors;
    final part =
        ref.watch(
          setPartsNotifierProvider(setId)
              .select((parts) => parts.value?.where((p) => p.id == partId).firstOrNull),
        ) ??
        initial;
    final notifier = ref.read(setPartsNotifierProvider(setId).notifier);
    final legoColor = ref.watch(colorsProvider.select((c) => c.value?[part.colorId]));
    final fraction = part.quantityNeeded == 0 ? 0.0 : part.quantityFound / part.quantityNeeded;

    Widget row(String label, Widget value) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        children: [
          Text(label, style: theme.typography.body.sm.copyWith(color: colors.mutedForeground)),
          const Spacer(),
          value,
        ],
      ),
    );

    return AppDialog(
      title: part.displayName,
      subtitle: 'Part ${part.partNum}',
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: FTappable(
              semanticsLabel: 'Enlarge image',
              onPress: part.imgUrl == null
                  ? null
                  : () => openImageViewer(context, imageUrl: part.imgUrl!, title: part.displayName),
              builder: (context, variants, _) => Stack(
                children: [
                  ItemImage(url: part.imgUrl, size: 136, padding: 10, radius: 16),
                  if (part.imgUrl != null)
                    Positioned(
                      right: 6,
                      bottom: 6,
                      child: Icon(
                        FLucideIcons.zoomIn,
                        size: 16,
                        color: const Color(0xFF0B1220).withValues(alpha: 0.5),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          row(
            'Color',
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (legoColor != null) ...[
                  ColorDot(color: legoColor.color, size: 14),
                  const SizedBox(width: 8),
                ],
                Text(
                  legoColor?.name ?? 'Color #${part.colorId}',
                  style: theme.typography.body.sm.copyWith(fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
          const FDivider(),
          row(
            'Found',
            QuantityStepper(
              value: part.quantityFound,
              max: part.quantityNeeded,
              onChanged: (value) => notifier.updateQuantity(part.id, value),
            ),
          ),
          ProgressBar(value: fraction, color: AppPalette.progress(fraction)),
          const SizedBox(height: 6),
          Text(
            '${part.quantityFound} of ${part.quantityNeeded} found',
            textAlign: TextAlign.end,
            style: theme.typography.body.xs.copyWith(color: colors.mutedForeground),
          ),
          const SizedBox(height: 6),
          const FDivider(),
          const SizedBox(height: 6),
          FSwitch(
            label: const Text('Unable to find'),
            description: const Text('Marks the part as lost so it can be exported for ordering.'),
            value: part.isLost,
            onChange: (value) => notifier.toggleLost(part.id, value),
          ),
          const SizedBox(height: 10),
          FSwitch(
            label: const Text('Spare part'),
            description: const Text('Spares are extras and don\'t count towards completion.'),
            value: part.isSpare,
            onChange: (value) => notifier.toggleSpare(part.id, value),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FButton(
                variant: FButtonVariant.outline,
                size: FButtonSizeVariant.sm,
                mainAxisSize: MainAxisSize.min,
                prefix: const Icon(FLucideIcons.search),
                onPress: () {
                  final goRouter = GoRouter.maybeOf(context) ?? router;
                  closeDialog(context);
                  goRouter.go(
                    '/scanner?q=${Uri.encodeQueryComponent(part.partNum)}',
                    extra: Object(),
                  );
                },
                child: const Text('Lookup'),
              ),
              FButton(
                variant: FButtonVariant.ghost,
                size: FButtonSizeVariant.sm,
                mainAxisSize: MainAxisSize.min,
                prefix: const Icon(FLucideIcons.externalLink),
                onPress: () => launchUrl(
                  Uri.parse('https://rebrickable.com/parts/${Uri.encodeComponent(part.partNum)}/'),
                  mode: LaunchMode.externalApplication,
                ),
                child: const Text('Rebrickable'),
              ),
              FButton(
                variant: FButtonVariant.ghost,
                size: FButtonSizeVariant.sm,
                mainAxisSize: MainAxisSize.min,
                prefix: const Icon(FLucideIcons.externalLink),
                onPress: () => launchUrl(
                  Uri.parse(
                    'https://www.bricklink.com/v2/catalog/catalogitem.page?P=${Uri.encodeQueryComponent(part.partNum)}',
                  ),
                  mode: LaunchMode.externalApplication,
                ),
                child: const Text('BrickLink'),
              ),
            ],
          ),
        ],
      ),
      actions: [
        FButton(
          variant: FButtonVariant.outline,
          mainAxisSize: MainAxisSize.min,
          onPress: part.isFinished
              ? null
              : () {
                  notifier.updateQuantity(part.id, part.quantityNeeded);
                  closeDialog(context);
                },
          prefix: const Icon(FLucideIcons.checkCheck),
          child: const Text('Found all'),
        ),
        FButton(
          mainAxisSize: MainAxisSize.min,
          onPress: () => closeDialog(context),
          child: const Text('Done'),
        ),
      ],
    );
  }
}
