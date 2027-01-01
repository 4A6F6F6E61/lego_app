import 'package:file_selector/file_selector.dart';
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
import 'package:lego_app/db/models/alt_build.dart';
import 'package:lego_app/db/models/lego_set.dart';
import 'package:lego_app/db/models/set_part.dart';
import 'package:lego_app/providers/alt_build_providers.dart';
import 'package:lego_app/providers/db_providers.dart';
import 'package:lego_app/providers/rebrickable_providers.dart';
import 'package:lego_app/providers/settings.dart';
import 'package:lego_app/router.dart';
import 'package:lego_app/services/alt_build_pdf_chunking.dart';
import 'package:lego_app/services/rebrickable_csv_parser.dart';
import 'package:lego_app/tabs/sets/details/alt_builds/alt_build_import_dialog.dart';
import 'package:lego_app/theme/app_theme.dart';
import 'package:lego_app/util.dart';
import 'package:open_filex/open_filex.dart';
import 'package:url_launcher/url_launcher.dart';

enum _LeftoverFilter {
  all('All', FLucideIcons.layers),
  remaining('Remaining', FLucideIcons.circleDashed),
  taken('Taken', FLucideIcons.circleCheck),
  spares('Spares', FLucideIcons.shapes);

  const _LeftoverFilter(this.label, this.icon);

  final String label;
  final IconData icon;

  bool matches(LeftoverPart part) => switch (this) {
    all => true,
    remaining => !part.isFinished && !part.isSpare,
    taken => part.quantityTaken > 0,
    spares => part.isSpare,
  };
}

enum _AltBuildAction { edit, markAllTaken, resetTaken, openRebrickable, delete }

const _pdfTypeGroup = XTypeGroup(
  label: 'PDF instructions',
  extensions: ['pdf'],
  mimeTypes: ['application/pdf'],
);

class AltBuildPage extends ConsumerWidget {
  const AltBuildPage({
    super.key,
    required this.setId,
    required this.altBuildId,
  });

  final String setId;
  final String altBuildId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final setAsync = ref.watch(setStreamProvider(setId));
    final altBuildsAsync = ref.watch(altBuildsProvider);
    final altBuild = ref.watch(altBuildByIdProvider(altBuildId));

    if (setAsync.isLoading || altBuildsAsync.isLoading) {
      return _AltBuildFrame(setId: setId, title: 'Alt build', child: const LoadingView());
    }

    if (setAsync.hasError) {
      return _AltBuildFrame(
        setId: setId,
        title: 'Alt build',
        child: ErrorView(
          error: setAsync.error!,
          title: 'Could not load this set',
          onRetry: () => ref.invalidate(setStreamProvider(setId)),
        ),
      );
    }

    final set = setAsync.value;
    if (set == null || altBuild == null || altBuild.setId != set.id) {
      return _AltBuildFrame(
        setId: setId,
        title: 'Alt build not found',
        child: const EmptyState(
          icon: FLucideIcons.searchX,
          title: 'Alt build not found',
          message: 'It may have been deleted or belongs to a different account.',
        ),
      );
    }

    return _AltBuildContent(set: set, altBuild: altBuild);
  }
}

class _AltBuildFrame extends StatelessWidget {
  const _AltBuildFrame({
    required this.setId,
    required this.title,
    required this.child,
  });

  final String setId;
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) => FScaffold(
    header: FHeader.nested(
      title: Text(title),
      titleAlignment: AlignmentDirectional.centerStart,
      prefixes: [
        FHeaderAction.back(
          onPress: () => context.go('/sets/details/$setId'),
          semanticsLabel: 'Back to set',
        ),
      ],
    ),
    child: child,
  );
}

class _AltBuildContent extends HookConsumerWidget {
  const _AltBuildContent({
    required this.set,
    required this.altBuild,
  });

  final LegoSet set;
  final AltBuild altBuild;

