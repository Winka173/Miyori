import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miyori/core/cloud_avatar.dart';
import 'package:miyori/core/domain.dart';
import 'package:miyori/core/model.dart';
import 'package:miyori/core/storage.dart';
import 'package:miyori/main.dart';
import 'package:miyori/ui/design.dart';
import 'package:miyori/ui/doodle.dart';
import 'package:miyori/ui/focus_ring.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<World> _openWorld(WidgetTester tester, {bool setup = false}) async =>
    (await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('miyori-r4');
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
      if (setup) await world.localSpace('An', 'Minh', DateTime(2024));
      await world.setting('language', 'en');
      await world.setting('effects', 'off');
      return world;
    }))!;

void _size(WidgetTester tester, Size size) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
}

Future<void> _waitFor(WidgetTester tester, Finder finder) async {
  await tester.runAsync(() async {
    for (
      var attempt = 0;
      attempt < 50 && finder.evaluate().isEmpty;
      attempt++
    ) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await tester.pump(const Duration(milliseconds: 20));
    }
  });
  await tester.pumpAndSettle();
  expect(finder, findsOneWidget);
}

Future<void> _openJournal(WidgetTester tester, World world) async {
  await tester.pumpWidget(Miyori(world: world, platform: false));
  await tester.pumpAndSettle();
  await tester.tap(
    find.descendant(
      of: find.byType(FloatingNavBar),
      matching: find.text('Journal'),
    ),
  );
  await tester.pumpAndSettle();
}

Finder _field(String label) => find.widgetWithText(TextFormField, label);

Future<void> _writeDiary(WidgetTester tester) async {
  await tester.tap(find.text('Write'));
  await tester.pumpAndSettle();
  await tester.tap(find.widgetWithText(ListTile, 'Diary'));
  await tester.pumpAndSettle();
  await _waitFor(tester, _field('Title'));
}

const _landscape = Size(820, 400);

Future<void> _key(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pumpAndSettle();
}

void _keyboard(WidgetTester tester, double height) {
  tester.view.viewInsets = FakeViewPadding(bottom: height);
  addTearDown(tester.view.resetViewInsets);
}

bool _typingIn(WidgetTester tester, String label) => tester
    .widget<EditableText>(
      find.descendant(of: _field(label), matching: find.byType(EditableText)),
    )
    .focusNode
    .hasFocus;

/// Fresh install up to the name step, opened by touch.
Future<World> _nameStep(WidgetTester tester, Size size) async {
  _size(tester, size);
  final world = await _openWorld(tester);
  await tester.runAsync(() async {
    await tester.pumpWidget(Miyori(world: world, platform: false));
    await Future<void>.delayed(const Duration(milliseconds: 100));
  });
  await tester.pumpAndSettle();
  // The welcome film plays first.
  await tester.runAsync(() async {
    await tester.tap(find.text('Skip'));
    await Future<void>.delayed(const Duration(milliseconds: 380));
  });
  await tester.pumpAndSettle();
  await tester.runAsync(() async {
    await tester.tap(find.text('Create our space'));
    await Future<void>.delayed(const Duration(milliseconds: 100));
  });
  await tester.pumpAndSettle();
  return world;
}

