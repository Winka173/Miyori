import 'dart:async';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miyori/core/cloud_avatar.dart';
import 'package:miyori/core/domain.dart';
import 'package:miyori/core/model.dart';
import 'package:miyori/core/pet.dart';
import 'package:miyori/core/storage.dart';
import 'package:miyori/main.dart';
import 'package:miyori/ui/couple_journal.dart';
import 'package:miyori/ui/design.dart';
import 'package:miyori/ui/doodle.dart';
import 'package:miyori/ui/forms.dart';
import 'package:miyori/ui/pet.dart';
import 'package:miyori/ui/today_mood.dart';
import 'package:miyori/ui/wardrobe_editor.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _TestWorld extends World {
  _TestWorld(super.vault);

  Completer<void>? diaryWrite;

  @override
  Future<void> writeDraft(String key, String owner, Json? data) async {
    if (key == 'draft/journal/diary/new') await diaryWrite?.future;
    await super.writeDraft(key, owner, data);
  }
}

Future<_TestWorld> _openWorld(
  WidgetTester tester, {
  bool setup = false,
}) async => (await tester.runAsync(() async {
  final dir = await Directory.systemTemp.createTemp('miyori-r4');
  final vault = await Vault.open(
    databaseFactoryFfi,
    dir.path,
    SecretKey(newKey()),
  );
  final world = _TestWorld(vault);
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

/// Leaves the welcome film for its last page, which holds the way in.
Future<void> _skipFilm(WidgetTester tester) async {
  await _waitFor(tester, find.text('Skip'));
  await tester.runAsync(() async {
    await tester.tap(find.text('Skip'));
    await Future<void>.delayed(const Duration(milliseconds: 380));
  });
  await tester.pumpAndSettle();
  expect(find.text('Our little\nworld.'), findsOneWidget);
}

void main() {
  sqfliteFfiInit();

  testWidgets('a tab responds on the first shell frame and after rotation', (
    tester,
  ) async {
    _size(tester, const Size(390, 844));
    final world = await _openWorld(tester, setup: true);
    await tester.runAsync(() => world.setting('effects', 'full'));
    await tester.pumpWidget(Miyori(world: world, platform: false));

    Future<void> tapTab(String label, int index) async {
      final bar = find.byType(FloatingNavBar);
      final tab = find.descendant(of: bar, matching: find.text(label));
      expect(tab.hitTestable(), findsOneWidget);
      await tester.tap(tab);
      await tester.pump();
      expect(tester.widget<FloatingNavBar>(bar).selected, index);
    }

    await tapTab('Journal', 1);
    tester.view.physicalSize = const Size(844, 390);
    await tester.pump();
    await tapTab('Together', 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a phone on its side shows at least three Journal entries', (
    tester,
  ) async {
    _size(tester, const Size(844, 390));
    final world = await _openWorld(tester, setup: true);
    await tester.runAsync(() async {
      for (var i = 0; i < 6; i++) {
        await world.save('journal', {
          'entryType': 'diary',
          'date': '2026-12-1${i + 1}',
          'title': 'Entry $i',
        });
      }
    });
    await _openJournal(tester, world);
    final visible = find.byType(ListTile).hitTestable();
    expect(visible.evaluate().length, greaterThanOrEqualTo(3));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Write is clear of the first entry', (tester) async {
    _size(tester, const Size(360, 740));
    final world = await _openWorld(tester, setup: true);
    await tester.runAsync(
      () => world.save('journal', {
        'entryType': 'diary',
        'date': '2026-12-18',
        'title': 'First entry',
      }),
    );
    await _openJournal(tester, world);

    final fab = find.byType(FloatingActionButton).hitTestable();
    final firstEntry = find.widgetWithText(ListTile, 'First entry');
    expect(fab, findsOneWidget);
    expect(firstEntry.hitTestable(), findsOneWidget);
    expect(
      tester.getRect(firstEntry).bottom,
      lessThan(tester.getTopLeft(fab).dy),
    );

    await tester.tap(find.text('Write'));
    await tester.pumpAndSettle();
    expect(
      find.widgetWithText(ListTile, 'Diary').hitTestable(),
      findsOneWidget,
    );
  });

  testWidgets('the entire empty Journal card can be scrolled above Write', (
    tester,
  ) async {
    _size(tester, const Size(720, 480));
    final world = await _openWorld(tester, setup: true);
    await _openJournal(tester, world);
    final journal = find.byType(CoupleJournal);
    final scrollView = find.descendant(
      of: journal,
      matching: find.byType(CustomScrollView),
    );
    final position = tester
        .state<ScrollableState>(
          find
              .descendant(of: scrollView, matching: find.byType(Scrollable))
              .first,
        )
        .position;
    position.jumpTo(position.maxScrollExtent);
    await tester.pumpAndSettle();

    final card = tester.getRect(find.byType(Empty).hitTestable());
    final viewport = tester.getRect(scrollView);
    final fab = tester.getRect(find.byType(FloatingActionButton).hitTestable());
    final tabs = tester.getRect(find.byType(FloatingNavBar));
    expect(card.top, greaterThanOrEqualTo(viewport.top));
    expect(card.bottom, lessThan(viewport.bottom));
    expect(viewport.bottom, lessThan(fab.top));
    expect(fab.bottom, lessThan(tabs.top));
  });

  testWidgets(
    'Continue stays above the keyboard and outside wardrobe scrolling',
    (tester) async {
      _size(tester, const Size(390, 760));
      addTearDown(tester.view.resetViewInsets);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final world = await _openWorld(tester);
      await tester.pumpWidget(Miyori(world: world, platform: false));
      final create = find.text('Create our space');
      final scrollable = find.byType(Scrollable).first;
      await _skipFilm(tester);
      await tester.scrollUntilVisible(create, 150, scrollable: scrollable);
      await tester.pumpAndSettle();
      await tester.tap(create.hitTestable());
      await tester.pumpAndSettle();
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      await tester.pumpAndSettle();

      final next = find.widgetWithText(CandyButton, 'Continue');
      Future<void> enterAndContinue(String label, String text) async {
        final field = _field(label);
        await tester.scrollUntilVisible(field, 150, scrollable: scrollable);
        await tester.pumpAndSettle();
        await tester.enterText(field, text);
        tester.view.viewInsets = const FakeViewPadding(bottom: 320);
        await tester.pumpAndSettle();
        expect(next.hitTestable(), findsOneWidget);
        expect(tester.getRect(next).bottom, lessThanOrEqualTo(440));
        await tester.tap(next.hitTestable());
        tester.view.resetViewInsets();
        await tester.pumpAndSettle();
      }

      await enterAndContinue('Your name', 'An');
      expect(find.text('Make your chibi'), findsOneWidget);
      final pinned = tester.getRect(next.hitTestable());
      await tester.drag(find.byType(ListView).first, const Offset(0, -450));
      await tester.pumpAndSettle();
      expect(tester.getRect(next.hitTestable()), pinned);
      await tester.tap(next.hitTestable());
      await tester.pumpAndSettle();

      expect(tester.widget<CandyButton>(next).onPressed, isNull);
      expect(
        find.text('Enter your partner’s name.').hitTestable(),
        findsOneWidget,
      );
      await enterAndContinue('Partner’s name', 'Minh');
      expect(find.text('Start our little world').hitTestable(), findsOneWidget);
    },
  );

  testWidgets('landscape wardrobe previews the same chibi that Home uses', (
    tester,
  ) async {
    _size(tester, const Size(1120, 680));
    final world = await _openWorld(tester);
    await tester.pumpWidget(Miyori(world: world, platform: false));
    await _skipFilm(tester);
    final create = find.text('Create our space');
    final scrollable = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(create, 150, scrollable: scrollable);
    await tester.tap(create.hitTestable());
    await tester.pumpAndSettle();
    final name = _field('Your name');
    await tester.scrollUntilVisible(name, 150, scrollable: scrollable);
    await tester.enterText(name, 'Alex');
    final next = find.widgetWithText(CandyButton, 'Continue');
    await tester.tap(next.hitTestable());
    await tester.pumpAndSettle();

    final preview = find.byType(Chibi).first;
    final wardrobe = find.byType(WardrobeEditor);
    final look = tester.widget<Chibi>(preview).config;
    expect(
      tester.getRect(preview).right,
      lessThan(tester.getRect(wardrobe).left),
    );
    expect(find.text('Skin tone').hitTestable(), findsOneWidget);
    expect(look['hair'], 0);
    expect(look['clothes'], 3);

    await tester.tap(next.hitTestable());
    await tester.pumpAndSettle();
    final partner = _field('Partner’s name');
    await tester.scrollUntilVisible(partner, 150, scrollable: scrollable);
    await tester.enterText(partner, 'Sam');
    await tester.pumpAndSettle();
    await tester.tap(next.hitTestable());
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(find.text('Start our little world').hitTestable());
      await tester.pump();
    });
    await _waitFor(tester, find.byType(FloatingNavBar));
    expect(myAvatar(world), look);
    final hero = find.byTooltip('Couple avatars').first;
    expect(
      tester
          .widget<Chibi>(
            find.descendant(of: hero, matching: find.byType(Chibi)).first,
          )
          .longHair,
      isFalse,
    );
  });

  testWidgets('Back from a dirty love letter asks before closing', (
    tester,
  ) async {
    _size(tester, const Size(390, 844));
    final world = await _openWorld(tester, setup: true);
    await tester.pumpWidget(Miyori(world: world, platform: false));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(FloatingNavBar),
        matching: find.text('Together'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Love letters'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Write letter'));
    await tester.pumpAndSettle();
    await _waitFor(tester, _field('Subject'));
    await tester.enterText(_field('Subject'), 'Dear Lan');
    await tester.runAsync(tester.binding.handlePopRoute);
    await tester.pumpAndSettle();
    expect(find.text('Keep your letter draft?'), findsOneWidget);
    expect(find.byType(EntryEditor), findsOneWidget);
    await tester.tap(find.text('Keep editing'));
    await tester.pumpAndSettle();
    expect(find.byType(EntryEditor), findsOneWidget);
  });

  testWidgets('onboarding with a keyboard lands in the name field', (
    tester,
  ) async {
    _size(tester, const Size(390, 844));
    FocusManager.instance.highlightStrategy =
        FocusHighlightStrategy.alwaysTraditional;
    addTearDown(
      () => FocusManager.instance.highlightStrategy =
          FocusHighlightStrategy.automatic,
    );
    final world = await _openWorld(tester);
    await tester.runAsync(() async {
      await tester.pumpWidget(Miyori(world: world, platform: false));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await _skipFilm(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.runAsync(() async {
      await tester.tap(find.text('Create our space'));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pumpAndSettle();
    expect(find.text('What should we call you?'), findsOneWidget);
    final editable = tester.widget<EditableText>(
      find.descendant(
        of: _field('Your name'),
        matching: find.byType(EditableText),
      ),
    );
    expect(editable.focusNode.hasFocus, isTrue);
  });

  testWidgets('Back from a drawn Love Doodle asks before closing', (
    tester,
  ) async {
    _size(tester, const Size(390, 844));
    final world = await _openWorld(tester, setup: true);
    await tester.pumpWidget(Miyori(world: world, platform: false));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(FloatingNavBar),
        matching: find.text('Together'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Love Doodle'));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -200));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Love Doodle'));
    await tester.pump(const Duration(milliseconds: 600));
    final canvas = find.byWidgetPredicate(
      (w) =>
          w is CustomPaint &&
          w.painter.runtimeType.toString() == '_DoodlePainter',
    );
    await _waitFor(tester, canvas);
    await tester.drag(canvas, const Offset(80, 60));
    await tester.pumpAndSettle();
    await tester.runAsync(tester.binding.handlePopRoute);
    await tester.pumpAndSettle();
    expect(find.text('Keep your doodle draft?'), findsOneWidget);
    await tester.tap(find.text('Keep editing'));
    await tester.pumpAndSettle();
    expect(find.byType(DoodleEditor), findsOneWidget);
  });

  testWidgets('a kept letter draft is listed under Drafts', (tester) async {
    _size(tester, const Size(390, 844));
    final world = await _openWorld(tester, setup: true);
    await tester.pumpWidget(Miyori(world: world, platform: false));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(FloatingNavBar),
        matching: find.text('Together'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Love letters'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Write letter'));
    await tester.pumpAndSettle();
    await _waitFor(tester, _field('Subject'));
    await tester.enterText(_field('Subject'), 'Dear Lan');
    await tester.runAsync(tester.binding.handlePopRoute);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save draft'));
    await _waitFor(tester, find.text('Write letter').hitTestable());
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );
    await tester.pump();
    await tester.tap(find.widgetWithText(ChoiceChip, 'Drafts'));
    await tester.pumpAndSettle();
    await _waitFor(tester, find.text('Dear Lan'));
    expect(find.text('The postbox is quiet'), findsNothing);
    await tester.tap(find.text('Dear Lan'));
    await tester.pumpAndSettle();
    await _waitFor(tester, _field('Subject'));
    expect(find.text('Recovered your unsaved draft.'), findsOneWidget);
  });

  testWidgets('Back after only a diary title asks like a love letter', (
    tester,
  ) async {
    _size(tester, const Size(390, 844));
    final world = await _openWorld(tester, setup: true);
    await _openJournal(tester, world);
    await _writeDiary(tester);
    await tester.enterText(_field('Title'), 'Just a title');
    await tester.runAsync(tester.binding.handlePopRoute);
    await tester.pumpAndSettle();
    expect(find.text('Keep your diary draft?'), findsOneWidget);
    expect(find.byType(EntryEditor), findsOneWidget);
  });

  testWidgets('Back waits for a new diary draft and Write restores it', (
    tester,
  ) async {
    _size(tester, const Size(390, 844));
    final world = await _openWorld(tester, setup: true);
    await _openJournal(tester, world);
    await _writeDiary(tester);
    final pending = world.diaryWrite = Completer<void>();
    await tester.enterText(_field('Title'), 'An unfinished thought');
    final reflection = _field('Reflection');
    await tester.ensureVisible(reflection);
    await tester.enterText(reflection, 'A few words worth keeping.');
    await tester.runAsync(tester.binding.handlePopRoute);
    await tester.pumpAndSettle();
    // Typed text asks first: keep as a draft, discard, or keep editing.
    expect(find.text('Keep your diary draft?'), findsOneWidget);
    await tester.tap(find.text('Save draft'));
    await tester.pump();
    expect(find.byType(EntryEditor), findsOneWidget);

    pending.complete();
    await _waitFor(tester, find.text('Write').hitTestable());
    expect(find.text('Diary draft saved.'), findsOneWidget);
    expect(world.list('journal'), isEmpty);
    await _writeDiary(tester);
    expect(find.text('An unfinished thought'), findsOneWidget);
    expect(find.text('A few words worth keeping.'), findsOneWidget);
    expect(find.text('Recovered your unsaved draft.'), findsOneWidget);

    await tester.enterText(_field('Title'), 'Keep this revision too');
    await tester.runAsync(() => tester.tap(find.byType(BackButton)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save draft'));
    await _waitFor(tester, find.text('Write').hitTestable());
    await _writeDiary(tester);
    expect(find.text('Keep this revision too'), findsOneWidget);
  });

  testWidgets('diary keeps Save above insets and saves a civil date', (
    tester,
  ) async {
    _size(tester, const Size(390, 844));
    tester.view.padding = const FakeViewPadding(bottom: 30);
    addTearDown(tester.view.resetPadding);
    addTearDown(tester.view.resetViewInsets);
    final world = await _openWorld(tester, setup: true);
    await _openJournal(tester, world);
    await _writeDiary(tester);
    final date = _field('Journal date');
    final save = find.widgetWithText(FilledButton, 'Save');
    final today = dayKey(DateTime.now());
    expect(
      find.descendant(
        of: date,
        matching: find.text(displayDate(tester.element(date), today)),
      ),
      findsOneWidget,
    );
    expect(find.text(today), findsNothing);
    expect(save.hitTestable(), findsOneWidget);

    await tester.enterText(_field('Title'), 'A saved entry');
    tester.view.viewInsets = const FakeViewPadding(bottom: 320);
    await tester.pumpAndSettle();
    expect(save.hitTestable(), findsOneWidget);
    expect(tester.getBottomRight(save).dy, lessThanOrEqualTo(524));
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    final pinned = tester.getRect(save);
    final media = find.text('Add photos or videos');
    await tester.scrollUntilVisible(
      media,
      200,
      scrollable: find
          .descendant(
            of: find.byType(Content),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.ensureVisible(media);
    await tester.pumpAndSettle();
    expect(media.hitTestable(), findsOneWidget);
    expect(tester.getBottomRight(media).dy, lessThan(pinned.top));
    expect(tester.getRect(save), pinned);

    await tester.runAsync(() => tester.tap(save));
    await _waitFor(tester, find.text('A saved entry'));
    expect(world.list('journal').single.data['date'], today);
  });

  testWidgets('recording a guest mood feeds Mochi on Home', (tester) async {
    _size(tester, const Size(480, 900));
    final world = await _openWorld(tester, setup: true);
    await tester.pumpWidget(Miyori(world: world, platform: false));
    await tester.pumpAndSettle();
    final hungry = find.text('Mochi is hungry. Share how you feel to feed it.');
    final card = find.byType(TodayMoodCard);
    await tester.scrollUntilVisible(
      card,
      250,
      scrollable: find.byType(Scrollable).first,
    );
    final happy = find.descendant(
      of: card,
      matching: find.widgetWithText(InkResponse, 'Happy'),
    );
    await tester.scrollUntilVisible(
      happy,
      150,
      scrollable: find.byType(Scrollable).first,
    );
    await Scrollable.ensureVisible(tester.element(happy), alignment: .5);
    await tester.pumpAndSettle();
    expect(hungry, findsOneWidget);
    await tester.runAsync(() => tester.tap(happy.hitTestable()));
    await _waitFor(tester, find.text('Your mood today'));
    expect(hungry, findsNothing);
    final mochi = tester.widget<PetMochi>(
      find.descendant(of: card, matching: find.byType(PetMochi)),
    );
    expect(
      mochi.pose,
      petPose(
        fed: true,
        upset: false,
        low: false,
        forgiven: false,
        hour: DateTime.now().hour,
      ),
    );
  });
}