  Future<void> _openOrAttachPdf(BuildContext context, WidgetRef ref, ValueNotifier<bool> pdfBusy) async {
    if (pdfBusy.value) return;
    final pdfService = ref.read(altBuildPdfServiceProvider);
    final repo = ref.read(repositoryProvider);

    Future<void> openStoredPdf(String storagePath, String? fileName) async {
      pdfBusy.value = true;
      try {
        final result = await pdfService.openFromStorage(
          repository: repo,
          storagePath: storagePath,
          fileName: fileName,
        );
        if (!context.mounted || result == null || result.type == ResultType.done) return;
        if (result.type == ResultType.noAppToOpen) {
          final canFallbackBrowser = !isChunkedPdfStoragePath(storagePath);
          showAppToast(
            context,
            'No PDF viewer found',
            description: canFallbackBrowser ? null : 'Install a PDF viewer app to open this file.',
            error: true,
            actionLabel: canFallbackBrowser ? 'Open in browser' : null,
            onAction: canFallbackBrowser
                ? () => pdfService.openInBrowser(repository: repo, storagePath: storagePath)
                : null,
          );
        } else {
          showAppToast(
            context,
            'Could not open PDF',
            description: result.message.isEmpty ? null : result.message,
            error: true,
          );
        }
      } catch (e) {
        if (context.mounted) showAppToast(context, 'Could not open PDF', description: '$e', error: true);
      } finally {
        if (context.mounted) pdfBusy.value = false;
      }
    }

    if (altBuild.hasInstructionPdf) {
      await openStoredPdf(altBuild.instructionPdfPath!, altBuild.instructionFileName);
      return;
    }

    try {
      final file = await openFile(acceptedTypeGroups: const [_pdfTypeGroup]);
      if (file == null || !context.mounted) return;
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty) {
        if (context.mounted) showAppToast(context, 'Selected PDF is empty', error: true);
        return;
      }
      pdfBusy.value = true;
      final updated = await ref.read(altBuildsProvider.notifier).updateAltBuild(
        altBuildId: altBuild.id,
        instructionPdfBytes: bytes,
        instructionFileName: file.name,
      );
      if (!context.mounted) return;
      pdfBusy.value = false;
      showAppToast(context, 'Uploaded ${file.name}');
      if (updated?.instructionPdfPath != null) {
        await openStoredPdf(updated!.instructionPdfPath!, updated.instructionFileName);
      }
    } catch (e) {
      if (context.mounted) {
        pdfBusy.value = false;
        showAppToast(context, 'Could not upload PDF', description: '$e', error: true);
      }
    }
  }

  Future<void> _openRebrickable() async {
    final targetUrl = altBuild.hasRebrickableUrl
        ? altBuild.rebrickableUrl!
        : rebrickableAltBuildsUrl(set.setNum);
    await launchUrl(Uri.parse(targetUrl), mode: LaunchMode.externalApplication);
  }

  Future<void> _showActions(BuildContext context, WidgetRef ref, AltBuildDiff diff) async {
    final action = await showAppSheet<_AltBuildAction>(
      context: context,
      title: 'Alt build actions',
      size: const Size(440, 470),
      builder: (_) => _AltBuildActionsPanel(set: set, altBuild: altBuild),
    );
    if (action == null || !context.mounted) return;

    final notifier = ref.read(altBuildsProvider.notifier);
    switch (action) {
      case _AltBuildAction.edit:
        await showImportAltBuildDialog(context, set: set, existing: altBuild);
      case _AltBuildAction.markAllTaken:
        final ok = await confirmAction(
          context,
          title: 'Mark all leftovers taken?',
          message: 'Every non-spare leftover piece for ${altBuild.name} will be marked as taken.',
          confirmLabel: 'Mark all taken',
          icon: FLucideIcons.checkCheck,
        );
        if (ok) {
          await notifier.markAllLeftoversTaken(altBuildId: altBuild.id, leftovers: diff.leftovers);
          if (context.mounted) showAppToast(context, 'All leftover pieces marked as taken');
        }
      case _AltBuildAction.resetTaken:
        final ok = await confirmAction(
          context,
          title: 'Reset taken counts?',
          message: 'All taken counts for ${altBuild.name} will go back to zero.',
          confirmLabel: 'Reset',
          destructive: true,
          icon: FLucideIcons.rotateCcw,
        );
        if (ok) {
          await notifier.resetTaken(altBuildId: altBuild.id);
          if (context.mounted) showAppToast(context, 'Taken counts reset');
        }
      case _AltBuildAction.openRebrickable:
        await _openRebrickable();
      case _AltBuildAction.delete:
        final ok = await confirmAction(
          context,
          title: 'Delete ${altBuild.name}?',
          message: 'This removes the imported alt build, its leftover checklist progress, and any attached PDF.',
          confirmLabel: 'Delete',
          destructive: true,
          icon: FLucideIcons.trash2,
        );
        if (ok) {
          await notifier.deleteAltBuild(altBuild.id);
          if (context.mounted) {
            showAppToast(context, 'Deleted ${altBuild.name}');
            context.go('/sets/details/${set.id}');
          }
        }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final partsAsync = ref.watch(setPartsNotifierProvider(set.id));
    final sortOption = ref.watch(partSortProvider);
    final colorsById = ref.watch(colorsProvider).value ?? const <int, LegoColor>{};

    final query = useState('');
    final filter = useState(_LeftoverFilter.all);
    final pdfBusy = useState(false);
    final searchFocus = useFocusNode();

    final setParts = partsAsync.value ?? const <SetPart>[];
    final diff = useMemoized(() => computeAltBuildDiff(setParts, altBuild), [setParts, altBuild]);

    final counts = useMemoized(
      () => {for (final f in _LeftoverFilter.values) f: diff.leftovers.where(f.matches).length},
      [diff.leftovers],
    );

    final visible = useMemoized(() {
      final q = query.value.trim().toLowerCase();
      final filtered = diff.leftovers.where((part) {
        if (!filter.value.matches(part)) return false;
        if (q.isEmpty) return true;
        return part.displayName.toLowerCase().contains(q) ||
            part.partNum.toLowerCase().contains(q) ||
            (colorsById[part.colorId]?.name.toLowerCase().contains(q) ?? false);
      }).toList();
      return sortLeftoverParts(filtered, sortOption);
    }, [diff.leftovers, query.value, filter.value, sortOption, colorsById]);

    final overview = _AltBuildOverview(
      set: set,
      altBuild: altBuild,
      diff: diff,
      partsLoaded: partsAsync.hasValue,
      pdfBusy: pdfBusy.value,
      onOpenPdf: () => _openOrAttachPdf(context, ref, pdfBusy),
      onOpenRebrickable: _openRebrickable,
      onShowExtraParts: () => _showExtraPartsDialog(context, set, diff.extraParts, colorsById),
    );

    final toolbar = _LeftoversToolbar(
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
            title: 'Could not load set parts',
            onRetry: () => ref.invalidate(setPartsNotifierProvider(set.id)),
          ),
        ),
        _ when !partsAsync.hasValue => const SliverFillRemaining(hasScrollBody: false, child: LoadingView()),
        _ when visible.isEmpty => SliverFillRemaining(
          hasScrollBody: false,
          child: EmptyState(
            icon: diff.leftovers.isEmpty ? FLucideIcons.circleCheck : FLucideIcons.searchX,
            title: diff.leftovers.isEmpty ? 'No leftover pieces' : 'No leftover pieces match',
            message: diff.leftovers.isEmpty
                ? 'This alt build uses every single piece in ${set.name}.'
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
              (context, index) => _LeftoverPartCard(
                key: ValueKey(visible[index].key),
                altBuildId: altBuild.id,
                part: visible[index],
              ),
              childCount: visible.length,
            ),
          ),
        ),
      },
      SliverPadding(padding: EdgeInsets.only(bottom: pageBottomPadding(context))),
    ];

    final content = LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 1100) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 360,
                child: ListView(
                  padding: EdgeInsets.only(bottom: pageBottomPadding(context)),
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
          );
        }
        return CustomScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
              sliver: SliverToBoxAdapter(child: overview),
            ),
            SliverToBoxAdapter(child: toolbar),
            ...partSlivers,
          ],
        );
      },
    );

    return FScaffold(
      header: FHeader.nested(
        title: Text(altBuild.name),
        titleAlignment: AlignmentDirectional.centerStart,
        prefixes: [
          FHeaderAction.back(
            onPress: () => context.go('/sets/details/${set.id}'),
            semanticsLabel: 'Back to set',
          ),
        ],
        suffixes: [
          FHeaderAction(
            icon: pdfBusy.value
                ? const FCircularProgress(size: FCircularProgressSizeVariant.sm)
                : const Icon(FLucideIcons.bookOpen),
            semanticsLabel: altBuild.hasInstructionPdf ? 'Open instruction PDF' : 'Upload instruction PDF',
            onPress: pdfBusy.value ? null : () => _openOrAttachPdf(context, ref, pdfBusy),
          ),
          FHeaderAction(
            icon: const Icon(FLucideIcons.externalLink),
            semanticsLabel: 'Open on Rebrickable',
            onPress: _openRebrickable,
          ),
          FHeaderAction(
            icon: const Icon(FLucideIcons.ellipsis),
            semanticsLabel: 'Alt build actions',
            onPress: () => _showActions(context, ref, diff),
          ),
        ],
      ),
      childPad: false,
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.keyF, control: true): searchFocus.requestFocus,
          const SingleActivator(LogicalKeyboardKey.keyF, meta: true): searchFocus.requestFocus,
        },
        child: Focus(autofocus: true, child: content),
      ),
    );
  }
}

