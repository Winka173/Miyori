import 'package:miyori/core/device.dart';
import 'package:miyori/ui/forms.dart';
import 'package:miyori/core/today_mood.dart';
import 'package:miyori/ui/today_mood.dart';
import 'package:miyori/ui/strings.dart';

import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:cryptography/cryptography.dart';
import 'package:flutter/rendering.dart'
    show RenderParagraph, RenderRepaintBoundary;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miyori/core/model.dart';
import 'package:miyori/core/storage.dart';
import 'package:miyori/main.dart';
import 'package:miyori/ui/chibi_stage.dart';
import 'package:miyori/ui/connect.dart';
import 'package:miyori/ui/design.dart';
import 'package:miyori/ui/home.dart';
import 'package:miyori/ui/love_gestures.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();

  Future<World> openWorld(WidgetTester tester) async {
    return (await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('miyori-r11-layout');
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

  testWidgets('all eight moods have readable labels at 2x text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final world = await openWorld(tester);
    await tester.runAsync(() async {
      await world.localSpace('Lan', 'Minh', DateTime(2024, 2, 14));
    });
    await tester.pumpWidget(
      MaterialApp(
        home: WorldScope(
          world: world,
          child: const Scaffold(
            body: SingleChildScrollView(child: TodayMoodCard()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final card = find.byType(TodayMoodCard).first;
    await tester.ensureVisible(card);
    await tester.pumpAndSettle();
    final context = tester.element(card);
    for (final mood in todayMoods) {
      expect(
        find.descendant(
          of: card,
          matching: find.text(context.miyoriLabel(moodLabel(mood))),
        ),
        findsWidgets,
      );
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('diary privacy text and Save share the scroll view at 2x', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 600);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final world = await openWorld(tester);
    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          home: WorldScope(
            world: world,
            child: const EntryEditor(
              id: 'layout-test',
              title: 'Diary',
              kind: 'journal',
              initial: {'entryType': 'diary'},
              visibility: true,
              fields: [Field('title', 'Title')],
            ),
          ),
        ),
      );
      await world.vault.setting(
        'draft/journal/diary/layout-test',
        <String, dynamic>{},
      );
    });
    await tester.pumpAndSettle();
    final privacy = find.text('Keep this entry in your personal collection.');
    final save = find.widgetWithText(FilledButton, 'Save');
    final scroll = find.byType(Scrollable).first;
    expect(find.descendant(of: scroll, matching: privacy), findsOneWidget);
    expect(find.descendant(of: scroll, matching: save), findsOneWidget);
    await tester.ensureVisible(save);
    expect(tester.getRect(privacy).bottom, lessThan(tester.getRect(save).top));
    expect(privacy.hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the photo booth tile wraps between words at 2x', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final world = await openWorld(tester);
    await tester.runAsync(
      () => world.localSpace('Lan', 'Minh', DateTime(2024, 2, 14)),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: WorldScope(
          world: world,
          child: WorldDirectory(device: DeviceServices()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final label = find.text('Photo booth');
    await tester.scrollUntilVisible(
      label,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    final paragraph = tester.renderObject<RenderParagraph>(label);
    expect(
      paragraph.getBoxesForSelection(
        const TextSelection(baseOffset: 0, extentOffset: 5),
      ),
      hasLength(1),
    );
    expect(
      paragraph.getBoxesForSelection(
        const TextSelection(baseOffset: 6, extentOffset: 11),
      ),
      hasLength(1),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('Welcome shows a usable language picker at 2x text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final world = await openWorld(tester);

    await tester.runAsync(() async {
      await tester.pumpWidget(Miyori(world: world, platform: false));
      // Wait for the vault read queued by Welcome's draft restoration.
      await world.vault.setting('draft/onboarding', <String, dynamic>{});
    });
    await tester.pumpAndSettle();
    final picker = find.byType(LanguagePicker);
    final scroll = find
        .ancestor(of: picker, matching: find.byType(Scrollable))
        .first;
    final viewport = tester.getRect(scroll);
    expect(picker.hitTestable(), findsOneWidget);
    expect(tester.getRect(picker).top, lessThan(viewport.top + 150));
    expect(tester.getRect(picker).bottom, lessThan(viewport.bottom));
    await tester.tap(picker);
    await tester.pumpAndSettle();
    final vietnamese = find.text('Tiếng Việt').hitTestable();
    expect(vietnamese, findsWidgets);
    await tester.runAsync(() async {
      final changed = Completer<void>();
      void listener() {
        if (world.preferences['language'] == 'vi' && !changed.isCompleted) {
          changed.complete();
        }
      }

      world.addListener(listener);
      try {
        await tester.tap(vietnamese.last);
        await tester.pumpAndSettle();
        await changed.future.timeout(const Duration(seconds: 5));
      } finally {
        world.removeListener(listener);
      }
    });
    await tester.pumpAndSettle();
    expect(Localizations.localeOf(tester.element(picker)), const Locale('vi'));

    final cta = find.text('Tạo không gian của hai ta');
    final ctaRect = tester.getRect(cta);
    expect(cta.hitTestable(), findsOneWidget);
    final scrollCue = find.byTooltip('Cuộn để xem thêm');
    expect(scrollCue.hitTestable(), findsOneWidget);
    await tester.tap(scrollCue);
    await tester.pumpAndSettle();
    expect(
      tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position
          .pixels,
      greaterThan(0),
    );
    final story = find.byWidgetPredicate(
      (widget) =>
          widget is ListView && widget.scrollDirection == Axis.horizontal,
    );
    await tester.scrollUntilVisible(
      story,
      240,
      scrollable: find.byType(Scrollable).first,
    );
    expect(tester.getRect(cta), ctaRect);
    for (final (english, translated) in [
      ('Keep every little moment', 'Giữ lại từng khoảnh khắc nhỏ'),
      ('Write your story together', 'Cùng nhau viết câu chuyện'),
      ('Private, on your phone first', 'Riêng tư, lưu trên máy trước tiên'),
    ]) {
      final caption = find.text(translated);
      final cards = find.descendant(
        of: story,
        matching: find.byType(Scrollable),
      );
      await tester.scrollUntilVisible(caption, 170, scrollable: cards);
      await tester.pumpAndSettle();
      expect(caption.hitTestable(), findsOneWidget);
      expect(find.text(english), findsNothing);
    }
    await tester.pumpWidget(const SizedBox.shrink());
    expect(tester.takeException(), isNull);
  });

  for (final (size, ratio, scale, keyboard) in [
    (const Size(2560, 1600), 2.0, 1.0, 660.0),
    (const Size(360, 800), 1.0, 2.0, 320.0),
  ]) {
    testWidgets('Partner setup stays scrollable at $size and ${scale}x text', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = ratio;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final world = await openWorld(tester);
      await tester.runAsync(() async {
        await world.writeDraft('draft/onboarding', world.me, {
          'step': 3,
          'name': 'Lan',
          'look': <String, dynamic>{},
        });
        await tester.pumpWidget(Miyori(world: world, platform: false));
        await world.vault.setting('draft/onboarding', <String, dynamic>{});
      });
      await tester.pumpAndSettle();
      final field = find.byType(EditableText);
      final helper = find.text('Enter your partner’s name.');
      final cta = find.widgetWithText(CandyButton, 'Continue');
      expect(tester.widget<CandyButton>(cta).onPressed, isNull);
      expect(
        tester.getTopLeft(helper).dy,
        greaterThan(tester.getBottomLeft(cta).dy),
      );
      // The field no longer grabs focus by itself (the keyboard hid the date
      // row on a tablet); a tap on it opens the keyboard.
      expect(tester.widget<EditableText>(field).focusNode.hasFocus, isFalse);
      await tester.ensureVisible(field);
      await tester.pumpAndSettle();
      await tester.tap(field, warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(tester.widget<EditableText>(field).focusNode.hasFocus, isTrue);

      tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
      await tester.pumpAndSettle();
      final pinned = tester.getRect(cta);
      final option = find.text('days together so far');
      final scroll = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(option, 140, scrollable: scroll);
      await tester.pumpAndSettle();
      final viewport = tester.getRect(scroll);
      expect(tester.getBottomLeft(option).dy, lessThan(viewport.bottom));
      expect(viewport.bottom, lessThan(pinned.top));
      expect(tester.getRect(cta), pinned);

      await tester.tap(helper);
      await tester.pumpAndSettle();
      expect(field.hitTestable(), findsOneWidget);
      await tester.enterText(field, 'Nam');
      await tester.pumpAndSettle();
      expect(tester.widget<CandyButton>(cta).onPressed, isNotNull);
      await tester.runAsync(() async {
        await tester.pumpWidget(const SizedBox.shrink());
      });
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Home visitor walks above the raised tabs at 2x text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(bottom: 24);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final world = await openWorld(tester);
    await tester.runAsync(() async {
      await world.localSpace('Lan', 'Minh', DateTime(2024, 2, 14));
      await world.setting('language', 'vi');
    });

    await tester.pumpWidget(Miyori(world: world, platform: false));
    await tester.pumpAndSettle();
    final stageFinder = find.byType(ChibiStage);
    final stage = tester.state<ChibiStageState>(stageFinder);
    final played = await tester.runAsync(() async {
      if (!stage.play(ChibiMoment.greet)) return false;
      await stage.prepared;
      return true;
    });
    expect(played, isTrue);
    for (var i = 0; i < 65; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }

    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.descendant(of: stageFinder, matching: find.byType(RepaintBoundary)),
    );
    final navTop = boundary
        .globalToLocal(tester.getTopLeft(find.byType(FloatingNavBar)))
        .dy
        .round();
    await tester.runAsync(() async {
      final image = await boundary.toImage();
      try {
        final data = (await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        ))!;
        final pixels = data.buffer.asUint32List(
          data.offsetInBytes,
          image.width * image.height,
        );
        final top = pixels.indexWhere((pixel) => pixel != 0) ~/ image.width;
        final bottom =
            pixels.lastIndexWhere((pixel) => pixel != 0) ~/ image.width;
        // The old counter lane showed only the top 35 pixels of this sprite.
        expect(bottom - top + 1, greaterThan(35));
        expect(bottom, lessThan(navTop));
      } finally {
        image.dispose();
      }
    });
    await tester.pumpWidget(const SizedBox.shrink());
    expect(tester.takeException(), isNull);
  });

  testWidgets('Landscape Home keeps chibis and their puffs below the date', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(2560, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final world = await openWorld(tester);
    await tester.runAsync(() async {
      await world.localSpace('Minh', 'Lan', DateTime(2024, 2, 14));
      await world.setting('language', 'en');
    });

    await tester.pumpWidget(Miyori(world: world, platform: false));
    await tester.pumpAndSettle();
    final home = tester.element(find.byType(Home));
    final date = find.text(
      MaterialLocalizations.of(home).formatFullDate(DateTime.now()),
    );
    final avatars = find.descendant(
      of: find.byType(LoveTap),
      matching: find.byType(LivelyChibi),
    );
    expect(avatars, findsNWidgets(2));
    final dateBottom = tester.getBottomLeft(date).dy;
    for (final avatar in avatars.evaluate()) {
      final finder = find.byWidget(avatar.widget);
      final bounds = tester.getRect(finder);
      // The sleep puff can rise 40% of the bust width above the sprite.
      expect(bounds.top - bounds.width * .4, greaterThan(dateBottom));
      expect(
        find.descendant(of: finder, matching: find.byType(RepaintBoundary)),
        findsWidgets,
      );
    }
    await tester.pumpWidget(const SizedBox.shrink());
    expect(tester.takeException(), isNull);
  });
}
