import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:cryptography/cryptography.dart' hide Hash;
import 'package:flutter_test/flutter_test.dart';
import 'package:miyori/core/backup.dart';
import 'package:miyori/core/backup_crypto.dart';
import 'package:miyori/core/backup_preferences.dart';
import 'package:miyori/core/domain.dart';
import 'package:miyori/core/model.dart';
import 'package:miyori/core/storage.dart';
import 'package:miyori/core/widget_presets.dart';
import 'package:miyori/core/widget_snapshot.dart' show WidgetSurface;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _password = 'orchid lantern summer 534';
const _id = '3f2504e0-4f89-41d3-9a0c-0305e82c3301';

Future<World> _world(Directory root, String name) async {
  final vault = await Vault.open(
    databaseFactoryFfi,
    '${root.path}/$name',
    SecretKey(newKey()),
  );
  final world = World(vault);
  addTearDown(() async {
    world.dispose();
    await vault.db.close();
  });
  await world.initialize(tick: false);
  return world;
}

Future<Directory> _root() async {
  final root = await Directory.systemTemp.createTemp('miyori-backup-');
  addTearDown(() => root.delete(recursive: true));
  return root;
}

Future<String> _photo(World world, String text) async {
  final name = '${uuid.v4()}.jpg';
  await world.vault.file(name).writeAsString(text);
  return name;
}