void main() {
  sqfliteFfiInit();

  // MINH33-miyori-01
  testWidgets('landscape Diary keeps the field above the keyboard', (
    tester,
  ) async {
    _size(tester, _landscape);
    tester.view.padding = const FakeViewPadding(top: 24, bottom: 12);
    addTearDown(tester.view.resetPadding);
    final world = await _openWorld(tester, setup: true);
    await _openJournal(tester, world);
    await _writeDiary(tester);
    for (final label in ['Title', 'Reflection']) {
      await tester.ensureVisible(_field(label));
      await tester.pumpAndSettle();
      await tester.tap(_field(label));
      await tester.pumpAndSettle();
      _keyboard(tester, 252);
      await tester.pumpAndSettle();
      await tester.enterText(_field(label), 'Soaked by the river');
      await tester.pumpAndSettle();
      final text = tester.getRect(
        find.descendant(of: _field(label), matching: find.byType(EditableText)),
      );
      expect(find.text('Save').hitTestable(), findsNothing);
      // At least one whole line of what is typed is in view.
      expect(text.top + 20, lessThanOrEqualTo(148), reason: label);
      expect(text.top, greaterThanOrEqualTo(60), reason: label);
      expect(_field(label).hitTestable(at: Alignment.topCenter), findsOne);
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
    }
    // The keyboard is closed: Save is back and what was typed is kept.
    expect(find.text('Save').hitTestable(), findsOneWidget);
    expect(find.text('Soaked by the river'), findsNWidgets(2));
  });

  // MINH33-miyori-02
  for (final size in [_landscape, const Size(390, 844)]) {
    testWidgets('the first Tab of a name step is its field at $size', (
      tester,
    ) async {
      await _nameStep(tester, size);
      await _key(tester, LogicalKeyboardKey.tab);
      expect(_typingIn(tester, 'Your name'), isTrue);
      await tester.enterText(_field('Your name'), 'Minh');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(find.text('And your person?'), findsOneWidget);
      await _key(tester, LogicalKeyboardKey.tab);
      expect(_typingIn(tester, 'Partner’s name'), isTrue);
    });
  }

  // MINH33-miyori-03
  for (final dark in [false, true]) {
    testWidgets('every focused control is ringed, dark=$dark', (tester) async {
      _size(tester, const Size(390, 844));
      final world = await _openWorld(tester, setup: true);
      await tester.runAsync(
        () => world.setting('theme', dark ? 'Dark' : 'Light'),
      );
      await tester.pumpWidget(Miyori(world: world, platform: false));
      await tester.pumpAndSettle();
      const screen = Size(390, 844);
      expect(focusRingRect(screen), isNull);
      final scheme = Theme.of(tester.element(find.byType(FloatingNavBar)))
          .colorScheme;
      bool Function(Symbol, List<dynamic>) ring(Color color, double width) =>
          (method, arguments) =>
              method == #drawRRect &&
              (arguments[1] as Paint).strokeWidth == width &&
              (arguments[1] as Paint).color.toARGB32() == color.toARGB32();
      final stops = <Rect>{};
      for (var i = 0; i < 12; i++) {
        await _key(tester, LogicalKeyboardKey.tab);
        final rect = focusRingRect(screen);
        if (rect == null) continue;
        stops.add(rect);
        expect(
          find
              .descendant(
                of: find.byType(FocusRing),
                matching: find.byType(CustomPaint),
              )
              .first,
          paints
            ..something(ring(scheme.surface, 7))
            ..something(ring(scheme.primary, 3)),
        );
      }
      expect(stops.length, greaterThan(4));
      // A touch takes the ring away.
      await tester.tapAt(const Offset(200, 110));
      await tester.pumpAndSettle();
      expect(focusRingRect(screen), isNull);
    });
  }

  // MINH33-miyori-04
  testWidgets('landscape name steps show their field at once', (tester) async {
    tester.view.padding = const FakeViewPadding(top: 24, bottom: 12);
    addTearDown(tester.view.resetPadding);
    await _nameStep(tester, _landscape);
    expect(_field('Your name').hitTestable(), findsOneWidget);
    final next = tester.getRect(find.text('Continue'));
    expect(tester.getRect(_field('Your name')).overlaps(next), isFalse);
    await tester.tap(_field('Your name'));
    await tester.pumpAndSettle();
    _keyboard(tester, 252);
    await tester.pumpAndSettle();
    await tester.enterText(_field('Your name'), 'Minh');
    await tester.pumpAndSettle();
    expect(_typingIn(tester, 'Your name'), isTrue);
    expect(tester.getRect(find.text('Minh')).bottom, lessThanOrEqualTo(148));
    expect(find.text('Minh').hitTestable(), findsOneWidget);
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(_field('Partner’s name').hitTestable(), findsOneWidget);
  });

  // MINH33-miyori-05
  testWidgets('tile labels never break inside a word at 2.0x', (tester) async {
    _size(tester, const Size(390, 844));
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final world = await _openWorld(tester, setup: true);
    await tester.pumpWidget(Miyori(world: world, platform: false));
    await tester.pumpAndSettle();
    for (final tab in ['Together', 'Us']) {
      await tester.tap(
        find.descendant(
          of: find.byType(FloatingNavBar),
          matching: find.text(tab),
        ),
      );
      await tester.pumpAndSettle();
      var seen = 0;
      for (final grid in find.byType(FeatureGrid).evaluate()) {
        for (final (title, _, _, _) in (grid.widget as FeatureGrid).features) {
          final label = find.descendant(
            of: find.byWidget(grid.widget),
            matching: find.text(title),
          );
          final paragraph = tester.renderObject<RenderParagraph>(
            find.descendant(of: label, matching: find.byType(RichText)),
          );
          for (final word in RegExp(r'\S+').allMatches(title)) {
            final boxes = paragraph.getBoxesForSelection(
              TextSelection(baseOffset: word.start, extentOffset: word.end),
            );
            expect(
              boxes.map((b) => b.top.round()).toSet(),
              hasLength(1),
              reason: '$tab: $title',
            );
            seen++;
          }
        }
      }
      expect(seen, greaterThan(3), reason: tab);
    }
  });

  // MINH33-miyori-06
  testWidgets('status bar icons part from the page', (tester) async {
    for (final (brightness, icons) in [
      (Brightness.light, Brightness.dark),
      (Brightness.dark, Brightness.light),
    ]) {
      final style = miyoriTheme(brightness).appBarTheme.systemOverlayStyle;
      expect(style?.statusBarIconBrightness, icons);
      expect(style?.statusBarBrightness, brightness);
    }
  });

  // MINH33-miyori-07
  testWidgets('Mood Diary writes its date like the Diary', (tester) async {
    _size(tester, const Size(390, 844));
    final world = await _openWorld(tester, setup: true);
    await _openJournal(tester, world);
    await tester.tap(find.text('Write'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, 'Mood Diary'));
    await tester.pumpAndSettle();
    await _waitFor(tester, _field('Journal date'));
    final now = DateTime.now();
    expect(find.text(dayKey(now)), findsNothing);
    expect(
      find.text(
        MaterialLocalizations.of(tester.element(_field('Journal date')))
            .formatShortDate(now),
      ),
      findsOneWidget,
    );
  });

  // MINH33-miyori-09
  testWidgets('landscape Love Doodle canvas fits the page', (tester) async {
    _size(tester, _landscape);
    tester.view.padding = const FakeViewPadding(top: 24, bottom: 12);
    addTearDown(tester.view.resetPadding);
    final world = await _openWorld(tester, setup: true);
    await _openJournal(tester, world);
    await tester.tap(find.text('Write'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.widgetWithText(ListTile, 'Doodle'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, 'Doodle'));
    await tester.pump(const Duration(milliseconds: 600));
    final canvas = find.descendant(
      of: find.byType(DoodleEditor),
      matching: find.byWidgetPredicate(
        (w) => w is SizedBox && w.width == w.height && (w.width ?? 0) > 200,
      ),
    );
    await _waitFor(tester, canvas);
    expect(tester.getSize(canvas.first).height, lessThanOrEqualTo(400 - 80));
  });

  // MINH33-miyori-10, LAN34-miyori-03
  testWidgets('the partner keeps one figure from setup to Home', (
    tester,
  ) async {
    for (final partner in ['Linh', 'An', 'Minh', 'Tom']) {
      await _nameStep(tester, const Size(390, 844));
      await tester.enterText(_field('Your name'), 'Lan');
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      Json? figure() =>
          tester.widgetList<Chibi>(find.byType(Chibi)).last.config;
      final before = figure();
      expect(before, isNotNull);
      await tester.enterText(_field('Partner’s name'), partner);
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pumpAndSettle();
      expect(figure(), before);
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(figure(), before);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    }
  });

  testWidgets('the setup figure of the partner outlives a new look of mine', (
    tester,
  ) async {
    final world = await _openWorld(tester);
    const look = {'hair': 2, 'skin': 2, 'clothes': 1};
    await tester.runAsync(
      () => world.localSpace(
        'Lan',
        'Minh',
        DateTime(2024),
        avatar: const {'hair': 0},
        partnerLook: look,
      ),
    );
    expect(partnerAvatar(world), look);
    await tester.runAsync(() => saveMyAvatar(world, const {'hair': 2}));
    expect(partnerAvatar(world), look);
  });
}
