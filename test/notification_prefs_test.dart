import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miyori/core/cloud_alerts.dart';
import 'package:miyori/core/destination.dart';
import 'package:miyori/core/domain.dart';
import 'package:miyori/core/inbox.dart';
import 'package:miyori/core/model.dart';
import 'package:miyori/core/notification_prefs.dart';
import 'package:miyori/core/reminders.dart';
import 'package:miyori/core/storage.dart';
import 'package:miyori/ui/design.dart';
import 'package:miyori/ui/inbox.dart';
import 'package:miyori/ui/notification_settings.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const room = '11111111-2222-4333-8444-555555555555';
const account = '99999999-2222-4333-8444-555555555555';

Future<(World, Directory)> _world() async {
  final root = await Directory.systemTemp.createTemp('miyori-notify-');
  final vault = await Vault.open(
    databaseFactoryFfi,
    '${root.path}/w',
    SecretKey(newKey()),
  );
  final world = World(vault);
  await world.initialize(tick: false);
  return (world, root);
}

Future<void> _close(World world, Directory root) async {
  world.dispose();
  await world.vault.db.close();
  await root.delete(recursive: true);
}

Json _notice(String id, String kind, {String? record, bool read = false}) => {
  'id': id,
  'kind': kind,
  'record_id': null,
  'event_key': 'event-$id',
  'record_kind': record,
  'category': noticeCategoryOf(kind, record),
  'created_at': '2026-12-1${id.length % 9}T10:00:00Z',
  'read_at': read ? '2026-12-11T10:00:00Z' : null,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  group('preferences', () {
    test('security is always on and cannot be muted', () {
      final prefs = NotificationPrefs(muted: {'security', 'love', 'unknown'});
      expect(prefs.muted, {'love'});
      expect(prefs.allows(securityCategory), isTrue);
      expect(prefs.allows('love'), isFalse);
      expect(prefs.allows('plans'), isTrue);
      expect(noticeCategories, hasLength(9));
    });

    test('quiet hours need two different valid times', () {
      expect(() => NotificationPrefs(quietStart: 600), throwsFormatException);
      expect(
        () => NotificationPrefs(quietStart: 600, quietEnd: 600),
        throwsFormatException,
      );
      expect(
        () => NotificationPrefs(quietStart: 1440, quietEnd: 60),
        throwsFormatException,
      );
    });

    test('device settings round trip and keep the Reminders keys', () {
      final prefs = NotificationPrefs(
        muted: {'plans', 'gifts'},
        safePreview: true,
        quietStart: 22 * 60,
        quietEnd: 7 * 60,
      );
      final stored = prefs.toSettings();
      expect(stored[mutedCategoriesKey], ['gifts', 'plans']);
      expect(stored['notificationPreview'], 'category');
      expect(stored['quietHours'], isTrue);
      expect(NotificationPrefs.fromSettings(stored), prefs);
      final generic = NotificationPrefs.fromSettings({
        'notificationPreview': 'generic',
        'quietHours': false,
        'quietStart': 60,
        'quietEnd': 120,
      });
      expect(generic.safePreview, isFalse);
      expect(generic.quiet, isFalse);
    });

    test('server settings use HH:MM clocks and the device zone', () {
      final prefs = NotificationPrefs.fromServer({
        'muted': ['love', 'security'],
        'preview': 'safe',
        'quiet_start': '22:30:00',
        'quiet_end': '06:05:00',
        'quiet_zone': 'Asia/Ho_Chi_Minh',
      });
      expect(prefs.muted, {'love'});
      expect(prefs.safePreview, isTrue);
      expect((prefs.quietStart, prefs.quietEnd), (22 * 60 + 30, 6 * 60 + 5));
      expect(prefs.toServer('Asia/Ho_Chi_Minh'), {
        'muted_categories': ['love'],
        'preview_mode': 'safe',
        'start_at': '22:30',
        'end_at': '06:05',
        'zone': 'Asia/Ho_Chi_Minh',
      });
      expect(NotificationPrefs().toServer('UTC')['preview_mode'], 'generic');
      expect(NotificationPrefs().toServer('UTC')['start_at'], isNull);
    });
  });

  group('notices', () {
    test('categories follow the server mapping', () {
      expect(noticeCategoryOf('plan_added', 'virtual_gift'), 'gifts');
      expect(noticeCategoryOf('plan_changed', 'coupon'), 'gifts');
      expect(noticeCategoryOf('plan_added', 'date_idea'), 'plans');
      expect(noticeCategoryOf('plan_added', 'date_jar'), 'plans');
      expect(noticeCategoryOf('plan_added', 'first_moment'), 'shared');
      expect(noticeCategoryOf('love_ping'), 'love');
      expect(noticeCategoryOf('question_answered'), 'questions');
      expect(noticeCategoryOf('booth_progress'), 'photobooth');
      expect(noticeCategoryOf('content_released', 'letter'), 'gifts');
      expect(noticeCategoryOf('anniversary'), 'anniversaries');
      expect(noticeCategoryOf('security_sign_in'), securityCategory);
      expect(noticeCategoryOf('partner_joined'), securityCategory);
      expect(noticeCategoryOf('memory_comment'), 'shared');
      expect(reminderNoticeCategory(ReminderCategory.checkin), 'reminders');
      expect(reminderNoticeCategory(ReminderCategory.capsule), 'gifts');
    });

    test('titles name the kind of update only', () {
      expect(
        noticeTitle('plan_added', recordKind: 'virtual_gift'),
        'Your partner sent you a gift',
      );
      expect(
        noticeTitle('plan_added', recordKind: 'date_idea'),
        'Your partner added a date idea',
      );
      expect(
        noticeTitle('content_released', recordKind: 'capsule'),
        'A time capsule unlocked',
      );
      expect(
        noticeTitle('content_released', recordKind: 'letter'),
        'A letter is ready to open',
      );
      expect(
        noticeTitle('plan_changed', relationshipDate: true),
        'Your partner updated your relationship date',
      );
      expect(
        noticeTitle('question_answered'),
        'Your partner answered a question',
      );
    });

    test('a local import of a remote event is counted once', () {
      expect(
        combinedUnread(
          localUnread: ['op-1', 'op-2', 'op-2'],
          remoteCount: 3,
          remoteEvents: {'op-1', 'op-9'},
        ),
        4,
      );
      expect(combinedUnread(localUnread: const []), 0);
    });
  });

  test(
    'muted categories and server anniversaries skip local reminders',
    () async {
      final (world, root) = await _world();
      addTearDown(() => _close(world, root));
      await world.localSpace('Ari', 'June', DateTime(2024, 2, 29));
      await world.setting('notifications', true);
      final now = DateTime(2026, 12, 11, 12);
      bool anniversary() => deviceReminders(
        world,
        now,
      ).any((item) => item.category == ReminderCategory.anniversary);
      expect(anniversary(), isTrue);
      await world.setting(mutedCategoriesKey, ['anniversaries']);
      expect(anniversary(), isFalse);
      await world.setting(mutedCategoriesKey, <String>[]);
      await world.setting(remoteAnniversaryKey, true);
      expect(anniversary(), isFalse);
      await world.setting('anniversaryLead', 7);
      expect(
        anniversary(),
        isTrue,
        reason: 'earlier lead reminders stay local',
      );
    },
  );

  test('launcher badge adds synced notices without double counting', () async {
    final (world, root) = await _world();
    addTearDown(() => _close(world, root));
    await world.localSpace('Ari', 'June', DateTime(2024));
    expect(launcherUnread(world, allowed: true, remoteCount: 2), 0);
    await world.setting('launcherActivityBadge', true);
    expect(launcherUnread(world, allowed: true, remoteCount: 2), 2);
    expect(launcherUnread(world, allowed: false, remoteCount: 2), 0);
    await world.setting('appLock', true);
    expect(launcherUnread(world, allowed: true, remoteCount: 2), 0);
  });

  test('cloud alerts sync read state, badges and settings', () async {
    final (world, root) = await _world();
    addTearDown(() => _close(world, root));
    final calls = <(String, Json)>[];
    var unread = 2;
    Json? saved;
    final alerts = CloudAlerts(
      world: world,
      changed: () {},
      onPush: () {},
      onOpen: (_) {},
      request: (name, params) async {
        calls.add((name, params));
        return switch (name) {
          'notices' => [
            _notice('n1', 'security_sign_in'),
            _notice('n22', 'plan_added', record: 'coupon'),
            _notice('n333', 'love_ping', read: true),
          ],
          'notice_summary' => {
            'unread': unread,
            'events': ['event-n1', 'event-n22'],
          },
          'read_notices' => () {
            unread = 0;
            return 2;
          }(),
          'notification_settings' =>
            saved == null
                ? {'saved': false, 'muted': [], 'preview': 'generic'}
                : {...saved!, 'saved': true},
          'set_notification_settings' => () {
            saved = {
              'muted': params['muted_categories'],
              'preview': params['preview_mode'],
              'quiet_start': params['start_at'],
              'quiet_end': params['end_at'],
              'quiet_zone': params['zone'],
            };
            return saved;
          }(),
          _ => null,
        };
      },
    );
    addTearDown(alerts.dispose);
    alerts.scope(account, room);
    await alerts.refresh();
    expect(alerts.unread, 2);
    expect(alerts.unreadEvents, {'event-n1', 'event-n22'});
    expect(alerts.notices.first.security, isTrue);
    expect(alerts.notices[1].category, 'gifts');
    expect(
      inboxUnread(
        world,
        remoteCount: alerts.unread,
        remoteEvents: alerts.unreadEvents,
      ),
      2,
    );
    await alerts.read(alerts.notices.first);
    expect(calls.last.$1, 'notice_summary');
    final read = calls.firstWhere((call) => call.$1 == 'read_notices').$2;
    expect(read, {
      'room': room,
      'notices': ['n1'],
    });
    await alerts.readAll();
    expect(alerts.unread, 0);

    // An account without saved settings adopts this device's choices.
    await world.setting(mutedCategoriesKey, ['photobooth']);
    await alerts.loadSettings(zone: 'Asia/Ho_Chi_Minh');
    expect(saved!['muted'], ['photobooth']);
    expect(saved!['quiet_zone'], 'Asia/Ho_Chi_Minh');
    // Later, the account's settings win and are mirrored on the device.
    saved = {
      ...saved!,
      'muted': ['love'],
      'preview': 'safe',
    };
    await alerts.loadSettings(zone: 'UTC');
    expect(alerts.settings!.muted, {'love'});
    expect(world.preferences[mutedCategoriesKey], ['love']);
    expect(world.preferences['notificationPreview'], 'category');
    alerts.scope(null, null);
    expect(alerts.signedIn, isFalse);
    expect(alerts.unread, 0);
  });

  group('partner pushes', () {
    late World world;
    late Directory root;
    late List<String> withdrawn;
    late List<Json> notices, settings;
    late String? zone;
    late CloudAlerts alerts;
    setUp(() async {
      (world, root) = await _world();
      withdrawn = [];
      settings = [];
      zone = 'Asia/Ho_Chi_Minh';
      // Newest first, as the server sends them.
      notices = [
        _notice('n333', 'mood_shared'),
        _notice('n22', 'love_ping'),
        _notice('n1', 'security_sign_in'),
      ];
      alerts = CloudAlerts(
        world: world,
        changed: () {},
        onPush: () {},
        onOpen: (_) {},
        withdraw: (notice) async => withdrawn.add(notice),
        deviceZone: () async => zone,
        request: (name, params) async {
          if (name == 'set_notification_settings') settings.add(params);
          return switch (name) {
            'notices' => notices,
            'notice_summary' => {'unread': 0, 'events': <String>[]},
            'notification_settings' || 'set_notification_settings' => {
              'saved': true,
              'muted': ['plans'],
              'preview': 'safe',
              'quiet_start': '22:00:00',
              'quiet_end': '07:00:00',
              'quiet_zone': settings.lastOrNull?['zone'] ?? 'Asia/Ho_Chi_Minh',
            },
            _ => null,
          };
        },
      );
      alerts.scope(account, room);
      await alerts.refresh();
    });
    tearDown(() async {
      alerts.dispose();
      await _close(world, root);
    });

    test('a notice read anywhere leaves the notification shade', () async {
      expect(withdrawn, isEmpty);
      notices = [
        _notice('n333', 'mood_shared'),
        _notice('n22', 'love_ping', read: true),
        _notice('n1', 'security_sign_in'),
      ];
      await alerts.refresh();
      expect(withdrawn, ['n22']);
      await alerts.refresh();
      expect(withdrawn, ['n22'], reason: 'once is enough');
    });

    test('unpairing clears the shared space, signing out everything', () {
      alerts.scope(account, null);
      expect(withdrawn, ['n333', 'n22']);
      withdrawn.clear();
      alerts.scope(null, null);
      expect(withdrawn, isEmpty);
    });

    test('signing out clears security notices too', () {
      alerts.scope(null, null);
      expect(withdrawn, ['n333', 'n22', 'n1']);
    });

    test('a tapped push waits for the app to be open, not for ever', () async {
      notices = [_notice('n4444', 'mood_shared'), ...notices];
      var open = false, loads = 0;
      Future<void> reload() {
        loads++;
        return alerts.refresh();
      }

      final found = alerts.find('n4444', open: () => open, reload: reload);
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(loads, 0, reason: 'still in the background');
      open = true;
      expect((await found)!.kind, 'mood_shared');
      expect(
        await alerts.find(
          'gone',
          open: () => true,
          reload: reload,
          limit: const Duration(milliseconds: 400),
        ),
        isNull,
      );
    });

    test('closing the app leaves the shade alone', () {
      final other = CloudAlerts(
        world: world,
        changed: () {},
        onPush: () {},
        onOpen: (_) {},
        withdraw: (notice) async => withdrawn.add(notice),
        request: (_, _) async => null,
      );
      other
        ..scope(account, room)
        ..notices = alerts.notices
        ..dispose();
      expect(withdrawn, isEmpty);
    });

    test('quiet hours follow the phone to another time zone', () async {
      await alerts.loadSettings();
      await alerts.followZone();
      expect(settings, isEmpty);
      zone = null;
      await alerts.followZone();
      expect(settings, isEmpty, reason: 'an unknown zone changes nothing');
      zone = 'Europe/Paris';
      await alerts.followZone();
      await alerts.followZone();
      expect(settings.single['zone'], 'Europe/Paris');
      expect(settings.single['start_at'], '22:00');
      expect(settings.single['muted_categories'], ['plans']);
    });
  });

  test('a push opens the screen it is about', () {
    AppDestination? open(String kind, {String? record}) => noticeDestination(
      CloudNotice(_notice('n1', kind, record: record)),
      null,
    );
    expect(open('mood_shared')!.kind, Destination.checkin);
    expect(open('mood_soothed')!.kind, Destination.checkin);
    expect(open('memory_comment')!.kind, Destination.memories);
    expect(open('anniversary')!.kind, Destination.counter);
    expect(
      open('content_released', record: 'capsule')!.kind,
      Destination.capsules,
    );
    expect(
      open('content_released', record: 'letter')!.kind,
      Destination.letters,
    );
    // Without a space there is no ping to open, and security says it all.
    expect(open('love_ping'), isNull);
    expect(open('security_sign_in'), isNull);
    expect(
      noticeTitle('plan_added', recordKind: 'avatar'),
      'Your partner has a new look',
    );
  });

  testWidgets('guests choose categories, previews and quiet hours', (
    tester,
  ) async {
    final (world, root) = (await tester.runAsync(_world))!;
    addTearDown(() => tester.runAsync(() => _close(world, root)));
    tester.view.physicalSize = const Size(480, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      WorldScope(
        world: world,
        child: MaterialApp(
          theme: miyoriTheme(Brightness.light),
          home: const NotificationSettings(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Saved on this device'), findsOneWidget);
    final security = tester.widget<SwitchListTile>(
      find.widgetWithText(SwitchListTile, 'Security'),
    );
    expect(security.value, isTrue);
    expect(security.onChanged, isNull);

    // Saving disables the controls until every preference reaches the vault.
    Future<void> settleSave() async {
      final previews = find.byType(SegmentedButton<bool>);
      bool enabled() =>
          tester.widget<SegmentedButton<bool>>(previews).onSelectionChanged !=
          null;
      await tester.pump();
      for (var i = 0; i < 300 && !enabled(); i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
      expect(enabled(), isTrue);
      await tester.pumpAndSettle();
    }

    await tester.tap(find.widgetWithText(SwitchListTile, 'Plans & calendar'));
    await settleSave();
    expect(world.preferences[mutedCategoriesKey], ['plans']);

    await tester.tap(find.text('Generic'));
    await settleSave();
    expect(world.preferences['notificationPreview'], 'generic');
    expect(find.textContaining('Shows only that'), findsOneWidget);
    await tester.tap(find.text('Safe preview'));
    await settleSave();
    expect(world.preferences['notificationPreview'], 'category');

    await tester.tap(
      find.widgetWithText(SwitchListTile, 'Pause notifications at night'),
    );
    await settleSave();
    expect(world.preferences['quietHours'], isTrue);
    expect(find.text('Quiet hours start'), findsOneWidget);
    expect(NotificationPrefs.fromSettings(world.preferences).quiet, isTrue);
  });
}
