import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:http/http.dart' as http;
import 'package:lego_app/api/models/color.dart';
import 'package:lego_app/api/services/brickset_api.dart';
import 'package:lego_app/app.dart';
import 'package:lego_app/components/export_missing_parts_dialog.dart';
import 'package:lego_app/components/part_card.dart';
import 'package:lego_app/components/ui/ui.dart';
import 'package:lego_app/data/lego_repository.dart';
import 'package:lego_app/db/models/lego_set.dart';
import 'package:lego_app/db/models/profile.dart';
import 'package:lego_app/db/models/set_part.dart';
import 'package:lego_app/db/models/set_progress.dart';
import 'package:lego_app/providers/db_providers.dart';
import 'package:lego_app/providers/rebrickable_providers.dart';
import 'package:lego_app/providers/settings.dart';
import 'package:lego_app/services/instruction_pdf_service.dart';
import 'package:lego_app/services/rebrickable_export.dart';
import 'package:lego_app/tabs/sets/details/instructions_dialog.dart';
import 'package:lego_app/theme/app_theme.dart';
import 'package:lego_app/util.dart';
import 'package:material_ui/material_ui.dart' show MaterialApp;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show User;

SetPart part(
  int id, {
  String setId = 'set-1',
  String partNum = '3001',
  int colorId = 1,
  String? name,
  int needed = 1,
  int found = 0,
  bool spare = false,
  bool lost = false,
}) => SetPart(
  id: id,
  setId: setId,
  userId: 'user-1',
  partNum: partNum,
  colorId: colorId,
  name: name,
  quantityNeeded: needed,
  quantityFound: found,
  isSpare: spare,
  isLost: lost,
);

LegoSet legoSet({String id = 'set-1', LegoSetStatus status = LegoSetStatus.currentlyBuilding}) => LegoSet(
  id: id,
  userId: 'user-1',
  setNum: '75192-1',
  name: 'Millennium Falcon',
  createdAt: DateTime(2024),
  status: status,
);

/// In-memory stand-in for Supabase.
class FakeRepository extends LegoRepository {
  FakeRepository({List<SetPart> parts = const []}) : parts = List.of(parts);

  final List<SetPart> parts;
  Profile? profile = const Profile(id: 'user-1');
  final writes = <({int id, int? quantityFound, bool? isSpare, bool? isLost})>[];
  final bulk = <({String setId, bool found})>[];
  bool failWrites = false;

  @override
  Future<List<SetPart>> fetchSetParts(String setId) async => parts.where((p) => p.setId == setId).toList();

  @override
  Stream<List<LegoSet>> watchSets() => Stream.value([legoSet()]);

  @override
  Future<Map<String, SetProgress>> fetchAllSetProgress() async => {'set-1': SetProgress.fromParts(parts)};

  @override
  Future<List<PartSetMatch>> findPartInCollection(String query, {bool exact = false}) async => [
    PartSetMatch(set: legoSet(), parts: parts.where((p) => p.partNum == query).toList()),
  ];

  @override
  Future<void> updatePart(int partId, {int? quantityFound, bool? isSpare, bool? isLost}) async {
    if (failWrites) throw const RepositoryException('offline');
    writes.add((id: partId, quantityFound: quantityFound, isSpare: isSpare, isLost: isLost));
  }

  @override
  Future<Profile?> fetchProfile() async => profile;

  @override
  Future<Profile> updateProfile({required String? displayName, required String? username}) async {
    if (username == 'taken') throw const RepositoryException('That username is already taken.');
    return profile = Profile(id: 'user-1', displayName: displayName, username: username, avatarUrl: profile?.avatarUrl);
  }

  @override
  Future<void> setAllPartsFound(String setId, {required bool found}) async {
    if (failWrites) throw const RepositoryException('offline');
    bulk.add((setId: setId, found: found));
  }
}

class FakeApiKey extends RebrickableApiKey {
  FakeApiKey(this.value);
  final String? value;

  @override
  Future<String?> build() async => value;
}

class FakeUserToken extends UserToken {
  FakeUserToken(this.value);
  final String? value;

  @override
  Future<String?> build() async => value;
}

class FakeBricksetKey extends BricksetApiKey {
  @override
  Future<String?> build() async => 'brickset-key';
}

