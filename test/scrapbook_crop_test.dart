import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as im;
import 'package:material_ui/material_ui.dart';
import 'package:miyori/core/model.dart';
import 'package:miyori/core/scrapbook.dart';
import 'package:miyori/core/storage.dart';
import 'package:miyori/ui/design.dart';
import 'package:miyori/ui/scrapbook.dart';
import 'package:miyori/ui/scrapbook_crop.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const photoA = '11111111-2222-4333-8444-555555555555.jpg';

/// A [width] × [height] image: red on the left half, blue on the right.
Future<ui.Image> _halves(int width, int height) {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawRect(
    Rect.fromLTWH(0, 0, width / 2, height.toDouble()),
    Paint()..color = const Color(0xffff0000),
  );
  canvas.drawRect(
    Rect.fromLTWH(width / 2, 0, width / 2, height.toDouble()),
    Paint()..color = const Color(0xff0000ff),
  );
  return recorder.endRecording().toImage(width, height);
}

Future<World> _world(Directory root) async {
  final vault = await Vault.open(
    databaseFactoryFfi,
    '${root.path}/w',
    SecretKey(newKey()),
  );
  final world = World(vault);
  await world.initialize(tick: false);
  await world.localSpace('Ari', 'June', DateTime(2024));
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

/// A phone 360 dp wide, text at 130 % and, when [still], reduced motion.
void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(360, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Widget _host(Widget child, {bool still = false}) => MaterialApp(
  theme: miyoriTheme(Brightness.light),
  builder: (context, page) => MediaQuery(
    data: MediaQuery.of(context).copyWith(
      textScaler: const TextScaler.linear(1.3),
      disableAnimations: still,
    ),
    child: page!,
  ),
  home: child,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  group('free crop', () {
    test('corners and edges resize, the body moves, all inside', () {
      const crop = ScrapCrop(.2, .2, .8, .8);
      final corner = crop.drag(CropHandle.bottomRight, .5, .5);
      expect([corner.right, corner.bottom], [1, 1]);
      expect([corner.left, corner.top], [.2, .2]);
      final edge = crop.drag(CropHandle.left, .9, 0);
      expect(edge.left, closeTo(.8 - ScrapCrop.minSide, 1e-9));
      expect(edge.width, closeTo(ScrapCrop.minSide, 1e-9));
      final moved = crop.drag(CropHandle.move, -1, .1);
      expect(moved.left, 0);
      expect(moved.width, closeTo(.6, 1e-9));
      expect(moved.top, closeTo(.3, 1e-9));
      expect(crop.resize(1).isFull, isTrue);
      expect(crop.resize(-1).width, closeTo(ScrapCrop.minSide, 1e-9));
      expect(
        crop.aspectOf(const Size(200, 100)),
        closeTo(2, 1e-9),
        reason: 'a square crop of a wide photo keeps the photo’s pixels',
      );
    });

    test('a touch finds the handle under it', () {
      const crop = ScrapCrop(.25, .25, .75, .75);
      const view = Size(400, 400);
      expect(
        cropHandleAt(crop, const Offset(100, 100), view),
        CropHandle.topLeft,
      );
      expect(
        cropHandleAt(crop, const Offset(300, 200), view),
        CropHandle.right,
      );
      expect(cropHandleAt(crop, const Offset(200, 200), view), CropHandle.move);
      expect(cropHandleAt(crop, const Offset(10, 10), view), isNull);
    });

    test('a crop is stored in the layer and old layers still load', () {
      const crop = ScrapCrop(.1, .2, .6, .9);
      final layer = const ScrapLayer.photo(
        photoA,
        aspect: 1,
      ).copyWith(crop: crop);
      final json = layer.toJson();
      expect(json['crop'], [.1, .2, .6, .9]);
      final doc = ScrapbookDoc(layers: [layer]);
      final data = scrapbookData(doc, title: 'Crop', date: '2026-12-10');
      expect(validScrapbook(data), isTrue);
      expect(ScrapbookDoc.read(data).layers.single.crop, crop);

      // A page saved before free crop existed has no `crop` key.
      final old = {
        'paper': 0,
        'pattern': 'dots',
        'layers': [
          {
            'type': 'photo',
            'media': photoA,
            'aspect': 1.5,
            'frame': 'polaroid',
            'x': .5,
            'y': .5,
            'scale': .6,
            'rotation': 0,
            'locked': false,
          },
        ],
        'title': 'Old page',
        'date': '2025-01-01',
        'media': [photoA],
      };
      expect(validScrapbook(old), isTrue);
      final read = ScrapbookDoc.read(old).layers.single;
      expect(read.crop, isNull);
      expect(read.aspect, 1.5);
      expect(read.toJson().containsKey('crop'), isFalse);

      // Resetting clears the crop.
      expect(layer.copyWith(crop: ScrapCrop.full).crop, isNull);

      Map<String, Object?> withCrop(Object? value) => {
        ...data,
        'layers': [
          {...json, 'crop': value},
        ],
      };
      expect(validScrapbook(withCrop([0, 0, .01, 1])), isFalse);
      expect(validScrapbook(withCrop([0, 0, 2, 1])), isFalse);
      expect(validScrapbook(withCrop('all')), isFalse);
      // Lenient reading drops a broken crop instead of the photo.
      expect(ScrapCrop.read([.5, .5, .5, .5]), isNull);
      expect(ScrapCrop.read([-1, 0, .5, 2]), const ScrapCrop(0, 0, .5, 1));
    });

    test('render and export draw only the cropped part', () async {
      final image = await _halves(200, 100);
      addTearDown(image.dispose);
      Future<im.Pixel> centre(ScrapCrop crop) async {
        final layer = const ScrapLayer.photo(
          photoA,
          aspect: 1,
          frame: 'none',
          rotation: 0,
        ).copyWith(crop: crop);
        final png = await renderScrapbookPng(
          ScrapbookDoc(layers: [layer]),
          photos: {photoA: image},
          scale: .25,
        );
        final decoded = im.decodePng(png)!;
        return decoded.getPixel(decoded.width ~/ 2, decoded.height ~/ 2);
      }

      final right = await centre(const ScrapCrop(.5, 0, 1, 1));
      expect([right.r, right.b], [0, 255]);
      final left = await centre(const ScrapCrop(0, 0, .5, 1));
      expect([left.r, left.b], [255, 0]);
    });
  });

  testWidgets('the crop page shows loading, error and apply at 360 dp', (
    tester,
  ) async {
    _phone(tester);
    final pending = Completer<ui.Image?>();
    await tester.pumpWidget(_host(ScrapCropPage(image: pending.future)));
    await tester.pump();
    expect(find.text('Opening photo…'), findsOneWidget);
    pending.complete(null);
    await tester.pumpAndSettle();
    expect(find.text('This photo could not be opened'), findsOneWidget);
    expect(tester.takeException(), isNull);

    final image = (await tester.runAsync(() => _halves(400, 300)))!;
    addTearDown(image.dispose);
    ScrapCrop? result;
    await tester.pumpWidget(
      _host(
        still: true,
        Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () async => result = await page<ScrapCrop>(
                  context,
                  ScrapCropPage(image: Future.value(image)),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final area = tester.getRect(find.byKey(const ValueKey('crop-area')));
    await tester.dragFrom(
      area.bottomRight - const Offset(2, 2),
      Offset(-area.width / 2, -area.height / 2),
    );
    await tester.pumpAndSettle();
    expect(find.text('Reset'), findsOneWidget);
    await tester.tap(find.byTooltip('Make crop smaller'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Apply crop'));
    await tester.tap(find.text('Apply crop'));
    await tester.pumpAndSettle();
    expect(result, isNotNull);
    expect(result!.right, lessThan(.6));
    expect(result!.bottom, lessThan(.6));
    expect(result!.isFull, isFalse);
  });

  testWidgets('the editor crops a photo freely and saves the crop', (
    tester,
  ) async {
    final (world, root, name) = (await tester.runAsync(() async {
      final root = await Directory.systemTemp.createTemp('miyori-crop-');
      final world = await _world(root);
      final source = File('${root.path}/photo.jpg')
        ..writeAsBytesSync(im.encodeJpg(im.Image(width: 300, height: 200)));
      final name = await world.vault.importFile(source.path);
      await world.writeDraft('draft/scrapbook/new', world.me, {
        ...ScrapbookDoc(
          layers: [ScrapLayer.photo(name, aspect: 1.5, frame: 'none')],
        ).toJson(),
        'id': '44444444-2222-4333-8444-555555555555',
        'base': null,
        'title': 'Cropped',
        'personal': true,
        'media': [name],
      });
      return (world, root, name);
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
    await _settle(
      tester,
      () => find.widgetWithText(ChoiceChip, 'Photo').evaluate().isNotEmpty,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, 'Photo'));
    await tester.pumpAndSettle();
    final crop = find.text('Crop freely');
    await tester.ensureVisible(crop);
    await tester.pumpAndSettle();
    await tester.tap(crop);
    await _settle(
      tester,
      () => find.byKey(const ValueKey('crop-area')).evaluate().isNotEmpty,
    );
    await tester.pumpAndSettle();
    final area = tester.getRect(find.byKey(const ValueKey('crop-area')));
    await tester.dragFrom(
      area.topLeft + const Offset(2, 2),
      Offset(area.width / 2, 0),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Apply crop'));
    await tester.pumpAndSettle();
    expect(find.text('Reset crop'), findsOneWidget);

    final save = find.text('Save page');
    await tester.ensureVisible(save);
    await tester.pumpAndSettle();
    await tester.tap(save);
    await _settle(tester, () => world.list(scrapbookKind).isNotEmpty);
    final saved = world.list(scrapbookKind).single;
    expect(validScrapbook(saved.data), isTrue);
    final layer = ScrapbookDoc.read(saved.data).layers.single;
    expect(layer.crop, isNotNull);
    expect(layer.crop!.left, greaterThan(.4));
    expect(layer.aspect, lessThan(1.5), reason: 'the crop is narrower');
    // The original file is untouched.
    expect(
      await tester.runAsync(() => world.vault.file(name).exists()),
      isTrue,
    );
    await _settle(tester, () => find.text('Share image').evaluate().isNotEmpty);
  });
}
