import 'dart:convert';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:lego_app/api/models/color.dart';
import 'package:lego_app/components/ui/ui.dart';
import 'package:lego_app/db/models/alt_build.dart';
import 'package:lego_app/db/models/lego_set.dart';
import 'package:lego_app/db/models/set_part.dart';
import 'package:lego_app/providers/alt_build_providers.dart';
import 'package:lego_app/providers/db_providers.dart';
import 'package:lego_app/providers/rebrickable_providers.dart';
import 'package:lego_app/services/alt_build_pdf_chunking.dart';
import 'package:lego_app/services/instruction_pdf_service.dart';
import 'package:lego_app/services/rebrickable_csv_parser.dart';
import 'package:lego_app/theme/app_theme.dart';
import 'package:url_launcher/url_launcher.dart';

const _csvTypeGroup = XTypeGroup(
  label: 'CSV files',
  extensions: ['csv'],
  mimeTypes: ['text/csv', 'text/comma-separated-values', 'text/plain'],
);

const _pdfTypeGroup = XTypeGroup(
  label: 'PDF instructions',
  extensions: ['pdf'],
  mimeTypes: ['application/pdf'],
);

/// Opens the dialog to import a new alt build from a Rebrickable CSV, or edit an [existing] one.
///
/// Returns the created/updated [AltBuild], or `null` if cancelled.
Future<AltBuild?> showImportAltBuildDialog(
  BuildContext context, {
  required LegoSet set,
  AltBuild? existing,
}) {
  return showAppDialog<AltBuild>(
    context: context,
    title: existing == null ? 'Import alt build' : 'Edit alt build',
    size: const Size(520, 640),
    builder: (_) => ImportAltBuildDialog(set: set, existing: existing),
  );
}

class ImportAltBuildDialog extends HookConsumerWidget {
  const ImportAltBuildDialog({
    super.key,
    required this.set,
    this.existing,
  });

  final LegoSet set;
  final AltBuild? existing;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = context.theme;
    final colors = theme.colors;
    final setParts = ref.watch(setPartsNotifierProvider(set.id)).value ?? const <SetPart>[];
    final colorsById = ref.watch(colorsProvider).value ?? const <int, LegoColor>{};

    final nameController = useTextEditingController(text: existing?.name ?? '');
    final urlController = useTextEditingController(text: existing?.rebrickableUrl ?? '');
    final pasteController = useTextEditingController();

    final parsedParts = useState<List<AltBuildPart>?>(existing?.parts);
    final csvSourceLabel = useState<String?>(
      existing == null ? null : '${existing!.parts.length} part lots imported',
    );
    final csvError = useState<String?>(null);
    final showPasteBox = useState(false);

    final pendingPdfBytes = useState<Uint8List?>(null);
    final pendingPdfName = useState<String?>(existing?.instructionFileName);
    final clearExistingPdf = useState(false);

    final saving = useState(false);
    final formName = useValueListenable(nameController).text;

    final previewDiff = useMemoized(
      () => parsedParts.value == null ? null : computeAltBuildDiffFromParts(setParts, parsedParts.value!),
      [setParts, parsedParts.value],
    );

    void applyParsedCsv(String rawText, {String? fileName}) {
      try {
        final result = parseRebrickableCsv(rawText, colorsById: colorsById);
        parsedParts.value = result.parts;
        csvError.value = null;
        csvSourceLabel.value = fileName ?? 'Pasted CSV (${result.parts.length} lots)';
        showPasteBox.value = false;

        if (fileName != null) {
          if (nameController.text.trim().isEmpty) {
            nameController.text = suggestAltBuildNameFromFileName(fileName);
          }
          if (urlController.text.trim().isEmpty) {
            final detectedUrl = detectRebrickableMocUrlFromFileName(fileName);
            if (detectedUrl != null) urlController.text = detectedUrl;
          }
        }
      } on FormatException catch (e) {
        csvError.value = e.message;
      } catch (e) {
        csvError.value = 'Could not parse CSV: $e';
      }
    }

    Future<void> pickCsvFile() async {
      try {
        final file = await openFile(acceptedTypeGroups: const [_csvTypeGroup]);
        if (file == null) return;
        final bytes = await file.readAsBytes();
        final content = utf8.decode(bytes, allowMalformed: true);
        applyParsedCsv(content, fileName: file.name);
      } catch (e) {
        csvError.value = 'Could not read file: $e';
      }
    }

    Future<void> pickPdfFile() async {
      try {
        final file = await openFile(acceptedTypeGroups: const [_pdfTypeGroup]);
        if (file == null) return;
        final bytes = await file.readAsBytes();
        if (bytes.isEmpty) {
          if (context.mounted) showAppToast(context, 'Selected PDF is empty', error: true);
          return;
        }
        pendingPdfBytes.value = bytes;
        pendingPdfName.value = file.name;
        clearExistingPdf.value = false;
      } catch (e) {
        if (context.mounted) showAppToast(context, 'Could not read PDF', description: '$e', error: true);
      }
    }

