import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lego_app/data/lego_repository.dart';
import 'package:lego_app/db/db.dart';
import 'dart:typed_data';

import 'package:lego_app/db/models/lego_set.dart';
import 'package:lego_app/db/models/profile.dart';
import 'package:lego_app/db/models/set_part.dart';
import 'package:lego_app/db/models/set_progress.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show User;

part 'db_providers.g.dart';

/// The data access layer; overridden with a fake in tests.
@Riverpod(keepAlive: true)
LegoRepository repository(Ref ref) => legoRepository;

// -------------------------------------------------------------------------------------------------------------------
// Auth
// -------------------------------------------------------------------------------------------------------------------

/// The signed-in Supabase user. Data providers watch [currentUserIdProvider] so that signing out or switching accounts
/// rebuilds them, instead of showing the previous account's cached data.
@Riverpod(keepAlive: true)
Stream<User?> currentUser(Ref ref) async* {
  yield auth.currentUser;
  yield* auth.onAuthStateChange.map((event) => event.session?.user);
}

@Riverpod(keepAlive: true)
String? currentUserId(Ref ref) => ref.watch(currentUserProvider).value?.id ?? auth.currentUser?.id;

// -------------------------------------------------------------------------------------------------------------------
// Profile
// -------------------------------------------------------------------------------------------------------------------

/// The signed-in user's shared profile (name, username, avatar). Null when signed out or when the backend doesn't
/// have profiles yet.
@Riverpod(keepAlive: true)
class CurrentProfile extends _$CurrentProfile {
  @override
  Future<Profile?> build() async {
    if (ref.watch(currentUserIdProvider) == null) return null;
    return ref.watch(repositoryProvider).fetchProfile();
  }

  Future<void> updateDetails({required String? displayName, required String? username}) async =>
      state = AsyncData(await ref.read(repositoryProvider).updateProfile(displayName: displayName, username: username));

  Future<void> setAvatar(Uint8List bytes, {required String extension}) async =>
      state = AsyncData(await ref.read(repositoryProvider).uploadAvatar(bytes, extension: extension));

  Future<void> removeAvatar() async => state = AsyncData(await ref.read(repositoryProvider).removeAvatar());
}

/// What the UI shows for the signed-in user, with fallbacks when the profile is empty.
class AccountInfo {
  const AccountInfo({required this.name, required this.email, required this.avatarUrl, required this.profile});

  final String name;
  final String? email;
  final String? avatarUrl;
  final Profile? profile;

  String get initials => Profile.initials(name);

  String? get username => profile?.username;
}

@Riverpod(keepAlive: true)
AccountInfo? account(Ref ref) {
  final user = ref.watch(currentUserProvider).value;
  if (user == null) return null;
  final profile = ref.watch(currentProfileProvider).value;
  return AccountInfo(
    name: profile?.nameOr(user.email) ?? Profile.fallbackName(user.email),
    email: user.email,
    avatarUrl: profile?.avatarUrl,
    profile: profile,
  );
}

// -------------------------------------------------------------------------------------------------------------------
// Save errors
// -------------------------------------------------------------------------------------------------------------------

/// A failed background write, surfaced to the user as a toast by the app shell.
class SaveError {
  SaveError(this.message);
  final String message;
}

/// Optimistic updates are applied locally first; when the matching database write fails the change is reverted and
/// the error is published here (previously these failures were silently swallowed).
@Riverpod(keepAlive: true)
class SaveErrors extends _$SaveErrors {
  @override
  SaveError? build() => null;

  void report(Object error) => state = SaveError('Could not save your change: $error');
}

// -------------------------------------------------------------------------------------------------------------------
// Sets
// -------------------------------------------------------------------------------------------------------------------

@riverpod
Stream<List<LegoSet>> setsStream(Ref ref) {
  if (ref.watch(currentUserIdProvider) == null) return Stream.value(const []);
  return ref.watch(repositoryProvider).watchSets();
}

@riverpod
Stream<LegoSet?> setStream(Ref ref, String setId) {
  if (ref.watch(currentUserIdProvider) == null) return Stream.value(null);
  return ref.watch(repositoryProvider).watchSet(setId);
}

/// Progress for every set, fetched with one aggregated query.
///
/// Refetched when sets are added or removed; parts edits patch it locally via [replace] / [adjustFound].
@Riverpod(keepAlive: true)
class SetsProgress extends _$SetsProgress {
  @override
  Future<Map<String, SetProgress>> build() async {
    if (ref.watch(currentUserIdProvider) == null) return const {};
    // Only the *membership* of the set list matters here, not status changes.
    ref.watch(setsStreamProvider.select((sets) => sets.value?.map((s) => s.id).join(',')));
    return ref.watch(repositoryProvider).fetchAllSetProgress();
  }

