import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:lego_app/api/services/brickset_api.dart';
import 'package:lego_app/components/ui/ui.dart';
import 'package:lego_app/db/models/lego_set.dart';
import 'package:lego_app/providers/settings.dart';
import 'package:lego_app/services/instruction_pdf_service.dart';
import 'package:open_filex/open_filex.dart';

/// Looks up the building instructions of [set] on Brickset and opens them.
///
/// A single, already downloaded booklet opens straight away; otherwise a dialog lists the booklets and downloads them
/// with progress.
Future<void> openInstructions(BuildContext context, WidgetRef ref, LegoSet set) async {
  final key = await ref.read(bricksetApiKeyProvider.future);
  if (!context.mounted) return;
  if (key == null || key.isEmpty) {
    showAppToast(
      context,
      'Brickset API key missing',
      description: 'Add it in Settings to load instructions.',
      error: true,
    );
    return;
  }

  try {
    final instructions = await bricksetApi.getInstructions(key, set.setNum);
    if (!context.mounted) return;
    if (instructions.isEmpty) {
      showAppToast(context, 'No instructions found for ${set.setNum}');
      return;
    }

    if (instructions.length == 1 &&
        await instructionPdfService.isInstructionDownloaded(set.setNum, instructions.single)) {
      final file = await instructionPdfService.getLocalInstructionFile(set.setNum, instructions.single);
      if (context.mounted) await openInstructionPdf(context, file, instructions.single);
      return;
    }

    if (!context.mounted) return;
    await showAppSheet<void>(
      context: context,
      title: 'Instructions · ${set.setNum}',
      size: Size(460, 180.0 + 86 * instructions.length.clamp(1, 5)),
      maxHeightRatio: 0.9,
      builder: (_) => InstructionsDialog(set: set, instructions: instructions),
    );
  } catch (e) {
    if (context.mounted) showAppToast(context, 'Could not load instructions', description: '$e', error: true);
  }
}

Future<void> openInstructionPdf(BuildContext context, File file, LegoInstruction instruction) async {
  try {
    final result = await instructionPdfService.openPdfFile(file);
    if (!context.mounted || result.type == ResultType.done) return;
    if (result.type == ResultType.noAppToOpen) {
      showAppToast(
        context,
        'No PDF viewer found',
        error: true,
        actionLabel: 'Open in browser',
        onAction: () => instructionPdfService.fallbackOpenInBrowser(instruction),
      );
    } else {
      showAppToast(context, 'Could not open PDF', description: result.message, error: true);
    }
  } catch (e) {
    if (context.mounted) showAppToast(context, 'Could not open PDF', description: '$e', error: true);
  }
}

typedef _Download = ({double progress, int received, int total});

class InstructionsDialog extends HookWidget {
  const InstructionsDialog({super.key, required this.set, required this.instructions});

  final LegoSet set;
  final List<LegoInstruction> instructions;

  @override
  Widget build(BuildContext context) {
    final downloaded = useState<Set<String>>({});
    final active = useState<Map<String, _Download>>({});
    final disposed = useRef(false);

    useEffect(() {
      () async {
        final found = <String>{};
        for (final instruction in instructions) {
          if (await instructionPdfService.isInstructionDownloaded(set.setNum, instruction)) found.add(instruction.url);
        }
        if (!disposed.value) downloaded.value = found;
      }();
      return () => disposed.value = true;
    }, const []);

    Future<void> openOrDownload(LegoInstruction instruction) async {
      if (active.value.containsKey(instruction.url)) return;
      try {
        final File file;
        if (downloaded.value.contains(instruction.url)) {
          file = await instructionPdfService.getLocalInstructionFile(set.setNum, instruction);
        } else {
          active.value = {...active.value, instruction.url: (progress: -1, received: 0, total: 0)};
          file = await instructionPdfService.downloadInstruction(
            setNum: set.setNum,
            instruction: instruction,
            isCancelled: () => disposed.value,
            onProgress: (progress, received, total) {
              if (!disposed.value) {
                active.value = {
                  ...active.value,
                  instruction.url: (progress: progress, received: received, total: total),
                };
              }
            },
          );
          if (disposed.value) return;
          downloaded.value = {...downloaded.value, instruction.url};
          active.value = {...active.value}..remove(instruction.url);
        }
        if (context.mounted) await openInstructionPdf(context, file, instruction);
      } catch (e) {
        if (disposed.value) return;
        active.value = {...active.value}..remove(instruction.url);
        if (context.mounted) showAppToast(context, 'Download failed', description: '$e', error: true);
      }
    }

    return AppDialog(
      title: 'Building instructions',
      subtitle: '${set.setNum} · ${set.name}',
      icon: FLucideIcons.bookOpen,
      body: Column(
        children: [
          for (final (index, instruction) in instructions.indexed) ...[
            if (index > 0) const SizedBox(height: 10),
            _BookletTile(
              index: index,
              count: instructions.length,
              instruction: instruction,
              isDownloaded: downloaded.value.contains(instruction.url),
              download: active.value[instruction.url],
              onPress: () => openOrDownload(instruction),
            ),
          ],
        ],
      ),
    );
  }
}

class _BookletTile extends StatelessWidget {
  const _BookletTile({
    required this.index,
    required this.count,
    required this.instruction,
    required this.isDownloaded,
    required this.download,
    required this.onPress,
  });

  final int index;
  final int count;
  final LegoInstruction instruction;
  final bool isDownloaded;
  final _Download? download;
  final VoidCallback onPress;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final colors = theme.colors;
    final downloading = download != null;

    final status = switch (download) {
      (progress: final p, :final received, :final total) when total > 0 =>
        'Downloading ${(p * 100).toInt()}% · ${InstructionPdfService.formatBytes(received)} of ${InstructionPdfService.formatBytes(total)}',
      (progress: _, :final received, total: _) when received > 0 =>
        'Downloading · ${InstructionPdfService.formatBytes(received)}',
      final _? => 'Starting download…',
      null when isDownloaded => 'Booklet ${index + 1} of $count · saved on this device',
      null => 'Booklet ${index + 1} of $count',
    };

    return Surface(
      padding: const EdgeInsets.all(12),
      onPress: downloading ? null : onPress,
      borderColor: isDownloaded ? colors.primary.withValues(alpha: 0.35) : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              IconBadge(
                icon: isDownloaded ? FLucideIcons.circleCheck : FLucideIcons.fileText,
                color: isDownloaded ? colors.primary : colors.mutedForeground,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      instruction.description,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.typography.body.sm.copyWith(fontWeight: FontWeight.w600, color: colors.foreground),
                    ),
                    Text(
                      status,
                      style: theme.typography.body.xs.copyWith(
                        color: downloading || isDownloaded ? colors.primary : colors.mutedForeground,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (downloading)
                const FCircularProgress(size: FCircularProgressSizeVariant.sm)
              else
                Icon(
                  isDownloaded ? FLucideIcons.externalLink : FLucideIcons.download,
                  size: 18,
                  color: colors.mutedForeground,
                ),
            ],
          ),
          if (downloading) ...[
            const SizedBox(height: 10),
            download!.progress >= 0 ? FDeterminateProgress(value: download!.progress) : const FProgress(),
          ],
        ],
      ),
    );
  }
}
