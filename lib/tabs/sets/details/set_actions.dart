import 'package:flutter/widgets.dart';
import 'package:forui/forui.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:lego_app/components/export_missing_parts_dialog.dart';
import 'package:lego_app/components/ui/ui.dart';
import 'package:lego_app/db/models/lego_set.dart';
import 'package:lego_app/providers/db_providers.dart';
import 'package:lego_app/services/rebrickable_csv_parser.dart';
import 'package:lego_app/tabs/sets/details/alt_builds/alt_build_import_dialog.dart';
import 'package:lego_app/theme/app_theme.dart';
import 'package:url_launcher/url_launcher.dart';

enum _SetAction { importAltBuild, browseAltBuilds, markAllFound, resetProgress, exportLost, openRebrickable }

/// Shows the set's actions and performs the chosen one.
///
/// The panel only *returns* the choice; follow-up dialogs are opened from the page's [context]. (Previously the next
/// dialog was opened with the context of the sheet that had just been closed.)
Future<void> showSetActions(BuildContext context, WidgetRef ref, LegoSet set) async {
  final action = await showAppSheet<_SetAction>(
    context: context,
    title: 'Set actions',
    size: const Size(440, 540),
    builder: (context) => _SetActionsPanel(set: set),
  );
  if (action == null || !context.mounted) return;

  final notifier = ref.read(setPartsNotifierProvider(set.id).notifier);

  Future<void> run(String done, Future<void> Function() task) async {
    try {
      await task();
      if (context.mounted) showAppToast(context, done);
    } catch (e) {
      if (context.mounted) showAppToast(context, 'Something went wrong', description: '$e', error: true);
    }
  }

  switch (action) {
    case _SetAction.importAltBuild:
      final created = await showImportAltBuildDialog(context, set: set);
      if (created != null && context.mounted) {
        context.go('/sets/details/${set.id}/alt-builds/${created.id}');
      }
    case _SetAction.browseAltBuilds:
      await launchUrl(
        Uri.parse(rebrickableAltBuildsUrl(set.setNum)),
        mode: LaunchMode.externalApplication,
      );
    case _SetAction.markAllFound:
      final ok = await confirmAction(
        context,
        title: 'Mark all parts as found?',
        message: 'Every part in ${set.name} will be marked as found. Parts flagged lost and spares stay unchanged.',
        confirmLabel: 'Mark all found',
        icon: FLucideIcons.checkCheck,
      );
      if (ok) await run('All parts marked as found', notifier.markAllFound);
    case _SetAction.resetProgress:
      final ok = await confirmAction(
        context,
        title: 'Reset progress?',
        message: 'All found counts in ${set.name} go back to zero. This is useful before taking the set apart again.',
        confirmLabel: 'Reset',
        destructive: true,
        icon: FLucideIcons.rotateCcw,
      );
      if (ok) await run('Progress reset', notifier.resetAllParts);
    case _SetAction.exportLost:
      final parts = ref.read(setPartsNotifierProvider(set.id)).value ?? const [];
      await showExportMissingParts(
        context,
        parts: parts.where((p) => p.isLost).toList(),
        defaultTitle: 'Missing parts - ${set.setNum} ${set.name}',
      );
    case _SetAction.openRebrickable:
      await launchUrl(
        Uri.parse('https://rebrickable.com/sets/${Uri.encodeComponent(set.setNum)}/'),
        mode: LaunchMode.externalApplication,
      );
  }
}

class _SetActionsPanel extends StatelessWidget {
  const _SetActionsPanel({required this.set});

  final LegoSet set;

  @override
  Widget build(BuildContext context) {
    FTile tile(_SetAction action, IconData icon, Color color, String title, String subtitle) => FTile(
      prefix: IconBadge(icon: icon, color: color, size: 32),
      title: Text(title),
      subtitle: Text(subtitle),
      suffix: const Icon(FLucideIcons.chevronRight),
      onPress: () => closeDialog(context, action),
    );

    return AppDialog(
      title: 'Set actions',
      subtitle: set.name,
      body: FTileGroup(
        children: [
          tile(
            _SetAction.importAltBuild,
            FLucideIcons.blocks,
            AppPalette.info,
            'Import alt build (CSV)',
            'Track leftover pieces from a Rebrickable CSV',
          ),
          tile(
            _SetAction.browseAltBuilds,
            FLucideIcons.sparkles,
            AppPalette.info,
            'Browse alt builds on Rebrickable',
            'See all alt builds, instructions & comments',
          ),
          tile(
            _SetAction.markAllFound,
            FLucideIcons.checkCheck,
            AppPalette.success,
            'Mark all parts found',
            'Sets every count to complete',
          ),
          tile(
            _SetAction.resetProgress,
            FLucideIcons.rotateCcw,
            AppPalette.warning,
            'Reset progress',
            'Start counting from zero again',
          ),
          tile(
            _SetAction.exportLost,
            FLucideIcons.shoppingCart,
            AppPalette.lost,
            'Export lost parts',
            'Order them via Rebrickable',
          ),
          tile(
            _SetAction.openRebrickable,
            FLucideIcons.externalLink,
            AppPalette.info,
            'Open on Rebrickable',
            'Inventory, alternates and MOCs',
          ),
        ],
      ),
    );
  }
}