class _AltBuildOverview extends ConsumerWidget {
  const _AltBuildOverview({
    required this.set,
    required this.altBuild,
    required this.diff,
    required this.partsLoaded,
    required this.pdfBusy,
    required this.onOpenPdf,
    required this.onOpenRebrickable,
    required this.onShowExtraParts,
  });

  final LegoSet set;
  final AltBuild altBuild;
  final AltBuildDiff diff;
  final bool partsLoaded;
  final bool pdfBusy;
  final VoidCallback onOpenPdf;
  final VoidCallback onOpenRebrickable;
  final VoidCallback onShowExtraParts;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = context.theme;
    final colors = theme.colors;
    final progressColor = AppPalette.progress(diff.takenFraction);

    return Surface(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              ItemImage(url: set.imgUrl, size: 78, padding: 6, radius: 12),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      altBuild.name,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: theme.typography.body.lg.copyWith(fontWeight: FontWeight.w700, color: colors.foreground),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'From ${set.name}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.typography.body.xs.copyWith(color: colors.mutedForeground),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        Pill(label: '#${set.setNum}', color: colors.primary),
                        Pill(label: '${diff.totalAltBuildParts} used', color: colors.mutedForeground),
                        if (partsLoaded)
                          Pill(label: '${diff.totalLeftoverParts} leftover', color: AppPalette.info),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Text(
                  partsLoaded
                      ? '${diff.totalTakenParts} of ${diff.totalLeftoverParts} leftover pieces taken'
                      : 'Loading set parts…',
                  style: theme.typography.body.sm.copyWith(color: colors.mutedForeground),
                ),
              ),
              Text(
                '${diff.takenPercent}%',
                style: theme.typography.body.lg.copyWith(fontWeight: FontWeight.w800, color: progressColor),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ProgressBar(value: diff.takenFraction, color: progressColor, height: 8),
          if (partsLoaded) ...[
            const SizedBox(height: 8),
            Text(
              diff.totalLeftoverSpares > 0
                  ? '${diff.remainingParts} still left in pile · +${diff.totalLeftoverSpares} spare pieces'
                  : '${diff.remainingParts} still left in pile',
              style: theme.typography.body.xs.copyWith(color: colors.mutedForeground),
            ),
          ],
          if (partsLoaded && diff.totalExtraParts > 0) ...[
            const SizedBox(height: 12),
            FTappable(
              onPress: onShowExtraParts,
              builder: (context, _, _) => Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: AppPalette.warning.withValues(alpha: 0.1),
                  borderRadius: theme.style.borderRadius.md,
                  border: Border.all(color: AppPalette.warning.withValues(alpha: 0.35)),
                ),
                child: Row(
                  children: [
                    const Icon(FLucideIcons.triangleAlert, size: 15, color: AppPalette.warning),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '${diff.totalExtraParts} ${diff.totalExtraParts == 1 ? 'piece' : 'pieces'} in CSV not in set',
                        style: theme.typography.body.xs.copyWith(color: AppPalette.warning, fontWeight: FontWeight.w600),
                      ),
                    ),
                    const Icon(FLucideIcons.chevronRight, size: 14, color: AppPalette.warning),
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: 14),
          const FDivider(),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FButton(
                variant: altBuild.hasInstructionPdf ? FButtonVariant.primary : FButtonVariant.outline,
                size: FButtonSizeVariant.sm,
                mainAxisSize: MainAxisSize.min,
                prefix: pdfBusy
                    ? const FCircularProgress(size: FCircularProgressSizeVariant.sm)
                    : Icon(altBuild.hasInstructionPdf ? FLucideIcons.fileText : FLucideIcons.upload),
                onPress: pdfBusy ? null : onOpenPdf,
                child: Text(
                  pdfBusy
                      ? (altBuild.hasInstructionPdf ? 'Loading…' : 'Uploading…')
                      : (altBuild.hasInstructionPdf ? 'Open PDF' : 'Upload PDF'),
                ),
              ),
              FButton(
                variant: FButtonVariant.outline,
                size: FButtonSizeVariant.sm,
                mainAxisSize: MainAxisSize.min,
                prefix: const Icon(FLucideIcons.externalLink),
                onPress: onOpenRebrickable,
                child: Text(altBuild.hasRebrickableUrl ? 'Rebrickable' : 'Alt builds'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _LeftoversToolbar extends StatelessWidget {
  const _LeftoversToolbar({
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
  final _LeftoverFilter filter;
  final Map<_LeftoverFilter, int> counts;
  final ValueChanged<_LeftoverFilter> onFilterChanged;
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
                prefixBuilder: (context, style, variants) =>
                    FTextField.prefixIconBuilder(context, style, variants, const Icon(FLucideIcons.search)),
              );
              final sortControl = SegmentedControl<PartSortOption>(
                semanticsLabel: 'Sort leftover parts by',
                value: sort,
                onChange: onSortChanged,
                segments: const [
                  Segment(value: PartSortOption.color, label: 'Color', icon: FLucideIcons.palette),
                  Segment(value: PartSortOption.type, label: 'Type', icon: FLucideIcons.shapes),
                ],
              );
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
          SegmentedControl<_LeftoverFilter>(
            scrollable: true,
            value: filter,
            onChange: onFilterChanged,
            segments: [
              for (final f in _LeftoverFilter.values)
                Segment(value: f, label: f.label, icon: f.icon, count: counts[f]),
            ],
          ),
        ],
      ),
    );
  }
}

({Color color, String? label}) _leftoverPartState(LeftoverPart part) {
  if (part.isFinished) return (color: AppPalette.success, label: null);
  if (part.isLostInSet) return (color: AppPalette.lost, label: 'Lost in set');
  if (part.isSpare) return (color: AppPalette.spare, label: 'Spare');
  if (part.quantityTaken > 0) return (color: AppPalette.warning, label: null);
  return (color: const Color(0x00000000), label: null);
}

class _LeftoverPartCard extends ConsumerWidget {
  const _LeftoverPartCard({
    super.key,
    required this.altBuildId,
    required this.part,
  });

