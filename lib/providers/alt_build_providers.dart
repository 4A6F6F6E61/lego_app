import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lego_app/db/models/alt_build.dart';
import 'package:lego_app/providers/db_providers.dart';
import 'package:lego_app/services/alt_build_store.dart';

/// Persistence store for alt builds; overridable in tests.
final altBuildStoreProvider = Provider<AltBuildStore>((ref) => altBuildStore);

/// All saved alt builds for the signed-in user.
final altBuildsProvider = AsyncNotifierProvider<AltBuildsNotifier, List<AltBuild>>(AltBuildsNotifier.new);

/// Saved alt builds belonging to a single set, newest first.
final setAltBuildsProvider = Provider.family<List<AltBuild>, String>((ref, setId) {
  final builds = ref.watch(altBuildsProvider).value ?? const <AltBuild>[];
  return builds.where((b) => b.setId == setId).toList()
    ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
});

/// Single saved alt build by its [altBuildId].
final altBuildByIdProvider = Provider.family<AltBuild?, String>((ref, altBuildId) {
  final builds = ref.watch(altBuildsProvider).value ?? const <AltBuild>[];
  return builds.where((b) => b.id == altBuildId).firstOrNull;
});

class AltBuildsNotifier extends AsyncNotifier<List<AltBuild>> {
  static final _random = math.Random();

  @override
  Future<List<AltBuild>> build() async {
    final userId = ref.watch(currentUserIdProvider);
    if (userId == null) return const [];
    return ref.watch(altBuildStoreProvider).loadAll(userId);
  }

  String _requireUserId() {
    final userId = ref.read(currentUserIdProvider);
    if (userId == null) throw StateError('Not signed in');
    return userId;
  }

  String _generateId() {
    final ts = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
    final rand = _random.nextInt(0xFFFFFF).toRadixString(36).padLeft(5, '0');
    return 'alt_${ts}_$rand';
  }

  Future<void> _persist(String userId, List<AltBuild> next) async {
    state = AsyncData(next);
    try {
      await ref.read(altBuildStoreProvider).saveAll(userId, next);
    } catch (e) {
      ref.read(saveErrorsProvider.notifier).report(e);
      rethrow;
    }
  }

  Future<AltBuild> addAltBuild({
    required String setId,
    required String name,
    required List<AltBuildPart> parts,
    String? rebrickableUrl,
    Uint8List? instructionPdfBytes,
    String? instructionFileName,
  }) async {
    final userId = _requireUserId();
    final current = state.value ?? await future;
    final store = ref.read(altBuildStoreProvider);
    final now = DateTime.now();
    final id = _generateId();

    String? pdfPath;
    String? pdfName;
    if (instructionPdfBytes != null && instructionPdfBytes.isNotEmpty && store.supportsLocalPdf) {
      pdfPath = await store.saveInstructionPdf(altBuildId: id, bytes: instructionPdfBytes);
      pdfName = (instructionFileName?.trim().isNotEmpty ?? false) ? instructionFileName!.trim() : '$name.pdf';
    }

    final trimmedUrl = rebrickableUrl?.trim();
    final build = AltBuild(
      id: id,
      setId: setId,
      name: name.trim(),
      rebrickableUrl: (trimmedUrl != null && trimmedUrl.isNotEmpty) ? trimmedUrl : null,
      instructionPdfPath: pdfPath,
      instructionFileName: pdfName,
      parts: parts,
      createdAt: now,
      updatedAt: now,
    );

    await _persist(userId, [...current, build]);
    return build;
  }

