import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:forui/forui.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:lego_app/api/models/color.dart';
import 'package:lego_app/api/services/brickognize_api.dart';
import 'package:lego_app/components/image_viewer.dart';
import 'package:lego_app/components/ui/ui.dart';
import 'package:lego_app/db/models/lego_set.dart';
import 'package:lego_app/db/models/set_part.dart';
import 'package:lego_app/providers/db_providers.dart';
import 'package:lego_app/providers/rebrickable_providers.dart';
import 'package:lego_app/services/color_matching.dart';
import 'package:lego_app/theme/app_theme.dart';
import 'package:url_launcher/url_launcher.dart';

enum _Mode { photo, lookup }

/// "Which of my sets does this loose piece belong to?" — by photo (Brickognize) or by typing a part number / name.
class ScannerPage extends HookWidget {
  const ScannerPage({super.key, this.initialQuery, this.lookupTrigger});

  /// Pre-fills Part lookup when navigating here from a part details sheet (e.g. `/scanner?q=3001`).
  final String? initialQuery;

  /// Distinct token per navigation so repeating the same [initialQuery] still switches back to lookup mode.
  final Object? lookupTrigger;

  @override
  Widget build(BuildContext context) {
    final hasInitialQuery = initialQuery?.trim().isNotEmpty ?? false;
    final mode = useState(hasInitialQuery ? _Mode.lookup : _Mode.photo);

    useEffect(() {
      if (initialQuery?.trim().isNotEmpty ?? false) {
        mode.value = _Mode.lookup;
      }
      return null;
    }, [initialQuery, lookupTrigger]);

    return FScaffold(
      header: const FHeader(title: Text('Identify')),
      child: IndexedStack(
        index: mode.value.index,
        children: [
          _PhotoMode(mode: mode.value, onModeChanged: (value) => mode.value = value),
          _LookupMode(
            mode: mode.value,
            onModeChanged: (value) => mode.value = value,
            initialQuery: initialQuery,
            lookupTrigger: lookupTrigger,
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------------------------------------------------
// Photo mode
// ---------------------------------------------------------------------------------------------------------------------

class _PhotoMode extends HookConsumerWidget {
  const _PhotoMode({required this.mode, required this.onModeChanged});

  final _Mode mode;
  final ValueChanged<_Mode> onModeChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = context.theme;
    final picker = useMemoized(ImagePicker.new);
    final scanning = useState(false);
    final error = useState<String?>(null);
    final image = useState<({Uint8List bytes, String name})?>(null);
    final prediction = useState<BrickognizePredictionResult?>(null);
    final selected = useState(0);

    Future<void> identify(Uint8List bytes, String name) async {
      scanning.value = true;
      error.value = null;
      selected.value = 0;
      try {
        final result = await brickognizeApi.predict(imageBytes: bytes, filename: name);
        prediction.value = result;
        if (result.items.isEmpty) {
          error.value = 'No LEGO piece recognized. Try a sharper photo of a single piece on a plain, contrasting background.';
        }
      } catch (e) {
        error.value = 'Identification failed: $e';
      } finally {
        if (context.mounted) scanning.value = false;
      }
    }

    Future<void> pick(ImageSource source) async {
      try {
        final file = await picker.pickImage(
          source: source,
          maxWidth: 1200,
          maxHeight: 1200,
          imageQuality: 85,
        );
        if (file == null) return;
        final bytes = await file.readAsBytes();
        image.value = (bytes: bytes, name: file.name.isEmpty ? 'piece.jpg' : file.name);
        prediction.value = null;
        await identify(bytes, image.value!.name);
      } catch (e) {
        error.value = 'Could not load the image: $e';
      }
    }

    final canUseCamera = picker.supportsImageSource(ImageSource.camera);
    final items = prediction.value?.items ?? const <BrickognizeItem>[];
    final current = selected.value < items.length ? items[selected.value] : null;
    final detectedColor = prediction.value?.colors.firstOrNull;

    final pickButtons = [
      if (canUseCamera)
        FButton(
          mainAxisSize: MainAxisSize.min,
          prefix: const Icon(FLucideIcons.camera),
          onPress: scanning.value ? null : () => pick(ImageSource.camera),
          child: const Text('Take photo'),
        ),
      FButton(
        variant: canUseCamera ? FButtonVariant.outline : FButtonVariant.primary,
        mainAxisSize: MainAxisSize.min,
        prefix: const Icon(FLucideIcons.images),
        onPress: scanning.value ? null : () => pick(ImageSource.gallery),
        child: const Text('Choose image'),
      ),
    ];

    return ListView(
      padding: .only(bottom: pageBottomPadding(context)),
      children: [
        const PageDescription('Find out which of your sets a loose piece belongs to.'),
        _ScannerModePicker(mode: mode, onChanged: onModeChanged),
        if (image.value == null)
          Surface(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: EmptyState(
              icon: FLucideIcons.scanSearch,
              color: theme.colors.primary,
              title: 'Identify a piece with Brickognize',
              message: 'Photograph a single piece, centered on a plain background, to see which of your sets need it.',
              action: Wrap(
                spacing: 10,
                runSpacing: 10,
                alignment: WrapAlignment.center,
                children: pickButtons,
              ),
            ),
          )
        else
          ScannedPhotoCard(
            imageBytes: image.value!.bytes,
            scanning: scanning.value,
            candidateCount: items.length,
            canUseCamera: canUseCamera,
            onTakePhoto: () => pick(ImageSource.camera),
            onChooseImage: () => pick(ImageSource.gallery),
          ),
        if (scanning.value) ...[const SizedBox(height: 16), const FProgress()],
        if (error.value != null) ...[
          const SizedBox(height: 16),
          FAlert(
            variant: FAlertVariant.destructive,
            icon: const Icon(FLucideIcons.circleAlert),
            title: Text(error.value!),
          ),
          if (image.value != null && !scanning.value) ...[
            const SizedBox(height: 8),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: FButton(
                variant: FButtonVariant.outline,
                size: FButtonSizeVariant.sm,
                mainAxisSize: MainAxisSize.min,
                prefix: const Icon(FLucideIcons.refreshCw),
                onPress: () => identify(image.value!.bytes, image.value!.name),
                child: const Text('Try again'),
              ),
            ),
          ],
        ],
        if (current != null) ...[
          if (items.length > 1) ...[
            const SizedBox(height: 20),
            const SectionTitle(title: 'Candidates'),
            SizedBox(
              height: 36,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: items.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (context, index) => FButton(
                  variant: index == selected.value
                      ? FButtonVariant.primary
                      : FButtonVariant.outline,
                  size: FButtonSizeVariant.sm,
                  mainAxisSize: MainAxisSize.min,
                  onPress: () => selected.value = index,
                  child: Text('${items[index].id} · ${(items[index].score * 100).toInt()}%'),
                ),
              ),
            ),
          ],
          const SizedBox(height: 16),
          _CandidateCard(item: current, detectedColor: detectedColor),
          const SizedBox(height: 24),
          SectionTitle(title: 'In your collection'),
          _Matches(query: current.id, exact: true, detectedColor: detectedColor),
        ],
      ],
    );
  }
}

class ScannedPhotoCard extends StatelessWidget {
  const ScannedPhotoCard({
    super.key,
    required this.imageBytes,
    required this.scanning,
    required this.candidateCount,
    required this.canUseCamera,
    required this.onTakePhoto,
    required this.onChooseImage,
  });

  final Uint8List imageBytes;
  final bool scanning;
  final int candidateCount;
  final bool canUseCamera;
  final VoidCallback onTakePhoto;
  final VoidCallback onChooseImage;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final statusText = scanning
        ? 'Identifying with Brickognize…'
        : candidateCount == 0
        ? 'No match'
        : '$candidateCount ${candidateCount == 1 ? 'candidate' : 'candidates'}';

    final thumbnail = ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: Image.memory(imageBytes, width: 64, height: 64, fit: BoxFit.cover),
    );

    final info = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          'Your photo',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.typography.body.sm.copyWith(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 2),
        Text(
          statusText,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: theme.typography.body.xs.copyWith(
            color: scanning ? theme.colors.primary : theme.colors.mutedForeground,
          ),
        ),
      ],
    );

