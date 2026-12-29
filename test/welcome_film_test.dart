import 'dart:io';
import 'dart:ui' as ui;

import 'package:cryptography/cryptography.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miyori/core/model.dart';
import 'package:miyori/core/storage.dart';
import 'package:miyori/main.dart';
import 'package:miyori/ui/design.dart' show WorldScope;
import 'package:miyori/ui/welcome_film.dart';
import 'package:miyori/ui/welcome_scenes.dart';
import 'package:miyori/ui/wardrobe.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// With SHOTS_DIR set, every resting page is also written there as a picture.
void main() {
  sqfliteFfiInit();
  final shots = Platform.environment['SHOTS_DIR'];

  Future<World> open(WidgetTester tester) async {
    return (await tester.runAsync(() async {
      if (shots != null) {
        for (final (family, files) in const [
          ('MaterialIcons', ['MaterialIcons-Regular.otf']),
          ('Baloo2', ['Baloo2-700.ttf', 'Baloo2-800.ttf']),
          ('Nunito', ['Nunito-600.ttf', 'Nunito-800.ttf', 'Nunito-900.ttf']),
        ]) {
          final loader = FontLoader(family);
          for (final f in files) {
            loader.addFont(
              rootBundle.load(
                f.endsWith('otf') ? 'fonts/$f' : 'assets/fonts/$f',
              ),
            );
          }
          await loader.load();
        }
      }
      final dir = await Directory.systemTemp.createTemp('miyori-film');
      final vault = await Vault.open(
        databaseFactoryFfi,
        dir.path,
        SecretKey(newKey()),
      );
      final world = World(vault);
      addTearDown(() async {
        world.dispose();
        await vault.db.close();
        await dir.delete(recursive: true);
      });
      await world.initialize(tick: false);
      return world;
    }))!;
  }

  void view(WidgetTester tester, Size size, {double text = 1}) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = text;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  }

  Future<void> mount(WidgetTester tester, World world) async {
    await tester.runAsync(() async {
      await tester.pumpWidget(Miyori(world: world, platform: false));
      await Future<void>.delayed(const Duration(milliseconds: 150));
    });
    await tester.pumpAndSettle();
    if (shots != null) {
      for (var i = 0; i < 24; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 160)),
        );
        await tester.pump();
      }
      await tester.pumpAndSettle();
    }
  }

  Future<void> shot(WidgetTester tester, String name) async {
    if (shots == null) return;
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byType(RepaintBoundary).first,
    );
    await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 1);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      File('$shots/$name.png')
        ..createSync(recursive: true)
        ..writeAsBytesSync(png!.buffer.asUint8List());
    });
  }

  /// A tap that may save the setup draft: the vault needs real time.
  Future<void> tap(WidgetTester tester, Finder what) async {
    await tester.runAsync(() async {
      await tester.tap(what);
      // Past the moment in which a double tap is ignored.
      await Future<void>.delayed(const Duration(milliseconds: 380));
    });
    await tester.pumpAndSettle();
  }

  final button = find.byKey(const ValueKey('film-button'));

  test('the film only dresses the couple in free outfits', () {
    for (final id in filmOutfits) {
      expect(costumes.firstWhere((c) => c.id == id).premium, isFalse);
    }
  });

  for (final (name, size, text, language, dark) in const [
    ('phone', Size(390, 844), 1.0, 'en', false),
    ('phone-vi', Size(390, 844), 1.0, 'vi', false),
    ('phone-dark', Size(390, 844), 1.0, 'en', true),
    ('small-vi', Size(320, 568), 1.0, 'vi', false),
    ('small-large-text', Size(320, 640), 2.0, 'vi', false),
    ('sideways', Size(844, 390), 1.0, 'en', false),
    ('tablet', Size(840, 1180), 1.0, 'en', false),
    ('wide', Size(1280, 800), 1.0, 'en', false),
  ]) {
    testWidgets('$name: Next walks the film to the door', (tester) async {
      view(tester, size, text: text);
      final world = await open(tester);
      await tester.runAsync(() async {
        await world.setting('language', language);
        await world.setting('theme', dark ? 'Dark' : 'Light');
      });
      await mount(tester, world);
      for (var page = 0; page < filmSeconds.length; page++) {
        expect(tester.takeException(), isNull, reason: 'page $page');
        final box = tester.getRect(button);
        expect(
          (Offset.zero & size).contains(box.topLeft) &&
              (Offset.zero & size).contains(box.bottomRight),
          isTrue,
          reason: 'button in view on page $page',
        );
        await shot(tester, '$name-$page');
        if (page < filmSeconds.length - 1) {
          await tap(tester, button);
        }
      }
      final start = language == 'vi'
          ? 'Tạo không gian của hai ta'
          : 'Create our space';
      expect(find.text(start), findsOneWidget);
      // One line and the button: nothing else to read or press.
      expect(
        find.text(
          language == 'vi' ? 'Thế giới nhỏ của hai ta.' : 'Our little world.',
        ),
        findsOneWidget,
      );
      expect(find.byType(TextButton).hitTestable(), findsOneWidget);
      expect(world.exists, isFalse);
      // Through the globe, half way and all the way.
      await tester.runAsync(() => tester.tap(button));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 420));
      await shot(tester, '$name-globe');
      expect(tester.takeException(), isNull);
      await tester.pumpAndSettle();
      expect(button.hitTestable(), findsNothing);
      await shot(tester, '$name-setup');
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a double tap turns one page and Back returns to it', (
    tester,
  ) async {
    view(tester, const Size(390, 844));
    final world = await open(tester);
    await mount(tester, world);
    await tester.tap(button);
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tap(button);
    await tester.pumpAndSettle();
    FilmPainter film() => tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((p) => p.painter)
        .whereType<FilmPainter>()
        .single;
    expect(film().page, 1);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(film().page, 0);
    expect(film().time, filmSeconds[0]);
  });

  testWidgets('pages turn by themselves until Pause or Back', (tester) async {
    view(tester, const Size(390, 844));
    final world = await open(tester);
    await tester.runAsync(() => world.setting('sounds', false));
    await mount(tester, world);
    FilmPainter film() => tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((p) => p.painter)
        .whereType<FilmPainter>()
        .single;
    // The pictures load in real time; after them the first page plays out.
    for (var i = 0; i < 200 && film().page == 0; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump(const Duration(milliseconds: 500));
    }
    expect(film().page, 1);
    await tester.tap(find.byIcon(Icons.pause_rounded));
    await tester.pump();
    final held = film().time;
    await tester.pump(const Duration(seconds: 20));
    await tester.pump(const Duration(seconds: 2));
    expect(film().page, 1);
    expect(film().time, held);
    await tester.tap(find.byIcon(Icons.play_arrow_rounded));
    for (var i = 0; i < 80; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    expect(film().page, filmSeconds.length - 1);
    expect(find.text('Create our space'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(const Duration(seconds: 5));
    expect(film().page, filmSeconds.length - 2);
  });

  testWidgets('reduced motion shows each resting page at once', (tester) async {
    view(tester, const Size(390, 844));
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final world = await open(tester);
    await mount(tester, world);
    for (var page = 0; page < filmSeconds.length; page++) {
      final film = tester
          .widgetList<CustomPaint>(find.byType(CustomPaint))
          .map((p) => p.painter)
          .whereType<FilmPainter>()
          .single;
      expect(film.page, page);
      expect(film.time, filmSeconds[page]);
      if (page < filmSeconds.length - 1) {
        await tap(tester, button);
      }
    }
  });

  testWidgets('Back from the setup rests on the door, not the start', (
    tester,
  ) async {
    view(tester, const Size(390, 844));
    final world = await open(tester);
    await mount(tester, world);
    await tap(tester, find.text('Skip'));
    await tap(tester, button);
    expect(find.text('What should we call you?'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Create our space'), findsOneWidget);
    expect(find.text('Send your heart over'), findsNothing);
  });

  testWidgets('the replay leaves by Skip and by its last button', (
    tester,
  ) async {
    view(tester, const Size(390, 844));
    final world = await open(tester);
    Widget app() => MaterialApp(
      home: WorldScope(
        world: world,
        child: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) =>
                    WorldScope(world: world, child: const WelcomeReplay()),
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.pumpWidget(app());
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tap(tester, find.text('Skip'));
    expect(find.text('open'), findsOneWidget);
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    for (var i = 0; i < filmSeconds.length - 1; i++) {
      await tap(tester, button);
    }
    expect(find.text('Create our space'), findsNothing);
    await tester.tap(find.text('Back to Miyori'));
    await tester.pumpAndSettle();
    expect(find.text('open'), findsOneWidget);
    expect(world.exists, isFalse);
  });
}
