import 'dart:io';
import 'dart:ui' as ui;

import 'package:cryptography/cryptography.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miyori/core/model.dart';
import 'package:miyori/core/storage.dart';
import 'package:miyori/core/wallpaper.dart';
import 'package:miyori/core/widget_presets.dart';
import 'package:miyori/core/widget_snapshot.dart';
import 'package:miyori/ui/design.dart';
import 'package:miyori/ui/platform_settings.dart';
import 'package:miyori/ui/wallpaper.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _phone = WallpaperTarget('Test phone', 1080, 2400);

Future<ui.Image> _halves(int width, int height) {
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  canvas.drawRect(
    ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    ui.Paint()..color = const Color(0xffff0000),
  );
  canvas.drawRect(
    ui.Rect.fromLTWH(width.toDouble(), 0, width.toDouble(), height.toDouble()),
    ui.Paint()..color = const Color(0xff0000ff),
  );
  return recorder.endRecording().toImage(width * 2, height);
}

Future<Color> _pixel(ui.Image image, int x, int y) async {
  final data = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
  final offset = (y * image.width + x) * 4;
  return Color.fromARGB(
    data.getUint8(offset + 3),
    data.getUint8(offset),
    data.getUint8(offset + 1),
    data.getUint8(offset + 2),
  );
}