    final buttons = [
      if (canUseCamera)
        FButton(
          size: FButtonSizeVariant.sm,
          mainAxisSize: MainAxisSize.min,
          prefix: const Icon(FLucideIcons.camera),
          onPress: scanning ? null : onTakePhoto,
          child: const Text('Take photo'),
        ),
      FButton(
        variant: canUseCamera ? FButtonVariant.outline : FButtonVariant.primary,
        size: FButtonSizeVariant.sm,
        mainAxisSize: MainAxisSize.min,
        prefix: const Icon(FLucideIcons.images),
        onPress: scanning ? null : onChooseImage,
        child: const Text('Choose image'),
      ),
    ];

    return Surface(
      padding: const EdgeInsets.all(12),
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth >= 560) {
            return Row(
              children: [
                thumbnail,
                const SizedBox(width: 14),
                Expanded(child: info),
                const SizedBox(width: 12),
                for (var i = 0; i < buttons.length; i++) ...[
                  if (i > 0) const SizedBox(width: 8),
                  buttons[i],
                ],
              ],
            );
          }

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  thumbnail,
                  const SizedBox(width: 14),
                  Expanded(child: info),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(spacing: 8, runSpacing: 8, children: buttons),
            ],
          );
        },
      ),
    );
  }
}

class _CandidateCard extends StatelessWidget {
  const _CandidateCard({required this.item, required this.detectedColor});

