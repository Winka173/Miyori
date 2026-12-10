import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miyori/core/date_ideas.dart';
import 'package:miyori/core/model.dart';
import 'package:miyori/core/storage.dart';
import 'package:miyori/ui/date_planner.dart';
import 'package:miyori/ui/design.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _original = [
  'herbs',
  'pho',
  'bookshop',
  'river',
  'market',
  'postcard',
  'quiet',
  'dishes',
  'museum',
  'skyline',
  'playlist',
  'hands',
  'break',
  'recipe',
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  group('catalog', () {
    test('keeps the original ids first and grows past 60 ideas', () {
      expect(dateIdeaCatalog.length, greaterThanOrEqualTo(60));
      expect(
        dateIdeaCatalog.take(_original.length).map((idea) => idea.id),
        _original,
      );
      final ids = dateIdeaCatalog.map((idea) => idea.id).toList();
      expect(ids.toSet().length, ids.length);
    });

    test('every idea is bilingual, tagged and fits a shared jar pick', () {
      for (final idea in dateIdeaCatalog) {
        for (final text in [idea.en, idea.enNotes, idea.vi, idea.viNotes]) {
          expect(text.trim(), isNotEmpty, reason: idea.id);
        }
        expect(idea.en, isNot(idea.vi), reason: idea.id);
        expect(idea.enNotes, isNot(idea.viNotes), reason: idea.id);
        expect(idea.categories, isNotEmpty, reason: idea.id);
        expect(
          idea.categories.contains(DateCategory.free),
          idea.cost == DateCost.free,
          reason: idea.id,
        );
        for (final vi in [false, true]) {
          expect(
            validDateJarPick({'title': idea.title(vi), 'idea': idea.id}),
            isTrue,
            reason: idea.id,
          );
        }
      }
    });

    test('every category, cost and duration has ideas', () {
      for (final category in DateCategory.values) {
        expect(
          dateIdeaCatalog.where((idea) => idea.categories.contains(category)),
          hasLength(greaterThanOrEqualTo(5)),
          reason: category.label,
        );
      }
      for (final cost in DateCost.values) {
        expect(dateIdeaCatalog.where((idea) => idea.cost == cost), isNotEmpty);
      }
      for (final length in DateLength.values) {
        expect(
          dateIdeaCatalog.where((idea) => idea.length == length),
          isNotEmpty,
        );
      }
    });
  });

  group('records', () {
    test('custom ideas accept current and legacy tags only', () {
      const current = {
        'title': 'Bánh xèo night',
        'body': 'Pour, flip, share.',
        'category': 'Food',
        'budget': 'Small budget',
        'cost': '120.000 ₫',
        'duration': 'A full day',
      };
      const legacy = {
        'title': 'Rainy reading',
        'setting': 'Indoors',
        'budget': 'Free',
        'duration': 'Half a day',
        'interest': 'Rest',
        'weather': 'Rainy day',
      };
      expect(validDateIdea(current), isTrue);
      expect(validDateIdea(legacy), isTrue);
      expect(validDateIdea({...current, 'category': 'Secret'}), isFalse);
      expect(validDateIdea({...current, 'media': <String>[]}), isFalse);
      expect(validDateIdea({...current, 'title': '  '}), isFalse);
      expect(validDateIdea({...current, 'title': 't' * 171}), isFalse);
      expect(validDateIdea({...current, 'body': 'b' * 2001}), isFalse);
      expect(validDateIdea({'body': 'No title'}), isFalse);
      final tags = customDateIdeaTags(legacy);
      expect(tags.categories, {DateCategory.rainyDay, DateCategory.free});
      expect(tags.length, DateLength.halfDay);
      expect(customDateIdeaTags(current).categories, {DateCategory.food});
    });

    test('shared jar picks hold only a title and an idea id', () {
      const pick = {'title': 'Fly a kite', 'idea': 'kite'};
      expect(validDateJarPick(pick), isTrue);
      expect(
        validDateJarPick({
          'title': 'Ours',
          'idea': '10000000-0000-4000-8000-000000000001',
        }),
        isTrue,
      );
      expect(validDateJarPick({...pick, 'idea': 'Kite!'}), isFalse);
      expect(validDateJarPick({...pick, 'note': 'extra'}), isFalse);
      expect(validDateJarPick({'idea': 'kite'}), isFalse);
    });

    test(
      'new custom ideas stay private and are listed with their tags',
      () async {
        final root = await Directory.systemTemp.createTemp(
          'miyori-date-ideas-',
        );
        addTearDown(() => root.delete(recursive: true));
        final world = await _world(root);
        final saved = await world.save(dateIdeaKind, {
          'title': 'Kite at dawn',
          'category': 'Outdoors',
          'budget': 'Free',
          'duration': 'Under an hour',
        }, personal: true);
        expect(saved.isPrivate, isTrue);
        final item = datePlannerItems(
          world,
          vi: false,
        ).singleWhere((item) => item.id == saved.id);
        expect(item.categories, {DateCategory.outdoors, DateCategory.free});
        expect(item.record?.id, saved.id);
        expect(
          datePlannerItems(world, vi: true).first.title,
          dateIdeaCatalog.first.vi,
        );
      },
    );
  });

  testWidgets('filters by category and saves an idea to the Date Jar', (
    tester,
  ) async {
    final (world, root) = (await tester.runAsync(() async {
      final root = await Directory.systemTemp.createTemp('miyori-planner-');
      final world = await _world(root, tearDown: false);
      await world.localSpace('Ari', 'June', DateTime(2024));
      return (world, root);
    }))!;
    addTearDown(() async {
      world.dispose();
      await world.vault.db.close();
      await root.delete(recursive: true);
    });
    tester.view.physicalSize = const Size(480, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      WorldScope(
        world: world,
        child: MaterialApp(
          theme: miyoriTheme(Brightness.light),
          home: const DatePlannerPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Date Planner'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilterChip, 'Long distance'));
    await tester.pumpAndSettle();
    expect(find.text('Write a postcard from today'), findsOneWidget);
    expect(find.text('An herb garden for two'), findsNothing);

    await tester.tap(find.text('Write a postcard from today'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save to Date Jar'));
    for (var i = 0; i < 400 && world.preferences['dateJar'] == null; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    expect(world.preferences['dateJar'], ['postcard']);
    await tester.pumpAndSettle();
    expect(find.text('Remove from Date Jar'), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, 'Date Jar'));
    await tester.pumpAndSettle();
    expect(find.text('Write a postcard from today'), findsOneWidget);
    expect(find.text('Three songs and a story'), findsNothing);
  });
}

Future<World> _world(Directory root, {bool tearDown = true}) async {
  final vault = await Vault.open(
    databaseFactoryFfi,
    '${root.path}/w',
    SecretKey(newKey()),
  );
  final world = World(vault);
  await world.initialize(tick: false);
  if (tearDown) {
    addTearDown(() async {
      world.dispose();
      await vault.db.close();
    });
  }
  return world;
}