final _stored = <String, Object>{
  'theme': 'Dark',
  'palette': 'rose',
  'language': 'vi',
  'counter': 'Days',
  'dashboardOrder': ['mood'],
  'dashboardHidden': ['pet'],
  'dressUp': false,
  'pet': false,
  'partnerWeather': true,
  'haptics': false,
  'sounds': false,
  'effects': 'off',
  'showTogether': true,
  'heartHintSeen': true,
  'todayMood': {'day': dayKey(DateTime.now()), 'mood': 'happy'},
  'partnerLook': {'hair': 1},
  'avatarShareOff': true,
  'journalFilter': {'favorites': true},
  'dailyQuestions': {'max': 'light'},
  'printFavorites': ['Film'],
  'wallpaperDesign': {'template': 'quote', 'palette': 'rose', 'quote': 1},
  'inboxRead': [_id],
  'inboxHidden': [_id],
  'galaxySeen': 4,
  'lastFortune': 'sunrise',
  'fortuneOpened': '2026-12-01',
  'fortuneFavourites': ['sunrise'],
  'treeSeen': 3,
  'reminderCategories': ['checkin'],
  'notificationMuted': ['love'],
  'notificationPreview': 'generic',
  'notificationSound': true,
  'notificationVibrate': true,
  'launcherActivityBadge': true,
  'anniversaryLead': 3,
  'checkinMinute': 1200,
  'quietHours': true,
  'quietStart': 1300,
  'quietEnd': 400,
  'widgetAvatarPose': 'Hugging',
  'widgetMemoryAlbum': _id,
  'widgetMemoryRotate': true,
  'widgetCoupon': _id,
  'widgetFirstMoment': _id,
  'widgetStyle/counter': widgetTemplates[2].style.toJson(),
  'widgetPresets': [
    WidgetPreset(
      id: _id,
      name: 'Ours',
      surface: WidgetSurface.counter,
      style: widgetTemplates[2].style,
    ).toJson(),
  ],
  'celebrated/days-100': true,
  'favorite/$_id': true,
  'hideResurface/$_id': true,
  'archive/$_id': true,
  'trashHidden/$_id': true,
  'couponReminder/$_id': true,
  'couponBefore/$_id': 'redeemed',
  'milestoneLead/$_id': 7,
  'eventReminders/$_id': [1, 7],
  'voiceSent/$_id': _id,
  'momentReviewSince': '2025-01-02T03:04:05.000Z',
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  // TUNG36-miyori-02
  test('a backup brings back every store of the device', () async {
    final root = await _root();
    final old = await _world(root, 'old');
    await old.localSpace('Tung', 'Linh', DateTime(2024));
    final note = await old.save('journal', {
      'title': 'Hôm nay',
      'body': 'Vui',
      'date': '2026-12-01',
      'entryType': 'diary',
      'createdAt': '2026-12-01T10:00:00.000Z',
    }, personal: true);
    await old.save('checkin', {
      'title': 'Happy',
      'date': '2026-11-30',
    }, personal: false);
    // Features that are gone: what was written with them stays.
    await old.save('expense', {
      'title': 'Train',
      'amount': '0.10',
      'currency': 'USD',
      'date': '2026-12-08',
      'category': 'Transport',
      'payer': 'Tung',
      'body': '',
    });
    await old.save('notes', {
      'title': 'For Saturday',
      'tasks': [
        {'id': _id, 'text': 'Bring snacks', 'done': true},
      ],
    });
    await old.save('star', {
      'title': 'Lantern',
      'source': note.id,
      'date': '2026-12-01',
    });
    await old.save('galaxy', {
      'sky': 'Aurora',
      'edges': ['a/b'],
    }, id: old.singleton('galaxy'));
    for (final item in _stored.entries) {
      await old.setting(item.key, item.value);
    }
    final frame = await _photo(old, 'frame'), sketch = await _photo(old, 'x');
    await old.setting(roomFramesKey, [null, frame]);
    for (final key in deviceOnlyPreferences) {
      await old.setting(key, true);
    }
    final drafts = {
      'draft/letter/new': {
        'id': _id,
        'fields': {'title': 'Gửi em'},
        'media': <String>[],
      },
      'draft/journal/moment/new': {'id': _id, 'fields': <String, dynamic>{}},
      'draft/doodle/new': {
        'id': _id,
        'title': 'Biển',
        'media': [sketch],
      },
    };
    for (final item in drafts.entries) {
      await old.writeDraft(item.key, old.me, item.value);
    }
    await old.vault.commit(
      settings: {
        'draft/onboarding': {'name': 'x'},
        'v3-push/account': true,
        'plusCloudEntitlement': {'token': 'x'},
      },
    );

    final file = await old.writeBackup(working: root, password: _password);
    final fresh = await _world(root, 'fresh');
    final pack = await readPackage(file.path, root, password: _password);
    await fresh.importPackage(pack);
    await pack.dispose();

    // Read back from the disk, not from memory.
    final again = World(fresh.vault);
    addTearDown(again.dispose);
    await again.initialize(tick: false);
    expect(again.entry(note.id)?.toJson(), old.entry(note.id)!.toJson());
    expect(
      (await again.vault.readAll()).map((e) => e.id).toSet(),
      (await old.vault.readAll()).map((e) => e.id).toSet(),
    );
    for (final item in _stored.entries) {
      expect(again.preferences[item.key], item.value, reason: item.key);
    }
    expect(again.preferences[roomFramesKey], [null, frame]);
    expect(await again.vault.file(frame).readAsString(), 'frame');
    expect(await again.vault.settingsWithPrefix('draft/'), drafts);
    expect(await again.vault.file(sketch).readAsString(), 'x');
    for (final key in deviceOnlyPreferences) {
      expect(again.preferences, isNot(contains(key)));
    }
    expect(await again.vault.setting('v3-push/account', false), isFalse);
    expect(await again.vault.setting('plusCloudEntitlement', ''), '');
  });

  test('a backup of an older version still opens', () async {
    final root = await _root();
    final old = await _world(root, 'old');
    await old.localSpace('Tung', 'Linh', DateTime(2024));
    final mood = {'day': dayKey(DateTime.now()), 'mood': 'loved'};
    for (final encrypted in [true, false]) {
      final zip = '${root.path}/old-$encrypted.zip';
      final writer = ZipFileEncoder()..create(zip);
      writer.addArchiveFile(
        ArchiveFile.string(
          'miyori.json',
          jsonEncode({
            'format': encrypted ? 2 : 1,
            if (encrypted) ...{
              'purpose': 'backup',
              'space': old.space!.id,
              'author': old.me,
            },
            'entries': [for (final e in await old.vault.readAll()) e.toJson()],
            'preferences': {
              'theme': 'Dark',
              'todayMood': mood,
              'appLock': true,
              'checkinMinute': 'late',
              'unheard-of': 1,
            },
          }),
        ),
      );
      writer.closeSync();
      final source = encrypted ? '${root.path}/old.miyori' : zip;
      if (encrypted) await BackupCrypto.seal(zip, source, _password);
      final fresh = await _world(root, 'fresh-$encrypted');
      final pack = await readPackage(source, root, password: _password);
      await fresh.importPackage(pack);
      await pack.dispose();
      expect(fresh.exists, isTrue);
      expect(fresh.preferences['theme'], 'Dark');
      expect(fresh.preferences['todayMood'], mood);
      for (final key in ['appLock', 'checkinMinute', 'unheard-of']) {
        expect(fresh.preferences, isNot(contains(key)));
      }
    }
  });

  test('drafts of a damaged package are refused', () {
    expect(validDrafts({'draft/letter/new': <String, dynamic>{}}), isTrue);
    expect(validDrafts({'localId': <String, dynamic>{}}), isFalse);
    expect(validDrafts({'draft/onboarding': <String, dynamic>{}}), isFalse);
    expect(validDrafts({'draft/letter/new': 'x'}), isFalse);
    expect(
      validDrafts({
        'draft/letter/new': {
          'media': [1],
        },
      }),
      isFalse,
    );
  });

  test('every preference is either in the backup or left out on purpose', () {
    final sources = [
      for (final file in Directory('lib').listSync(recursive: true))
        if (file is File && file.path.endsWith('.dart'))
          file.readAsStringSync(),
    ];
    final names = <String, String>{
      for (final source in sources)
        for (final m in RegExp(
          r"const (\w+(?:Key|Setting)) = '([^']+)'",
        ).allMatches(source))
          m[1]!: m[2]!,
    };
    final keys = <String>{};
    for (final source in sources) {
      for (final m in RegExp(
        r"(?:(?<!vault)\.setting\(\s*|[pP]references\[)(?:'([^']+)'|(\w+)\])",
      ).allMatches(source)) {
        if (m[1] case final String key) {
          if (!key.startsWith('draft/')) {
            keys.add(key.replaceAll(RegExp(r'\$\{?[\w.]+\}?'), _id));
          }
        } else if (names[m[2]] case final String key) {
          keys.add(key);
        }
      }
    }
    expect(keys.length, greaterThan(50));
    // Read from the server's answer, not from the device.
    keys.removeAll({
      'partner_updates',
      'quiet_start',
      'quiet_end',
      'quiet_zone',
    });
    // Vault settings, not preferences.
    keys.removeAll({'localId', 'preferences', 'room', 'account'});
    expect(keys.where((key) => !preferenceIsClassified(key)), isEmpty);
  });
}
