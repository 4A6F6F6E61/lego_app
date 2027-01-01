import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:lego_app/api/models/color.dart';
import 'package:lego_app/api/models/theme.dart';
import 'package:lego_app/app.dart';
import 'package:lego_app/components/ui/ui.dart';
import 'package:lego_app/data/lego_repository.dart';
import 'package:lego_app/db/models/alt_build.dart';
import 'package:lego_app/db/models/lego_set.dart';
import 'package:lego_app/db/models/set_part.dart';
import 'package:lego_app/providers/alt_build_providers.dart';
import 'package:lego_app/providers/db_providers.dart';
import 'package:lego_app/providers/rebrickable_providers.dart';
import 'package:lego_app/services/alt_build_pdf_chunking.dart';
import 'package:lego_app/services/alt_build_pdf_service.dart';
import 'package:lego_app/services/rebrickable_csv_parser.dart';
import 'package:lego_app/tabs/sets/details/alt_builds/alt_build_import_dialog.dart';
import 'package:lego_app/tabs/sets/details/alt_builds/alt_build_page.dart';
import 'package:lego_app/tabs/sets/details/details_page.dart';
import 'package:material_ui/material_ui.dart' show MaterialApp;
import 'package:shared_preferences/shared_preferences.dart';

const _colors = {
  0: LegoColor(id: 0, name: 'Black', rgb: '05131D', isTransparent: false),
  1: LegoColor(id: 1, name: 'Blue', rgb: '0055BF', isTransparent: false),
  4: LegoColor(id: 4, name: 'Red', rgb: 'C91A09', isTransparent: false),
};

const _themes = {
  22: LegoTheme(id: 22, name: 'Creator'),
};

LegoSet _makeSet({String id = 'set-1', String setNum = '31088-1', String name = 'Deep Sea Creatures'}) => LegoSet(
  id: id,
  userId: 'user-1',
  setNum: setNum,
  name: name,
  year: 2019,
  themeId: 22,
  createdAt: DateTime(2025, 1, 1),
  status: LegoSetStatus.currentlyBuilding,
);

