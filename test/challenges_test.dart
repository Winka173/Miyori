import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miyori/core/challenges.dart';
import 'package:miyori/core/model.dart';
import 'package:miyori/core/storage.dart';
import 'package:miyori/ui/challenges.dart';
import 'package:miyori/ui/design.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

ChallengeTemplate _template(String id) => challengeTemplate(id)!;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  group('catalog', () {
    test('has at least 12 challenges and 6 journeys, all bilingual', () {
      final challenges = challengeCatalog.where((item) => !item.journey);
      final journeys = challengeCatalog.where((item) => item.journey);
      expect(challenges.length, greaterThanOrEqualTo(12));
      expect(journeys.length, greaterThanOrEqualTo(6));
      expect(
        challengeCatalog.map((item) => item.id).toSet().length,
        challengeCatalog.length,
      );
      for (final item in challengeCatalog) {
        for (final text in [
          item.titleEn,
          item.titleVi,
          item.summaryEn,
          item.summaryVi,
        ]) {
          expect(text.trim(), isNotEmpty, reason: item.id);
        }
        expect(item.titleEn, isNot(item.titleVi), reason: item.id);
        expect(item.steps.length, inInclusiveRange(3, 31), reason: item.id);
        for (final step in item.steps) {
          expect(step.en.trim(), isNotEmpty, reason: item.id);
          expect(step.vi.trim(), isNotEmpty, reason: item.id);
          expect(step.en, isNot(step.vi), reason: item.id);
        }
      }
      for (final item in challenges) {
        expect([7, 14, 30], contains(item.length), reason: item.id);
      }
      expect(_template('gratitude-7').length, 7);
      expect(_template('dates-30').length, 30);
      expect(_template('connection-30').length, 30);
    });
  });

  group('validator', () {
    final day = DateTime(2026, 12, 1, 9);
    test('accepts a fresh start and rejects malformed payloads', () {
      final fresh = startChallenge(_template('gratitude-7'), day);
      expect(fresh['date'], '2026-12-01');
      expect(validChallenge(fresh), isTrue);
      expect(validChallenge({...fresh, 'title': 'Other'}), isFalse);
      expect(validChallenge({...fresh, 'challengeId': 'nope'}), isFalse);
      expect(validChallenge({...fresh, 'status': 'winning'}), isFalse);
      expect(validChallenge({...fresh, 'date': '2026-02-30'}), isFalse);
      expect(validChallenge({...fresh, 'points': 3}), isFalse);
      expect(
        validChallenge({
          ...fresh,
          'done': {'7': '2026-12-01'},
        }),
        isFalse,
      );
      expect(
        validChallenge({
          ...fresh,
          'done': {'01': '2026-12-01'},
        }),
        isFalse,
      );
      expect(
        validChallenge({
          ...fresh,
          'done': {'0': '2026-12-01'},
          'skipped': [0],
        }),
        isFalse,
      );
      expect(
        validChallenge({
          ...fresh,
          'skipped': [1, 1],
        }),
        isFalse,
      );
      expect(validChallenge({...fresh, 'restarts': -1}), isFalse);
      expect(
        validChallenge({...fresh, 'status': 'completed'}),
        isFalse,
        reason: 'unfinished runs cannot be completed',
      );
      expect(validChallenge({...fresh, 'completed': '2026-12-01'}), isFalse);
    });
  });

  group('progress', () {
    final template = _template('kindness-7');
    DateTime on(int day) => DateTime(2026, 12, day, 20);

    test('ticks, skips, streaks and completion', () {
      var data = startChallenge(template, on(1));
      data = tickStep(data, 0, on(1));
      data = tickStep(data, 1, on(2));
      data = tickStep(data, 2, on(3));
      var progress = ChallengeProgress.of(data)!;
      expect(progress.doneCount, 3);
      expect(progress.nextStep, 3);
      expect(progress.streak(on(3)), 3);
      // Nothing ticked yet today does not break the run.
      expect(progress.streak(on(4)), 3);
      expect(progress.streak(on(5)), 0);
      data = skipStep(data, 3, on(5));
      data = tickStep(data, 4, on(6));
      data = tickStep(data, 5, on(7));
      progress = ChallengeProgress.of(data)!;
      expect(progress.bestStreak, 3);
      expect(progress.isSkipped(3), isTrue);
      expect(progress.status, ChallengeStatus.active);
      data = tickStep(data, 6, on(8));
      progress = ChallengeProgress.of(data)!;
      expect(progress.status, ChallengeStatus.completed);
      expect(progress.completedOn, '2026-12-08');
      expect(validChallenge(data), isTrue);
      expect(() => tickStep(data, 3, on(9)), throwsFormatException);
      expect(() => abandonChallenge(data), throwsFormatException);
    });

    test('a step ticked late at night stays on its civil day', () {
      final data = tickStep(
        startChallenge(template, on(1)),
        0,
        DateTime(2026, 12, 1, 23, 59),
      );
      expect((data['done'] as Map)['0'], '2026-12-01');
    });

    test('skipping every step is refused, clearing reopens a step', () {
      var data = startChallenge(_template('journey-home'), on(1));
      for (var i = 0; i < 4; i++) {
        data = skipStep(data, i, on(1));
      }
      expect(() => skipStep(data, 4, on(1)), throwsFormatException);
      data = clearStep(data, 2);
      expect(ChallengeProgress.of(data)!.nextStep, 2);
    });

    test('pause, resume, abandon and restart', () {
      var data = tickStep(startChallenge(template, on(1)), 0, on(1));
      data = pauseChallenge(data);
      expect(ChallengeProgress.of(data)!.status, ChallengeStatus.paused);
      expect(() => tickStep(data, 1, on(2)), throwsFormatException);
      expect(() => pauseChallenge(data), throwsFormatException);
      data = resumeChallenge(data);
      data = tickStep(data, 1, on(2));
      data = abandonChallenge(data);
      expect(ChallengeProgress.of(data)!.status, ChallengeStatus.abandoned);
      expect(() => resumeChallenge(data), throwsFormatException);
      data = restartChallenge(data, on(10));
      final progress = ChallengeProgress.of(data)!;
      expect(progress.status, ChallengeStatus.active);
      expect(progress.doneCount, 0);
      expect(progress.started, '2026-12-10');
      expect(progress.restarts, 1);
    });
  });

  test('progress is saved as a shared entry', () async {
    final root = await Directory.systemTemp.createTemp('miyori-challenge-');
    addTearDown(() => root.delete(recursive: true));
    final world = await _world(root, 'w');
    await world.localSpace('Ari', 'June', DateTime(2024));
    final saved = await world.save(
      challengeKind,
      startChallenge(_template('gratitude-7'), DateTime.now()),
    );
    expect(saved.isPrivate, isFalse);
    expect(saved.scope, 'shared');
    expect(validChallenge(world.entry(saved.id)!.data), isTrue);
  });

  testWidgets('start a challenge, tick a step and celebrate at the end', (
    tester,
  ) async {
    final (world, root) = (await tester.runAsync(() async {
      final root = await Directory.systemTemp.createTemp('miyori-challenges-');
      final world = await _world(root, 'w', tearDown: false);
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
          home: const Challenges(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Challenges'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Our story so far'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Guided Journeys'), findsOneWidget);
    await tester.ensureVisible(find.text('Our story so far'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Our story so far'));
    await tester.pumpAndSettle();
    expect(find.text('Steps'), findsOneWidget);
    await tester.tap(find.text('Start together'));
    Future<void> settle(bool Function() done) async {
      for (var i = 0; i < 400 && !done(); i++) {
        await tester.pump(const Duration(milliseconds: 20));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
      }
      await tester.pumpAndSettle();
    }

    await settle(() => world.list(challengeKind).isNotEmpty);
    expect(world.list(challengeKind), hasLength(1));
    expect(find.text('0 of 5 steps done'), findsOneWidget);

    for (var step = 0; step < 5; step++) {
      await tester.tap(find.text('Mark as done'));
      await settle(
        () =>
            ChallengeProgress.of(world.list(challengeKind).single.data)!
                .doneCount ==
            step + 1,
      );
    }
    await settle(
      () =>
          ChallengeProgress.of(world.list(challengeKind).single.data)!.status ==
          ChallengeStatus.completed,
    );
    final progress = ChallengeProgress.of(
      world.list(challengeKind).single.data,
    )!;
    expect(progress.status, ChallengeStatus.completed);
    expect(find.text('5 of 5 steps done'), findsOneWidget);
    expect(find.text('Challenge complete!'), findsWidgets);
    expect(find.text('Mark as done'), findsNothing);
  });
}

Future<World> _world(
  Directory root,
  String name, {
  bool tearDown = true,
}) async {
  final vault = await Vault.open(
    databaseFactoryFfi,
    '${root.path}/$name',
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