Future<World> _world() async {
  final folder = await Directory.systemTemp.createTemp('miyori-wallpaper-');
  final vault = await Vault.open(
    databaseFactoryFfi,
    folder.path,
    SecretKey(newKey()),
  );
  final world = World(vault);
  await world.initialize(tick: false);
  await world.localSpace('Nhi', 'Linh', DateTime(2024, 2, 29));
  addTearDown(() async {
    world.dispose();
    await vault.db.close();
    await folder.delete(recursive: true);
  });
  return world;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  group('wallpaper sizes', () {
    test('a single wallpaper matches the screen and a pair is two wide', () {
      for (final template in WallpaperTemplate.values) {
        final canvas = wallpaperCanvas(template, _phone);
        final logical = wallpaperLogicalSize(template, _phone);
        final ratio = wallpaperPixelRatio(_phone);
        final phones = template == WallpaperTemplate.pair ? 2 : 1;
        expect(canvas.width, 1080 * phones);
        expect(canvas.height, 2400);
        expect(logical.width * ratio, closeTo(canvas.width, .001));
        expect(logical.height * ratio, closeTo(canvas.height, .001));
      }
    });

    test('the screen target is portrait and bounded', () {
      final landscape = WallpaperTarget.screen(const Size(2400.4, 1079.6));
      expect((landscape.width, landscape.height), (1080, 2400));
      final huge = WallpaperTarget.screen(const Size(9000, 12000));
      expect(huge.height, maxWallpaperSide);
      expect(landscape, const WallpaperTarget('Other label', 1080, 2400));
    });

    test('pair halves cover the canvas without overlap', () {
      final left = wallpaperHalf(WallpaperSide.left, _phone);
      final right = wallpaperHalf(WallpaperSide.right, _phone);
      expect(left, const Rect.fromLTWH(0, 0, 1080, 2400));
      expect(right, const Rect.fromLTWH(1080, 0, 1080, 2400));
      expect(left.overlaps(right), isFalse);
    });

    test('text and stored designs are bounded', () {
      expect(wallpaperText('  a   b  ', 10), 'a b');
      expect(wallpaperText('x' * 200, wallpaperQuoteLimit).length, 120);
      expect(wallpaperImageName('a.JPG'), isTrue);
      expect(wallpaperImageName('a.mp4'), isFalse);
      final design = wallpaperDesign(
        template: WallpaperTemplate.pair,
        palette: 'rose',
        quote: 2,
      );
      expect(validWallpaperDesign(design), isTrue);
      expect(validWallpaperDesign({...design, 'quote': 99}), isFalse);
      expect(validWallpaperDesign({...design, 'template': 'x'}), isFalse);
    });
  });

  test('a pair splits into a left and a right phone image', () async {
    final source = await _halves(120, 200);
    const target = WallpaperTarget('Small', 120, 200);
    final images = await wallpaperImages(
      WallpaperTemplate.pair,
      target,
      source,
    );
    source.dispose();
    expect(images, hasLength(2));
    for (final image in images) {
      expect((image.width, image.height), (120, 200));
    }
    expect(await _pixel(images[0], 0, 0), const Color(0xffff0000));
    expect(await _pixel(images[0], 119, 199), const Color(0xffff0000));
    expect(await _pixel(images[1], 0, 0), const Color(0xff0000ff));
    expect(await _pixel(images[1], 119, 199), const Color(0xff0000ff));
    final single = await wallpaperImages(
      WallpaperTemplate.counter,
      target,
      await _halves(60, 200),
    );
    expect(single, hasLength(1));
    expect((single.single.width, single.single.height), (120, 200));
  });

  for (final template in [
    WallpaperTemplate.counter,
    WallpaperTemplate.hill,
    WallpaperTemplate.quote,
    WallpaperTemplate.pair,
  ]) {
    testWidgets('${template.name} renders at the screen size', (tester) async {
      const target = WallpaperTarget('Tiny', 360, 800);
      final key = GlobalKey();
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: FittedBox(
              child: RepaintBoundary(
                key: key,
                child: WallpaperArt(
                  template: template,
                  palette: MiyoriPalette.matcha,
                  target: target,
                  content: WallpaperContent(
                    myName: 'Nhi',
                    partnerName: 'Linh',
                    start: DateTime(2024, 2, 29),
                    today: DateTime(2026, 12, 10),
                    quote: wallpaperQuotes.first,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      if (template != WallpaperTemplate.pair) {
        expect(find.textContaining('Nhi & Linh'), findsOneWidget);
      }
      if (template == WallpaperTemplate.counter) {
        expect(find.text('1015'), findsOneWidget);
      }
      final images = await tester.runAsync(
        () => renderWallpapers(
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary,
          template,
          target,
        ),
      );
      expect(images, hasLength(template == WallpaperTemplate.pair ? 2 : 1));
      for (final image in images!) {
        expect((image.width, image.height), (360, 800));
        image.dispose();
      }
    });
  }

  group('widget presets', () {
    const id = '11111111-2222-4333-8444-555555555555';

    test('styles accept only known tokens', () {
      expect(validWidgetStyle(const WidgetStyle().toJson()), isTrue);
      expect(validWidgetStyle({'palette': 'cherry'}), isTrue);
      expect(validWidgetStyle({'palette': 'neon'}), isFalse);
      expect(validWidgetStyle({'text': 'Our secret'}), isFalse);
      expect(validWidgetStyle({'private': 'yes'}), isFalse);
      expect(validWidgetStyle('cherry'), isFalse);
      for (final template in widgetTemplates) {
        expect(validWidgetStyle(template.style.toJson()), isTrue);
        expect(WidgetStyle.fromJson(template.style.toJson()), template.style);
      }
    });

    test('templates have unique ids and many distinct structures', () {
      expect(
        widgetTemplates.map((t) => t.id).toSet(),
        hasLength(widgetTemplates.length),
      );
      expect(widgetTemplates.length, greaterThanOrEqualTo(28));
      expect(distinctWidgetTemplates, greaterThanOrEqualTo(20));
    });

    test('presets validate, save, replace and delete', () {
      final preset = WidgetPreset(
        id: id,
        name: '  Our counter  ',
        surface: WidgetSurface.counter,
        style: widgetTemplates[2].style,
      );
      final saved = savedWidgetPresets(null, preset);
      expect(saved.single['name'], 'Our counter');
      expect(validWidgetPreset(saved.single), isTrue);
      expect(validWidgetPreset({...saved.single, 'name': ''}), isFalse);
      expect(validWidgetPreset({...saved.single, 'name': 'x' * 41}), isFalse);
      expect(validWidgetPreset({...saved.single, 'id': 'nope'}), isFalse);
      expect(validWidgetPreset({...saved.single, 'surface': 'x'}), isFalse);
      expect(
        validWidgetPreset({
          ...saved.single,
          'style': {'body': 'secret'},
        }),
        isFalse,
      );
      final renamed = savedWidgetPresets(
        saved,
        WidgetPreset(
          id: id,
          name: 'Renamed',
          surface: WidgetSurface.galaxy,
          style: const WidgetStyle(),
        ),
      );
      expect(readWidgetPresets(renamed).single.name, 'Renamed');
      expect(readWidgetPresets([...renamed, 'junk', 4]), hasLength(1));
      expect(removedWidgetPreset(renamed, id), isEmpty);
      expect(
        () => savedWidgetPresets(
          null,
          WidgetPreset(
            id: id,
            name: ' ',
            surface: WidgetSurface.counter,
            style: const WidgetStyle(),
          ),
        ),
        throwsFormatException,
      );
      final full = [
        for (var i = 0; i < widgetPresetLimit; i++)
          WidgetPreset(
            id: '11111111-2222-4333-8444-${i.toString().padLeft(12, '0')}',
            name: 'P$i',
            surface: WidgetSurface.counter,
            style: const WidgetStyle(),
          ).toJson(),
      ];
      expect(() => savedWidgetPresets(full, preset), throwsFormatException);
    });

    test(
      'snapshot rows gain an optional style and private redaction',
      () async {
        final world = await _world();
        final now = DateTime(2026, 12, 10, 9);
        await world.save('memory', {'title': 'Beach day'});
        await world.setting('widget', true);
        await world.setting('widgetDetail', true);
        final plain = widgetSnapshot(world, now);
        for (final surface in WidgetSurface.values) {
          expect((plain[surface.name] as Map).containsKey('style'), isFalse);
        }
        expect(plain['memories']['text'], 'Beach day');

        await world.setting(
          widgetStyleKey(WidgetSurface.memories),
          const WidgetStyle(palette: WidgetPalette.cherry).toJson(),
        );
        final styled = widgetSnapshot(world, now);
        expect(styled['memories']['style']['palette'], 'cherry');
        expect(styled['memories']['text'], 'Beach day');
        expect(styled['counter'], plain['counter']);

        await world.setting(
          widgetStyleKey(WidgetSurface.memories),
          const WidgetStyle(private: true).toJson(),
        );
        final private = widgetSnapshot(world, now)['memories'] as Map;
        expect(private.containsKey('text'), isFalse);
        expect(private.containsKey('link'), isFalse);
        expect(private['count'], 1);
        expect(private['style']['private'], isTrue);

        // A default or malformed style leaves the row untouched.
        await world.setting(widgetStyleKey(WidgetSurface.memories), {
          'text': 'x',
        });
        expect(
          (widgetSnapshot(world, now)['memories'] as Map).containsKey('style'),
          isFalse,
        );
        expect(redactedWidgetRow(WidgetSurface.coupon, {'text': 'x'}), isEmpty);
      },
    );
  });

  group('pages', () {
    Future<World> open(WidgetTester tester) async {
      final folder = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('miyori-wallpaper-page-'),
      ))!;
      final world = (await tester.runAsync(() async {
        final vault = await Vault.open(
          databaseFactoryFfi,
          folder.path,
          SecretKey(newKey()),
        );
        final world = World(vault);
        await world.initialize(tick: false);
        await world.localSpace('Nhi', 'Linh', DateTime(2024, 2, 29));
        await world.setting('widget', true);
        return world;
      }))!;
      addTearDown(
        () => tester.runAsync(() async {
          world.dispose();
          await world.vault.db.close();
          await folder.delete(recursive: true);
        }),
      );
      return world;
    }

    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 4; i++) {
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
      }
      await tester.pump(const Duration(milliseconds: 400));
    }

    testWidgets('the wallpaper page previews every template', (tester) async {
      final world = await open(tester);
      await tester.pumpWidget(
        WorldScope(
          world: world,
          child: const MaterialApp(home: CoupleWallpapers()),
        ),
      );
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byType(WallpaperArt), findsOneWidget);
      for (final template in WallpaperTemplate.values) {
        await tester.tap(find.text(template.label));
        await tester.pump(const Duration(milliseconds: 300));
        expect(
          tester.widget<WallpaperArt>(find.byType(WallpaperArt)).template,
          template,
        );
        expect(
          find.text('Left half'),
          template == WallpaperTemplate.pair ? findsOneWidget : findsNothing,
        );
      }
    });

    testWidgets('the design editor saves a preset and applies a style', (
      tester,
    ) async {
      final world = await open(tester);
      await tester.pumpWidget(
        WorldScope(
          world: world,
          child: const MaterialApp(home: WidgetDesignEditor()),
        ),
      );
      await tester.pump(const Duration(milliseconds: 600));
      await tester.tap(find.text('Cherry Pop'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.scrollUntilVisible(
        find.text('Save design'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Save design'));
      await settle(tester);
      final presets = readWidgetPresets(world.preferences[widgetPresetsKey]);
      expect(presets.single.name, 'Cherry Pop');
      expect(presets.single.style.palette, WidgetPalette.cherry);
      await tester.tap(find.text('Use on my widget'));
      await settle(tester);
      expect(
        widgetStyleFor(world.preferences, WidgetSurface.counter)?.palette,
        WidgetPalette.cherry,
      );
    });
  });
}
