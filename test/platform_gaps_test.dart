import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miyori/core/destination.dart';
import 'package:miyori/core/domain.dart';
import 'package:miyori/core/model.dart';
import 'package:miyori/core/reminders.dart';
import 'package:miyori/core/storage.dart';
import 'package:miyori/core/widget_snapshot.dart';
import 'package:miyori/main.dart';
import 'package:miyori/ui/cloud_space.dart';
import 'package:miyori/ui/inbox.dart';
import 'package:miyori/ui/incoming_share.dart';
import 'package:miyori/ui/memory_library.dart' show Memories;
import 'package:miyori/ui/quick_actions_help.dart';
import 'package:miyori/ui/transfer.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<World> openWorld(Directory dir, {bool space = true}) async {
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

Future<void> closeWorld(World world, Directory dir) async {
  world.dispose();
  await world.vault.db.close();
  if (await dir.exists()) await dir.delete(recursive: true);
}

Future<void> savePlace(
  World world,
  double lat,
  double lon, {
  bool partner = false,
}) => world.save(
  'location',
  {
    'title': partner ? 'Hà Nội' : 'Sài Gòn',
    'lat': lat,
    'lon': lon,
    'slot': partner ? 'partner' : 'me',
  },
  id: world.singleton('location', partner ? 'partner' : world.me),
  personal: true,
);

