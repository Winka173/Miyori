import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miyori/core/couple_journal.dart';
import 'package:miyori/core/domain.dart';
import 'package:miyori/core/model.dart';
import 'package:miyori/core/print_layers.dart';
import 'package:miyori/core/scrapbook.dart';
import 'package:miyori/core/storage.dart';
import 'package:miyori/ui/design.dart';
import 'package:miyori/ui/doodle.dart';
import 'package:miyori/ui/scrapbook.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const photoA = '11111111-2222-4333-8444-555555555555.jpg';
const photoB = '22222222-2222-4333-8444-555555555555.jpg';
const preview = '33333333-2222-4333-8444-555555555555.png';
const entryId = '44444444-2222-4333-8444-555555555555';

ScrapbookDoc _doc() => const ScrapbookDoc(
  paper: 1,
  pattern: 'grid',
  layers: [
    ScrapLayer.photo(photoA, aspect: 1.5, frame: 'polaroid', x: .4, y: .4),
    ScrapLayer.tape(2, x: .4, y: .15),
    ScrapLayer.print(PrintLayer('Our day', color: Color(0xff4a2c33))),
    ScrapLayer.print(PrintLayer('♡', art: 'heart', scale: .12)),
  ],
);

Json _data({ScrapbookDoc? doc, String? image = preview}) => scrapbookData(
  doc ?? _doc(),
  title: 'Picnic',
  date: '2026-12-10',
  preview: image,
  createdAt: '2026-12-10T08:00:00.000Z',
);

Entry _doodle(Json data, List<String> media) => Entry(
  id: entryId,
  kind: 'journal',
  owner: entryId,
  data: {
    'entryType': 'doodle',
    'title': 'Hearts',
    'date': '2026-12-10',
    'createdAt': '2026-12-10T08:00:00.000Z',
    'media': media,
    ...data,
  },
  scope: 'private',
  updated: DateTime.utc(2026, 12, 10),
  operation: entryId,
);

const _stroke = {
  'color': 0xff38243d,
  'width': .012,
  'points': [
    [.1, .1],
    [.2, .3],
  ],
};

Future<World> _world(Directory root) async {
  final vault = await Vault.open(
    databaseFactoryFfi,
    '${root.path}/w',
    SecretKey(newKey()),
  );
  final world = World(vault);
  await world.initialize(tick: false);
  return world;
}

