import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:lego_app/data/lego_repository.dart';
import 'package:lego_app/services/alt_build_pdf_chunking.dart';
import 'package:lego_app/services/alt_build_web_opener_stub.dart'
    if (dart.library.js_interop) 'package:lego_app/services/alt_build_web_opener_web.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

/// Downloads (into an ephemeral cache on native) and opens alt build instruction PDFs stored in Supabase Storage.
class AltBuildPdfService {
  const AltBuildPdfService();

  /// Opens the PDF at [storagePath] from Supabase Storage.
  ///
  /// On web, single-file PDFs open via a short-lived signed URL, while chunked PDFs are reassembled in memory and
  /// opened via a browser Blob URL.
  /// On native platforms, downloads (and reassembles if chunked) into the OS temp cache directory and launches via
  /// [OpenFilex].
  Future<OpenResult?> openFromStorage({
    required LegoRepository repository,
    required String storagePath,
    String? fileName,
    Directory? cacheDir,
  }) async {
    if (kIsWeb) {
      if (isChunkedPdfStoragePath(storagePath)) {
        final bytes = await repository.downloadAltBuildPdf(storagePath);
        await openPdfBytesInWebBrowser(bytes, fileName: fileName);
      } else {
        final url = await repository.createAltBuildPdfSignedUrl(storagePath);
        await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
      }
      return null;
    }

    final file = await _getOrDownloadCachedFile(
      repository: repository,
      storagePath: storagePath,
      fileName: fileName,
      cacheDir: cacheDir,
    );
    return OpenFilex.open(file.path);
  }

  /// Opens a short-lived signed URL in the external browser (only available for single-object PDFs).
  Future<bool> openInBrowser({
    required LegoRepository repository,
    required String storagePath,
  }) async {
    final url = await repository.createAltBuildPdfSignedUrl(storagePath);
    return launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  }

  Future<File> _getOrDownloadCachedFile({
    required LegoRepository repository,
    required String storagePath,
    String? fileName,
    Directory? cacheDir,
  }) async {
    final root = cacheDir ?? await getTemporaryDirectory();
    final dir = Directory('${root.path}/alt_instructions_cache');
    if (!dir.existsSync()) await dir.create(recursive: true);

    final safeKey = storagePath.replaceAll(RegExp(r'[^a-zA-Z0-9_\-]'), '_');
    final safeSuffix = (fileName ?? 'instructions.pdf')
        .replaceAll(RegExp(r'[^a-zA-Z0-9_\-.]'), '_')
        .replaceAll(RegExp(r'_+'), '_');
    final name = safeSuffix.toLowerCase().endsWith('.pdf') ? safeSuffix : '$safeSuffix.pdf';
    final file = File('${dir.path}/${safeKey}_$name');

    if (file.existsSync() && await file.length() > 0) return file;

    final bytes = await repository.downloadAltBuildPdf(storagePath);
    await file.writeAsBytes(bytes, flush: true);
    return file;
  }
}

const altBuildPdfService = AltBuildPdfService();
