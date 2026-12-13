import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miyori/core/checkin_streak.dart';
import 'package:miyori/core/diagnostics.dart';
import 'package:miyori/core/domain.dart';
import 'package:miyori/core/event_reminders.dart';
import 'package:miyori/core/model.dart';
import 'package:miyori/core/premium.dart';
import 'package:miyori/core/profile.dart';
import 'package:miyori/core/reminders.dart';
import 'package:miyori/core/storage.dart';
import 'package:miyori/ui/design.dart';
import 'package:miyori/ui/haptics.dart';
import 'package:miyori/ui/partner_care.dart';
import 'package:miyori/ui/plans.dart';
import 'package:miyori/ui/together.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<World> _open(Directory dir, {bool space = true}) async {
  final vault = await Vault.open(
    databaseFactoryFfi,
    dir.path,
    SecretKey(newKey()),
  );
  final world = World(vault);
  await world.initialize(tick: false);
  if (space) await world.localSpace('Ari', 'Bao', DateTime(2024, 2, 14));
  return world;
}

Future<void> _close(World world, Directory dir) async {
  world.dispose();
  await world.vault.db.close();
  if (await dir.exists()) await dir.delete(recursive: true);
}

Entry _checkin(String owner, String date, {bool deleted = false}) => Entry(
  id: uuid.v4(),
  kind: 'checkin',
  owner: owner,
  data: {'title': 'Happy', 'date': date},
  updated: DateTime.utc(2026),
  operation: uuid.v4(),
  deleted: deleted,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  for (final reduceMotion in [false, true]) {
    testWidgets(
      'Together shelves open their pages with Reduce Motion $reduceMotion',
      (tester) async {
        final dir = (await tester.runAsync(
          () => Directory.systemTemp.createTemp('miyori-profile-hero'),
        ))!;
        final world = (await tester.runAsync(() => _open(dir)))!;
        addTearDown(() => tester.runAsync(() => _close(world, dir)));
        await tester.pumpWidget(
          WorldScope(
            world: world,
            child: MaterialApp(
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(disableAnimations: reduceMotion),
                child: child!,
              ),
              home: const TogetherDirectory(),
            ),
          ),
        );
        await tester.pump(const Duration(seconds: 1));

        // Three shelves; the profile moved to Us.
        expect(find.text('Every day'), findsOneWidget);
        expect(find.text('Plan together'), findsOneWidget);
        await tester.scrollUntilVisible(find.text('Gifts and play'), 300);
        expect(find.text('Gifts and play'), findsOneWidget);
        expect(find.byType(PartnerProfileAvatar), findsNothing);

        // Today's mood replaced the check-in; notes, expenses, the fortune
        // cookie and the merged tiles are gone.
        expect(find.text('Today’s mood'), findsOneWidget);
        for (final gone in [
          'Daily check-in',
          'Shared notes',
          'Couple Expenses',
          'Love Fortune Cookie',
          'Calendar',
          'Love Wishlist',
          'Thumb kiss',
        ]) {
          expect(find.text(gone), findsNothing, reason: gone);
        }
        await tester.ensureVisible(find.text('Bucket list'));
        await tester.pump(const Duration(seconds: 1));
        await tester.tap(find.text('Bucket list'));
        await tester.pump();
        // With motion the icon pops first; Reduce Motion opens at once.
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(seconds: 1));
        expect(find.byType(Goals), findsOneWidget);
        // The wishlist lives behind the bucket list now.
        expect(find.byTooltip('Love Wishlist'), findsOneWidget);
        await tester.pageBack();
        await tester.pump();
        await tester.pump(const Duration(seconds: 2));
        expect(find.byType(Goals), findsNothing);
        expect(find.text('Gifts and play'), findsOneWidget);
      },
    );
  }

  test('check-in streak counts consecutive civil days by me only', () {
    final now = DateTime(2026, 12, 10, 20);
    expect(checkinStreak([], 'me', now), 0);
    final days = [
      _checkin('me', '2026-12-09'),
      _checkin('me', '2026-12-08'),
      _checkin('me', '2026-12-08'),
      _checkin('me', '2026-12-06'),
      _checkin('partner', '2026-12-07'),
      _checkin('me', '2026-12-07', deleted: true),
    ];
    // No check-in yet today keeps yesterday's run alive.
    expect(checkinStreak(days, 'me', now), 2);
    expect(
      checkinStreak([...days, _checkin('me', '2026-12-10')], 'me', now),
      3,
    );
    // A full missed day starts a new count.
    expect(checkinStreak(days, 'me', DateTime(2026, 12, 11)), 0);
    // Month boundaries are civil days.
    expect(
      checkinStreak(
        [_checkin('me', '2026-03-01'), _checkin('me', '2026-02-28')],
        'me',
        DateTime(2026, 3, 1),
      ),
      2,
    );
  });

  test('trash restores and deletes forever for goals, events, check-ins '
      'and milestones', () async {
    final dir = await Directory.systemTemp.createTemp('miyori-trash');
    final world = await _open(dir);
    addTearDown(() => _close(world, dir));
    for (final kind in ['goal', 'event', 'checkin', 'milestone']) {
      final item = await world.save(kind, {
        'title': 'A $kind',
        'date': '2026-12-20',
        'body': 'Private words',
      });
      final removed = await world.save(
        kind,
        item.data,
        id: item.id,
        deleted: true,
        expectedOperation: item.operation,
      );
      expect(world.list(kind), isEmpty);
      expect(world.trashed(kind).single.id, item.id);

      await world.restoreFromTrash(removed);
      expect(world.list(kind).single.title, 'A $kind');
      expect(world.trashed(kind), isEmpty);

      final again = await world.save(
        kind,
        world.list(kind).single.data,
        id: item.id,
        deleted: true,
        expectedOperation: world.list(kind).single.operation,
      );
      await world.purge(again);
      expect(world.trashed(kind), isEmpty);
      final tombstone = world.list(kind, trash: true).single;
      expect(tombstone.data, {'purged': true});
      expect(tombstone.deleted, true);
    }
    // Purged tombstones survive a reload without their content.
    final stored = await world.vault.readAll();
    expect(stored.where((e) => e.data['body'] == 'Private words'), isEmpty);
  });

  test('undo puts back a goal status change and refuses stale undo', () async {
    final dir = await Directory.systemTemp.createTemp('miyori-undo');
    final world = await _open(dir);
    addTearDown(() => _close(world, dir));
    final goal = await world.save('goal', {
      'title': 'Learn to dance',
      'status': GoalStatus.planned.name,
      'category': 'Learning',
    });
    final changed = await world.save(
      'goal',
      {'status': GoalStatus.paused.name, 'statusBy': world.me},
      id: goal.id,
      merge: true,
      expectedOperation: goal.operation,
    );
    expect(GoalStatus.of(world.entry(goal.id)!), GoalStatus.paused);
    await world.revert(goal, after: changed);
    final back = world.entry(goal.id)!;
    expect(GoalStatus.of(back), GoalStatus.planned);
    expect(back.data.containsKey('statusBy'), false);
    expect(back.ancestors, contains(changed.operation));
    await expectLater(
      world.revert(goal, after: changed),
      throwsA(isA<FormatException>()),
    );
    expect(goalCategories, containsAll(['Travel', 'Other', 'Dates', 'Home']));
    expect(goalCategories, contains('Fitness & wellbeing'));
  });

  test('relationship name and optional profile fields', () async {
    final dir = await Directory.systemTemp.createTemp('miyori-profile');
    final world = await _open(dir);
    addTearDown(() => _close(world, dir));
    expect(world.spaceTitle, defaultSpaceTitle);
    expect(customSpaceTitle(world.space), false);
    await world.renameSpace('  Ari   and Bao ');
    expect(world.spaceTitle, 'Ari and Bao');
    expect(customSpaceTitle(world.space), true);
    expect(world.space!.date, '2024-02-14');
    await expectLater(
      world.renameSpace('x' * 61),
      throwsA(isA<FormatException>()),
    );
    await world.renameSpace('');
    expect(customSpaceTitle(world.space), false);

    final today = DateTime(2026, 12, 10);
    expect(validProfileExtras({'title': 'Ari'}, today: today), true);
    expect(
      validProfileExtras({
        'birthday': '1998-02-28',
        'timeZone': 'Asia/Ho_Chi_Minh',
      }, today: today),
      true,
    );
    expect(validProfileExtras({'birthday': '2027-01-01'}, today: today), false);
    expect(validProfileExtras({'birthday': '1998-02-30'}, today: today), false);
    expect(validProfileExtras({'timeZone': 'Mars/Base'}, today: today), false);
    expect(normalizeProfile({'title': 'Ari', 'birthday': '', 'timeZone': ''}), {
      'title': 'Ari',
    });
    expect(
      () => normalizeProfile({'timeZone': 'Nowhere'}),
      throwsA(isA<FormatException>()),
    );
  });

  test('premium keeps the last verified entitlement in the vault', () async {
    final dir = await Directory.systemTemp.createTemp('miyori-plus');
    final world = await _open(dir, space: false);
    addTearDown(() => _close(world, dir));
    final cache = VaultEntitlementCache(world.vault);

    final fresh = Premium(cache: cache, product: 'plus.lifetime');
    await fresh.initialize();
    expect(fresh.active, false);
    fresh.dispose();

    await cache.write('plus.lifetime', true);
    final offline = Premium(cache: cache, product: 'plus.lifetime');
    await offline.initialize();
    expect(offline.active, true);
    offline.dispose();

    final other = Premium(cache: cache, product: 'another.product');
    await other.initialize();
    expect(other.active, false);
    other.dispose();

    await cache.write('plus.lifetime', false);
    expect(await cache.read('plus.lifetime'), false);
  });

  test('diagnostics keep a bounded list without error messages', () {
    Diagnostics.clear();
    for (var i = 0; i < Diagnostics.capacity + 5; i++) {
      Diagnostics.record(
        FormatException('secret note from Ari $i'),
        where: 'test/site',
      );
    }
    Diagnostics.record(StateError('x'), where: 'bad tag with spaces!');
    expect(Diagnostics.recent, hasLength(Diagnostics.capacity));
    final report = Diagnostics.report(
      platform: 'android 15',
      locale: 'vi',
      flags: {'haptics': true},
    );
    expect(report, contains('App version: $appVersion'));
    expect(report, contains('haptics: true'));
    expect(report, contains('FormatException'));
    expect(report, isNot(contains('secret')));
    expect(report, isNot(contains('bad tag')));
    Diagnostics.clear();
  });

  test('events can have several device-only reminders', () async {
    final dir = await Directory.systemTemp.createTemp('miyori-leads');
    final world = await _open(dir);
    addTearDown(() => _close(world, dir));
    final now = DateTime(2026, 12, 10, 8);
    final event = await world.save('event', {
      'title': 'Picnic',
      'date': '2026-12-24',
      'reminder': '2026-12-23',
    });
    await world.setting('notifications', true);
    await world.setting(eventRemindersKey(event.id), [7, 1, 99, 7]);
    expect(eventReminderLeads(world.preferences, event.id), [1, 7]);
    expect(cleanEventReminderLeads([0, 1, 2, 3, 7, 14]), isNull);
    expect(cleanEventReminderLeads([30, 0]), [0, 30]);
    final keys = deviceReminders(world, now)
        .where((r) => r.category == ReminderCategory.calendar)
        .map((r) => (r.key, r.at))
        .toList();
    expect(
      keys,
      contains(('${event.id}/2026-12-24', DateTime(2026, 12, 23, 9))),
    );
    expect(
      keys,
      contains(('${event.id}/2026-12-24/lead7', DateTime(2026, 12, 17, 9))),
    );
    expect(
      keys,
      contains(('${event.id}/2026-12-24/lead1', DateTime(2026, 12, 23, 9))),
    );
    // The shared event itself never carries the lead times.
    expect(world.entry(event.id)!.data.keys, isNot(contains('reminderLeads')));
  });

  testWidgets('haptics follow the preference', (tester) async {
    final calls = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        calls.add(call.method);
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    final preferences = <String, dynamic>{};
    MiyoriFeedback.attach(preferences);
    tapFeedback();
    MiyoriFeedback.medium();
    MiyoriFeedback.click();
    expect(calls.where((c) => c == 'HapticFeedback.vibrate'), hasLength(2));
    expect(calls.where((c) => c == 'SystemSound.play'), hasLength(1));
    calls.clear();
    preferences[hapticsSetting] = false;
    preferences[soundsSetting] = false;
    tapFeedback();
    MiyoriFeedback.light();
    MiyoriFeedback.click();
    expect(calls, isEmpty);
    MiyoriFeedback.attach(<String, dynamic>{});
  });

  testWidgets('deleting a goal offers Undo and lands in its trash', (
    tester,
  ) async {
    final dir = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('miyori-goal-undo'),
    ))!;
    final world = (await tester.runAsync(() => _open(dir)))!;
    final goal = (await tester.runAsync(
      () => world.save('goal', {'title': 'See the sea', 'category': 'Dates'}),
    ))!;
    addTearDown(() => tester.runAsync(() => _close(world, dir)));
    await tester.pumpWidget(
      WorldScope(
        world: world,
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () => page(context, GoalDetail(goal.id)),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Delete goal'));
    await tester.pumpAndSettle();
    Future<void> settleIo() async {
      for (var i = 0; i < 5; i++) {
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
      }
      await tester.pump(const Duration(milliseconds: 400));
    }

    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await settleIo();
    expect(world.list('goal'), isEmpty);
    expect(world.trashed('goal').single.id, goal.id);
    expect(find.text('Goal moved to trash.'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 750));
    await tester.tap(find.text('Undo'));
    await settleIo();
    expect(world.list('goal').single.title, 'See the sea');
    expect(world.trashed('goal'), isEmpty);
  });
}
