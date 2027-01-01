import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:lego_app/db/models/alt_build.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Persists saved alt builds and their leftover check-off state locally per signed-in user,
/// and manages attached instruction PDF files on native platforms.
class AltBuildStore {
  const AltBuildStore();

  static const _keyPrefix = 'alt_builds_v1_';

  bool get supportsLocalPdf => !kIsWeb;

  String _storageKey(String userId) => '$_keyPrefix$userId';

  Future<List<AltBuild>> loadAll(String userId) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_storageKey(userId));
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded
          .whereType<Map>()
          .map((entry) => AltBuild.fromJson(entry.cast<String, dynamic>()))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> saveAll(String userId, List<AltBuild> builds) async {
    final prefs = await SharedPreferences.getInstance();
    final encoded = jsonEncode([for (final b in builds) b.toJson()]);
    await prefs.setString(_storageKey(userId), encoded);
  }

  Future<String> saveInstructionPdf({
    required String altBuildId,
    required Uint8List bytes,
    Directory? baseDir,
  }) async {
    if (kIsWeb) {
      throw UnsupportedError('Local instruction PDF storage is not supported on web.');
    }
    final rootDir = baseDir ?? await getApplicationDocumentsDirectory();
    final dir = Directory('${rootDir.path}/alt_instructions');
    if (!dir.existsSync()) {
      await dir.create(recursive: true);
    }
    final safeId = altBuildId.replaceAll(RegExp(r'[^a-zA-Z0-9_\-]'), '_');
    final file = File('${dir.path}/$safeId.pdf');
    await file.writeAsBytes(bytes, flush: true);
    return file.path;
  }

  Future<bool> hasInstructionPdfFile(String? path) async {
    if (kIsWeb || path == null || path.isEmpty) return false;
    try {
      final file = File(path);
      return file.existsSync() && await file.length() > 0;
    } catch (_) {
      return false;
    }
  }

  Future<void> deleteInstructionPdf(String? path) async {
    if (kIsWeb || path == null || path.isEmpty) return;
    try {
      final file = File(path);
      if (file.existsSync()) await file.delete();
    } catch (_) {}
  }

  Future<OpenResult> openInstructionPdf(String path) => OpenFilex.open(path);
}

const altBuildStore = AltBuildStore();
