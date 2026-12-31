import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miyori/core/backup.dart';
import 'package:miyori/core/calendar.dart';
import 'package:miyori/core/destination.dart';
import 'package:miyori/core/domain.dart';
import 'package:miyori/core/letters_capsules.dart';
import 'package:miyori/core/model.dart';
import 'package:miyori/core/notification_prefs.dart';
import 'package:miyori/core/reminder_scheduler.dart';
import 'package:miyori/core/reminders.dart';
import 'package:miyori/core/storage.dart';
import 'package:miyori/main.dart';
import 'package:miyori/ui/design.dart';
import 'package:miyori/ui/post.dart';
import 'package:miyori/ui/reminder_access.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:timezone/timezone.dart' as tz;

const password = 'orchid lantern summer 534';

class FakeNotifier implements ReminderNotifier {
  final scheduled = <PlannedReminder>[];
  var cancels = 0, clears = 0;

  @override
  Future<void> cancelPending() async {
    cancels++;
    scheduled.clear();
  }

  @override
  Future<void> cancelDelivered() async => clears++;

  @override
  Future<void> schedule(PlannedReminder item, ReminderPlan plan) async =>
      scheduled.add(item);

  final shown = <PlannedReminder>[];

  @override
  Future<Set<int>> waiting() async => {for (final e in scheduled) e.id};

  @override
  Future<void> show(PlannedReminder item, ReminderPlan plan) async =>
      shown.add(item);

  List<PlannedReminder> of(ReminderCategory category) =>
      scheduled.where((e) => e.reminder.category == category).toList();
}

Future<World> _world(Directory root, String name) async {
  final vault = await Vault.open(
    databaseFactoryFfi,
    '${root.path}/$name',
    SecretKey(newKey()),
  );
  final world = World(vault);
  await world.initialize(tick: false);
  return world;
}

Future<void> _close(World world) async {
  world.dispose();
  await world.vault.db.close();
}