  final String altBuildId;
  final LeftoverPart part;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = context.theme;
    final colors = theme.colors;
    final legoColor = ref.watch(colorsProvider.select((c) => c.value?[part.colorId]));
    final state = _leftoverPartState(part);
    final tinted = state.color.a > 0;

    return Surface(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      color: tinted ? Color.alphaBlend(state.color.withValues(alpha: 0.08), colors.card) : null,
      borderColor: tinted ? state.color.withValues(alpha: 0.45) : null,
      semanticsLabel: '${part.displayName}, ${part.quantityTaken} of ${part.quantityLeftover} leftover taken',
      onPress: () => _showLeftoverPartDetails(context, altBuildId: altBuildId, part: part),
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
            value: part.quantityTaken,
            max: part.quantityLeftover,
            decreaseLabel: 'Decrease taken count',
            increaseLabel: 'Increase taken count',
            onChanged: (value) => ref.read(altBuildsProvider.notifier).setTakenQuantity(
              altBuildId: altBuildId,
              partKey: part.key,
              quantity: value,
              maxQuantity: part.quantityLeftover,
            ),
          ),
        ],
      ),
    );
  }
}

Future<void> _showLeftoverPartDetails(
  BuildContext context, {
  required String altBuildId,
  required LeftoverPart part,
}) {
  FocusScope.of(context).unfocus();
  return showAppSheet<void>(
    context: context,
    title: part.displayName,
    size: const Size(440, 600),
    maxHeightRatio: 0.9,
    builder: (_) => _LeftoverPartDetailDialog(altBuildId: altBuildId, initial: part),
  );
}

