import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miyori/core/challenges.dart';
import 'package:miyori/core/domain.dart';
import 'package:miyori/core/firsts.dart';
import 'package:miyori/core/model.dart';
import 'package:miyori/core/passport.dart';
import 'package:miyori/core/storage.dart';
import 'package:miyori/core/virtual_gifts.dart';
import 'package:miyori/core/wrapped.dart';
import 'package:miyori/ui/design.dart';
import 'package:miyori/ui/wrapped.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const me = '11111111-1111-4111-8111-111111111111';
const partner = '22222222-2222-4222-8222-222222222222';
var _next = 0;

Entry _e(
  String kind,
  Json data, {
  String owner = me,
  bool private = false,
  bool deleted = false,
  DateTime? updated,
  DateTime? releaseAt,
}) => Entry(
  id: '00000000-0000-4000-8000-${(_next++).toString().padLeft(12, '0')}',
  kind: kind,
  owner: owner,
  scope: private ? 'private' : 'shared',
  data: data,
  deleted: deleted,
  releaseAt: releaseAt,
  updated: updated ?? DateTime.utc(2026, 11, 15, 12),
  operation: 'op',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  group('periods', () {
    test('months and years step and contain civil days', () {
      const nov = WrappedPeriod.month(2026, 11);
      expect(nov.contains('2026-11-30'), isTrue);
      expect(nov.contains('2026-12-01'), isFalse);
      expect(nov.contains('2026-11-31'), isFalse);
      expect(nov.days, 30);
      expect(const WrappedPeriod.month(2024, 2).days, 29);
      expect(const WrappedPeriod.month(2026, 1).previous, isA<WrappedPeriod>());
      expect(
        const WrappedPeriod.month(2026, 1).previous,
        const WrappedPeriod.month(2025, 12),
      );
      expect(
        const WrappedPeriod.month(2026, 12).next,
        const WrappedPeriod.month(2027, 1),
      );
      expect(const WrappedPeriod.year(2026).days, 365);
      expect(const WrappedPeriod.year(2026).contains('2026-07-04'), isTrue);
    });

    test('offered periods run from the earliest record to now', () {
      final periods = wrappedPeriods(
        [
          _e('memory', {'title': 'Old', 'date': '2026-09-03'}),
          _e('memory', {'title': 'Gone', 'date': '2020-01-01'}, deleted: true),
        ],
        today: DateTime(2026, 12, 10),
        yearly: false,
      );
      expect(periods.map((p) => p.prefix), [
        '2026-12',
        '2026-11',
        '2026-10',
        '2026-09',
      ]);
      expect(
        wrappedPeriods(
          const [],
          today: DateTime(2026, 12, 10),
          yearly: true,
          start: '2024-02-14',
        ).map((p) => p.prefix),
        ['2026', '2025', '2024'],
      );
    });
  });

  group('recap', () {
    final today = DateTime(2026, 12, 10, 9);
    const nov = WrappedPeriod.month(2026, 11);

    test('counts every kind and highlight from visible records', () {
      final entries = [
        _e('memory', {
          'title': 'Beach day',
          'date': '2026-11-02',
          'media': ['a.jpg', 'b.jpg', 'c.mp4'],
        }),
        _e('memory', {'title': 'Tea', 'date': '2026-11-20'}),
        _e('journal', {
          'title': 'Notes',
          'date': '2026-11-03',
          'media': ['d.jpg'],
        }),
        _e('checkin', {'title': 'Happy', 'date': '2026-11-03'}),
        _e('checkin', {'title': 'Happy', 'date': '2026-11-04'}),
        _e('checkin', {'title': 'Calm', 'date': '2026-11-04'}, owner: partner),
        _e('checkin', {'title': '', 'date': '2026-11-05'}),
        _e('goal', {
          'title': 'Learn to swim',
          'done': true,
          'completed': '2026-11-12',
          'date': '2025-01-01',
        }),
        _e('goal', {'title': 'Not yet', 'date': '2026-11-12'}),
        _e('event', {
          'title': 'Dinner',
          'category': 'Date',
          'date': '2026-11-14',
        }),
        _e('event', {'title': 'Dentist', 'date': '2026-11-15'}),
        _e('daily_answer', {'title': 'Q', 'date': '2026-11-06'}),
        _e('daily_answer', {
          'title': 'Q',
          'date': '2026-11-06',
        }, owner: partner),
        _e(firstMomentKind, {
          'title': 'First trip',
          'body': '',
          'date': '2026-11-08',
          'firstType': 'trip',
        }),
        _e(passportKind, {
          'title': 'Old town',
          'country': 'Vietnam',
          'city': 'Hội An',
          'date': '2026-11-09',
          'body': '',
          'stamp': 'Sunrise stamp',
        }),
        _e(virtualGiftKind, {
          'title': virtualGiftTitle,
          'artwork': 'Bouquet',
          'body': '',
        }),
        _e(virtualGiftKind, {
          'title': virtualGiftTitle,
          'artwork': 'Little teddy',
          'body': '',
        }, owner: partner),
        _e(
          challengeKind,
          tickStep(
            tickStep(
              startChallenge(
                challengeTemplate('gratitude-7')!,
                DateTime(2026, 10, 31),
              ),
              0,
              DateTime(2026, 10, 31),
            ),
            1,
            DateTime(2026, 11, 1),
          ),
        ),
      ];
      final recap = buildWrapped(
        entries,
        me: me,
        period: nov,
        today: today,
        start: '2026-11-10',
      );
      expect(recap.memories, 2);
      expect(recap.photos, 3, reason: 'videos are not photos');
      expect(recap.journal, 1);
      expect(recap.checkins, 4);
      expect(recap.topMood, 'Happy');
      expect(recap.moods.first, ('Happy', 2));
      expect(recap.goalsCompleted, 1);
      expect(recap.plans, 2);
      expect(recap.dates, 1);
      expect(recap.questions, 1, reason: 'answers count once per day');
      expect(recap.firsts.single.title, 'First trip');
      expect(recap.places, ['Hội An, Vietnam']);
      expect(recap.giftsSent, 1);
      expect(recap.giftsReceived, 1);
      expect(recap.challengeSteps, 1);
      expect(recap.featuredMemory?.title, 'Beach day');
      expect(recap.daysTogether, 21, reason: 'November 10 to 30');
      expect(recap.isEmpty, isFalse);
      expect(recap.activeDays, greaterThan(10));
    });

    test('private records count only for their owner, deleted never', () {
      final entries = [
        _e('journal', {'title': 'Mine', 'date': '2026-11-03'}, private: true),
        _e(
          'journal',
          {'title': 'Theirs', 'date': '2026-11-03'},
          owner: partner,
          private: true,
        ),
        _e('journal', {'title': 'Bin', 'date': '2026-11-03'}, deleted: true),
        _e('memory', {
          'title': 'Secret',
          'date': '2026-11-03',
          'media': ['x.jpg'],
        }, private: true),
      ];
      final mine = buildWrapped(entries, me: me, period: nov, today: today);
      expect(mine.journal, 1);
      expect(mine.memories, 1);
      expect(
        mine.featuredMemory,
        isNull,
        reason: 'private titles are never featured on shareable cards',
      );
      final theirs = buildWrapped(
        entries,
        me: partner,
        period: nov,
        today: today,
      );
      expect(theirs.journal, 1);
      expect(theirs.memories, 0);
    });

    test(
      'sealed letters stay out and future days do not add together time',
      () {
        final recap = buildWrapped(
          [
            _e('memory', {
              'title': 'Later',
              'date': '2026-12-01',
            }, releaseAt: DateTime.now().toUtc().add(const Duration(days: 9))),
          ],
          me: me,
          period: const WrappedPeriod.month(2026, 12),
          today: today,
          start: '2020-01-01',
        );
        expect(recap.memories, 0);
        expect(recap.daysTogether, 10);
        expect(recap.isEmpty, isTrue);
      },
    );

    test('undated records fall on the local day of their last edit', () {
      final local = DateTime(2026, 11, 30, 23, 30);
      final recap = buildWrapped(
        [
          _e(virtualGiftKind, {
            'title': virtualGiftTitle,
            'artwork': 'Bouquet',
            'body': '',
          }, updated: local.toUtc()),
        ],
        me: me,
        period: nov,
        today: today,
      );
      expect(recap.giftsSent, 1);
    });

    test('an empty period is empty', () {
      final recap = buildWrapped(
        const [],
        me: me,
        period: const WrappedPeriod.year(2019),
        today: today,
        start: '2024-01-01',
      );
      expect(recap.isEmpty, isTrue);
      expect(recap.daysTogether, 0);
    });
  });

  testWidgets('cards swipe, redact titles and show an empty period', (
    tester,
  ) async {
    final now = DateTime.now();
    final (world, root) = (await tester.runAsync(() async {
      final root = await Directory.systemTemp.createTemp('miyori-wrapped-');
      final vault = await Vault.open(
        databaseFactoryFfi,
        '${root.path}/w',
        SecretKey(newKey()),
      );
      final world = World(vault);
      await world.initialize(tick: false);
      await world.localSpace('Ari', 'June', DateTime(2024));
      await world.save('memory', {
        'title': 'Picnic by the lake',
        'date': dayKey(now),
      });
      await world.save('checkin', {'title': 'Happy', 'date': dayKey(now)});
      return (world, root);
    }))!;
    addTearDown(() async {
      world.dispose();
      await world.vault.db.close();
      await root.delete(recursive: true);
    });
    tester.view.physicalSize = const Size(480, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      WorldScope(
        world: world,
        child: MaterialApp(
          theme: miyoriTheme(Brightness.light),
          home: const LoveWrapped(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byTooltip('Share image'), findsOneWidget);
    expect(find.textContaining('wrapped'), findsOneWidget);

    await tester.fling(find.byType(PageView), const Offset(-400, 0), 1200);
    await tester.pumpAndSettle();
    expect(find.text('Moments you kept'), findsOneWidget);
    expect(find.text('“Picnic by the lake”'), findsOneWidget);

    await tester.tap(find.text('Hide titles and places on the cards'));
    await tester.pumpAndSettle();
    expect(find.text('“Picnic by the lake”'), findsNothing);
    expect(find.text('1 memory'), findsOneWidget);

    await tester.fling(find.byType(PageView), const Offset(-400, 0), 1200);
    await tester.pumpAndSettle();
    expect(find.text('How the days felt'), findsOneWidget);
    expect(find.textContaining('Most often you felt Happy'), findsOneWidget);

    await tester.tap(find.byTooltip('Earlier'));
    await tester.pumpAndSettle();
    expect(find.text('A quiet month so far'), findsOneWidget);
    expect(find.byTooltip('Share image'), findsNothing);
  });
}
