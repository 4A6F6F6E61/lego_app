import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lego_app/data/lego_repository.dart';
import 'package:lego_app/db/models/alt_build.dart';
import 'package:lego_app/providers/db_providers.dart';
import 'package:lego_app/services/alt_build_pdf_service.dart';

/// Helper for downloading and opening alt build PDFs from Supabase Storage; overridable in tests.
final altBuildPdfServiceProvider = Provider<AltBuildPdfService>((ref) => altBuildPdfService);

/// All saved alt builds for the signed-in user (backed by Supabase `lego_app.alt_builds`).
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
  static const _debounce = Duration(milliseconds: 350);

  final Map<String, Timer> _debounceTimers = {};
  final Map<String, ({Map<String, int> pending, Map<String, int> confirmed})> _pendingTaken = {};
  late LegoRepository _repository;

  @override
  Future<List<AltBuild>> build() async {
    final errors = ref.read(saveErrorsProvider.notifier);
    _repository = ref.watch(repositoryProvider);
    ref.onDispose(() => _flushPendingWrites(errors));
    if (ref.watch(currentUserIdProvider) == null) return const [];
    return _repository.fetchAltBuilds();
  }

  AltBuild? _find(String altBuildId) => state.value?.where((b) => b.id == altBuildId).firstOrNull;

  void _replace(AltBuild updated) {
    final current = state.value;
    if (current == null) return;
    state = AsyncData([for (final item in current) item.id == updated.id ? updated : item]);
  }

  Future<AltBuild> addAltBuild({
    required String setId,
    required String name,
    required List<AltBuildPart> parts,
    String? rebrickableUrl,
    Uint8List? instructionPdfBytes,
    String? instructionFileName,
  }) async {
    final current = state.value ?? await future;
    final created = await _repository.createAltBuild(
      setId: setId,
      name: name,
      parts: parts,
      rebrickableUrl: rebrickableUrl,
      instructionPdfBytes: instructionPdfBytes,
      instructionFileName: instructionFileName,
    );
    state = AsyncData([created, ...current]);
    return created;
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
    final current = state.value ?? await future;
    final existing = current.where((b) => b.id == altBuildId).firstOrNull;
    if (existing == null) return null;

    final updated = await _repository.updateAltBuild(
      existing: existing,
      name: name,
      parts: parts,
      rebrickableUrl: rebrickableUrl,
      clearRebrickableUrl: clearRebrickableUrl,
      instructionPdfBytes: instructionPdfBytes,
      instructionFileName: instructionFileName,
      clearInstructionPdf: clearInstructionPdf,
    );
    _replace(updated);
    return updated;
  }

  Future<void> deleteAltBuild(String altBuildId) async {
    final current = state.value ?? await future;
    final existing = current.where((b) => b.id == altBuildId).firstOrNull;
    if (existing == null) return;

    _debounceTimers.remove(altBuildId)?.cancel();
    _pendingTaken.remove(altBuildId);

    await _repository.deleteAltBuild(existing);
    state = AsyncData([for (final item in current) if (item.id != altBuildId) item]);
  }

  void setTakenQuantity({
    required String altBuildId,
    required String partKey,
    required int quantity,
    required int maxQuantity,
  }) {
    final existing = _find(altBuildId);
    if (existing == null) return;

    final clamped = quantity.clamp(0, maxQuantity);
    final prev = existing.takenByKey[partKey] ?? 0;
    if (prev == clamped) return;

    final confirmed = _pendingTaken[altBuildId]?.confirmed ?? existing.takenByKey;
    final nextTaken = Map<String, int>.of(existing.takenByKey);
    if (clamped == 0) {
      nextTaken.remove(partKey);
    } else {
      nextTaken[partKey] = clamped;
    }

    _replace(existing.copyWith(takenByKey: nextTaken, updatedAt: DateTime.now()));
    _pendingTaken[altBuildId] = (pending: nextTaken, confirmed: confirmed);

    _debounceTimers[altBuildId]?.cancel();
    _debounceTimers[altBuildId] = Timer(_debounce, () => _writeTaken(altBuildId));
  }

  Future<void> markAllLeftoversTaken({
    required String altBuildId,
    required List<LeftoverPart> leftovers,
  }) async {
    final existing = _find(altBuildId);
    if (existing == null) return;

    final nextTaken = Map<String, int>.of(existing.takenByKey);
    for (final part in leftovers) {
      if (part.isSpare) continue;
      nextTaken[part.key] = part.quantityLeftover;
    }
    await _writeTakenImmediate(existing, nextTaken);
  }

  Future<void> resetTaken({required String altBuildId}) async {
    final existing = _find(altBuildId);
    if (existing == null) return;
    await _writeTakenImmediate(existing, const {});
  }

  Future<void> _writeTakenImmediate(AltBuild existing, Map<String, int> nextTaken) async {
    final altBuildId = existing.id;
    _debounceTimers.remove(altBuildId)?.cancel();
    final confirmed = _pendingTaken.remove(altBuildId)?.confirmed ?? existing.takenByKey;

    _replace(existing.copyWith(takenByKey: nextTaken, updatedAt: DateTime.now()));
    try {
      await _repository.updateAltBuildTaken(altBuildId, nextTaken);
    } catch (e) {
      final latest = _find(altBuildId);
      if (latest != null) _replace(latest.copyWith(takenByKey: confirmed));
      ref.read(saveErrorsProvider.notifier).report(e);
      rethrow;
    }
  }

  Future<void> _writeTaken(String altBuildId) async {
    _debounceTimers.remove(altBuildId);
    final entry = _pendingTaken[altBuildId];
    if (entry == null) return;
    final errors = ref.read(saveErrorsProvider.notifier);

    try {
      await _repository.updateAltBuildTaken(altBuildId, entry.pending);
      if (_pendingTaken[altBuildId]?.pending == entry.pending) {
        _pendingTaken.remove(altBuildId);
      }
    } catch (e) {
      if (_pendingTaken[altBuildId]?.pending == entry.pending) {
        _pendingTaken.remove(altBuildId);
        if (ref.mounted) {
          final latest = _find(altBuildId);
          if (latest != null) _replace(latest.copyWith(takenByKey: entry.confirmed));
        }
      }
      errors.report(e);
    }
  }

  void _flushPendingWrites(SaveErrors errors) {
    for (final timer in _debounceTimers.values) {
      timer.cancel();
    }
    _debounceTimers.clear();
    final entries = Map<String, ({Map<String, int> pending, Map<String, int> confirmed})>.of(_pendingTaken);
    _pendingTaken.clear();

    for (final entry in entries.entries) {
      unawaited(
        _repository.updateAltBuildTaken(entry.key, entry.value.pending).catchError((Object e) {
          errors.report(e);
        }),
      );
    }
  }
}
