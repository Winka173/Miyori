import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miyori/core/galaxy.dart';
import 'package:miyori/core/model.dart';
import 'package:miyori/core/premium.dart';
import 'package:miyori/core/storage.dart';
import 'package:miyori/core/tree_growth.dart';
import 'package:miyori/ui/design.dart';
import 'package:miyori/ui/paywall.dart';
import 'package:miyori/ui/world_views.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<World> _world({DateTime? start}) async {
  final folder = await Directory.systemTemp.createTemp('miyori-galaxy-tree-');
  final vault = await Vault.open(
    databaseFactoryFfi,
    folder.path,
    SecretKey(newKey()),
  );
  final world = World(vault);
  await world.initialize(tick: false);
  await world.localSpace('Nhi', 'Linh', start ?? DateTime(2020, 2, 29));
  addTearDown(() async {
    world.dispose();
    await vault.db.close();
    await folder.delete(recursive: true);
  });
  return world;
}

void main() {
  setUpAll(sqfliteFfiInit);

  group('galaxy data', () {
    test('older galaxy records keep their sky, colour and links', () {
      final legacy = <String, dynamic>{
        'sky': 'Aurora',
        'color': 'Pink',
        'edges': ['a/b', 'b/c', 'x/y'],
      };
      final prefs = starPrefs(legacy, 'a');
      expect(prefs.pinned, isFalse);
      expect(prefs.hidden, isFalse);
      expect(prefs.color, isNull);
      final pinned = withStarPrefs(legacy, 'a', {
        'pinned': true,
        'color': 'Mint',
        'style': 'Heart',
        'note': 'Our first trip',
        'date': '2024-05-01',
      });
      expect(pinned['sky'], 'Aurora');
      expect(pinned['edges'], legacy['edges']);
      final stored = starPrefs(pinned, 'a');
      expect(stored.pinned, isTrue);
      expect(stored.color, 'Mint');
      expect(stored.style, 'Heart');
      expect(stored.note, 'Our first trip');
      expect(stored.date, '2024-05-01');
      final cleared = withStarPrefs(pinned, 'a', {
        'pinned': false,
        'color': null,
        'style': null,
        'note': null,
        'date': null,
      });
      expect((cleared['stars'] as Map).containsKey('a'), isFalse);
    });

    test('ignores malformed star preferences', () {
      final data = <String, dynamic>{
        'stars': {
          'a': {'color': 'Neon', 'style': 7, 'date': '2024-02-30'},
          'b': 'nope',
        },
      };
      final prefs = starPrefs(data, 'a');
      expect(prefs.color, isNull);
      expect(prefs.style, isNull);
      expect(prefs.date, isNull);
      expect(starPrefs(data, 'b').pinned, isFalse);
      expect(starPrefs(null, 'c').hidden, isFalse);
    });
  });

  group('moment approval', () {
    test('new moments wait for approval by default', () async {
      final world = await _world();
      expect(automaticMoments(world.preferences), isFalse);
      final memory = await world.save('memory', {'title': 'Picnic'});
      final other = await world.save('memory', {'title': 'Rainy walk'});
      await world.save('memory', {'title': 'Mine'}, personal: true);
      expect(readGrowth(world.preferences['treeGrowth']), isEmpty);

      final pending = pendingMoments(world, DateTime.now());
      expect(pending.map((moment) => moment.key), contains(memory.id));
      expect(pending.map((moment) => moment.key), contains(other.id));
      expect(pending.where((moment) => moment.entry?.title == 'Mine'), isEmpty);
      expect(
        pending.where((moment) => moment.kind == 'anniversary'),
        isNotEmpty,
      );
      expect(starApproved(world, null, memory), isFalse);

      await acceptMoments(world, pending.where((m) => m.key == memory.id));
      expect(
        readGrowth(world.preferences['treeGrowth']).map((mark) => mark.source),
        [memory.id],
      );
      expect(starApproved(world, galaxyOf(world)?.data, memory), isTrue);

      await dismissMomentKeys(world, [other.id]);
      var keys = pendingMoments(world, DateTime.now()).map((m) => m.key);
      expect(keys, isNot(contains(other.id)));
      expect(keys, isNot(contains(memory.id)));
      expect(dismissedMomentList(world, DateTime.now()).map((m) => m.key), [
        other.id,
      ]);

      await restoreMomentKeys(world, [other.id]);
      keys = pendingMoments(world, DateTime.now()).map((m) => m.key);
      expect(keys, contains(other.id));

      // Accepted marks are retained after the source is deleted.
      await world.save('memory', {}, id: memory.id, merge: true, deleted: true);
      expect(
        readGrowth(world.preferences['treeGrowth']).map((mark) => mark.source),
        contains(memory.id),
      );
      expect(
        pendingMoments(world, DateTime.now()).map((m) => m.key),
        isNot(contains(memory.id)),
      );
    });

    test('automatic mode adds waiting and new moments', () async {
      final world = await _world();
      final first = await world.save('memory', {'title': 'First'});
      final skipped = await world.save('memory', {'title': 'Skipped'});
      await dismissMomentKeys(world, [skipped.id]);
      await setMomentApproval(world, true);
      expect(pendingMoments(world, DateTime.now()), isEmpty);
      final sources = readGrowth(world.preferences['treeGrowth'])
          .map((mark) => mark.source);
      expect(sources, contains(first.id));
      expect(sources, isNot(contains(skipped.id)));
      expect(
        sources.where((key) => key.startsWith('anniversary/')),
        isNotEmpty,
      );
      final later = await world.save('memory', {'title': 'Later'});
      expect(
        readGrowth(world.preferences['treeGrowth']).map((mark) => mark.source),
        contains(later.id),
      );
      await setMomentApproval(world, false);
      final asked = await world.save('memory', {'title': 'Asked'});
      expect(pendingMoments(world, DateTime.now()).map((m) => m.key), [
        asked.id,
      ]);
    });

    test('existing stars stay after upgrading', () async {
      final world = await _world();
      final since = momentReviewSince(world.preferences);
      expect(since, isNotNull);
      // A ledger written before approval existed keeps its stars.
      final memory = await world.save('memory', {'title': 'Old'});
      await world.setting('treeGrowth', {
        memory.id: {'kind': 'memory', 'day': '2024-01-01', 'owner': world.me},
      });
      expect(starApproved(world, null, memory), isTrue);
      // Capsules are not in the ledger. One already open before the
      // review stamp stays a star, a later one waits in the tray.
      final capsule = await world.save('capsule', {'title': 'Letter'});
      expect(starApproved(world, null, capsule), isFalse);
      expect(
        pendingMoments(world, DateTime.now()).map((m) => m.key),
        contains(capsule.id),
      );
      await world.setting(
        momentReviewSinceKey,
        DateTime.now().toUtc().add(const Duration(days: 1)).toIso8601String(),
      );
      expect(starApproved(world, null, capsule), isTrue);
      await world.setting(
        momentReviewSinceKey,
        DateTime.utc(2000).toIso8601String(),
      );
      await acceptMoments(
        world,
        pendingMoments(world, DateTime.now()).where((m) => m.key == capsule.id),
      );
      expect(galaxyOf(world)?.data['accepted'], [capsule.id]);
      expect(starApproved(world, galaxyOf(world)?.data, capsule), isTrue);
    });
  });

  testWidgets('the tray adds a moment and the tree explains growth', (
    tester,
  ) async {
    final (world, memory) = (await tester.runAsync(() async {
      final world = await _world(start: DateTime.now());
      final memory = await world.save('memory', {'title': 'Lantern night'});
      return (world, memory);
    }))!;
    final premium = Premium();
    addTearDown(premium.dispose);
    await tester.pumpWidget(
      WorldScope(
        world: world,
        child: PremiumScope(
          premium: premium,
          child: MaterialApp(
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: true),
              child: child!,
            ),
            home: const TreeView(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // The tree comes first; the tray of new moments sits below it.
    await tester.scrollUntilVisible(
      find.text('Lantern night'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('New moments'), findsOneWidget);
    expect(find.text('Lantern night'), findsOneWidget);
    expect(starApproved(world, null, memory), isFalse);
    await tester.ensureVisible(find.byTooltip('Add to our tree').first);
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(find.byTooltip('Add to our tree').first);
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    for (var i = 0; i < 400 && !starApproved(world, null, memory); i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(find.text('New moments'), findsNothing);
    expect(starApproved(world, galaxyOf(world)?.data, memory), isTrue);

    // Open the page afresh, from its top.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(
      WorldScope(
        world: world,
        child: PremiumScope(
          premium: premium,
          child: MaterialApp(
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: true),
              child: child!,
            ),
            home: const TreeView(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(growthStageNotes[1]), findsOneWidget);
    await tester.tap(find.byTooltip('How your tree grows'));
    await tester.pumpAndSettle();
    expect(find.text('Private entries never count.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