void main() {
  sqfliteFfiInit();

  test('reminder actions route through existing destinations', () {
    final checkin = reminderAction(ReminderCategory.checkin);
    expect(checkin.id, reminderCheckinAction);
    expect(checkin.label, 'Pick a mood');
    expect(
      reminderAction(ReminderCategory.checkin, vietnamese: true).label,
      'Chọn cảm xúc',
    );
    // A generic preview never reveals the category through the button.
    expect(
      reminderAction(ReminderCategory.checkin, showCategory: false).id,
      reminderOpenAction,
    );
    expect(reminderAction(ReminderCategory.letter).label, 'Open');

    const space = '0f8fad5b-d9cb-469f-a165-70867728950e';
    final letter = const AppDestination(Destination.letters, space: space).link;
    expect(notificationLink(letter, null), letter);
    expect(notificationLink(letter, reminderOpenAction), letter);
    expect(
      notificationLink(letter, reminderCheckinAction),
      const AppDestination(Destination.checkin, space: space).link,
    );
    expect(notificationLink(null, reminderCheckinAction), isNull);
  });

  test('links of removed pages open Home', () {
    for (final link in [
      'miyori://open/v1/galaxy',
      'miyori://open/v1/fortune',
      'miyori://open/v1/star/3f2504e0-4f89-41d3-9a0c-0305e82c3301',
      'miyori://open/v1/expense/3f2504e0-4f89-41d3-9a0c-0305e82c3301?space=x',
      'miyori://open/v1/sharedNote/3f2504e0-4f89-41d3-9a0c-0305e82c3301',
      'miyori://open/v1/checkinEntry/3f2504e0-4f89-41d3-9a0c-0305e82c3301',
    ]) {
      final open = AppDestination.parse(link)!;
      expect(open.kind, Destination.world, reason: link);
      expect(open.target, isNull);
    }
    // Today's mood took the check-in's link over.
    expect(
      AppDestination.parse('miyori://open/v1/checkin')?.kind,
      Destination.checkin,
    );
  });

  test('inbox groups items by local day with Today and Yesterday', () {
    final now = DateTime(2026, 12, 10, 9);
    expect(inboxDayLabel('2026-12-10', now), 'Today');
    expect(inboxDayLabel('2026-12-09', now), 'Yesterday');
    expect(inboxDayLabel('2026-12-08', now), isNull);
    // Month boundaries use the civil calendar.
    expect(inboxDayLabel('2026-11-30', DateTime(2026, 12, 1)), 'Yesterday');
    final groups = groupByDay([
      DateTime(2026, 12, 10, 20),
      DateTime(2026, 12, 10, 8),
      DateTime(2026, 12, 9, 23),
      DateTime(2026, 12, 7, 1),
    ], (time) => time);
    expect(groups.map((group) => group.$1), [
      '2026-12-10',
      '2026-12-09',
      '2026-12-07',
    ]);
    expect(groups.first.$2, hasLength(2));
  });

  test(
    'widget distance needs consent, details, no app lock and fresh places',
    () async {
      final dir = await Directory.systemTemp.createTemp('miyori-distance');
      final world = await openWorld(dir);
      addTearDown(() => closeWorld(world, dir));
      final now = DateTime.now();
      await world.setting('widget', true);
      await world.setting('widgetDetail', true);
      await savePlace(world, 10.8, 106.7);
      Json counter() => Json.from(widgetSnapshot(world, now)['counter'] as Map);

      expect(widgetDistance(world, now), isNull, reason: 'one place only');
      await savePlace(world, 21.0, 105.8, partner: true);
      expect(widgetDistance(world, now), {'value': 1140, 'unit': 'km'});
      expect(counter().containsKey('distance'), isFalse, reason: 'no consent');

      await world.setting('widgetDistance', true);
      expect(counter()['distance'], {'value': 1140, 'unit': 'km'});

      await world.setting('miles', true);
      expect(counter()['distance'], {'value': 710, 'unit': 'mi'});

      // Stale places are left off.
      expect(widgetDistance(world, now.add(const Duration(days: 15))), isNull);

      await world.setting('appLock', true);
      expect(counter().containsKey('distance'), isFalse);
      await world.setting('appLock', false);
      await world.setting('widgetDetail', false);
      expect(counter().containsKey('distance'), isFalse);
    },
  );

  test('shared photos only offer albums that fit their visibility', () async {
    final dir = await Directory.systemTemp.createTemp('miyori-albums');
    final world = await openWorld(dir);
    addTearDown(() => closeWorld(world, dir));
    final shared = await world.save('album', {'title': 'Trips'});
    final mine = await world.save('album', {
      'title': 'Just me',
    }, personal: true);
    final open = await world.save('memory', {
      'title': 'Beach',
      'date': '2026-12-01',
    });
    final private = await world.save('memory', {
      'title': 'Diary',
      'date': '2026-12-01',
    }, personal: true);
    expect(albumsFor(world, open).map((e) => e.id), {shared.id, mine.id});
    expect(albumsFor(world, private).map((e) => e.id), [mine.id]);
  });

  testWidgets('a deep link opened before setup opens after the space exists', (
    tester,
  ) async {
    final dir = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('miyori-pending'),
    ))!;
    final world = (await tester.runAsync(() => openWorld(dir, space: false)))!;
    addTearDown(() => tester.runAsync(() => closeWorld(world, dir)));
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.runAsync(() async {
      await tester.pumpWidget(Miyori(world: world, platform: false));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pumpAndSettle();
    final state = tester.state(find.byType(Miyori)) as dynamic;
    state.openDestination(const AppDestination(Destination.memories).link);
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Finish setting up your space. Miyori will open this link next.',
      ),
      findsOneWidget,
    );
    expect(find.byType(Memories), findsNothing);
    await tester.runAsync(
      () => world.localSpace('Ari', 'Bao', DateTime(2024, 2, 14)),
    );
    await tester.pumpAndSettle();
    expect(find.byType(Memories), findsWidgets);
  });

  testWidgets('leaving a cloud space offers to back up first', (tester) async {
    final dir = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('miyori-leave'),
    ))!;
    final world = (await tester.runAsync(() => openWorld(dir)))!;
    addTearDown(() => tester.runAsync(() => closeWorld(world, dir)));
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(Miyori(world: world, platform: false));
    await tester.pumpAndSettle();
    final context = tester.element(find.byType(Shell));
    bool? left;
    confirmLeave(context).then((value) => left = value);
    await tester.pumpAndSettle();
    expect(find.text('Leave this cloud space?'), findsOneWidget);
    await tester.tap(find.text('Back up first'));
    await tester.pumpAndSettle();
    expect(find.byType(TransferView), findsOneWidget);
    expect(find.text('Back up this space'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(left, isFalse);
  });

  testWidgets('quick actions explainer lists every shortcut', (tester) async {
    final dir = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('miyori-shortcuts'),
    ))!;
    final world = (await tester.runAsync(() => openWorld(dir)))!;
    addTearDown(() => tester.runAsync(() => closeWorld(world, dir)));
    await tester.pumpWidget(Miyori(world: world, platform: false));
    await tester.pumpAndSettle();
    Navigator.of(
      tester.element(find.byType(Shell)),
    ).push(MaterialPageRoute<void>(builder: (_) => const QuickActionsHelp()));
    await tester.pumpAndSettle();
    expect(find.text('Quick actions'), findsWidgets);
    for (final (_, label) in quickActionGuide.take(4)) {
      expect(find.text(label), findsOneWidget);
    }
  });
}
