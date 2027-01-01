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
import 'package:lego_app/services/alt_build_store.dart';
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
  _FakeRepo({required this.sets, required this.parts});

  final List<LegoSet> sets;
  final List<SetPart> parts;

  @override
  Stream<List<LegoSet>> watchSets() => Stream.value(sets);

  @override
  Stream<LegoSet?> watchSet(String setId) => Stream.value(sets.where((s) => s.id == setId).firstOrNull);

  @override
  Future<List<SetPart>> fetchSetParts(String setId) async => parts.where((p) => p.setId == setId).toList();
}

Future<void> _pumpApp(
  WidgetTester tester,
  Widget child, {
  required _FakeRepo repo,
  Map<String, Object> initialPrefs = const {},
  Size surfaceSize = const Size(1200, 1000),
}) async {
  SharedPreferences.setMockInitialValues(initialPrefs);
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

  group('AltBuildStore & AltBuildsNotifier', () {
    test('persists alt builds per user and updates taken quantities', () async {
      SharedPreferences.setMockInitialValues({});
      final container = ProviderContainer(
        overrides: [currentUserIdProvider.overrideWithValue('user-1')],
      );
      addTearDown(container.dispose);

      final notifier = container.read(altBuildsProvider.notifier);
      final created = await notifier.addAltBuild(
        setId: 'set-1',
        name: 'Shark Mech',
        rebrickableUrl: 'https://rebrickable.com/mocs/MOC-12345/',
        parts: const [AltBuildPart(partNum: '3001', colorId: 1, quantity: 2)],
      );

      final key = leftoverPartKey('3001', 1, isSpare: false);
      await notifier.setTakenQuantity(altBuildId: created.id, partKey: key, quantity: 2, maxQuantity: 3);

      // Reload with a fresh container to verify persistence.
      final reloaded = ProviderContainer(
        overrides: [currentUserIdProvider.overrideWithValue('user-1')],
      );
      addTearDown(reloaded.dispose);
      final builds = await reloaded.read(altBuildsProvider.future);
      expect(builds.length, 1);
      expect(builds.single.name, 'Shark Mech');
      expect(builds.single.takenByKey[key], 2);

      // Different user sees an isolated empty list.
      final otherUser = ProviderContainer(
        overrides: [currentUserIdProvider.overrideWithValue('user-2')],
      );
      addTearDown(otherUser.dispose);
      expect(await otherUser.read(altBuildsProvider.future), isEmpty);
    });

    test('saves and cleans up local instruction PDFs', () async {
      final tempDir = await Directory.systemTemp.createTemp('alt_pdf_test_');
      addTearDown(() => tempDir.delete(recursive: true));

      final path = await altBuildStore.saveInstructionPdf(
        altBuildId: 'alt-1',
        bytes: Uint8List.fromList([0x25, 0x50, 0x44, 0x46]),
        baseDir: tempDir,
      );
      expect(await altBuildStore.hasInstructionPdfFile(path), isTrue);

      await altBuildStore.deleteInstructionPdf(path);
      expect(await altBuildStore.hasInstructionPdfFile(path), isFalse);
    });
  });

  group('Alt build UI widgets', () {
    testWidgets('ImportAltBuildDialog parses pasted CSV, previews leftovers, and saves', (tester) async {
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

      final saved = await altBuildStore.loadAll('user-1');
      expect(saved.length, 1);
      expect(saved.single.name, 'Submarine');
      expect(saved.single.parts.single.partNum, '3001');
    });

    testWidgets('AltBuildPage displays leftover pieces and persists check-off increments', (tester) async {
      final set = _makeSet();
      final repo = _FakeRepo(
        sets: [set],
        parts: [
          _makePart(1, partNum: '3001', colorId: 1, name: 'Brick 2 x 4', needed: 4),
          _makePart(2, partNum: '3023', colorId: 4, name: 'Plate 1 x 2', needed: 2),
          _makePart(3, partNum: '3024', colorId: 0, name: 'Plate 1 x 1', needed: 1, spare: true),
        ],
      );

      SharedPreferences.setMockInitialValues({});
      final alt = AltBuild(
        id: 'alt-1',
        setId: set.id,
        name: 'Deep Sea Sub',
        rebrickableUrl: 'https://rebrickable.com/mocs/MOC-12345/',
        parts: const [
          AltBuildPart(partNum: '3001', colorId: 1, quantity: 3), // 1 leftover
          AltBuildPart(partNum: '3023', colorId: 4, quantity: 2), // 0 leftover
        ],
        createdAt: DateTime(2025, 1, 2),
        updatedAt: DateTime(2025, 1, 2),
      );
      await altBuildStore.saveAll('user-1', [alt]);

      tester.view.physicalSize = const Size(1200, 1000);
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
            home: AltBuildPage(setId: set.id, altBuildId: alt.id),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Deep Sea Sub'), findsWidgets);
      expect(find.text('Brick 2 x 4'), findsOneWidget);
      expect(find.text('Plate 1 x 2'), findsNothing); // fully used, not leftover
      expect(find.text('0 of 1 leftover pieces taken'), findsOneWidget);

      // Increment taken count specifically on Brick 2 x 4 (non-spare).
      final brickCard = find.ancestor(of: find.text('Brick 2 x 4'), matching: find.byType(Surface)).first;
      await tester.tap(find.descendant(of: brickCard, matching: find.bySemanticsLabel('Increase taken count')));
      await tester.pumpAndSettle();

      expect(find.text('1 of 1 leftover pieces taken'), findsOneWidget);
      expect(find.text('100%'), findsOneWidget);

      // Switch filter to Taken -> Brick 2 x 4 stays visible, Spare is hidden.
      await tester.tap(find.text('Taken'));
      await tester.pumpAndSettle();
      expect(find.text('Brick 2 x 4'), findsOneWidget);
      expect(find.text('Plate 1 x 1'), findsNothing);

      // Switch filter to Spares -> Plate 1 x 1 is shown.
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
      );

      SharedPreferences.setMockInitialValues({});
      await altBuildStore.saveAll('user-1', [
        AltBuild(
          id: 'alt-1',
          setId: set.id,
          name: 'Mini Crab',
          parts: const [AltBuildPart(partNum: '3001', colorId: 1, quantity: 1)],
          createdAt: DateTime(2025, 1, 2),
          updatedAt: DateTime(2025, 1, 2),
        ),
      ]);

      tester.view.physicalSize = const Size(1200, 1000);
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
            home: DetailsPage(setId: set.id),
          ),
        ),
      );
      await tester.pumpAndSettle();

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
      );

      SharedPreferences.setMockInitialValues({});
      await altBuildStore.saveAll('user-1', [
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
      ]);

      tester.view.physicalSize = const Size(390, 844);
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
            home: AltBuildPage(setId: set.id, altBuildId: 'alt-phone'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Compact Rover (MOC-42)'), findsWidgets);
      expect(find.text('1 piece in CSV not in set'), findsOneWidget);
      expect(find.text('Brick 2 x 4'), findsOneWidget);
    });
  });
}