  void replace(String setId, SetProgress progress) {
    final current = state.value;
    if (current == null) return;
    state = AsyncData({...current, setId: progress});
  }

  void adjustFound(String setId, int delta) {
    final current = state.value?[setId];
    if (current != null) replace(setId, current.adjustFound(delta));
  }
}

// -------------------------------------------------------------------------------------------------------------------
// Parts of one set
// -------------------------------------------------------------------------------------------------------------------

@Riverpod(name: 'setPartsNotifierProvider')
class SetPartsNotifier extends _$SetPartsNotifier {
  static const _debounce = Duration(milliseconds: 350);

  final Map<int, Timer> _debounceTimers = {};
  late LegoRepository _repository;

  /// Quantity writes waiting for the debounce, with the last value the database is known to hold (for rollback).
  final Map<int, ({int pending, int confirmed})> _pendingQuantities = {};

  @override
  Future<List<SetPart>> build(String setId) async {
    // `ref` must not be used inside lifecycle callbacks, so grab the error sink up front.
    final errors = ref.read(saveErrorsProvider.notifier);
    _repository = ref.watch(repositoryProvider);
    ref.onDispose(() => _flushPendingWrites(errors));
    if (ref.watch(currentUserIdProvider) == null) return const [];
    return ref.watch(repositoryProvider).fetchSetParts(setId);
  }

  SetPart? _find(int partId) => state.value?.where((p) => p.id == partId).firstOrNull;

  /// Replaces one part in the local state and keeps the shared [setsProgressProvider] in sync.
  void _replace(SetPart updated) {
    final parts = state.value;
    if (parts == null) return;
    final next = [for (final p in parts) p.id == updated.id ? updated : p];
    state = AsyncData(next);
    ref.read(setsProgressProvider.notifier).replace(setId, SetProgress.fromParts(next));
  }

  void updateQuantity(int partId, int quantity) {
    final part = _find(partId);
    if (part == null || quantity < 0 || part.quantityFound == quantity) return;

    final confirmed = _pendingQuantities[partId]?.confirmed ?? part.quantityFound;
    _replace(part.copyWith(quantityFound: quantity));
    _pendingQuantities[partId] = (pending: quantity, confirmed: confirmed);

    _debounceTimers[partId]?.cancel();
    _debounceTimers[partId] = Timer(_debounce, () => _writeQuantity(partId));
  }

  void incrementQuantity(int partId) {
    final part = _find(partId);
    if (part != null && !part.isFinished) updateQuantity(partId, part.quantityFound + 1);
  }

  void decrementQuantity(int partId) {
    final part = _find(partId);
    if (part != null && part.quantityFound > 0) updateQuantity(partId, part.quantityFound - 1);
  }

  Future<void> _writeQuantity(int partId) async {
    _debounceTimers.remove(partId);
    final pending = _pendingQuantities.remove(partId);
    if (pending == null) return;
    try {
      await _repository.updatePart(partId, quantityFound: pending.pending);
    } catch (error) {
      ref.read(saveErrorsProvider.notifier).report(error);
      // Roll back unless the user changed the value again in the meantime.
      if (ref.mounted && !_pendingQuantities.containsKey(partId)) {
        final part = _find(partId);
        if (part != null) _replace(part.copyWith(quantityFound: pending.confirmed));
      }
    }
  }

  /// Sends any debounced writes immediately (on dispose, or before bulk operations).
  void _flushPendingWrites(SaveErrors errors) {
    for (final timer in _debounceTimers.values) {
      timer.cancel();
    }
    _debounceTimers.clear();
    final pending = Map.of(_pendingQuantities);
    _pendingQuantities.clear();
    for (final MapEntry(key: partId, value: (:pending, confirmed: _)) in pending.entries) {
      _repository.updatePart(partId, quantityFound: pending).catchError(errors.report);
    }
  }

  Future<void> _optimisticFlag(int partId, SetPart Function(SetPart) apply, Future<void> Function() write) async {
    final part = _find(partId);
    if (part == null) return;
    _replace(apply(part));
    try {
      await write();
    } catch (error) {
      ref.read(saveErrorsProvider.notifier).report(error);
      if (ref.mounted) _replace(part);
    }
  }