    Future<void> save() async {
      final name = nameController.text.trim();
      final parts = parsedParts.value;
      if (name.isEmpty || parts == null || parts.isEmpty) return;

      final url = urlController.text.trim();
      if (url.isNotEmpty) {
        final uri = Uri.tryParse(url);
        if (uri == null || !uri.hasScheme || (uri.scheme != 'http' && uri.scheme != 'https')) {
          showAppToast(context, 'Invalid URL', description: 'Enter a full https:// link or leave it blank.', error: true);
          return;
        }
      }

      saving.value = true;
      try {
        final notifier = ref.read(altBuildsProvider.notifier);
        final AltBuild? result;
        if (existing == null) {
          result = await notifier.addAltBuild(
            setId: set.id,
            name: name,
            parts: parts,
            rebrickableUrl: url,
            instructionPdfBytes: pendingPdfBytes.value,
            instructionFileName: pendingPdfName.value,
          );
        } else {
          result = await notifier.updateAltBuild(
            altBuildId: existing!.id,
            name: name,
            parts: parts,
            rebrickableUrl: url,
            clearRebrickableUrl: url.isEmpty,
            instructionPdfBytes: pendingPdfBytes.value,
            instructionFileName: pendingPdfName.value,
            clearInstructionPdf: clearExistingPdf.value,
          );
        }
        if (context.mounted) closeDialog(context, result);
      } catch (e) {
        saving.value = false;
        if (context.mounted) showAppToast(context, 'Could not save alt build', description: '$e', error: true);
      }
    }

    final hasPdf = !clearExistingPdf.value && (pendingPdfBytes.value != null || (existing?.hasInstructionPdf ?? false));
    final canSave = !saving.value && formName.trim().isNotEmpty && (parsedParts.value?.isNotEmpty ?? false);
    final pendingSizeLabel = pendingPdfBytes.value == null
        ? null
        : InstructionPdfService.formatBytes(pendingPdfBytes.value!.length);
    final pdfSubtitle = hasPdf
        ? [pendingPdfName.value ?? 'Uploaded PDF', ?pendingSizeLabel].join(' · ')
        : 'Upload a downloaded PDF to your account';
    final willChunkUpload = (pendingPdfBytes.value?.length ?? 0) > maxSinglePdfUploadBytes;