class _LeftoverPartDetailDialog extends ConsumerWidget {
  const _LeftoverPartDetailDialog({
    required this.altBuildId,
    required this.initial,
  });

  final String altBuildId;
  final LeftoverPart initial;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = context.theme;
    final colors = theme.colors;
    final altBuild = ref.watch(altBuildByIdProvider(altBuildId));
    final taken = altBuild?.takenFor(initial.key, initial.quantityLeftover) ?? initial.quantityTaken;
    final legoColor = ref.watch(colorsProvider.select((c) => c.value?[initial.colorId]));
    final fraction = initial.quantityLeftover == 0 ? 1.0 : taken / initial.quantityLeftover;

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
      title: initial.displayName,
      subtitle: 'Part ${initial.partNum}${initial.isSpare ? ' · Spare' : ''}',
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: FTappable(
              semanticsLabel: 'Enlarge image',
              onPress: initial.imgUrl == null
                  ? null
                  : () => openImageViewer(context, imageUrl: initial.imgUrl!, title: initial.displayName),
              builder: (context, _, _) => Stack(
                children: [
                  ItemImage(url: initial.imgUrl, size: 136, padding: 10, radius: 16),
                  if (initial.imgUrl != null)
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
                  legoColor?.name ?? 'Color #${initial.colorId}',
                  style: theme.typography.body.sm.copyWith(fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
          row('In set', Text('${initial.quantityInSet}', style: theme.typography.body.sm.copyWith(fontWeight: FontWeight.w600))),
          row('Used in alt build', Text('${initial.quantityUsed}', style: theme.typography.body.sm.copyWith(fontWeight: FontWeight.w600))),
          row('Leftover', Text('${initial.quantityLeftover}', style: theme.typography.body.sm.copyWith(fontWeight: FontWeight.w700, color: colors.primary))),
          const FDivider(),
          row(
            'Taken from leftovers',
            QuantityStepper(
              value: taken,
              max: initial.quantityLeftover,
              decreaseLabel: 'Decrease taken count',
              increaseLabel: 'Increase taken count',
              onChanged: (value) => ref.read(altBuildsProvider.notifier).setTakenQuantity(
                altBuildId: altBuildId,
                partKey: initial.key,
                quantity: value,
                maxQuantity: initial.quantityLeftover,
              ),
            ),
          ),
          ProgressBar(value: fraction, color: AppPalette.progress(fraction)),
          const SizedBox(height: 6),
          Text(
            '$taken of ${initial.quantityLeftover} taken',
            textAlign: TextAlign.end,
            style: theme.typography.body.xs.copyWith(color: colors.mutedForeground),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FButton(
                variant: taken < initial.quantityLeftover ? FButtonVariant.primary : FButtonVariant.outline,
                size: FButtonSizeVariant.sm,
                mainAxisSize: MainAxisSize.min,
                prefix: Icon(taken < initial.quantityLeftover ? FLucideIcons.checkCheck : FLucideIcons.rotateCcw),
                onPress: () => ref.read(altBuildsProvider.notifier).setTakenQuantity(
                  altBuildId: altBuildId,
                  partKey: initial.key,
                  quantity: taken < initial.quantityLeftover ? initial.quantityLeftover : 0,
                  maxQuantity: initial.quantityLeftover,
                ),
                child: Text(taken < initial.quantityLeftover ? 'Mark all taken' : 'Reset to 0'),
              ),
              FButton(
                variant: FButtonVariant.outline,
                size: FButtonSizeVariant.sm,
                mainAxisSize: MainAxisSize.min,
                prefix: const Icon(FLucideIcons.search),
                onPress: () {
                  closeDialog(context);
                  router.go(
                    Uri(path: '/scanner', queryParameters: {'q': initial.partNum}).toString(),
                    extra: Object(),
                  );
                },
                child: const Text('Find in collection'),
              ),
              FButton(
                variant: FButtonVariant.outline,
                size: FButtonSizeVariant.sm,
                mainAxisSize: MainAxisSize.min,
                prefix: const Icon(FLucideIcons.externalLink),
                onPress: () => launchUrl(
                  Uri.parse('https://rebrickable.com/parts/${Uri.encodeComponent(initial.partNum)}/'),
                  mode: LaunchMode.externalApplication,
                ),
                child: const Text('Rebrickable'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

Future<void> _showExtraPartsDialog(
  BuildContext context,
  LegoSet set,
  List<ExtraAltBuildPart> extraParts,
  Map<int, LegoColor> colorsById,
) {
  return showAppDialog<void>(
    context: context,
    title: 'Parts not in ${set.setNum}',
    size: const Size(440, 480),
    builder: (context) {
      final theme = context.theme;
      final colors = theme.colors;
      return AppDialog(
        title: 'Extra parts in CSV',
        subtitle: 'Required by the imported CSV beyond ${set.setNum}\'s inventory.',
        icon: FLucideIcons.triangleAlert,
        iconColor: AppPalette.warning,
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, extra) in extraParts.indexed) ...[
              if (i > 0) const SizedBox(height: 8),
              Surface(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                child: Row(
                  children: [
                    if (colorsById[extra.colorId] != null) ...[
                      ColorDot(color: colorsById[extra.colorId]!.color, size: 14),
                      const SizedBox(width: 10),
                    ],
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Part ${extra.partNum}',
                            style: theme.typography.body.sm.copyWith(fontWeight: FontWeight.w600),
                          ),
                          Text(
                            colorsById[extra.colorId]?.name ?? 'Color #${extra.colorId}',
                            style: theme.typography.body.xs.copyWith(color: colors.mutedForeground),
                          ),
                        ],
                      ),
                    ),
                    Pill(label: '+${extra.quantityMissing} extra', color: AppPalette.warning),
                  ],
                ),
              ),
            ],
          ],
        ),
        actions: [
          FButton(
            variant: FButtonVariant.outline,
            mainAxisSize: MainAxisSize.min,
            onPress: () => closeDialog(context),
            child: const Text('Close'),
          ),
        ],
      );
    },
  );
}

