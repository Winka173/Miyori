import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:miyori/core/calendar.dart';
import 'package:miyori/core/couple_journal.dart';
import 'package:miyori/core/coupons.dart';
import 'package:miyori/core/destination.dart';
import 'package:miyori/core/domain.dart';
import 'package:miyori/core/firsts.dart';
import 'package:miyori/core/inbox.dart';
import 'package:miyori/core/memories.dart';
import 'package:miyori/core/model.dart';
import 'package:miyori/core/reminders.dart';
import 'package:miyori/core/storage.dart';
import 'package:miyori/core/tree_growth.dart';
import 'package:miyori/core/widget_snapshot.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  test(
    'selected First and Coupon widgets honor privacy and coupon expiry',
    () async {
      final world = await fixture();
      final now = DateTime(2026, 12, 8, 8);
      final source = await world.save('memory', {'title': 'Original record'});
      final first = await world.save(firstMomentKind, {
        'title': 'First trip',
        'body': 'The train ride',
        'date': '2026-02-28',
        'firstType': 'trip',
        'source': source.id,
        'sourceKind': 'memory',
      });
      expect(firstMomentCloudPayload(first.data), isNull);
      final draft = await world.save(couponKind, {
        'title': 'Two coffees',
        'body': 'No rush',
        'status': 'draft',
        'expiry': '2200-02-20',
      }, personal: true);
      final coupon = await world.save(
        couponKind,
        {'status': 'available'},
        id: draft.id,
        merge: true,
        personal: false,
        expectedOperation: draft.operation,
      );
      await world.setting('widget', true);
      await world.setting('widgetDetail', true);
      await world.setting('widgetFirstMoment', first.id);
      await world.setting('widgetCoupon', coupon.id);
      final details = widgetSnapshot(world, now);
      expect(details['firsts']['text'], 'First trip');
      expect(
        AppDestination.parse(details['couponExpiry']['link'])?.target,
        coupon.id,
      );
      await world.save(
        'memory',
        {},
        id: source.id,
        merge: true,
        personal: true,
      );
      expect(widgetSnapshot(world, now)['firsts']['text'], isNull);
      await world.setting('appLock', true);
      expect(widgetSnapshot(world, now)['coupon']['text'], isNull);
      await world.setting('notifications', true);
      await world.setting('reminderCategories', ['coupon']);
      await world.setting('couponReminder/${coupon.id}', true);
      expect(deviceReminders(world, now).single.at, DateTime(2200, 2, 19, 9));
      expect(deviceReminders(world, DateTime(2200, 2, 21)), isEmpty);
      expect(
        couponStatus(coupon.data, DateTime(2200, 2, 21)),
        CouponStatus.expired,
      );
    },
  );

  test('Doodle payload validates bounded strokes and widget additions respect lock', () async {
    final world = await fixture();
    final date = DateTime.utc(2026, 12, 8);
    final article = {
      'entryType': 'doodle',
      'title': 'A drawing',
      'createdAt': date.toIso8601String(),
      'date': dayKey(date),
      'paper': 1,
      'media': ['drawing.png'],
      'strokes': [
        {
          'color': 0xff38243d,
          'width': .02,
          'points': [
            [.15, .72],
            [.4, .6],
          ],
        },
      ],
    };
    final drawing = await world.save('journal', article, personal: true);
    final bad = await world.save('journal', {
      ...article,
      'strokes': [
        {
          'width': .4,
          'points': [
            [-1, 2],
          ],
        },
      ],
    });
    expect(validJournal(drawing), isTrue);
    expect(validJournal(bad), isFalse);
    await world.setting('widget', true);
    await world.setting('widgetDetail', true);
    await world.save('daily_answer', {
      'title': 'A question',
      'date': dayKey(date),
      'body': 'Private response',
    });
    final seeded = widgetSnapshot(world, date);
    expect(seeded['calendarAge']['start'], '2020-02-29');
    expect(
      AppDestination.parse(seeded['anniversary']['link'])?.kind,
      Destination.counter,
    );
    expect(seeded['question']['checked'], isTrue);
    expect(seeded.toString(), isNot(contains('Private response')));
    expect(seeded['galaxy']['count'], 0);
    await world.setting('appLock', true);
    expect(
      widgetSnapshot(world, date)['question'].containsKey('checked'),
      isFalse,
    );
  });

  test('scrapbook search, album covers and leap-day resurfacing keep private entries out', () async {
    final world = await fixture();
    expect(foldMemorySearch('Đà Lạt, ấm áp'), 'da lat, am ap');
    expect(foldMemorySearch('Đa\u0300 La\u0323t'), 'da lat');
    final shared = await world.save('memory', {
      'title': 'Đà Lạt',
      'date': '2024-02-29',
      'media': ['shared.jpg'],
    });
    final personal = await world.save('memory', {
      'title': 'Personal',
      'date': '2024-02-29',
      'media': ['private.jpg'],
    }, personal: true);
    final second = await world.save('memory', {
      'title': 'Video',
      'date': '2024-02-29',
      'media': ['clip.mp4'],
    });
    final future = await world.save('memory', {
      'title': 'Future',
      'date': '2029-02-28',
    });
    final album = await world.save('album', {
      'title': 'Trip',
      'members': [personal.id, second.id, shared.id],
      'coverMemory': personal.id,
    });
    final members = albumMemories(album, world.list('memory'));
    expect(members.map((entry) => entry.id), [second.id, shared.id]);
    expect(albumCover(album, members)?.id, second.id);
    final recentAlbum = await world.save('album', {'title': 'Newer album'});
    await world.setting('memoryAlbumOrder', [album.id, album.id, 'missing']);
    expect(memoryAlbums(world).map((item) => item.id), [
      album.id,
      recentAlbum.id,
    ]);
    expect(memoryHasMedia(second, MemoryMedia.video), isTrue);
    expect(memoryHasMedia(future, MemoryMedia.text), isTrue);
    final today = DateTime(2027, 2, 28);
    expect(canResurfaceMemory(world, shared, today), isTrue);
    expect(canResurfaceMemory(world, shared, DateTime(2028, 2, 28)), isFalse);
    expect(canResurfaceMemory(world, personal, today), isFalse);
    expect(canResurfaceMemory(world, future, today), isFalse);
    await world.setting('notifications', true);
    expect(
      deviceReminders(
        world,
        today,
      ).where((item) => item.category == ReminderCategory.memories),
      isEmpty,
    );
    await world.setting('reminderCategories', ['memories']);
    final reminder = deviceReminders(world, today).single;
    expect(reminder.at, DateTime(2027, 2, 28, 9));
    expect(
      AppDestination.parse(reminder.destination.link)?.kind,
      Destination.onThisDay,
    );
    await world.setting('hideResurface/${shared.id}', true);
    expect(canResurfaceMemory(world, shared, today), isFalse);
    await world.save('memory', second.data, id: second.id, deleted: true);
    expect(deviceReminders(world, today), isEmpty);
    await world.setting('hideResurface/${shared.id}', false);
    await world.setting('appLock', true);
    expect(deviceReminders(world, today), isEmpty);
  });

  test('offline widget rotation covers a bounded shared collection', () async {
    final world = await fixture();
    final memories = <Entry>[];
    for (var i = 0; i < 8; i++) {
      memories.add(
        await world.save('memory', {
          'title': 'Photo $i',
          'media': ['preview-$i.jpg'],
        }),
      );
    }
    final personal = await world.save('memory', {
      'title': 'Private photo',
      'media': ['private.jpg'],
    }, personal: true);
    final album = await world.save('album', {
      'title': 'Together',
      'members': [...memories.map((entry) => entry.id), personal.id],
    });
    await world.setting('widget', true);
    await world.setting('widgetMemoryAlbum', album.id);
    await world.setting('widgetDetail', true);
    await world.setting('widgetVisuals', true);
    await world.setting('widgetMemoryRotate', true);
    final day = DateTime(2026, 1, 1);
    final pictures = {
      for (final item in [...memories, personal])
        'memory/${item.id}': item.media.single,
    };
    final initial = widgetSnapshot(world, day, pictures: pictures)['memories'];
    final rows = initial['rotation'] as List;
    expect(rows, hasLength(memoryWidgetRotationLimit));
    expect(
      rows.map((item) => item['link']).toSet(),
      hasLength(memoryWidgetRotationLimit),
    );
    expect(rows.every((item) => item.containsKey('picture')), isTrue);
    expect(rows.toString(), isNot(contains('Private photo')));
    for (var offset = 0; offset < rows.length; offset++) {
      final row = widgetSnapshot(
        world,
        day.add(Duration(days: offset)),
        pictures: pictures,
      )['memories'];
      expect(row['link'], rows[offset]['link']);
      expect(row['picture'], rows[offset]['picture']);
    }
    await world.setting('appLock', true);
    expect(widgetSnapshot(world, day, pictures: pictures)['memories'], {
      'count': memories.length,
      'link': AppDestination(Destination.memories, space: world.space!.id).link,
    });
    await world.setting('appLock', false);
    await world.setting('widgetMemoryRotate', false);
    expect(
      widgetSnapshot(world, day, pictures: pictures)['memories']['rotation'],
      isNull,
    );
  });

  test(
    'launcher badge counts unread imports with permission and opt-in',
    () async {
      final original = await fixture();
      final partner = uuid.v4();
      final imported = Entry(
        id: uuid.v4(),
        kind: 'memory',
        owner: partner,
        data: {'title': 'Partner memory'},
        updated: DateTime.utc(2026),
        operation: uuid.v4(),
      );
      await original.vault.commit(entries: [imported]);
      final world = World(original.vault);
      addTearDown(world.dispose);
      await world.initialize(tick: false);
      expect(inboxUnread(world), 1);
      expect(launcherUnread(world, allowed: true), 0);
      await world.setting('launcherActivityBadge', true);
      expect(launcherUnread(world, allowed: false), 0);
      expect(launcherUnread(world, allowed: true), 1);
      await world.setting('appLock', true);
      expect(launcherUnread(world, allowed: true), 0);
      await world.setting('appLock', false);
      await world.setting('inboxRead', [imported.operation]);
      expect(launcherUnread(world, allowed: true), 0);
      await world.setting('inboxRead', <String>[]);
      await world.setting('inboxHidden', [imported.operation]);
      expect(launcherUnread(world, allowed: true), 0);
      final target = AppDestination(
        Destination.activity,
        space: world.space!.id,
      );
      expect(AppDestination.parse(target.link)?.kind, Destination.activity);
    },
  );

  test(
    'milestone dates and local reminders honor civil dates and timing',
    () async {
      final world = await fixture();
      await world.setting('momentApproval', 'automatic');
      final start = DateTime(2020, 2, 29);
      expect(dayKey(milestoneDay(start, months: 12)), '2021-02-28');
      expect(
        dayKey(milestoneDay(DateTime(2026, 8, 31), months: 6)),
        '2027-02-28',
      );
      expect(dayKey(milestoneDay(start, days: 7)), '2020-03-07');
      await world.setting('notifications', true);
      await world.setting('anniversaryLead', 7);
      final milestone = await world.save('milestone', {
        'date': '2099-03-08',
        'title': 'A future milestone',
      });
      expect(
        readGrowth(world.preferences['treeGrowth'])
            .any((mark) => mark.source == milestone.id),
        isFalse,
      );
      final now = DateTime(2099, 2, 20);
      expect(deviceReminders(world, now).single.at, DateTime(2099, 2, 21, 9));
      await world.setting('milestoneLead/${milestone.id}', 1);
      final reminders = deviceReminders(world, DateTime(2099, 2, 22));
      expect(reminders.map((item) => item.at), [
        DateTime(2099, 3, 7, 9),
        DateTime(2100, 2, 21, 9),
      ]);
      expect(
        AppDestination.parse(reminders.first.destination.link)?.target,
        milestone.id,
      );
      await world.update(milestone, {'celebrated': true});
      expect(
        deviceReminders(
          world,
          now,
        ).any((item) => item.category == ReminderCategory.milestone),
        isFalse,
      );
      final grown = addGrowth(
        world.preferences,
        [milestone],
        world.space,
        DateTime(2099, 3, 8),
      );
      expect(
        readGrowth(grown['treeGrowth'])
            .singleWhere((mark) => mark.source == milestone.id)
            .day,
        '2099-03-08',
      );
      expect(
        identical(
          addGrowth(grown, [milestone], world.space, DateTime(2099, 3, 8)),
          grown,
        ),
        isTrue,
      );
    },
  );

  test(
    'tree records each shared completion once and retains it after reopening',
    () async {
      final world = await fixture();
      await world.setting('momentApproval', 'automatic');
      final goal = await world.save('goal', {
        'title': 'Climb a hill',
        'done': true,
      });
      expect(GoalStatus.of(goal), GoalStatus.completed);
      final personal = await world.save('memory', {
        'title': 'Personal',
      }, personal: true);
      await world.save('memory', {'title': 'The climb', 'goalSource': goal.id});
      await world.save(
        'goal',
        {'title': 'Climb the hill again'},
        id: goal.id,
        merge: true,
      );
      await world.save(
        'goal',
        {'done': false, 'status': GoalStatus.planned.name},
        id: goal.id,
        merge: true,
      );
      final stored = await world.vault.setting(
        'preferences',
        <String, dynamic>{},
      );
      final marks = readGrowth(stored['treeGrowth']);
      expect(marks.where((mark) => mark.source == goal.id), hasLength(1));
      expect(marks.where((mark) => mark.source == personal.id), isEmpty);
      expect(marks.where((mark) => mark.kind == 'memory'), isEmpty);
      final anniversaries = marks.where((mark) => mark.kind == 'anniversary');
      expect(anniversaries.first.day, '2021-02-28');
      await world.save(
        'goal',
        {'done': true, 'status': GoalStatus.completed.name},
        id: goal.id,
        merge: true,
      );
      await world.save('goal', {}, id: goal.id, merge: true, deleted: true);
      final restarted = World(world.vault);
      addTearDown(restarted.dispose);
      await restarted.initialize(tick: false);
      expect(readGrowth(restarted.preferences['treeGrowth']), marks);
      expect(restarted.timeline.any((entry) => entry.id == goal.id), isFalse);
    },
  );

  test(
    'calendar export uses the selected occurrence and folds UTF-8 safely',
    () async {
      final world = await fixture();
      final event = await world.save('event', {
        'title': 'Bữa tối, chỉ hai đứa',
        'date': '2027-02-28',
        'repeat': 'Yearly',
        'notes':
            'Quán quen; ${List.filled(40, 'trăng').join(' ')}\r\nEND:VEVENT',
        'exceptions': {
          '2027-02-28': {'date': '2027-03-02', 'time': '9:05'},
        },
      });
      final slot = eventOccurrence(event, '2027-02-28')!;
      final original = exportOccurrence(
        slot,
        DateTime.utc(2027, 1, 31, 1, 2, 3),
      );
      final unfolded = original.replaceAll('\r\n ', '');
      expect(
        original.split('\r\n').every((line) => utf8.encode(line).length <= 75),
        isTrue,
      );
      expect(unfolded, contains('DTSTART:20270302T090500\r\n'));
      expect(unfolded, contains('DTSTAMP:20270131T010203Z\r\n'));
      expect(unfolded, contains(r'SUMMARY:Bữa tối\, chỉ hai đứa'));
      expect(unfolded, contains(r'\nEND:VEVENT'));
      expect('\r\nEND:VEVENT\r\n'.allMatches(unfolded).length, 1);
      expect(unfolded, isNot(contains('RRULE:')));
      final allDay = eventOccurrence(event, '2028-02-28')!;
      expect(
        exportOccurrence(allDay, DateTime.utc(2027)),
        contains('DTEND;VALUE=DATE:20280229'),
      );
    },
  );

  test(
    'moving and skipping a recurrence updates reminders, routes and widgets',
    () async {
      final world = await fixture();
      await world.setting('widget', true);
      await world.setting('widgetDetail', true);
      await world.setting('notifications', true);
      await world.setting('reminderCategories', ['calendar']);
      final base = await world.save('event', {
        'title': 'Date night',
        'date': '2027-01-31',
        'repeat': 'Monthly',
        'reminder': '2027-01-30',
      });
      final changed = await world.save(
        'event',
        {
          'exceptions': {
            '2027-02-28': {'date': '2027-03-02', 'title': 'Dinner'},
            '2027-03-31': {'cancelled': true},
          },
        },
        id: base.id,
        merge: true,
        expectedOperation: base.operation,
      );
      await expectLater(
        world.save(
          'event',
          {'title': 'Stale edit'},
          id: base.id,
          merge: true,
          expectedOperation: base.operation,
        ),
        throwsFormatException,
      );
      final slots = calendarOccurrences(
        [changed],
        DateTime(2027, 3, 1),
        DateTime(2027, 4, 30),
      );
      expect(slots.map((e) => (e.key, dayKey(e.day), e.title)), [
        ('2027-02-28', '2027-03-02', 'Dinner'),
        ('2027-04-30', '2027-04-30', 'Date night'),
      ]);
      expect(eventOccurrence(changed, '2027-03-31'), isNull);
      expect(eventOccurrence(changed, '2027-02-30'), isNull);
      final now = DateTime(2027, 2, 28, 12);
      final snapshot = widgetSnapshot(world, now)['calendar'] as Json;
      expect(snapshot['date'], '2027-03-02');
      final deepLink = AppDestination.parse(snapshot['link'] as String)!;
      expect(deepLink.occurrence, '2027-02-28');
      expect(
        AppDestination.parse(
          deepLink.link.replaceAll('2027-02-28', '2027-02-30'),
        ),
        isNull,
      );
      final reminders = deviceReminders(world, now);
      expect(reminders.first.at, DateTime(2027, 3, 1, 9));
      expect(reminders.first.destination.occurrence, '2027-02-28');
      expect(
        reminders.any(
          (reminder) => reminder.destination.occurrence == '2027-03-31',
        ),
        isFalse,
      );
    },
  );

  test(
    'calendar durations and reminders follow the event zone across DST',
    () async {
      final world = await fixture();
      await world.setting('notifications', true);
      await world.setting('reminderCategories', ['calendar']);
      final fields = normalizeEventTiming({
        'title': 'Late dinner',
        'date': '2027-03-13',
        'timeMode': 'Timed',
        'time': '23:30',
        'endDate': '2027-03-14',
        'endTime': '01:15',
        'timezone': 'America/New_York',
        'repeat': 'Weekly',
        'reminder': '2027-03-13',
      });
      final event = await world.save('event', fields);
      final first = eventOccurrence(event, '2027-03-13')!;
      final next = eventOccurrence(event, '2027-03-20')!;
      final firstExport = exportOccurrence(first, DateTime.utc(2027));
      final nextExport = exportOccurrence(next, DateTime.utc(2027));
      expect(firstExport, contains('DTSTART:20270314T043000Z'));
      expect(firstExport, contains('DTEND:20270314T061500Z'));
      expect(nextExport, contains('DTSTART:20270321T033000Z'));
      expect(nextExport, contains('DTEND:20270321T051500Z'));
      expect(dayKey(next.endDay), '2027-03-21');
      final onSunday = DateTime(2027, 3, 21);
      expect(calendarOccurrences([event], onSunday, onSunday), isEmpty);
      expect(
        calendarOccurrences(
          [event],
          onSunday,
          onSunday,
          includeOverlaps: true,
        ).single.key,
        '2027-03-20',
      );
      final reminders = deviceReminders(world, DateTime(2027, 3, 12));
      expect(reminders.first.at.toUtc(), DateTime.utc(2027, 3, 13, 14));
      expect(reminders[1].at.toUtc(), DateTime.utc(2027, 3, 20, 13));
      expect(
        () => normalizeEventTiming({
          'date': '2027-03-14',
          'timeMode': 'Timed',
          'time': '02:30',
          'timezone': 'America/New_York',
        }),
        throwsFormatException,
      );
      expect(
        () => normalizeEventTiming({
          'date': '2027-03-13',
          'timeMode': 'Timed',
          'time': '12:00',
          'endTime': '11:00',
        }),
        throwsFormatException,
      );
    },
  );

  test(
    'all-day ranges use an exclusive calendar end and retain moved duration',
    () async {
      final world = await fixture();
      final fields = normalizeEventTiming({
        'title': 'Weekend together',
        'date': '2027-11-05',
        'endDate': '2027-11-07',
        'timeMode': 'All day',
        'time': '19:30',
        'timezone': 'America/New_York',
        'repeat': 'Monthly',
      });
      final event = await world.save('event', {
        ...fields,
        'exceptions': {
          '2027-12-05': {'date': '2027-12-07'},
        },
      });
      final first = exportOccurrence(
        eventOccurrence(event, '2027-11-05')!,
        DateTime.utc(2027),
      );
      final moved = exportOccurrence(
        eventOccurrence(event, '2027-12-05')!,
        DateTime.utc(2027),
      );
      expect(first, contains('DTSTART;VALUE=DATE:20271105'));
      expect(first, contains('DTEND;VALUE=DATE:20271108'));
      expect(moved, contains('DTSTART;VALUE=DATE:20271207'));
      expect(moved, contains('DTEND;VALUE=DATE:20271210'));
    },
  );

  test(
    'unsaved drafts are encrypted and cannot return after device erasure',
    () async {
      final world = await fixture();
      final owner = world.me;
      const key = 'draft/memory/new';
      await world.writeDraft(key, owner, {
        'id': uuid.v4(),
        'fields': {'title': 'A private unsaved title'},
        'media': <String>[],
      });
      final draft = (await world.vault.editorDrafts()).single;
      expect(draft['fields']['title'], 'A private unsaved title');
      expect(
        (await world.vault.db.query('settings')).toString(),
        isNot(contains('A private unsaved title')),
      );
      await world.eraseLocal();
      await world.writeDraft(key, owner, draft);
      expect(await world.vault.editorDrafts(), isEmpty);
    },
  );

  test(
    'widget snapshots omit personal titles and stale check-in status',
    () async {
      final world = await fixture();
      final now = DateTime(2026, 12, 7, 12);
      await world.save('memory', {'title': 'Private caption'}, personal: true);
      final shared = await world.save('memory', {'title': 'Picnic'});
      await world.save('checkin', {'title': 'Calm', 'date': '2026-12-06'});
      await world.save('event', {
        'title': 'Private appointment',
        'date': '2026-12-08',
      }, personal: true);
      expect(widgetSnapshot(world, now), isEmpty);
      await world.setting('widget', true);
      var snapshot = widgetSnapshot(world, now);
      expect(snapshot.length, WidgetSurface.values.length + 2);
      expect(snapshot['checkin']['checked'], false);
      expect(snapshot['memories']['count'], 1);
      expect(snapshot['memories'].containsKey('text'), false);
      expect(snapshot['calendar'].containsKey('date'), false);
      await world.setting('widgetDetail', true);
      snapshot = widgetSnapshot(world, now);
      expect(snapshot['memories']['text'], 'Picnic');
      expect(snapshot.toString(), isNot(contains('Private caption')));
      expect(
        AppDestination.parse(snapshot['memories']['link'] as String)?.target,
        shared.id,
      );
      await world.eraseLocal();
      expect(widgetSnapshot(world, now), isEmpty);
    },
  );

  test(
    'widget albums, agenda rows and photos respect secure widget settings',
    () async {
      final world = await fixture();
      final now = DateTime(2026, 12, 7);
      final shared = await world.save('memory', {'title': 'A walk together'});
      final private = await world.save('memory', {
        'title': 'Personal photo',
      }, personal: true);
      final album = await world.save('album', {
        'title': 'Shared trips',
        'members': [shared.id, private.id],
      });
      await world.save('event', {'title': 'Breakfast', 'date': '2026-12-08'});
      await world.save('event', {
        'title': 'Evening walk',
        'date': '2026-12-09',
      });
      await world.save('event', {
        'title': 'Private event',
        'date': '2026-12-09',
      }, personal: true);
      await world.setting('widget', true);
      await world.setting('widgetMemoryAlbum', album.id);
      await world.setting('widgetDetail', true);
      await world.setting('widgetVisuals', true);
      const pictures = {
        'memories': '<encoded memory>',
        'avatar': '<encoded avatar>',
      };
      final snapshot = widgetSnapshot(world, now, pictures: pictures);
      expect(snapshot['memories']['count'], 1);
      expect(snapshot['memories']['text'], 'A walk together');
      expect(snapshot['memories']['picture'], pictures['memories']);
      final upcoming = snapshot['calendar']['upcoming'] as List;
      expect(upcoming.map((row) => row['text']), ['Breakfast', 'Evening walk']);
      expect(
        AppDestination.parse(upcoming.last['link'])?.occurrence,
        '2026-12-09',
      );
      await world.setting('appLock', true);
      final protected = widgetSnapshot(world, now, pictures: pictures);
      expect(protected['memories'].containsKey('picture'), isFalse);
      expect(protected['avatar'].containsKey('picture'), isFalse);
      expect(
        (protected['calendar']['upcoming'] as List).map((row) => row['text']),
        [null, null],
      );
      expect(protected.toString(), isNot(contains('Personal photo')));
    },
  );

  test(
    'local schedules honor quiet hours, category controls and targeted routes',
    () async {
      final world = await fixture();
      final now = DateTime(2026, 12, 7, 15);
      await world.setting('notifications', true);
      await world.setting('quietHours', true);
      await world.setting('quietStart', 22 * 60);
      await world.setting('quietEnd', 8 * 60);
      final capsule = await world.save(
        'capsule',
        {'title': 'Private message'},
        personal: true,
        releaseAt: DateTime(2026, 12, 7, 23),
      );
      final schedule = deviceReminders(world, now);
      final row = schedule.singleWhere(
        (e) => e.category == ReminderCategory.capsule,
      );
      expect(row.at, DateTime(2026, 12, 8, 8));
      expect(AppDestination.parse(row.destination.link)?.target, capsule.id);
      expect(row.message(), isNot(contains('Private message')));
      await world.setting('reminderCategories', ['checkin']);
      await world.setting('checkinMinute', 23 * 60);
      await world.save('checkin', {'title': 'Calm', 'date': dayKey(now)});
      final checkins = deviceReminders(world, now);
      expect(
        checkins.every((e) => e.category == ReminderCategory.checkin),
        isTrue,
      );
      expect(checkins.first.at, DateTime(2026, 12, 9, 8));
    },
  );
}

Future<World> fixture() async {
  final folder = await Directory.systemTemp.createTemp('miyori-platform-data-');
  final vault = await Vault.open(
    databaseFactoryFfi,
    folder.path,
    SecretKey(newKey()),
  );
  final world = World(vault);
  await world.initialize(tick: false);
  await world.localSpace('Nhi', 'Linh', DateTime(2020, 2, 29));
  addTearDown(() async {
    world.dispose();
    await vault.db.close();
    await folder.delete(recursive: true);
  });
  return world;
}
