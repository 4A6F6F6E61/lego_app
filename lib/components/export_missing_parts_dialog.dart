import 'package:flutter/widgets.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:lego_app/api/services/rebrickable/users_api.dart';
import 'package:lego_app/components/ui/ui.dart';
import 'package:lego_app/db/models/set_part.dart';
import 'package:lego_app/providers/db_providers.dart';
import 'package:lego_app/providers/settings.dart';
import 'package:lego_app/router.dart';
import 'package:lego_app/services/rebrickable_export.dart';
import 'package:lego_app/theme/app_theme.dart';
import 'package:url_launcher/url_launcher.dart';

/// Exports "unable to find" parts to Rebrickable. Without [parts], all lost parts of the collection are exported.
Future<void> showExportMissingParts(BuildContext context, {List<SetPart>? parts, String? defaultTitle}) {
  return showAppSheet<void>(
    context: context,
    title: 'Export missing parts',
    size: const Size(480, 560),
    maxHeightRatio: 0.9,
    builder: (_) => ExportMissingPartsDialog(initialParts: parts, defaultTitle: defaultTitle),
  );
}

class ExportMissingPartsDialog extends HookConsumerWidget {
  const ExportMissingPartsDialog({super.key, this.initialParts, this.defaultTitle});

  final List<SetPart>? initialParts;
  final String? defaultTitle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = context.theme;
    final apiKey = ref.watch(rebrickableApiKeyProvider).value;
    final userToken = ref.watch(userTokenProvider).value;
    final credentialsLoading = ref.watch(rebrickableApiKeyProvider).isLoading || ref.watch(userTokenProvider).isLoading;
    final hasCredentials = (apiKey?.isNotEmpty ?? false) && (userToken?.isNotEmpty ?? false);

    final partsAsync = initialParts != null ? AsyncData(initialParts!) : ref.watch(lostPartsProvider);

    final destination = useState(ExportDestination.lostParts);
    final clearExisting = useState(false);
    final exporting = useState(false);
    final error = useState<String?>(null);
    final result = useState<MissingPartsExportResult?>(null);
    final listName = useTextEditingController(text: defaultTitle ?? 'Missing parts - ${_today()}');

    // How many entries the Rebrickable "Lost Parts" list already has (to warn about duplicates).
    final existingLost = useFuture(
      useMemoized(() async {
        if (!hasCredentials) return null;
        try {
          final res = await userApi.getLostParts(apiKey: apiKey!, userToken: userToken!, pageSize: 1);
          return res['count'] as int? ?? 0;
        } catch (_) {
          return null;
        }
      }, [apiKey, userToken]),
    );

    if (credentialsLoading || partsAsync.isLoading) {
      return const AppDialog(
        title: 'Export missing parts',
        icon: FLucideIcons.shoppingCart,
        iconColor: AppPalette.lost,
        body: SizedBox(height: 120, child: LoadingView()),
      );
    }

    if (!hasCredentials) {
      return AppDialog(
        title: 'Rebrickable setup required',
        icon: FLucideIcons.keyRound,
        iconColor: AppPalette.warning,
        body: const Text(
          'To export parts to Rebrickable, add your Rebrickable API key and link your account in Settings first.',
        ),
        actions: [
          FButton(
            mainAxisSize: MainAxisSize.min,
            onPress: () {
              closeDialog(context);
              router.go('/settings');
            },
            child: const Text('Open settings'),
          ),
        ],
      );
    }

    if (partsAsync case AsyncError(:final error)) {
      return AppDialog(
        title: 'Export missing parts',
        body: ErrorView(error: error),
      );
    }

    final parts = partsAsync.value ?? const <SetPart>[];
    if (parts.isEmpty) {
      return AppDialog(
        title: 'No missing parts',
        icon: FLucideIcons.circleCheck,
        iconColor: AppPalette.success,
        body: const Text(
          'No parts are marked as "Unable to find". Open a part in any set and switch on "Unable to find" to export it '
          'here.',
        ),
        actions: [
          FButton(mainAxisSize: MainAxisSize.min, onPress: () => closeDialog(context), child: const Text('Got it')),
        ],
      );
    }

    if (result.value case final done?) return _ExportDone(result: done);

    final totalPieces = parts.fold(0, (sum, p) => sum + missingQuantity(p));
    final toLostParts = destination.value == ExportDestination.lostParts;

    Future<void> export() async {
      if (!toLostParts && listName.text.trim().isEmpty) {
        error.value = 'Please enter a name for the list.';
        return;
      }
      exporting.value = true;
      error.value = null;
      try {
        final res = toLostParts
            ? await exportToLostParts(
                apiKey: apiKey!,
                userToken: userToken!,
                missingParts: parts,
                clearExisting: clearExisting.value,
              )
            : await exportMissingPartsToRebrickable(
                apiKey: apiKey!,
                userToken: userToken!,
                listName: listName.text.trim(),
                missingParts: parts,
              );
        if (context.mounted) result.value = res;
      } catch (e) {
        if (context.mounted) error.value = 'Export failed: $e';
      } finally {
        if (context.mounted) exporting.value = false;
      }
    }