class _AltBuildActionsPanel extends StatelessWidget {
  const _AltBuildActionsPanel({
    required this.set,
    required this.altBuild,
  });

  final LegoSet set;
  final AltBuild altBuild;

  @override
  Widget build(BuildContext context) {
    FTile tile(_AltBuildAction action, IconData icon, Color color, String title, String subtitle) => FTile(
      prefix: IconBadge(icon: icon, color: color, size: 32),
      title: Text(title),
      subtitle: Text(subtitle),
      suffix: const Icon(FLucideIcons.chevronRight),
      onPress: () => closeDialog(context, action),
    );

    return AppDialog(
      title: 'Alt build actions',
      subtitle: altBuild.name,
      body: FTileGroup(
        children: [
          tile(
            _AltBuildAction.edit,
            FLucideIcons.pencil,
            AppPalette.info,
            'Edit alt build',
            'Rename, replace CSV, link or PDF',
          ),
          tile(
            _AltBuildAction.markAllTaken,
            FLucideIcons.checkCheck,
            AppPalette.success,
            'Mark all leftovers taken',
            'Sets every leftover count to complete',
          ),
          tile(
            _AltBuildAction.resetTaken,
            FLucideIcons.rotateCcw,
            AppPalette.warning,
            'Reset taken progress',
            'Start checking off leftovers from zero',
          ),
          tile(
            _AltBuildAction.openRebrickable,
            FLucideIcons.externalLink,
            AppPalette.info,
            altBuild.hasRebrickableUrl ? 'Open MOC on Rebrickable' : 'Browse alt builds on Rebrickable',
            altBuild.hasRebrickableUrl ? 'Discussions, user photos & updates' : 'All alt builds for ${set.setNum}',
          ),
          tile(
            _AltBuildAction.delete,
            FLucideIcons.trash2,
            AppPalette.lost,
            'Delete alt build',
            'Remove from this set',
          ),
        ],
      ),
    );
  }
}