  Future<void> toggleSpare(int partId, bool isSpare) => _optimisticFlag(
    partId,
    (p) => p.copyWith(isSpare: isSpare),
    () => _repository.updatePart(partId, isSpare: isSpare),
  );

  Future<void> toggleLost(int partId, bool isLost) async {
    await _optimisticFlag(
      partId,
      (p) => p.copyWith(isLost: isLost),
      () => _repository.updatePart(partId, isLost: isLost),
    );
    if (ref.mounted) ref.invalidate(lostPartsProvider);
  }

  Future<void> markAllFound() => _bulkUpdate(
    found: true,
    apply: (part) => part.isSpare || part.isLost ? part : part.copyWith(quantityFound: part.quantityNeeded),
  );

  Future<void> resetAllParts() => _bulkUpdate(found: false, apply: (part) => part.copyWith(quantityFound: 0));

  Future<void> _bulkUpdate({required bool found, required SetPart Function(SetPart) apply}) async {
    final before = state.value;
    if (before == null) return;
    _flushPendingWrites(ref.read(saveErrorsProvider.notifier));

    final after = before.map(apply).toList();
    state = AsyncData(after);
    ref.read(setsProgressProvider.notifier).replace(setId, SetProgress.fromParts(after));

    try {
      await _repository.setAllPartsFound(setId, found: found);
    } catch (_) {
      if (ref.mounted) {
        state = AsyncData(before);
        ref.read(setsProgressProvider.notifier).replace(setId, SetProgress.fromParts(before));
      }
      rethrow;
    }
  }
}

// -------------------------------------------------------------------------------------------------------------------
// Collection-wide part queries
// -------------------------------------------------------------------------------------------------------------------

/// Every part marked "unable to find", across all sets.
@riverpod
class LostParts extends _$LostParts {
  @override
  Future<List<SetPart>> build() async {
    if (ref.watch(currentUserIdProvider) == null) return const [];
    return ref.watch(repositoryProvider).fetchLostParts();
  }

  /// Clears the "lost" flag on [part] optimistically and keeps set details & progress counts in sync.
  Future<void> unmarkLost(SetPart part) async {
    final before = state.value;
    if (before != null) {
      state = AsyncData([for (final p in before) if (p.id != part.id) p]);
    }

    final setParts = setPartsNotifierProvider(part.setId);
    if (ref.read(setParts.exists) && ref.read(setParts).hasValue) {
      await ref.read(setParts.notifier).toggleLost(part.id, false);
      return;
    }

    try {
      await ref.read(repositoryProvider).updatePart(part.id, isLost: false);
      if (ref.mounted) ref.invalidate(setsProgressProvider);
    } catch (error) {
      ref.read(saveErrorsProvider.notifier).report(error);
      if (ref.mounted && before != null) state = AsyncData(before);
    }
  }
}

/// Where is this part used? Powers both the scanner ([exact] part number) and the manual part lookup.
@riverpod
class PartLookup extends _$PartLookup {
  @override
  Future<List<PartSetMatch>> build(String query, {bool exact = false}) async {
    if (ref.watch(currentUserIdProvider) == null) return const [];
    return ref.watch(repositoryProvider).findPartInCollection(query, exact: exact);
  }

  /// Changes the found count of a part shown in the results, optimistically.
  Future<void> setQuantityFound(SetPart part, int quantity) async {
    if (quantity < 0 || quantity > part.quantityNeeded || quantity == part.quantityFound) return;
    final delta = quantity - part.quantityFound;
    _replace(part.copyWith(quantityFound: quantity));

    // If the set is currently open its notifier owns the debounced write; keep both views consistent.
    final setParts = setPartsNotifierProvider(part.setId);
    if (ref.read(setParts.exists) && ref.read(setParts).hasValue) {
      ref.read(setParts.notifier).updateQuantity(part.id, quantity);
      return;
    }

    if (!part.isSpare) ref.read(setsProgressProvider.notifier).adjustFound(part.setId, delta);
    try {
      await ref.read(repositoryProvider).updatePart(part.id, quantityFound: quantity);
    } catch (error) {
      ref.read(saveErrorsProvider.notifier).report(error);
      if (ref.mounted) _replace(part);
      if (!part.isSpare) ref.read(setsProgressProvider.notifier).adjustFound(part.setId, -delta);
    }
  }

  void _replace(SetPart updated) {
    final matches = state.value;
    if (matches == null) return;
    state = AsyncData([
      for (final match in matches)
        match.set.id == updated.setId
            ? match.copyWith(parts: [for (final p in match.parts) p.id == updated.id ? updated : p])
            : match,
    ]);
  }
}