    return AppDialog(
      title: existing == null ? 'Import alt build' : 'Edit alt build',
      subtitle: '${set.setNum} · ${set.name}',
      icon: FLucideIcons.blocks,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Surface(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    IconBadge(
                      icon: parsedParts.value != null ? FLucideIcons.fileCheck : FLucideIcons.fileSpreadsheet,
                      color: parsedParts.value != null ? AppPalette.success : colors.primary,
                      size: 34,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Rebrickable Parts CSV',
                            style: theme.typography.body.sm.copyWith(fontWeight: FontWeight.w600),
                          ),
                          Text(
                            csvSourceLabel.value ?? 'Export from a MOC\'s Inventory tab on Rebrickable',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.typography.body.xs.copyWith(color: colors.mutedForeground),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FButton(
                      variant: parsedParts.value == null ? FButtonVariant.primary : FButtonVariant.outline,
                      size: FButtonSizeVariant.sm,
                      mainAxisSize: MainAxisSize.min,
                      prefix: const Icon(FLucideIcons.upload),
                      onPress: saving.value ? null : pickCsvFile,
                      child: Text(parsedParts.value == null ? 'Choose CSV file' : 'Replace CSV'),
                    ),
                    FButton(
                      variant: FButtonVariant.outline,
                      size: FButtonSizeVariant.sm,
                      mainAxisSize: MainAxisSize.min,
                      prefix: const Icon(FLucideIcons.clipboardPaste),
                      onPress: saving.value ? null : () => showPasteBox.value = !showPasteBox.value,
                      child: Text(showPasteBox.value ? 'Hide paste' : 'Paste CSV'),
                    ),
                    FButton(
                      variant: FButtonVariant.ghost,
                      size: FButtonSizeVariant.sm,
                      mainAxisSize: MainAxisSize.min,
                      prefix: const Icon(FLucideIcons.externalLink),
                      onPress: () => launchUrl(
                        Uri.parse(rebrickableAltBuildsUrl(set.setNum)),
                        mode: LaunchMode.externalApplication,
                      ),
                      child: const Text('Browse on Rebrickable'),
                    ),
                  ],
                ),
                if (showPasteBox.value) ...[
                  const SizedBox(height: 10),
                  FTextField.multiline(
                    control: FTextFieldControl.managed(controller: pasteController),
                    hint: 'Part,Color,Quantity,Is Spare\n3001,1,4,False',
                    minLines: 4,
                    maxLines: 6,
                  ),
                  const SizedBox(height: 8),
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: FButton(
                      size: FButtonSizeVariant.sm,
                      mainAxisSize: MainAxisSize.min,
                      onPress: () => applyParsedCsv(pasteController.text),
                      child: const Text('Parse CSV'),
                    ),
                  ),
                ],
                if (csvError.value != null) ...[
                  const SizedBox(height: 10),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(FLucideIcons.circleAlert, size: 15, color: AppPalette.lost),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          csvError.value!,
                          style: theme.typography.body.xs.copyWith(color: AppPalette.lost),
                        ),
                      ),
                    ],
                  ),
                ],
                if (previewDiff != null) ...[
                  const SizedBox(height: 10),
                  const FDivider(),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      Pill(label: '${previewDiff.totalAltBuildParts} pcs in alt build', color: colors.primary),
                      Pill(
                        label: '${previewDiff.totalLeftoverParts} leftover (${previewDiff.totalLeftoverLots} lots)',
                        color: AppPalette.success,
                      ),
                      if (previewDiff.totalLeftoverSpares > 0)
                        Pill(label: '+${previewDiff.totalLeftoverSpares} spares', color: AppPalette.spare),
                    ],
                  ),
                  if (previewDiff.totalExtraParts > 0) ...[
                    const SizedBox(height: 8),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(FLucideIcons.triangleAlert, size: 14, color: AppPalette.warning),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            '${previewDiff.totalExtraParts} ${previewDiff.totalExtraParts == 1 ? 'piece' : 'pieces'} '
                            'in this CSV exceed ${set.setNum}\'s inventory (or are not in this set).',
                            style: theme.typography.body.xs.copyWith(color: AppPalette.warning),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ],
            ),
          ),
          const SizedBox(height: 14),
          FTextField(
            label: const Text('Alt build name'),
            hint: 'e.g. Fighter Jet (MOC-12345)',
            control: FTextFieldControl.managed(controller: nameController),
            clearable: (value) => value.text.isNotEmpty,
          ),
          const SizedBox(height: 12),
          FTextField(
            label: const Text('Rebrickable link (optional)'),
            description: const Text('Quick shortcut to comments, user photos, and MOC updates.'),
            hint: 'https://rebrickable.com/mocs/MOC-...',
            control: FTextFieldControl.managed(controller: urlController),
            clearable: (value) => value.text.isNotEmpty,
          ),
          const SizedBox(height: 14),
          Surface(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                IconBadge(
                  icon: hasPdf ? FLucideIcons.fileText : FLucideIcons.bookOpen,
                  color: hasPdf ? colors.primary : colors.mutedForeground,
                  size: 32,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Instruction PDF (optional)',
                        style: theme.typography.body.sm.copyWith(fontWeight: FontWeight.w600),
                      ),
                      Text(
                        pdfSubtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.typography.body.xs.copyWith(color: colors.mutedForeground),
                      ),
                      if (saving.value && pendingPdfBytes.value != null)
                        Text(
                          willChunkUpload ? 'Uploading large PDF in chunks…' : 'Uploading PDF…',
                          style: theme.typography.body.xs.copyWith(color: colors.primary),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                FButton(
                  variant: FButtonVariant.outline,
                  size: FButtonSizeVariant.sm,
                  mainAxisSize: MainAxisSize.min,
                  onPress: saving.value ? null : pickPdfFile,
                  child: Text(hasPdf ? 'Replace' : 'Upload'),
                ),
                if (hasPdf) ...[
                  const SizedBox(width: 6),
                  FButton.icon(
                    variant: FButtonVariant.ghost,
                    size: FButtonSizeVariant.sm,
                    semanticsLabel: 'Remove PDF',
                    onPress: saving.value
                        ? null
                        : () {
                            pendingPdfBytes.value = null;
                            pendingPdfName.value = null;
                            clearExistingPdf.value = true;
                          },
                    child: const Icon(FLucideIcons.x),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
      actions: [
        FButton(
          variant: FButtonVariant.outline,
          mainAxisSize: MainAxisSize.min,
          onPress: saving.value ? null : () => closeDialog(context),
          child: const Text('Cancel'),
        ),
        FButton(
          mainAxisSize: MainAxisSize.min,
          onPress: canSave ? save : null,
          child: saving.value
              ? const FCircularProgress(size: FCircularProgressSizeVariant.sm)
              : Text(existing == null ? 'Import alt build' : 'Save changes'),
        ),
      ],
    );
  }
}