  Future<AltBuild?> updateAltBuild({
    required String altBuildId,
    String? name,
    List<AltBuildPart>? parts,
    String? rebrickableUrl,
    bool clearRebrickableUrl = false,
    Uint8List? instructionPdfBytes,
    String? instructionFileName,
    bool clearInstructionPdf = false,
  }) async {
    final userId = _requireUserId();
    final current = state.value ?? await future;
    final existing = current.where((b) => b.id == altBuildId).firstOrNull;
    if (existing == null) return null;

    final store = ref.read(altBuildStoreProvider);
    String? nextPdfPath = existing.instructionPdfPath;
    String? nextPdfName = existing.instructionFileName;

    if (clearInstructionPdf) {
      await store.deleteInstructionPdf(existing.instructionPdfPath);
      nextPdfPath = null;
      nextPdfName = null;
    } else if (instructionPdfBytes != null && instructionPdfBytes.isNotEmpty && store.supportsLocalPdf) {
      nextPdfPath = await store.saveInstructionPdf(altBuildId: existing.id, bytes: instructionPdfBytes);
      nextPdfName = (instructionFileName?.trim().isNotEmpty ?? false)
          ? instructionFileName!.trim()
          : '${(name ?? existing.name).trim()}.pdf';
    }

    final trimmedUrl = rebrickableUrl?.trim();
    final updated = existing.copyWith(
      name: name?.trim(),
      parts: parts,
      rebrickableUrl: (trimmedUrl != null && trimmedUrl.isNotEmpty) ? trimmedUrl : null,
      clearRebrickableUrl: clearRebrickableUrl || (rebrickableUrl != null && (trimmedUrl == null || trimmedUrl.isEmpty)),
      instructionPdfPath: nextPdfPath,
      instructionFileName: nextPdfName,
      clearInstructionPdf: clearInstructionPdf,
      updatedAt: DateTime.now(),
    );

    final next = [for (final item in current) item.id == altBuildId ? updated : item];
    await _persist(userId, next);
    return updated;
  }

  Future<void> deleteAltBuild(String altBuildId) async {
    final userId = _requireUserId();
    final current = state.value ?? await future;
    final existing = current.where((b) => b.id == altBuildId).firstOrNull;
    if (existing == null) return;

    await ref.read(altBuildStoreProvider).deleteInstructionPdf(existing.instructionPdfPath);
    await _persist(userId, [for (final item in current) if (item.id != altBuildId) item]);
  }

  Future<void> setTakenQuantity({
    required String altBuildId,
    required String partKey,
    required int quantity,
    required int maxQuantity,
  }) async {
    final userId = _requireUserId();
    final current = state.value ?? await future;
    final existing = current.where((b) => b.id == altBuildId).firstOrNull;
    if (existing == null) return;

    final clamped = quantity.clamp(0, maxQuantity);
    final prev = existing.takenByKey[partKey] ?? 0;
    if (prev == clamped) return;

    final nextTaken = Map<String, int>.of(existing.takenByKey);
    if (clamped == 0) {
      nextTaken.remove(partKey);
    } else {
      nextTaken[partKey] = clamped;
    }

    final updated = existing.copyWith(takenByKey: nextTaken, updatedAt: DateTime.now());
    final next = [for (final item in current) item.id == altBuildId ? updated : item];
    await _persist(userId, next);
  }

  Future<void> markAllLeftoversTaken({
    required String altBuildId,
    required List<LeftoverPart> leftovers,
  }) async {
    final userId = _requireUserId();
    final current = state.value ?? await future;
    final existing = current.where((b) => b.id == altBuildId).firstOrNull;
    if (existing == null) return;

    final nextTaken = Map<String, int>.of(existing.takenByKey);
    for (final part in leftovers) {
      if (part.isSpare) continue;
      nextTaken[part.key] = part.quantityLeftover;
    }

    final updated = existing.copyWith(takenByKey: nextTaken, updatedAt: DateTime.now());
    final next = [for (final item in current) item.id == altBuildId ? updated : item];
    await _persist(userId, next);
  }

  Future<void> resetTaken({required String altBuildId}) async {
    final userId = _requireUserId();
    final current = state.value ?? await future;
    final existing = current.where((b) => b.id == altBuildId).firstOrNull;
    if (existing == null) return;

    final updated = existing.copyWith(takenByKey: const {}, updatedAt: DateTime.now());
    final next = [for (final item in current) item.id == altBuildId ? updated : item];
    await _persist(userId, next);
  }
}
