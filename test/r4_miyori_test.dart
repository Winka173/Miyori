import 'dart:async';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miyori/core/domain.dart';
import 'package:miyori/core/model.dart';
import 'package:miyori/core/storage.dart';
import 'package:miyori/main.dart';
import 'package:miyori/ui/couple_journal.dart';
import 'package:miyori/ui/design.dart';
import 'package:miyori/ui/forms.dart';
import 'package:miyori/ui/roaming_chibi.dart';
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

void main() {
  sqfliteFfiInit();

  testWidgets('Write is clear of the decorative mascot and first entry', (
    tester,
  ) async {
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
    final roamer = find.byType(RoamingChibi);
    expect(
      tester.getRect(roamer).bottom,
      lessThanOrEqualTo(tester.getRect(fab).top),
    );
    final decorative = find.descendant(
      of: roamer,
      matching: find.byType(IgnorePointer),
    );
    expect(tester.widget<IgnorePointer>(decorative).ignoring, isTrue);
    expect(
      find.descendant(of: roamer, matching: find.byType(ExcludeSemantics)),
      findsOneWidget,
    );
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
      await _waitFor(tester, find.text('Our little\nworld.'));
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

      await enterAndContinue('Partner’s name', 'Minh');
      expect(find.text('Start our little world').hitTestable(), findsOneWidget);
    },
  );

  testWidgets('Back waits for a new diary draft and Write restores it', (
    tester,
  ) async {
    _size(tester, const Size(390, 844));
    final world = await _openWorld(tester, setup: true);
    await _openJournal(tester, world);
    Future<void> writeDiary() async {
      await tester.tap(find.text('Write'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ListTile, 'Diary'));
      await tester.pumpAndSettle();
      await _waitFor(tester, _field('Title'));
    }

    await writeDiary();
    final pending = world.diaryWrite = Completer<void>();
    await tester.enterText(_field('Title'), 'An unfinished thought');
    final reflection = _field('Reflection');
    await tester.ensureVisible(reflection);
    await tester.enterText(reflection, 'A few words worth keeping.');
    await tester.runAsync(tester.binding.handlePopRoute);
    await tester.pump();
    expect(find.byType(EntryEditor), findsOneWidget);

    pending.complete();
    await _waitFor(tester, find.text('Write').hitTestable());
    expect(world.list('journal'), isEmpty);
    await writeDiary();
    expect(find.text('An unfinished thought'), findsOneWidget);
    expect(find.text('A few words worth keeping.'), findsOneWidget);
    expect(find.text('Recovered your unsaved draft.'), findsOneWidget);
  });
}