ReminderPlan _plan(World world, DateTime now, {String zone = 'UTC'}) =>
    planReminders(world, now, permitted: true, zone: zone);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  group('capsule notices', () {
    late Directory root;
    late World world;
    final now = DateTime.utc(2030, 1, 10, 12);

    setUp(() async {
      root = await Directory.systemTemp.createTemp('miyori-capsule-notice-');
      world = await _world(root, 'w');
      await world.localSpace('Ari', 'Minh', DateTime(2024, 5, 5));
      await world.setting('notifications', true);
    });

    tearDown(() async {
      await _close(world);
      await root.delete(recursive: true);
    });

    test('create, edit and delete reschedule or cancel the notice', () async {
      final notifier = FakeNotifier();
      final scheduler = ReminderScheduler(notifier);
      final release = DateTime.utc(2030, 2, 1, 6);
      final capsule = await world.save('capsule', {
        'title': 'Our secret plans',
      }, releaseAt: release);
      expect(await scheduler.apply(_plan(world, now)), isTrue);
      final row = notifier.of(ReminderCategory.capsule).single;
      expect(row.reminder.at.isAtSameMomentAs(release), isTrue);
      expect(row.body, 'A capsule is ready to open');
      expect(row.body, isNot(contains('secret')));
      final link = AppDestination.parse(row.payload)!;
      expect(link.kind, Destination.capsule);
      expect(link.target, capsule.id);

      // An unchanged world (app start, unrelated rebuild) reposts nothing.
      final cancels = notifier.cancels;
      expect(await scheduler.apply(_plan(world, now)), isFalse);
      expect(notifier.cancels, cancels);

      final later = DateTime.utc(2030, 3, 1, 6);
      await world.save(
        'capsule',
        capsule.data,
        id: capsule.id,
        releaseAt: later,
        replaceRelease: true,
      );
      expect(await scheduler.apply(_plan(world, now)), isTrue);
      expect(
        notifier
            .of(ReminderCategory.capsule)
            .single
            .reminder
            .at
            .isAtSameMomentAs(later),
        isTrue,
      );

      await world.save('capsule', capsule.data, id: capsule.id, deleted: true);
      expect(await scheduler.apply(_plan(world, now)), isTrue);
      expect(notifier.of(ReminderCategory.capsule), isEmpty);
    });

    test('a new plan never reuses the id of a delivered notice', () async {
      final first = await world.save('capsule', {
        'title': 'First',
      }, releaseAt: DateTime.utc(2030, 2, 1));
      final second = await world.save('capsule', {
        'title': 'Second',
      }, releaseAt: DateTime.utc(2030, 2, 2));
      int id(ReminderPlan plan, String key) =>
          plan.items.singleWhere((e) => e.reminder.key == key).id;
      final before = _plan(world, now);
      final delivered = id(before, first.id);
      final waiting = id(before, second.id);
      expect({for (final item in before.items) item.id}, hasLength(2 + 1));
      // The first opened and still sits in the shade.
      final after = _plan(world, DateTime.utc(2030, 2, 1, 1));
      expect(after.items.map((e) => e.id), isNot(contains(delivered)));
      expect(id(after, second.id), waiting);
      expect(delivered, greaterThan(1200));
    });

    test(
      'opening the app never loses a reminder Android is late with',
      () async {
        final notifier = FakeNotifier();
        final scheduler = ReminderScheduler(notifier);
        final capsule = await world.save('capsule', {
          'title': 'Soon',
        }, releaseAt: now.add(const Duration(minutes: 5)));
        await scheduler.apply(_plan(world, now));
        // Two minutes after the time, still not posted: the app is opened.
        final late = now.add(const Duration(minutes: 7));
        await scheduler.apply(_plan(world, late));
        expect(notifier.shown.map((e) => e.reminder.key), [capsule.id]);
        expect(notifier.of(ReminderCategory.capsule), isEmpty);
        // Posted once: no further opening repeats it.
        scheduler.reset();
        await scheduler.apply(
          _plan(world, late.add(const Duration(minutes: 1))),
        );
        expect(notifier.shown, hasLength(1));
        // A reminder Android did post in time is not posted again.
        final other = FakeNotifier();
        await ReminderScheduler(other).apply(_plan(world, late));
        expect(other.shown, isEmpty);
      },
    );

    test('past-due capsules show as ready without a late notice', () async {
      final due = await world.save('capsule', {
        'title': 'Last year',
      }, releaseAt: now.subtract(const Duration(hours: 3)));
      final plan = _plan(world, now);
      expect(
        plan.items.where(
          (e) => e.reminder.category == ReminderCategory.capsule,
        ),
        isEmpty,
      );
      expect(
        capsuleState(due, opened: false, archived: false, now: now),
        CapsuleState.ready,
      );
    });

    test('only the opening person is notified', () async {
      final mine = await world.save('capsule', {
        'title': 'For you',
        recipientKey: recipientPartner,
      }, releaseAt: DateTime.utc(2030, 2, 1));
      final both = await world.save('capsule', {
        'title': 'For us',
      }, releaseAt: DateTime.utc(2030, 2, 2));
      final letter = await world.save('letter', {
        'title': 'Sent',
      }, releaseAt: DateTime.utc(2030, 2, 3));
      final keys = _plan(world, now).items.map((e) => e.reminder.key);
      expect(keys, contains(both.id));
      expect(keys, isNot(contains(mine.id)));
      expect(keys, isNot(contains(letter.id)));
      expect(releaseNotifiesMe(mine, 'someone else'), isTrue);
    });

    test('app lock and generic previews hide the category', () async {
      await world.save('capsule', {
        'title': 'Hidden',
      }, releaseAt: DateTime.utc(2030, 2, 1));
      await world.setting('appLock', true);
      var row = _plan(world, now).items.singleWhere(
        (e) => e.reminder.category == ReminderCategory.capsule,
      );
      expect(row.body, 'You have a reminder.');
      expect(row.actionId, reminderOpenAction);
      await world.setting('appLock', false);
      await world.setting('notificationPreview', 'generic');
      await world.setting('language', 'vi');
      row = _plan(world, now).items.singleWhere(
        (e) => e.reminder.category == ReminderCategory.capsule,
      );
      expect(row.body, 'Có một lời nhắc mới.');
      await world.setting('notificationPreview', 'category');
      row = _plan(world, now).items.singleWhere(
        (e) => e.reminder.category == ReminderCategory.capsule,
      );
      expect(row.body, 'Đã đến lúc mở hộp thời gian');
    });

    test('denied permission schedules nothing and says why', () async {
      await world.save('capsule', {
        'title': 'Soon',
      }, releaseAt: DateTime.utc(2030, 2, 1));
      final notifier = FakeNotifier();
      final scheduler = ReminderScheduler(notifier);
      await scheduler.apply(_plan(world, now));
      expect(notifier.scheduled, isNotEmpty);
      await scheduler.apply(
        planReminders(world, now, permitted: false, zone: 'UTC'),
      );
      expect(notifier.scheduled, isEmpty);
      expect(notifier.clears, 1);

      final prefs = world.preferences;
      expect(readyNotice(prefs, 'capsule'), ReadyNotice.on);
      expect(
        readyNotice(prefs, 'capsule', permitted: false),
        ReadyNotice.permissionDenied,
      );
      await world.setting('reminderCategories', ['letter']);
      expect(
        readyNotice(world.preferences, 'capsule'),
        ReadyNotice.categoryOff,
      );
      expect(readyNotice(world.preferences, 'letter'), ReadyNotice.on);
      await world.setting('reminderCategories', ['letter', 'capsule']);
      await world.setting(mutedCategoriesKey, ['gifts']);
      expect(
        readyNotice(world.preferences, 'capsule'),
        ReadyNotice.categoryOff,
      );
      await world.setting('notifications', false);
      expect(
        readyNotice(world.preferences, 'capsule', permitted: true),
        ReadyNotice.remindersOff,
      );
    });

    test('opening instants survive daylight-saving changes', () async {
      initializeCalendarZones();
      final york = tz.getLocation('America/New_York');
      // 02:30 does not exist on 14 March 2027 in New York; the instant
      // stored in UTC still fires, at 03:30 daylight time.
      final spring = DateTime.utc(2027, 3, 14, 7, 30);
      // 01:30 happens twice on 7 November 2027; both capsules keep their own
      // instant, an hour apart.
      final first = DateTime.utc(2027, 11, 7, 5, 30);
      final second = DateTime.utc(2027, 11, 7, 6, 30);
      for (final at in [spring, first, second]) {
        await world.save('capsule', {'title': 'DST'}, releaseAt: at);
      }
      final start = DateTime.utc(2027, 1, 1);
      final rows = _plan(world, start, zone: york.name).items
          .where((e) => e.reminder.category == ReminderCategory.capsule)
          .toList();
      expect(rows.map((e) => e.reminder.at.toUtc()), [spring, first, second]);
      final springLocal = reminderTime(rows[0].reminder.at, york);
      expect((springLocal.hour, springLocal.minute), (3, 30));
      final a = reminderTime(rows[1].reminder.at, york);
      final b = reminderTime(rows[2].reminder.at, york);
      expect((a.hour, a.minute, b.hour, b.minute), (1, 30, 1, 30));
      expect(b.difference(a), const Duration(hours: 1));
      expect(a.timeZoneName, 'EDT');
      expect(b.timeZoneName, 'EST');
      // Moving to another zone reschedules the same instants.
      expect(
        _plan(world, start, zone: york.name).signature,
        isNot(_plan(world, start, zone: 'Asia/Ho_Chi_Minh').signature),
      );
    });

    test('opening re-checks the stored time, not the link', () async {
      final release = DateTime.now().toUtc().add(const Duration(days: 2));
      final capsule = await world.save('capsule', {
        'title': 'Not yet',
      }, releaseAt: release);
      expect(
        canOpenNow(capsule, release.subtract(const Duration(minutes: 1))),
        isFalse,
      );
      expect(canOpenNow(capsule, release), isTrue);
      // A copy without the opening time (an edited payload) is ignored; the
      // stored record decides.
      final forged = Entry.fromJson({...capsule.toJson(), 'release_at': null});
      await expectLater(markOpened(world, forged), throwsStateError);
      expect(world.list('opened'), isEmpty);
    });

    test('older capsule payloads still load and schedule', () async {
      final legacy = Entry.fromJson({
        'id': '0f8fad5b-d9cb-469f-a165-70867728950e',
        'kind': 'capsule',
        'owner': world.me,
        'scope': 'shared',
        'data': {'title': 'From 2025', 'body': 'Hello'},
        'operation': '7c9e6679-7425-40de-944b-e07fc1f90ae7',
        'updated': '2025-01-01T00:00:00Z',
        'release_at': '2030-06-01T09:00:00+07:00',
        'revision': 1,
      });
      expect(validCapsule(legacy.data), isTrue);
      expect(capsuleRecipient(legacy.data), CapsuleRecipient.both);
      expect(releaseNotifiesMe(legacy, world.me), isTrue);
      final saved = await world.save(
        'capsule',
        legacy.data,
        releaseAt: legacy.releaseAt,
      );
      final row = _plan(
        world,
        now,
      ).items.singleWhere((e) => e.reminder.key == saved.id);
      expect(
        row.reminder.at.isAtSameMomentAs(DateTime.utc(2030, 6, 1, 2)),
        isTrue,
      );
    });
  });

  test(
    'capsules and letters received from the partner are scheduled',
    () async {
      final root = await Directory.systemTemp.createTemp('miyori-capsule-in-');
      addTearDown(() => root.delete(recursive: true));
      final a = await _world(root, 'a');
      final b = await _world(root, 'b');
      addTearDown(() async {
        await _close(a);
        await _close(b);
      });
      await a.localSpace('An', 'Minh', DateTime(2024));
      await b.localSpace('Minh', 'An', DateTime(2024));
      await b.setting('notifications', true);
      final release = DateTime.now().toUtc().add(const Duration(days: 9));
      final shared = await a.save('capsule', {
        'title': 'For us',
        recipientKey: recipientPartner,
      }, releaseAt: release);
      final hers = await a.save('capsule', {
        'title': 'For me',
        recipientKey: recipientMe,
      }, releaseAt: release);
      final letter = await a.save('letter', {
        'title': 'Open later',
      }, releaseAt: release);
      final notifier = FakeNotifier();
      final scheduler = ReminderScheduler(notifier);
      final now = DateTime.now();
      await scheduler.apply(_plan(b, now));
      expect(notifier.of(ReminderCategory.capsule), isEmpty);
      final file = await writePackage(
        vault: a.vault,
        working: await root.createTemp('export-'),
        password: password,
        purpose: PackagePurpose.transfer,
        spaceId: a.space!.id,
        author: a.me,
        entries: [shared, hers, letter],
      );
      final pack = await readPackage(file.path, root, password: password);
      try {
        await b.importPackage(pack);
      } finally {
        await pack.dispose();
      }
      expect(await scheduler.apply(_plan(b, now)), isTrue);
      final keys = notifier.scheduled.map((e) => e.reminder.key);
      expect(keys, contains(shared.id));
      expect(keys, contains(letter.id));
      expect(keys, isNot(contains(hers.id)));
    },
  );

  testWidgets('a capsule notice opens the capsule, which unseals on time', (
    tester,
  ) async {
    final (world, root) = (await tester.runAsync(() async {
      final root = await Directory.systemTemp.createTemp('miyori-capsule-tap-');
      final world = await _world(root, 'w');
      await world.localSpace('Ari', 'Bao', DateTime(2024, 2, 14));
      await world.setting('notifications', true);
      await world.save('capsule', {
        'title': 'Open me later',
      }, releaseAt: DateTime.now().toUtc().add(const Duration(minutes: 10)));
      return (world, root);
    }))!;
    addTearDown(
      () => tester.runAsync(() async {
        await _close(world);
        await root.delete(recursive: true);
      }),
    );
    tester.view.physicalSize = const Size(480, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.runAsync(() async {
      await tester.pumpWidget(Miyori(world: world, platform: false));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pumpAndSettle();
    final state = tester.state(find.byType(Miyori)) as dynamic;
    (state.device.reminderAccess as ValueNotifier<bool?>).value = false;
    final payload = _plan(world, DateTime.now()).items
        .singleWhere((e) => e.reminder.category == ReminderCategory.capsule)
        .payload;
    state.openDestination(
      notificationLink(payload, reminderOpenAction),
      trusted: true,
    );
    await tester.pumpAndSettle();
    expect(find.byType(CapsuleDetail), findsOneWidget);
    expect(find.text('Sealed for the future'), findsOneWidget);
    expect(find.text('Open capsule'), findsNothing);
    expect(find.text('No notice when it opens'), findsOneWidget);

    await tester.pump(const Duration(minutes: 11));
    await tester.pumpAndSettle();
    expect(find.text('It’s time'), findsOneWidget);
    expect(find.text('Open capsule'), findsOneWidget);
    expect(find.text('No notice when it opens'), findsNothing);
  });

  testWidgets('with notifications denied, ready capsules still show', (
    tester,
  ) async {
    final (world, root) = (await tester.runAsync(() async {
      final root = await Directory.systemTemp.createTemp('miyori-denied-');
      final world = await _world(root, 'w');
      await world.localSpace('Ari', 'Bao', DateTime(2024, 2, 14));
      await world.setting('notifications', true);
      final now = DateTime.now().toUtc();
      await world.save('capsule', {
        'title': 'Sealed one',
      }, releaseAt: now.add(const Duration(days: 30)));
      await world.save('capsule', {
        'title': 'Ready one',
      }, releaseAt: now.subtract(const Duration(days: 1)));
      return (world, root);
    }))!;
    addTearDown(
      () => tester.runAsync(() async {
        await _close(world);
        await root.delete(recursive: true);
      }),
    );
    tester.view.physicalSize = const Size(480, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final access = ValueNotifier<bool?>(false);
    addTearDown(access.dispose);
    await tester.pumpWidget(
      WorldScope(
        world: world,
        child: ReminderAccessScope(
          access: access,
          child: MaterialApp(
            theme: miyoriTheme(Brightness.light),
            home: const Capsules(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Ready to open'), findsOneWidget);
    expect(find.text('Ready one'), findsOneWidget);
    expect(find.text('No notice when it opens'), findsOneWidget);
    expect(
      find.textContaining('Settings › Apps › Miyori › Notifications'),
      findsOneWidget,
    );

    access.value = true;
    await tester.pumpAndSettle();
    expect(find.text('No notice when it opens'), findsNothing);

    await tester.runAsync(() => world.setting('notifications', false));
    await tester.pumpAndSettle();
    expect(find.textContaining('Settings › Reminders'), findsOneWidget);
    expect(find.text('Ready to open'), findsOneWidget);
  });
}