Future<void> _settle(WidgetTester tester, bool Function() done) async {
  for (var i = 0; i < 400 && !done(); i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 25)),
    );
    await tester.pump(const Duration(milliseconds: 20));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  group('scrapbook document', () {
    test('a saved page validates and lists its media', () {
      final data = _data();
      expect(validScrapbook(data), isTrue);
      expect(data['media'], [preview, photoA]);
      expect(_data(image: null)['media'], [photoA]);
      expect(validScrapbook(_data(image: null)), isTrue);
    });

    test('the document survives a round trip', () {
      final read = ScrapbookDoc.read(_doc().toJson());
      expect(read.paper, 1);
      expect(read.pattern, 'grid');
      expect(read.layers.map((l) => l.kind), [
        ScrapLayerKind.photo,
        ScrapLayerKind.tape,
        ScrapLayerKind.print,
        ScrapLayerKind.print,
      ]);
      expect(read.layers.first.media, photoA);
      expect(read.layers.first.aspect, 1.5);
      expect(read.layers.first.x, closeTo(.4, 1e-9));
      expect(read.layers[1].style, 2);
      expect(read.layers[2].print!.text, 'Our day');
      expect(read.layers[3].print!.art, 'heart');
    });

    test('lenient reading clamps and skips unknown layers', () {
      final read = ScrapbookDoc.read({
        'paper': 99,
        'pattern': 'zigzag',
        'layers': [
          {'type': 'photo', 'media': photoA, 'x': 9, 'scale': 40},
          {'type': 'hologram'},
          {'type': 'photo', 'media': 'not a file'},
        ],
      });
      expect(read.paper, 0);
      expect(read.pattern, 'plain');
      expect(read.layers, hasLength(1));
      expect(read.layers.single.x, 1);
      expect(read.layers.single.scale, 1);
    });

    test('limits and references are enforced', () {
      Json with_(Json patch) => {..._data(), ...patch};
      final tooMany = ScrapbookDoc(
        layers: [
          for (var i = 0; i <= maxScrapbookLayers; i++)
            const ScrapLayer.tape(0),
        ],
      );
      expect(validScrapbook(_data(doc: tooMany)), isFalse);

      final photos = [
        for (var i = 0; i <= maxScrapbookPhotos; i++)
          ScrapLayer.photo(
            '${'$i' * 8}-2222-4333-8444-555555555555.jpg',
            aspect: 1,
          ),
      ];
      expect(validScrapbook(_data(doc: ScrapbookDoc(layers: photos))), isFalse);

      final layers = (_data()['layers'] as List).cast<Json>();
      Json layer(int index, Json patch) => with_({
        'layers': [
          for (var i = 0; i < layers.length; i++)
            i == index ? {...layers[i], ...patch} : layers[i],
        ],
      });
      expect(validScrapbook(layer(0, {'x': 1.5})), isFalse);
      expect(validScrapbook(layer(0, {'scale': 3})), isFalse);
      expect(validScrapbook(layer(0, {'rotation': 9})), isFalse);
      expect(validScrapbook(layer(0, {'media': photoB})), isFalse);
      expect(validScrapbook(layer(0, {'frame': 'gold'})), isFalse);
      expect(validScrapbook(layer(0, {'bytes': 'AAAA'})), isFalse);
      expect(validScrapbook(layer(1, {'style': 40})), isFalse);
      expect(validScrapbook(layer(2, {'text': 'x' * 101})), isFalse);
      expect(validScrapbook(layer(2, {'type': 'doodle'})), isFalse);
      expect(
        validScrapbook(
          with_({
            'layers': [
              ...layers,
              {'type': 'image', 'data': 'iVBORw0KGgo='},
            ],
          }),
        ),
        isFalse,
      );
      // Media must be a placed photo or the preview, never a video.
      expect(
        validScrapbook(
          with_({
            'media': [preview, photoA, photoB],
          }),
        ),
        isFalse,
      );
      expect(
        validScrapbook(
          with_({
            'media': [preview, photoA, photoA],
          }),
        ),
        isFalse,
      );
      expect(
        validScrapbook(
          with_({'preview': '55555555-2222-4333-8444-555555555555.mp4'}),
        ),
        isFalse,
      );
      expect(validScrapbook(with_({'title': ' '})), isFalse);
      expect(validScrapbook(with_({'paper': 40})), isFalse);
      expect(validScrapbook(with_({'note': 'x' * 100000})), isFalse);
      expect(validScrapbook({'purged': true}), isTrue);
    });

    test('a page renders to a 2160 × 2700 PNG', () async {
      final png = await renderScrapbookPng(_doc());
      expect(png.sublist(1, 4), 'PNG'.codeUnits);
      final header = ByteData.sublistView(png, 16, 24);
      expect(header.getUint32(0), 2160);
      expect(header.getUint32(4), 2700);
    });

    test('hit tests follow the z-order', () {
      final doc = _doc();
      final center = Offset(
        .4 * scrapbookPage.width,
        .15 * scrapbookPage.height,
      );
      expect(hitScrapLayer(center, scrapbookPage, doc.layers), 1);
      expect(hitScrapLayer(Offset.zero, scrapbookPage, doc.layers), isNull);
    });
  });

  group('love doodle data', () {
    test('older doodles stay valid', () {
      final legacy = _doodle(
        {
          'paper': 2,
          'strokes': [_stroke],
        },
        [preview],
      );
      expect(validJournal(legacy), isTrue);
      expect(
        validJournal(_doodle({'paper': 2, 'strokes': []}, [preview])),
        isFalse,
      );
    });

    test('a photo background and layers are checked', () {
      final layer = textLayer('Hi').toJson();
      final annotated = _doodle(
        {
          'paper': 0,
          'strokes': [_stroke],
          'photo': photoA,
          'layers': [layer, stickerLayer('heart').toJson()],
        },
        [preview, photoA],
      );
      expect(validJournal(annotated), isTrue);
      // Text only on a photo is a drawing too.
      expect(
        validJournal(
          _doodle(
            {
              'paper': 0,
              'strokes': [],
              'photo': photoA,
              'layers': [layer],
            },
            [preview, photoA],
          ),
        ),
        isTrue,
      );
      expect(
        validJournal(
          _doodle(
            {
              'paper': 0,
              'strokes': [_stroke],
              'photo': photoA,
            },
            [preview],
          ),
        ),
        isFalse,
      );
      expect(
        validJournal(
          _doodle(
            {
              'paper': 0,
              'strokes': [_stroke],
              'layers': [
                {...layer, 'x': 4},
              ],
            },
            [preview],
          ),
        ),
        isFalse,
      );
      expect(
        validJournal(
          _doodle(
            {
              'paper': 0,
              'strokes': [_stroke],
              'layers': List.filled(13, layer),
            },
            [preview],
          ),
        ),
        isFalse,
      );
    });
  });

  testWidgets('a scrapbook page is composed, undone and saved', (tester) async {
    final (world, root) = (await tester.runAsync(() async {
      final root = await Directory.systemTemp.createTemp('miyori-scrap-');
      final world = await _world(root);
      await world.localSpace('Ari', 'June', DateTime(2024));
      return (world, root);
    }))!;
    addTearDown(() async {
      world.dispose();
      await world.vault.db.close();
      await root.delete(recursive: true);
    });
    tester.view.physicalSize = const Size(600, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      WorldScope(
        world: world,
        child: MaterialApp(
          theme: miyoriTheme(Brightness.light),
          home: const ScrapbookEditor(),
        ),
      ),
    );
    await _settle(tester, () => find.text('Washi tape').evaluate().isNotEmpty);
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(ActionChip, 'Washi tape'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ActionChip, 'Text'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), 'Our picnic');
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(ChoiceChip, 'Our picnic'), findsOneWidget);

    await tester.tap(find.byTooltip('Undo'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(ChoiceChip, 'Our picnic'), findsNothing);
    await tester.tap(find.byTooltip('Redo'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(ChoiceChip, 'Our picnic'), findsOneWidget);

    // The selected text layer can be duplicated and locked.
    await tester.tap(find.widgetWithText(ChoiceChip, 'Our picnic'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byTooltip('Duplicate layer'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Duplicate layer'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(ChoiceChip, 'Our picnic'), findsNWidgets(2));
    await tester.ensureVisible(find.byTooltip('Lock layer'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Lock layer'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Unlock layer'), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, 'Picnic day');
    await tester.pump();
    final save = find.text('Save page');
    await tester.ensureVisible(save);
    await tester.pumpAndSettle();
    await tester.tap(save);
    await _settle(tester, () => world.list(scrapbookKind).isNotEmpty);
    await _settle(tester, () => find.text('Share image').evaluate().isNotEmpty);
    final saved = world.list(scrapbookKind).single;
    expect(saved.title, 'Picnic day');
    expect(saved.isPrivate, isTrue);
    expect(validScrapbook(saved.data), isTrue);
    expect(saved.data['layers'], hasLength(3));
    final image = saved.data['preview'] as String;
    expect(saved.media, [image]);
    expect(
      await tester.runAsync(() => world.vault.file(image).exists()),
      isTrue,
    );
    expect(find.text('Add to journal'), findsOneWidget);
  });

  testWidgets('a doodle keeps text above its strokes', (tester) async {
    final (world, root) = (await tester.runAsync(() async {
      final root = await Directory.systemTemp.createTemp('miyori-doodle-');
      final world = await _world(root);
      await world.localSpace('Ari', 'June', DateTime(2024));
      return (world, root);
    }))!;
    addTearDown(() async {
      world.dispose();
      await world.vault.db.close();
      await root.delete(recursive: true);
    });
    tester.view.physicalSize = const Size(600, 2200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      WorldScope(
        world: world,
        child: MaterialApp(
          theme: miyoriTheme(Brightness.light),
          home: const DoodleEditor(),
        ),
      ),
    );
    await _settle(tester, () => find.text('Draw').evaluate().isNotEmpty);
    await tester.pumpAndSettle();

    final canvas = find.bySemanticsLabel('Drawing canvas');
    await tester.dragFrom(tester.getCenter(canvas), const Offset(60, 40));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ActionChip, 'Text'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), 'Hello you');
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.widgetWithText(FilledButton, 'Save'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Edit layer text'), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, 'Note');
    await tester.pump();
    final save = find.widgetWithText(FilledButton, 'Save');
    await tester.ensureVisible(save);
    await tester.pumpAndSettle();
    await tester.tap(save);
    await _settle(tester, () => world.list('journal').isNotEmpty);
    final saved = world.list('journal').single;
    expect(saved.data['entryType'], 'doodle');
    expect(saved.data['strokes'], hasLength(1));
    expect(saved.data['layers'], hasLength(1));
    expect(saved.media, hasLength(1));
    expect(validJournal(saved), isTrue);
  });
}