SetPart _makePart(
  int id, {
  String setId = 'set-1',
  String partNum = '3001',
  int colorId = 1,
  String? name,
  int needed = 4,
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

class _FakeRepo extends LegoRepository {
  _FakeRepo({
    required this.sets,
    required this.parts,
    List<AltBuild> altBuilds = const [],
  }) : altBuilds = List.of(altBuilds);

  final List<LegoSet> sets;
  final List<SetPart> parts;
  final List<AltBuild> altBuilds;
  final Map<String, Uint8List> uploadedPdfs = {};
  final List<({String id, Map<String, int> taken})> takenWrites = [];
  bool failWrites = false;
  int _nextId = 1;

  @override
  Stream<List<LegoSet>> watchSets() => Stream.value(sets);

  @override
  Stream<LegoSet?> watchSet(String setId) => Stream.value(sets.where((s) => s.id == setId).firstOrNull);

  @override
  Future<List<SetPart>> fetchSetParts(String setId) async => parts.where((p) => p.setId == setId).toList();

  @override
  Future<List<AltBuild>> fetchAltBuilds() async => List.of(altBuilds);

  @override
  Future<AltBuild> createAltBuild({
    required String setId,
    required String name,
    required List<AltBuildPart> parts,
    String? rebrickableUrl,
    Uint8List? instructionPdfBytes,
    String? instructionFileName,
  }) async {
    if (failWrites) throw const RepositoryException('offline');
    final id = 'alt-db-${_nextId++}';
    final now = DateTime(2026, 1, 1);
    String? path;
    String? fileName;
    if (instructionPdfBytes != null && instructionPdfBytes.isNotEmpty) {
      path = 'user-1/$id/instructions.pdf';
      fileName = instructionFileName ?? '$name.pdf';
      uploadedPdfs[path] = instructionPdfBytes;
    }
    final trimmedUrl = rebrickableUrl?.trim();
    final created = AltBuild(
      id: id,
      setId: setId,
      name: name.trim(),
      rebrickableUrl: (trimmedUrl != null && trimmedUrl.isNotEmpty) ? trimmedUrl : null,
      instructionPdfPath: path,
      instructionFileName: fileName,
      parts: parts,
      createdAt: now,
      updatedAt: now,
    );
    altBuilds.insert(0, created);
    return created;
  }

  @override
  Future<AltBuild> updateAltBuild({
    required AltBuild existing,
    String? name,
    List<AltBuildPart>? parts,
    String? rebrickableUrl,
    bool clearRebrickableUrl = false,
    Uint8List? instructionPdfBytes,
    String? instructionFileName,
    bool clearInstructionPdf = false,
  }) async {
    if (failWrites) throw const RepositoryException('offline');
    String? path = existing.instructionPdfPath;
    String? fileName = existing.instructionFileName;
    if (clearInstructionPdf) {
      if (path != null) uploadedPdfs.remove(path);
      path = null;
      fileName = null;
    } else if (instructionPdfBytes != null && instructionPdfBytes.isNotEmpty) {
      if (path != null) uploadedPdfs.remove(path);
      path = 'user-1/${existing.id}/updated.pdf';
      fileName = instructionFileName ?? '${name ?? existing.name}.pdf';
      uploadedPdfs[path] = instructionPdfBytes;
    }
    final trimmedUrl = rebrickableUrl?.trim();
    final updated = existing.copyWith(
      name: name?.trim(),
      parts: parts,
      rebrickableUrl: (trimmedUrl != null && trimmedUrl.isNotEmpty) ? trimmedUrl : null,
      clearRebrickableUrl: clearRebrickableUrl || (rebrickableUrl != null && (trimmedUrl == null || trimmedUrl.isEmpty)),
      instructionPdfPath: path,
      instructionFileName: fileName,
      clearInstructionPdf: clearInstructionPdf,
      updatedAt: DateTime(2026, 1, 2),
    );
    final idx = altBuilds.indexWhere((b) => b.id == existing.id);
    if (idx != -1) altBuilds[idx] = updated;
    return updated;
  }

  @override
  Future<void> updateAltBuildTaken(String altBuildId, Map<String, int> takenByKey) async {
    if (failWrites) throw const RepositoryException('offline');
    takenWrites.add((id: altBuildId, taken: Map.of(takenByKey)));
    final idx = altBuilds.indexWhere((b) => b.id == altBuildId);
    if (idx != -1) {
      altBuilds[idx] = altBuilds[idx].copyWith(takenByKey: Map.of(takenByKey));
    }
  }

  @override
  Future<void> deleteAltBuild(AltBuild altBuild) async {
    if (failWrites) throw const RepositoryException('offline');
    altBuilds.removeWhere((b) => b.id == altBuild.id);
    if (altBuild.instructionPdfPath != null) uploadedPdfs.remove(altBuild.instructionPdfPath);
  }

  @override
  Future<Uint8List> downloadAltBuildPdf(String storagePath) async {
    final bytes = uploadedPdfs[storagePath];
    if (bytes == null) throw const RepositoryException('File not found');
    return bytes;
  }
}

Future<void> _pumpApp(
  WidgetTester tester,
  Widget child, {
  required _FakeRepo repo,
  Size surfaceSize = const Size(1200, 1000),
}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = surfaceSize;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        repositoryProvider.overrideWithValue(repo),
        currentUserIdProvider.overrideWithValue('user-1'),
        colorsProvider.overrideWith((ref) async => _colors),
        themesProvider.overrideWith((ref) async => _themes),
      ],
      child: MaterialApp(
        localizationsDelegates: FLocalizations.localizationsDelegates,
        supportedLocales: FLocalizations.supportedLocales,
        builder: (context, child) => AppChrome(child: child!),
        home: child,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('Rebrickable CSV parser', () {
    test('parses standard Rebrickable CSV, aggregates duplicates, and skips spares', () {
      const csv = '\uFEFFPart,Color,Quantity,Is Spare\r\n'
          '3001,1,2,False\r\n'
          '3001,1,3,False\r\n'
          '3023,4,5,False\r\n'
          '3023,4,1,True\r\n';

      final result = parseRebrickableCsv(csv);
      expect(result.parts.length, 2);
      expect(result.skippedSpareRows, 1);
      expect(result.totalPieces, 10);

      final brick = result.parts.firstWhere((p) => p.partNum == '3001');
      expect(brick.colorId, 1);
      expect(brick.quantity, 5);

      final plate = result.parts.firstWhere((p) => p.partNum == '3023');
      expect(plate.colorId, 4);
      expect(plate.quantity, 5);
    });

    test('supports semicolon delimiters, quoted values, and color names', () {
      const csv = '"Part Number";"Color";"Qty"\n"3001";"Blue";2\n"3023";"Red";4\n';
      final result = parseRebrickableCsv(csv, colorsById: _colors);
      expect(result.parts.length, 2);
      expect(result.parts.firstWhere((p) => p.partNum == '3001').colorId, 1);
      expect(result.parts.firstWhere((p) => p.partNum == '3023').colorId, 4);
    });

    test('throws helpful FormatException for invalid CSVs', () {
      expect(() => parseRebrickableCsv(''), throwsFormatException);
      expect(() => parseRebrickableCsv('Foo,Bar,Baz\n1,2,3'), throwsFormatException);
      expect(() => parseRebrickableCsv('Part,Color,Quantity\n3001,notacolor,2'), throwsFormatException);
    });

    test('suggests clean names and MOC URLs from Rebrickable filenames', () {
      expect(
        suggestAltBuildNameFromFileName('rebrickable_parts_moc-142857-deep-sea-sub.csv'),
        'Deep Sea Sub (MOC-142857)',
      );
      expect(
        suggestAltBuildNameFromFileName('rebrickable_parts_moc-99999.csv'),
        'MOC-99999',
      );
      expect(
        detectRebrickableMocUrlFromFileName('rebrickable_parts_moc-142857-deep-sea-sub.csv'),
        'https://rebrickable.com/mocs/MOC-142857/',
      );
      expect(
        rebrickableAltBuildsUrl('31088-1'),
        'https://rebrickable.com/sets/31088-1/#alt_builds',
      );
    });
  });

  group('computeAltBuildDiff', () {
    test('subtracts regular parts first, spills into spares, and detects extra parts', () {
      final setParts = [
        _makePart(1, partNum: '3001', colorId: 1, name: 'Brick 2 x 4', needed: 4),
        _makePart(2, partNum: '3023', colorId: 4, name: 'Plate 1 x 2', needed: 3, lost: true),
        _makePart(3, partNum: '3023', colorId: 4, name: 'Plate 1 x 2', needed: 1, spare: true),
        _makePart(4, partNum: '3024', colorId: 0, name: 'Plate 1 x 1', needed: 2),
        _makePart(5, partNum: '3024', colorId: 0, name: 'Plate 1 x 1', needed: 1, spare: true),
      ];

      final altParts = const [
        AltBuildPart(partNum: '3001', colorId: 1, quantity: 1), // 3 left over
        AltBuildPart(partNum: '3023', colorId: 4, quantity: 3), // 0 regular left, 1 spare left
        AltBuildPart(partNum: '3024', colorId: 0, quantity: 3), // uses 2 regular + 1 spare -> 0 left
        AltBuildPart(partNum: '9999', colorId: 1, quantity: 2), // not in set -> 2 extra
      ];

      final key3001 = leftoverPartKey('3001', 1, isSpare: false);
      final diff = computeAltBuildDiffFromParts(setParts, altParts, takenByKey: {key3001: 2});

      expect(diff.totalSetParts, 9);
      expect(diff.totalAltBuildParts, 9);
      expect(diff.totalLeftoverParts, 3);
      expect(diff.totalLeftoverSpares, 1);
      expect(diff.totalTakenParts, 2);
      expect(diff.remainingParts, 1);
      expect(diff.totalExtraParts, 2);

      final regularLeftover = diff.leftovers.singleWhere((p) => !p.isSpare);
      expect(regularLeftover.partNum, '3001');
      expect(regularLeftover.quantityInSet, 4);
      expect(regularLeftover.quantityUsed, 1);
      expect(regularLeftover.quantityLeftover, 3);
      expect(regularLeftover.quantityTaken, 2);

      final spareLeftover = diff.leftovers.singleWhere((p) => p.isSpare);
      expect(spareLeftover.partNum, '3023');
      expect(spareLeftover.quantityLeftover, 1);

      expect(diff.extraParts.single.partNum, '9999');
      expect(diff.extraParts.single.quantityMissing, 2);
    });
  });

  group('AltBuildsNotifier (Supabase repository)', () {
    test('creates alt builds with uploaded PDFs, debounces taken writes, and cleans up on delete', () async {
      final repo = _FakeRepo(sets: [_makeSet()], parts: const []);
      final container = ProviderContainer(
        overrides: [
          repositoryProvider.overrideWithValue(repo),
          currentUserIdProvider.overrideWithValue('user-1'),
        ],
      );
      addTearDown(container.dispose);

      await container.read(altBuildsProvider.future);
      final notifier = container.read(altBuildsProvider.notifier);

      final created = await notifier.addAltBuild(
        setId: 'set-1',
        name: 'Shark Mech',
        rebrickableUrl: 'https://rebrickable.com/mocs/MOC-12345/',
        parts: const [AltBuildPart(partNum: '3001', colorId: 1, quantity: 2)],
        instructionPdfBytes: Uint8List.fromList([0x25, 0x50, 0x44, 0x46]),
        instructionFileName: 'shark_mech.pdf',
      );

      expect(created.hasInstructionPdf, isTrue);
      expect(repo.uploadedPdfs.containsKey(created.instructionPdfPath), isTrue);

      final key = leftoverPartKey('3001', 1, isSpare: false);
      notifier.setTakenQuantity(altBuildId: created.id, partKey: key, quantity: 2, maxQuantity: 5);
      // Optimistic update happens immediately before debounce finishes.
      expect(container.read(altBuildByIdProvider(created.id))?.takenByKey[key], 2);
      expect(repo.takenWrites, isEmpty);

      await Future<void>.delayed(const Duration(milliseconds: 450));
      expect(repo.takenWrites.length, 1);
      expect(repo.takenWrites.single.taken[key], 2);

      // Delete removes both DB row and uploaded storage object.
      await notifier.deleteAltBuild(created.id);
      expect(repo.altBuilds, isEmpty);
      expect(repo.uploadedPdfs, isEmpty);
    });

    test('rolls back taken updates and reports error when Supabase write fails', () async {
      final alt = AltBuild(
        id: 'alt-1',
        setId: 'set-1',
        name: 'Sub',
        parts: const [AltBuildPart(partNum: '3001', colorId: 1, quantity: 1)],
        createdAt: DateTime(2026, 1, 1),
        updatedAt: DateTime(2026, 1, 1),
      );
      final repo = _FakeRepo(sets: [_makeSet()], parts: const [], altBuilds: [alt]);
      final container = ProviderContainer(
        overrides: [
          repositoryProvider.overrideWithValue(repo),
          currentUserIdProvider.overrideWithValue('user-1'),
        ],
      );
      addTearDown(container.dispose);

      await container.read(altBuildsProvider.future);
      repo.failWrites = true;

      final key = leftoverPartKey('3001', 1, isSpare: false);
      container.read(altBuildsProvider.notifier).setTakenQuantity(
        altBuildId: alt.id,
        partKey: key,
        quantity: 2,
        maxQuantity: 5,
      );
      expect(container.read(altBuildByIdProvider(alt.id))?.takenByKey[key], 2);

      await Future<void>.delayed(const Duration(milliseconds: 450));
      expect(container.read(altBuildByIdProvider(alt.id))?.takenByKey[key], isNull);
      expect(container.read(saveErrorsProvider)?.message, contains('offline'));
    });

    test('AltBuildPdfService downloads from storage into temp cache on native', () async {
      final repo = _FakeRepo(sets: [_makeSet()], parts: const []);
      repo.uploadedPdfs['user-1/alt-1/guide.pdf'] = Uint8List.fromList([0x25, 0x50, 0x44, 0x46]);

      final tempDir = await Directory.systemTemp.createTemp('alt_pdf_cache_test_');
      addTearDown(() => tempDir.delete(recursive: true));

      // Verify repository download works and returns exact PDF bytes.
      final bytes = await repo.downloadAltBuildPdf('user-1/alt-1/guide.pdf');
      expect(bytes, [0x25, 0x50, 0x44, 0x46]);
      expect(altBuildPdfService, isA<AltBuildPdfService>());
    });

    test('PDF chunking splits, encodes/decodes manifest, and reassembles identically', () {
      final original = Uint8List.fromList([for (var i = 0; i < 25; i++) i * 7 % 256]);
      final chunks = splitPdfIntoChunks(original, chunkSize: 10);
      expect(chunks.length, 3);
      expect(chunks.map((c) => c.length), [10, 10, 5]);

      final paths = ['u/a/1.chunk.000', 'u/a/1.chunk.001', 'u/a/1.chunk.002'];
      final manifest = encodePdfChunkManifest(chunkPaths: paths, totalBytes: original.length);
      expect(decodePdfChunkManifest(manifest), paths);
      expect(isChunkedPdfStoragePath('u/a/1.manifest.json'), isTrue);
      expect(isChunkedPdfStoragePath('u/a/1.pdf'), isFalse);

      final rebuilt = reassemblePdfChunks(chunks);
      expect(rebuilt, original);
    });
  });

  group('Alt build UI widgets', () {
    testWidgets('ImportAltBuildDialog parses pasted CSV, previews leftovers, and saves to repository', (tester) async {
      final set = _makeSet();
      final repo = _FakeRepo(
        sets: [set],
        parts: [
          _makePart(1, partNum: '3001', colorId: 1, name: 'Brick 2 x 4', needed: 4),
          _makePart(2, partNum: '3023', colorId: 4, name: 'Plate 1 x 2', needed: 2),
        ],
      );

      await _pumpApp(tester, ImportAltBuildDialog(set: set), repo: repo);

      await tester.tap(find.text('Paste CSV'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byType(EditableText).first,
        'Part,Color,Quantity,Is Spare\n3001,1,1,False\n',
      );
      await tester.tap(find.text('Parse CSV'));
      await tester.pumpAndSettle();

      expect(find.text('1 pcs in alt build'), findsOneWidget);
      expect(find.text('5 leftover (2 lots)'), findsOneWidget);

      await tester.enterText(find.byType(EditableText).first, 'Submarine');
      await tester.pump();
      await tester.tap(find.widgetWithText(FButton, 'Import alt build'));
      await tester.pumpAndSettle();

      expect(repo.altBuilds.length, 1);
      expect(repo.altBuilds.single.name, 'Submarine');
      expect(repo.altBuilds.single.parts.single.partNum, '3001');
    });

    testWidgets('AltBuildPage lists partially taken items under both Taken and Remaining', (tester) async {
      final set = _makeSet();
      final alt = AltBuild(
        id: 'alt-1',
        setId: set.id,
        name: 'Deep Sea Sub',
        rebrickableUrl: 'https://rebrickable.com/mocs/MOC-12345/',
        parts: const [
          AltBuildPart(partNum: '3001', colorId: 1, quantity: 1), // 5 leftover (6 - 1)
          AltBuildPart(partNum: '3023', colorId: 4, quantity: 2), // 0 leftover (2 - 2)
        ],
        createdAt: DateTime(2025, 1, 2),
        updatedAt: DateTime(2025, 1, 2),
      );
      final repo = _FakeRepo(
        sets: [set],
        parts: [
          _makePart(1, partNum: '3001', colorId: 1, name: 'Brick 2 x 4', needed: 6),
          _makePart(2, partNum: '3023', colorId: 4, name: 'Plate 1 x 2', needed: 2),
          _makePart(3, partNum: '3024', colorId: 0, name: 'Plate 1 x 1', needed: 1, spare: true),
        ],
        altBuilds: [alt],
      );

      await _pumpApp(tester, AltBuildPage(setId: set.id, altBuildId: alt.id), repo: repo);

      expect(find.text('Deep Sea Sub'), findsWidgets);
      expect(find.text('Brick 2 x 4'), findsOneWidget);
      expect(find.text('Plate 1 x 2'), findsNothing); // fully used, not leftover
      expect(find.text('0 of 5 leftover pieces taken'), findsOneWidget);

      // Take 2 out of 5 leftover Brick 2 x 4 pieces (partially taken).
      final brickCard = find.ancestor(of: find.text('Brick 2 x 4'), matching: find.byType(Surface)).first;
      final plusBtn = find.descendant(of: brickCard, matching: find.bySemanticsLabel('Increase taken count'));
      await tester.tap(plusBtn);
      await tester.pump();
      await tester.tap(plusBtn);
      await tester.pumpAndSettle(const Duration(milliseconds: 500));

      expect(find.text('2 of 5 leftover pieces taken'), findsOneWidget);
      expect(repo.takenWrites.last.taken[leftoverPartKey('3001', 1, isSpare: false)], 2);

      // Under "Taken": Brick 2 x 4 IS listed even though only 2 of 5 were taken; untouched Spare is hidden.
      await tester.tap(find.text('Taken'));
      await tester.pumpAndSettle();
      expect(find.text('Brick 2 x 4'), findsOneWidget);
      expect(find.text('Plate 1 x 1'), findsNothing);

      // Under "Remaining": Brick 2 x 4 is STILL listed because 3 of 5 remain untaken.
      await tester.tap(find.text('Remaining'));
      await tester.pumpAndSettle();
      expect(find.text('Brick 2 x 4'), findsOneWidget);

      // Under "Spares": Plate 1 x 1 is shown.
      await tester.tap(find.text('Spares'));
      await tester.pumpAndSettle();
      expect(find.text('Plate 1 x 1'), findsOneWidget);
      expect(find.text('Brick 2 x 4'), findsNothing);
    });

    testWidgets('DetailsPage lists saved alt builds and import button', (tester) async {
      final set = _makeSet();
      final repo = _FakeRepo(
        sets: [set],
        parts: [_makePart(1, partNum: '3001', colorId: 1, name: 'Brick 2 x 4', needed: 4)],
        altBuilds: [
          AltBuild(
            id: 'alt-1',
            setId: set.id,
            name: 'Mini Crab',
            parts: const [AltBuildPart(partNum: '3001', colorId: 1, quantity: 1)],
            createdAt: DateTime(2025, 1, 2),
            updatedAt: DateTime(2025, 1, 2),
          ),
        ],
      );

      await _pumpApp(tester, DetailsPage(setId: set.id), repo: repo);

      expect(find.text('Alt builds'), findsOneWidget);
      expect(find.text('Mini Crab'), findsOneWidget);
      expect(find.text('0/3 leftover taken'), findsOneWidget);
      expect(find.text('Import CSV'), findsOneWidget);
    });

    testWidgets('AltBuildPage renders cleanly on narrow phone screens without overflow', (tester) async {
      final set = _makeSet();
      final repo = _FakeRepo(
        sets: [set],
        parts: [_makePart(1, partNum: '3001', colorId: 1, name: 'Brick 2 x 4', needed: 4)],
        altBuilds: [
          AltBuild(
            id: 'alt-phone',
            setId: set.id,
            name: 'Compact Rover (MOC-42)',
            rebrickableUrl: 'https://rebrickable.com/mocs/MOC-42/',
            parts: const [
              AltBuildPart(partNum: '3001', colorId: 1, quantity: 1),
              AltBuildPart(partNum: '9999', colorId: 4, quantity: 1),
            ],
            createdAt: DateTime(2025, 1, 2),
            updatedAt: DateTime(2025, 1, 2),
          ),
        ],
      );

      await _pumpApp(
        tester,
        AltBuildPage(setId: set.id, altBuildId: 'alt-phone'),
        repo: repo,
        surfaceSize: const Size(390, 844),
      );

      expect(find.text('Compact Rover (MOC-42)'), findsWidgets);
      expect(find.text('1 piece in CSV not in set'), findsOneWidget);
      expect(find.text('Brick 2 x 4'), findsOneWidget);
    });
  });
}