    return AppDialog(
      title: 'Export missing parts',
      subtitle: '$totalPieces pieces in ${parts.length} entries',
      icon: FLucideIcons.shoppingCart,
      iconColor: AppPalette.lost,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Destination', style: theme.typography.body.xs.copyWith(color: theme.colors.mutedForeground)),
          const SizedBox(height: 6),
          SegmentedControl<ExportDestination>(
            value: destination.value,
            onChange: exporting.value ? null : (value) => destination.value = value,
            segments: const [
              Segment(value: ExportDestination.lostParts, label: 'My Lost Parts', icon: FLucideIcons.circleAlert),
              Segment(value: ExportDestination.customList, label: 'New part list', icon: FLucideIcons.listTodo),
            ],
          ),
          const SizedBox(height: 16),
          if (toLostParts) ...[
            const FAlert(
              icon: Icon(FLucideIcons.info),
              title: Text('Adds the pieces to Rebrickable\'s "My Lost Parts".'),
              subtitle: Text('From there you can buy replacements via BrickLink or BrickOwl.'),
            ),
            if (existingLost.data case final count? when count > 0) ...[
              const SizedBox(height: 12),
              FAlert(
                icon: const Icon(FLucideIcons.triangleAlert),
                title: Text('Your Lost Parts list already has $count ${count == 1 ? 'entry' : 'entries'}.'),
                subtitle: const Text('Exporting again may create duplicates.'),
              ),
              const SizedBox(height: 12),
              FCheckbox(
                label: const Text('Clear the list before exporting'),
                value: clearExisting.value,
                enabled: !exporting.value,
                onChange: (value) => clearExisting.value = value,
              ),
            ],
          ] else
            FTextField(
              label: const Text('List name'),
              control: FTextFieldControl.managed(controller: listName),
              enabled: !exporting.value,
            ),
          if (error.value != null) ...[
            const SizedBox(height: 12),
            FAlert(
              variant: FAlertVariant.destructive,
              icon: const Icon(FLucideIcons.circleAlert),
              title: Text(error.value!),
            ),
          ],
          if (exporting.value) ...[
            const SizedBox(height: 16),
            const FProgress(),
            const SizedBox(height: 6),
            Text(
              toLostParts ? 'Adding parts to "My Lost Parts"…' : 'Creating the list on Rebrickable…',
              style: theme.typography.body.xs.copyWith(color: theme.colors.mutedForeground),
            ),
          ],
        ],
      ),
      actions: [
        FButton(
          variant: FButtonVariant.outline,
          mainAxisSize: MainAxisSize.min,
          onPress: exporting.value ? null : () => closeDialog(context),
          child: const Text('Cancel'),
        ),
        FButton(
          mainAxisSize: MainAxisSize.min,
          onPress: exporting.value ? null : export,
          prefix: const Icon(FLucideIcons.cloudUpload),
          child: Text(toLostParts ? 'Add to Lost Parts' : 'Create list'),
        ),
      ],
    );
  }

  static String _today() {
    final now = DateTime.now();
    return '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
  }
}

class _ExportDone extends StatelessWidget {
  const _ExportDone({required this.result});

  final MissingPartsExportResult result;

  @override
  Widget build(BuildContext context) {
    final toLostParts = result.destination == ExportDestination.lostParts;
    return AppDialog(
      title: toLostParts ? 'Added to Lost Parts' : 'Part list created',
      icon: FLucideIcons.circleCheck,
      iconColor: AppPalette.success,
      body: Text(
        toLostParts
            ? 'Added ${result.totalQuantity} pieces (${result.uniquePartsCount} unique parts) to your Rebrickable '
                  '"My Lost Parts". You can order replacements from there via BrickLink or BrickOwl.'
            : 'Created "${result.listName}" with ${result.totalQuantity} pieces (${result.uniquePartsCount} unique '
                  'parts). Open it on Rebrickable to order from BrickLink or BrickOwl.',
      ),
      actions: [
        FButton(
          variant: FButtonVariant.outline,
          mainAxisSize: MainAxisSize.min,
          onPress: () => closeDialog(context),
          child: const Text('Close'),
        ),
        FButton(
          mainAxisSize: MainAxisSize.min,
          prefix: const Icon(FLucideIcons.externalLink),
          onPress: () {
            launchUrl(Uri.parse(result.webUrl), mode: LaunchMode.externalApplication);
            closeDialog(context);
          },
          child: const Text('Open on Rebrickable'),
        ),
      ],
    );
  }
}