  final BrickognizeItem item;
  final BrickognizeColor? detectedColor;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final colors = theme.colors;
    final scoreColor = item.score >= 0.7
        ? AppPalette.success
        : item.score >= 0.4
        ? AppPalette.warning
        : colors.mutedForeground;

    final bricklink = item.externalSites
        .where((s) => s.name.toLowerCase().contains('bricklink'))
        .firstOrNull;
    var bricklinkUrl =
        bricklink?.url ?? 'https://www.bricklink.com/v2/catalog/catalogitem.page?P=${item.id}';
    if (detectedColor != null && detectedColor!.id.isNotEmpty) {
      bricklinkUrl = '${bricklinkUrl.split('#').first}#C=${detectedColor!.id}';
    }

    return Surface(
      borderColor: scoreColor.withValues(alpha: 0.5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FTappable(
                semanticsLabel: 'Enlarge image',
                onPress: item.imgUrl.isEmpty
                    ? null
                    : () => openImageViewer(context, imageUrl: item.imgUrl, title: item.name),
                builder: (_, _, _) => ItemImage(url: item.imgUrl, size: 88, padding: 6, radius: 12),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        Pill(label: '${(item.score * 100).toInt()}% match', color: scoreColor),
                        if (item.category?.isNotEmpty ?? false)
                          Pill(label: item.category!, color: colors.mutedForeground),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      item.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.typography.body.md.copyWith(fontWeight: FontWeight.w600),
                    ),
                    Text(
                      'Part ${item.id}',
                      style: theme.typography.body.sm.copyWith(color: colors.mutedForeground),
                    ),
                    if (detectedColor != null) ...[
                      const SizedBox(height: 6),
                      Text(
                        'Detected color: ${detectedColor!.name} (${(detectedColor!.score * 100).toInt()}%)',
                        style: theme.typography.body.xs.copyWith(color: colors.mutedForeground),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 8,
            runSpacing: 8,
            children: [
              FButton(
                variant: FButtonVariant.ghost,
                size: FButtonSizeVariant.sm,
                mainAxisSize: MainAxisSize.min,
                prefix: const Icon(FLucideIcons.externalLink),
                onPress: () =>
                    launchUrl(Uri.parse(bricklinkUrl), mode: LaunchMode.externalApplication),
                child: Text(
                  detectedColor == null ? 'BrickLink' : 'BrickLink (${detectedColor!.name})',
                ),
              ),
              for (final site in item.externalSites.where(
                (s) => s != bricklink && s.url.isNotEmpty,
              ))
                FButton(
                  variant: FButtonVariant.ghost,
                  size: FButtonSizeVariant.sm,
                  mainAxisSize: MainAxisSize.min,
                  prefix: const Icon(FLucideIcons.externalLink),
                  onPress: () =>
                      launchUrl(Uri.parse(site.url), mode: LaunchMode.externalApplication),
                  child: Text(site.name),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------------------------------------------------
// Lookup mode (new): find a part by number or name, without a photo.
// ---------------------------------------------------------------------------------------------------------------------

class _LookupMode extends HookWidget {
  const _LookupMode({
    required this.mode,
    required this.onModeChanged,
    this.initialQuery,
    this.lookupTrigger,
  });

  final _Mode mode;
  final ValueChanged<_Mode> onModeChanged;
  final String? initialQuery;
  final Object? lookupTrigger;

  @override
  Widget build(BuildContext context) {
    final seeded = initialQuery?.trim() ?? '';
    final controller = useTextEditingController(text: seeded);
    final input = useState(seeded);
    final query = useState(seeded);

    useEffect(() {
      final next = initialQuery?.trim();
      if (next != null && next.isNotEmpty) {
        controller.text = next;
        input.value = next;
        query.value = next;
      }
      return null;
    }, [initialQuery, lookupTrigger]);

    // Debounce typing so every keystroke doesn't hit the database.
    useEffect(() {
      final trimmed = input.value.trim();
      if (trimmed == query.value) return null;
      final timer = Timer(const Duration(milliseconds: 350), () => query.value = trimmed);
      return timer.cancel;
    }, [input.value]);

    return ListView(
      padding: .only(bottom: pageBottomPadding(context)),
      children: [
        const PageDescription('Find out which of your sets a loose piece belongs to.'),
        _ScannerModePicker(mode: mode, onChanged: onModeChanged),
        FTextField(
          autofocus: seeded.isEmpty,
          hint: 'e.g. 3001, 3023b or "plate 1 x 2"',
          description: const Text(
            'Part numbers are often molded on the piece itself. Searches every set in your collection.',
          ),
          control: FTextFieldControl.managed(
            controller: controller,
            onChange: (value) => input.value = value.text,
          ),
          clearable: (value) => value.text.isNotEmpty,
          prefixBuilder: (context, style, variants) => FTextField.prefixIconBuilder(
            context,
            style,
            variants,
            const Icon(FLucideIcons.search),
          ),
        ),
        const SizedBox(height: 20),
        if (query.value.length < 2)
          const EmptyState(
            icon: FLucideIcons.toyBrick,
            title: 'Look up a part',
            message: 'Type at least two characters of a part number or name.',
          )
        else
          _Matches(query: query.value, exact: false, detectedColor: null),
      ],
    );
  }
}

class _ScannerModePicker extends StatelessWidget {
  const _ScannerModePicker({required this.mode, required this.onChanged});

  final _Mode mode;
  final ValueChanged<_Mode> onChanged;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Align(
      alignment: AlignmentDirectional.centerStart,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: SegmentedControl<_Mode>(
          value: mode,
          onChange: onChanged,
          segments: const [
            Segment(value: _Mode.photo, label: 'Photo', icon: FLucideIcons.camera),
            Segment(value: _Mode.lookup, label: 'Part lookup', icon: FLucideIcons.search),
          ],
        ),
      ),
    ),
  );
}

// ---------------------------------------------------------------------------------------------------------------------
// Shared: sets containing a part
// ---------------------------------------------------------------------------------------------------------------------

class _Matches extends ConsumerWidget {
  const _Matches({required this.query, required this.exact, required this.detectedColor});

  final String query;
  final bool exact;
  final BrickognizeColor? detectedColor;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(colorsProvider).value ?? const <int, LegoColor>{};
    final provider = partLookupProvider(query, exact: exact);

    return switch (ref.watch(provider)) {
      AsyncData(value: final matches) when matches.isEmpty => EmptyState(
        icon: FLucideIcons.packageSearch,
        title: 'Not in your collection',
        message: exact
            ? 'None of your synced sets use part $query.'
            : 'No part numbers or names in your sets match "$query".',
      ),
      AsyncData(value: final matches) => _MatchList(
        matches: matches,
        colors: colors,
        detectedColor: detectedColor,
        showPartNames: !exact,
        onQuantityChanged: (part, quantity) =>
            ref.read(provider.notifier).setQuantityFound(part, quantity),
      ),
      AsyncError(:final error) => ErrorView(error: error, onRetry: () => ref.invalidate(provider)),
      _ => const Padding(padding: EdgeInsets.all(32), child: LoadingView()),
    };
  }
}

class _MatchList extends StatelessWidget {
  const _MatchList({
    required this.matches,
    required this.colors,
    required this.detectedColor,
    required this.showPartNames,
    required this.onQuantityChanged,
  });

  final List<PartSetMatch> matches;
  final Map<int, LegoColor> colors;
  final BrickognizeColor? detectedColor;
  final bool showPartNames;
  final void Function(SetPart part, int quantity) onQuantityChanged;

  bool _matchesColor(SetPart part) => colorMatchesPrediction(part.colorId, detectedColor, colors);

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;

    // Sets that still need the piece come first, then (with a photo) sets using the detected color.
    int rank(PartSetMatch m) => (m.isFullyFound ? 2 : 0) + (m.parts.any(_matchesColor) ? 0 : 1);
    final sorted = List.of(matches)
      ..sort((a, b) {
        final byRank = rank(a).compareTo(rank(b));
        return byRank != 0 ? byRank : a.set.status.sortRank.compareTo(b.set.status.sortRank);
      });
    final stillNeeded = matches.where((m) => !m.isFullyFound).length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Found in ${matches.length} ${matches.length == 1 ? 'set' : 'sets'} · still needed in $stillNeeded',
          style: theme.typography.body.xs.copyWith(color: theme.colors.mutedForeground),
        ),
        const SizedBox(height: 10),
        for (final match in sorted) ...[
          _MatchCard(
            match: match,
            colors: colors,
            isColorMatch: _matchesColor,
            showPartNames: showPartNames,
            onQuantityChanged: onQuantityChanged,
          ),
          const SizedBox(height: 12),
        ],
      ],
    );
  }
}

