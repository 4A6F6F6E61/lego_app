import 'dart:convert';
import 'dart:typed_data';

/// Suffix used for Supabase Storage manifest objects representing chunked PDFs.
const altBuildPdfManifestSuffix = '.manifest.json';

/// Files up to 45 MB are uploaded as a single PDF object (safely below Supabase Free plan's 50 MB limit).
const maxSinglePdfUploadBytes = 45 * 1024 * 1024;

/// Chunk size (20 MB) used when splitting PDFs larger than [maxSinglePdfUploadBytes].
const altBuildPdfChunkSizeBytes = 20 * 1024 * 1024;

bool isChunkedPdfStoragePath(String path) => path.endsWith(altBuildPdfManifestSuffix);

/// Splits [bytes] into contiguous views of at most [chunkSize] bytes without duplicating the underlying buffer.
List<Uint8List> splitPdfIntoChunks(Uint8List bytes, {int chunkSize = altBuildPdfChunkSizeBytes}) {
  assert(chunkSize > 0, 'chunkSize must be positive');
  if (bytes.isEmpty) return const [];
  final chunks = <Uint8List>[];
  for (var offset = 0; offset < bytes.length; offset += chunkSize) {
    final end = (offset + chunkSize).clamp(0, bytes.length);
    chunks.add(Uint8List.sublistView(bytes, offset, end));
  }
  return chunks;
}

/// Encodes a chunked-PDF manifest for storage alongside its chunk objects.
Uint8List encodePdfChunkManifest({
  required List<String> chunkPaths,
  required int totalBytes,
}) {
  final payload = {
    'version': 1,
    'content_type': 'application/pdf',
    'total_bytes': totalBytes,
    'chunks': chunkPaths,
  };
  return Uint8List.fromList(utf8.encode(jsonEncode(payload)));
}

/// Parses the ordered chunk object paths from a stored chunked-PDF manifest.
List<String> decodePdfChunkManifest(Uint8List manifestBytes) {
  final decoded = jsonDecode(utf8.decode(manifestBytes));
  if (decoded is! Map<String, dynamic>) {
    throw const FormatException('Invalid PDF manifest format.');
  }
  final rawChunks = decoded['chunks'];
  if (rawChunks is! List || rawChunks.isEmpty) {
    throw const FormatException('PDF manifest contains no chunks.');
  }
  return [for (final item in rawChunks) item.toString()];
}

/// Reassembles downloaded chunk buffers back into a single PDF byte buffer.
Uint8List reassemblePdfChunks(List<Uint8List> chunks) {
  final builder = BytesBuilder(copy: false);
  for (final chunk in chunks) {
    builder.add(chunk);
  }
  return builder.takeBytes();
}