const testColors = {
  1: LegoColor(id: 1, name: 'Red', rgb: 'C91A09', isTransparent: false),
  2: LegoColor(id: 2, name: 'Blue', rgb: '0055BF', isTransparent: false),
};

ProviderContainer makeContainer(FakeRepository repository) {
  final container = ProviderContainer(
    overrides: [
      repositoryProvider.overrideWithValue(repository),
      currentUserIdProvider.overrideWithValue('user-1'),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

/// Pumps [child] inside the app's chrome (forui theme, toaster, localizations).
Future<void> pumpApp(WidgetTester tester, Widget child, {List<dynamic> overrides = const []}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = const Size(1200, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        currentUserIdProvider.overrideWithValue('user-1'),
        colorsProvider.overrideWith((ref) async => testColors),
        ...overrides.cast(),
      ],
      child: MaterialApp(
        localizationsDelegates: FLocalizations.localizationsDelegates,
        supportedLocales: FLocalizations.supportedLocales,
        builder: (context, child) => AppChrome(child: child!),
        home: child,
      ),
    ),
  );
  await tester.pump();
}

void main() {
  group('SetProgress', () {
    test('ignores spares and counts lost lots', () {
      final progress = SetProgress.fromParts([
        part(1, needed: 4, found: 2),
        part(2, needed: 6, found: 6, lost: true),
        part(3, needed: 10, found: 0, spare: true),
      ]);
      expect(progress.totalNeeded, 10);
      expect(progress.totalFound, 8);
      expect(progress.lostLots, 1);
      expect(progress.percent, 80);
    });

    test('never counts more found than needed', () {
      final progress = SetProgress.fromParts([part(1, needed: 2, found: 5), part(2, needed: 2, found: 0)]);
      expect(progress.totalFound, 2);
      expect(progress.fraction, 0.5);
    });

    test('empty set has zero progress and is not complete', () {
      expect(SetProgress.fromParts(const []).fraction, 0);
      expect(SetProgress.fromParts(const []).isComplete, isFalse);
    });

    test('adjustFound clamps to the valid range', () {
      const progress = SetProgress(totalNeeded: 10, totalFound: 9);
      expect(progress.adjustFound(5).totalFound, 10);
      expect(progress.adjustFound(-20).totalFound, 0);
    });

    test('progress color goes red → amber → green', () {
      expect(AppPalette.progress(0), AppPalette.lost);
      expect(AppPalette.progress(0.5), AppPalette.warning);
      expect(AppPalette.progress(1), AppPalette.success);
    });
  });

  group('Models', () {
    test('unknown status index falls back to backlog', () {
      expect(LegoSetStatus.fromIndex(2), LegoSetStatus.built);
      expect(LegoSetStatus.fromIndex(99), LegoSetStatus.backlog);
      expect(LegoSetStatus.fromIndex(null), LegoSetStatus.backlog);
    });

    test('SetPart helpers', () {
      expect(part(1, needed: 5, found: 2).remaining, 3);
      expect(part(1, needed: 5, found: 7).remaining, 0);
      expect(part(1, partNum: '3001').displayName, 'Part 3001');
      expect(part(1, name: ' Brick 2 x 4 ').displayName, 'Brick 2 x 4');
    });

    test('LegoInstruction.fromJson falls back to a default description', () {
      final parsed = LegoInstruction.fromJson({'description': '  ', 'URL': 'https://example.com/a.pdf'});
      expect(parsed.description, 'Instruction Booklet');
      expect(parsed.url, 'https://example.com/a.pdf');
    });
  });

  group('Profile', () {
    test('name falls back from display name to username to email', () {
      expect(const Profile(id: 'u', displayName: ' Alice ', username: 'ali').nameOr('a@x.com'), 'Alice');
      expect(const Profile(id: 'u', username: 'ali').nameOr('a@x.com'), 'ali');
      expect(const Profile(id: 'u').nameOr('very.long.address@example.com'), 'very.long.address');
      expect(Profile.fallbackName(null), 'You');
    });

    test('initials', () {
      expect(Profile.initials('Alice Builder'), 'AB');
      expect(Profile.initials('alice'), 'A');
      expect(Profile.initials('very.long.address'), 'VA');
      expect(Profile.initials('  '), '?');
    });

    test('username validation matches the database rule', () {
      expect(validateUsername(''), isNull);
      expect(validateUsername('brick_builder.42'), isNull);
      expect(validateUsername('ab'), isNotNull);
      expect(validateUsername('Bad Name'), isNotNull);
      expect(validateUsername('a' * 31), isNotNull);
    });

    test('account info and profile updates', () async {
      final repository = FakeRepository();
      final container = ProviderContainer(
        overrides: [
          repositoryProvider.overrideWithValue(repository),
          currentUserIdProvider.overrideWithValue('user-1'),
          currentUserProvider.overrideWith(
            (ref) => Stream.value(
              User.fromJson({
                'id': 'user-1',
                'app_metadata': <String, dynamic>{},
                'user_metadata': <String, dynamic>{},
                'aud': 'authenticated',
                'created_at': '2024-01-01T00:00:00Z',
                'email': 'builder@example.com',
              }),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      container.listen(accountProvider, (_, _) {});
      await container.read(currentUserProvider.future);
      await container.read(currentProfileProvider.future);
      expect(container.read(accountProvider)!.name, 'builder');

      await container.read(currentProfileProvider.notifier).updateDetails(displayName: 'Alice Builder', username: 'alice');
      expect(container.read(accountProvider)!.name, 'Alice Builder');
      expect(container.read(accountProvider)!.initials, 'AB');

      await expectLater(
        container.read(currentProfileProvider.notifier).updateDetails(displayName: null, username: 'taken'),
        throwsA(isA<RepositoryException>()),
      );
      expect(container.read(accountProvider)!.name, 'Alice Builder', reason: 'failed update keeps the old profile');
    });
  });

  group('Rebrickable export aggregation', () {
    test('part lists merge the same part/color across sets', () {
      final rows = aggregateByPartAndColor([
        part(1, setId: 'a', partNum: '3001', colorId: 1, needed: 5, found: 2),
        part(2, setId: 'b', partNum: '3001', colorId: 1, needed: 4, found: 0),
        part(3, setId: 'b', partNum: '3002', colorId: 5, needed: 2, found: 1),
      ]);
      expect(rows, {('3001', 1): 7, ('3002', 5): 1});
    });

    test('lost parts are keyed by inventory part and count at least one piece', () {
      final rows = aggregateByInventoryPart([
        part(101, needed: 5, found: 2),
        part(102, needed: 1, found: 1, lost: true),
      ]);
      expect(rows, {101: 3, 102: 1});
    });
  });

  group('Sorting', () {
    test('compareNatural sorts embedded numbers numerically', () {
      expect(compareNatural('Brick 1 x 2', 'Brick 1 x 10'), isNegative);
      expect(compareNatural('brick 1 x 1', 'BRICK 1 X 1'), 0);
      expect(compareNatural('Plate 2 x 4', 'Brick 2 x 4'), isPositive);
    });

    test('by color groups colors first, then type', () {
      final sorted = sortParts([
        part(1, colorId: 2, name: 'Brick 2 x 4'),
        part(2, colorId: 1, name: 'Plate 2 x 4'),
        part(3, colorId: 1, name: 'Brick 1 x 1'),
      ], PartSortOption.color);
      expect(sorted.map((p) => p.id), [3, 2, 1]);
    });

    test('by type groups the same part across colors', () {
      final sorted = sortParts([
        part(1, colorId: 5, partNum: '3001', name: 'Brick 2 x 4'),
        part(2, colorId: 1, partNum: '3001', name: 'Brick 2 x 4'),
        part(3, colorId: 9, partNum: '3004', name: 'Brick 1 x 2'),
        part(4, colorId: 2, partNum: '6111', name: 'Brick 1 x 10'),
      ], PartSortOption.type);
      expect(sorted.map((p) => p.id), [3, 4, 2, 1]);
    });
  });

  group('SetPartsNotifier', () {
    test('applies changes optimistically and writes them debounced', () async {
      final repository = FakeRepository(parts: [part(101, needed: 5, found: 2), part(102, needed: 3)]);
      final container = makeContainer(repository);
      final provider = setPartsNotifierProvider('set-1');
      container.listen(provider, (_, _) {});
      await container.read(provider.future);
      await container.read(setsProgressProvider.future);
      final notifier = container.read(provider.notifier);

      notifier.incrementQuantity(101);
      notifier.incrementQuantity(101);
      notifier.decrementQuantity(102); // already 0: ignored
      expect(container.read(provider).value!.first.quantityFound, 4);
      expect(container.read(setsProgressProvider).value!['set-1']!.totalFound, 4);
      expect(repository.writes, isEmpty, reason: 'writes are debounced');

      await Future<void>.delayed(const Duration(milliseconds: 400));
      expect(repository.writes, [(id: 101, quantityFound: 4, isSpare: null, isLost: null)]);
    });

    test('rolls back and reports when a write fails', () async {
      final repository = FakeRepository(parts: [part(101, needed: 5, found: 2)])..failWrites = true;
      final container = makeContainer(repository);
      final provider = setPartsNotifierProvider('set-1');
      container.listen(provider, (_, _) {});
      await container.read(provider.future);

      await container.read(provider.notifier).toggleLost(101, true);
      expect(container.read(provider).value!.single.isLost, isFalse);
      expect(container.read(saveErrorsProvider)?.message, contains('offline'));

      container.read(provider.notifier).updateQuantity(101, 5);
      expect(container.read(provider).value!.single.quantityFound, 5);
      await Future<void>.delayed(const Duration(milliseconds: 400));
      expect(container.read(provider).value!.single.quantityFound, 2);
    });

    test('markAllFound leaves spares and lost parts alone', () async {
      final repository = FakeRepository(
        parts: [part(1, needed: 3), part(2, needed: 2, lost: true), part(3, needed: 4, spare: true)],
      );
      final container = makeContainer(repository);
      final provider = setPartsNotifierProvider('set-1');
      container.listen(provider, (_, _) {});
      await container.read(provider.future);

      await container.read(provider.notifier).markAllFound();
      expect(container.read(provider).value!.map((p) => p.quantityFound), [3, 0, 0]);
      expect(repository.bulk, [(setId: 'set-1', found: true)]);
    });
  });

  group('PartLookup', () {
    test('updates the found count in the results and saves it', () async {
      final repository = FakeRepository(parts: [part(7, partNum: '3023', needed: 4, found: 1)]);
      final container = makeContainer(repository);
      final provider = partLookupProvider('3023', exact: true);
      container.listen(provider, (_, _) {});
      final matches = await container.read(provider.future);

      await container.read(provider.notifier).setQuantityFound(matches.single.parts.single, 2);
      expect(container.read(provider).value!.single.parts.single.quantityFound, 2);
      expect(repository.writes.single.quantityFound, 2);
    });
  });

  group('Widgets', () {
    testWidgets('PartCard shows the part and increments the found count', (tester) async {
      final repository = FakeRepository(parts: [part(1, name: 'Brick 2 x 4', needed: 3, found: 1)]);
      await pumpApp(
        tester,
        Consumer(
          builder: (context, ref, _) {
            final parts = ref.watch(setPartsNotifierProvider('set-1')).value;
            return parts == null ? const SizedBox() : Center(child: SizedBox(width: 420, child: PartCard(part: parts.single)));
          },
        ),
        overrides: [repositoryProvider.overrideWithValue(repository)],
      );
      await tester.pump();

      expect(find.text('Brick 2 x 4'), findsOneWidget);
      expect(find.text('Red · 3001'), findsOneWidget);
      expect(find.text(' / 3'), findsOneWidget);

      await tester.tap(find.bySemanticsLabel('Increase found count'));
      await tester.pump();
      expect(find.text('2'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 400));
      expect(repository.writes.single.quantityFound, 2);
    });

    testWidgets('SegmentedControl reports the selected segment', (tester) async {
      String? selected;
      await pumpApp(
        tester,
        Center(
          child: SizedBox(
            width: 400,
            child: SegmentedControl<String>(
              value: 'a',
              onChange: (value) => selected = value,
              segments: const [
                Segment(value: 'a', label: 'All', count: 3),
                Segment(value: 'b', label: 'Lost', count: 1),
              ],
            ),
          ),
        ),
      );
      await tester.tap(find.text('Lost'));
      await tester.pump(const Duration(milliseconds: 200)); // let the press animation finish
      expect(selected, 'b');
    });

    testWidgets('confirmAction resolves to true when confirmed', (tester) async {
      bool? result;
      await pumpApp(
        tester,
        Builder(
          builder: (context) => Center(
            child: FButton(
              mainAxisSize: MainAxisSize.min,
              onPress: () async => result = await confirmAction(context, title: 'Reset?', message: 'Sure?', confirmLabel: 'Reset'),
              child: const Text('Open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(find.text('Sure?'), findsOneWidget);

      await tester.tap(find.text('Reset'));
      await tester.pumpAndSettle();
      expect(result, isTrue);
      expect(find.text('Sure?'), findsNothing);
    });

    testWidgets('InstructionsDialog lists every booklet', (tester) async {
      await pumpApp(
        tester,
        InstructionsDialog(
          set: legoSet(),
          instructions: const [
            LegoInstruction(description: 'Booklet 1 (Front)', url: 'https://example.com/1.pdf'),
            LegoInstruction(description: 'Booklet 2 (Rear)', url: 'https://example.com/2.pdf'),
          ],
        ),
        overrides: [bricksetApiKeyProvider.overrideWith(FakeBricksetKey.new)],
      );
      expect(find.text('Building instructions'), findsOneWidget);
      expect(find.text('Booklet 1 (Front)'), findsOneWidget);
      expect(find.text('Booklet 2 (Rear)'), findsOneWidget);
    });

    testWidgets('Export dialog asks for Rebrickable setup without credentials', (tester) async {
      await pumpApp(
        tester,
        ExportMissingPartsDialog(initialParts: [part(1, lost: true)]),
        overrides: [
          rebrickableApiKeyProvider.overrideWith(() => FakeApiKey(null)),
          userTokenProvider.overrideWith(() => FakeUserToken(null)),
        ],
      );
      await tester.pump();
      expect(find.text('Rebrickable setup required'), findsOneWidget);
    });

    testWidgets('Export dialog switches to a new part list', (tester) async {
      await pumpApp(
        tester,
        ExportMissingPartsDialog(initialParts: [part(1, needed: 3, lost: true)], defaultTitle: 'Falcon'),
        overrides: [
          rebrickableApiKeyProvider.overrideWith(() => FakeApiKey('key')),
          userTokenProvider.overrideWith(() => FakeUserToken('token')),
        ],
      );
      await tester.pump();
      expect(find.text('3 pieces in 1 entries'), findsOneWidget);
      expect(find.text('Add to Lost Parts'), findsOneWidget);

      await tester.tap(find.text('New part list'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('List name'), findsOneWidget);
      expect(find.text('Create list'), findsOneWidget);
    });
  });

  group('InstructionPdfService', () {
    test('file names are sanitized and unique per URL', () {
      const instruction = LegoInstruction(description: 'BI 3104, 120+4 / V29', url: 'https://example.com/6280459.pdf');
      final name = instructionPdfService.getInstructionFileName('75192-1', instruction);
      expect(name, startsWith('75192-1_BI_3104_120_4_V29_'));
      expect(name, endsWith('.pdf'));
    });

    test('formatBytes', () {
      expect(InstructionPdfService.formatBytes(0), '0 B');
      expect(InstructionPdfService.formatBytes(1024), '1.0 KB');
      expect(InstructionPdfService.formatBytes(1024 * 1024 * 5), '5.0 MB');
    });

    test('downloadInstruction streams to disk and reports progress', () async {
      final dir = Directory.systemTemp.createTempSync('lego_instructions_test_');
      addTearDown(() => dir.deleteSync(recursive: true));
      const instruction = LegoInstruction(description: 'Manual', url: 'https://example.com/manual.pdf');
      final bytes = List<int>.generate(100, (i) => i);
      final client = _MockHttpClient(
        (_) async => http.StreamedResponse(Stream.fromIterable([bytes.sublist(0, 50), bytes.sublist(50)]), 200, contentLength: 100),
      );

      final progress = <double>[];
      final file = await instructionPdfService.downloadInstruction(
        setNum: '9999-1',
        instruction: instruction,
        client: client,
        baseDir: dir,
        onProgress: (p, _, _) => progress.add(p),
      );

      expect(file.readAsBytesSync(), bytes);
      expect(progress.last, 1.0);
      expect(await instructionPdfService.isInstructionDownloaded('9999-1', instruction, baseDir: dir), isTrue);
    });
  });
}

class _MockHttpClient extends http.BaseClient {
  _MockHttpClient(this.handler);

  final Future<http.StreamedResponse> Function(http.BaseRequest request) handler;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) => handler(request);
}