class _MatchCard extends StatelessWidget {
  const _MatchCard({
    required this.match,
    required this.colors,
    required this.isColorMatch,
    required this.showPartNames,
    required this.onQuantityChanged,
  });

  final PartSetMatch match;
  final Map<int, LegoColor> colors;
  final bool Function(SetPart) isColorMatch;
  final bool showPartNames;
  final void Function(SetPart part, int quantity) onQuantityChanged;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final set = match.set;
    final parts = List.of(match.parts)
      ..sort((a, b) {
        final byColor = (isColorMatch(a) ? 0 : 1).compareTo(isColorMatch(b) ? 0 : 1);
        return byColor != 0 ? byColor : a.colorId.compareTo(b.colorId);
      });
    final highlighted = parts.any(isColorMatch);

    return Surface(
      padding: const EdgeInsets.all(14),
      borderColor: highlighted ? AppPalette.success.withValues(alpha: 0.55) : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              ItemImage(url: set.imgUrl, size: 52, padding: 4),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      set.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.typography.body.sm.copyWith(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        Pill(
                          label: set.status.label,
                          icon: set.status.icon,
                          color: set.status.color,
                        ),
                        Pill(label: '#${set.setNum}', color: theme.colors.mutedForeground),
                      ],
                    ),
                  ],
                ),
              ),
              FButton.icon(
                variant: FButtonVariant.ghost,
                semanticsLabel: 'Open set',
                onPress: () => context.go('/sets/details/${set.id}'),
                child: const Icon(FLucideIcons.arrowRight),
              ),
            ],
          ),
          const SizedBox(height: 10),
          for (final part in parts) ...[
            _PartRow(
              part: part,
              color: colors[part.colorId],
              isColorMatch: isColorMatch(part),
              showName: showPartNames,
              onQuantityChanged: (quantity) => onQuantityChanged(part, quantity),
            ),
            if (part != parts.last) const SizedBox(height: 6),
          ],
        ],
      ),
    );
  }
}

class _PartRow extends StatelessWidget {
  const _PartRow({
    required this.part,
    required this.color,
    required this.isColorMatch,
    required this.showName,
    required this.onQuantityChanged,
  });

  final SetPart part;
  final LegoColor? color;
  final bool isColorMatch;
  final bool showName;
  final ValueChanged<int> onQuantityChanged;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final colors = theme.colors;
    final fraction = part.quantityNeeded == 0 ? 0.0 : part.quantityFound / part.quantityNeeded;

    return Container(
      padding: const EdgeInsets.fromLTRB(10, 8, 8, 8),
      decoration: BoxDecoration(
        color: isColorMatch
            ? AppPalette.success.withValues(alpha: 0.08)
            : colors.foreground.withValues(alpha: 0.03),
        borderRadius: theme.style.borderRadius.md,
        border: Border.all(
          color: isColorMatch ? AppPalette.success.withValues(alpha: 0.4) : colors.border,
        ),
      ),
      child: Row(
        children: [
          if (showName) ...[
            ItemImage(url: part.imgUrl, size: 40, padding: 3, radius: 8),
            const SizedBox(width: 10),
          ],
          if (color != null) ...[ColorDot(color: color!.color, size: 14), const SizedBox(width: 8)],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  showName ? part.displayName : (color?.name ?? 'Color #${part.colorId}'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.typography.body.sm.copyWith(fontWeight: FontWeight.w600),
                ),
                Text(
                  [
                    if (showName) '${color?.name ?? 'Color #${part.colorId}'} · ${part.partNum}',
                    '${part.quantityFound} of ${part.quantityNeeded} found',
                    if (part.isSpare) 'spare',
                    if (isColorMatch) 'color match',
                  ].join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.typography.body.xs.copyWith(color: AppPalette.progress(fraction)),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          QuantityStepper(
            compact: true,
            value: part.quantityFound,
            max: part.quantityNeeded,
            onChanged: onQuantityChanged,
          ),
        ],
      ),
    );
  }
}
