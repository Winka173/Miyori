import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miyori/core/device.dart';
import 'package:miyori/core/domain.dart';
import 'package:miyori/core/model.dart';
import 'package:miyori/core/storage.dart';
import 'package:miyori/main.dart';
import 'package:miyori/ui/booth.dart';
import 'package:miyori/ui/challenges.dart';
import 'package:miyori/ui/cloud_space.dart';
import 'package:miyori/ui/couple_journal.dart';
import 'package:miyori/ui/couple_room.dart';
import 'package:miyori/ui/coupons.dart';
import 'package:miyori/ui/daily_question.dart';
import 'package:miyori/ui/date_planner.dart';
import 'package:miyori/ui/doodle.dart';
import 'package:miyori/ui/connect.dart';
import 'package:miyori/ui/expenses.dart';
import 'package:miyori/ui/firsts.dart';
import 'package:miyori/ui/fortune_cookie.dart';
import 'package:miyori/ui/help.dart';
import 'package:miyori/ui/home.dart';
import 'package:miyori/ui/journal.dart';
import 'package:miyori/ui/notification_settings.dart';
import 'package:miyori/ui/partner_care.dart';
import 'package:miyori/ui/passport.dart';
import 'package:miyori/ui/paywall.dart';
import 'package:miyori/ui/plans.dart';
import 'package:miyori/ui/platform_settings.dart' as platform;
import 'package:miyori/ui/playlist.dart';
import 'package:miyori/ui/post.dart';
import 'package:miyori/ui/quick_actions_help.dart';
import 'package:miyori/ui/relationship_book.dart';
import 'package:miyori/ui/scrapbook.dart';
import 'package:miyori/ui/shared_notes.dart';
import 'package:miyori/ui/thumb_kiss.dart';
import 'package:miyori/ui/today_mood.dart';
import 'package:miyori/ui/together.dart';
import 'package:miyori/ui/transfer.dart';
import 'package:miyori/ui/vi_labels.dart';
import 'package:miyori/ui/virtual_gifts.dart';
import 'package:miyori/ui/voice.dart';
import 'package:miyori/ui/wallpaper.dart';
import 'package:miyori/ui/wishlist.dart';
import 'package:miyori/ui/world_views.dart';
import 'package:miyori/ui/wrapped.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/source_strings.dart';

/// Names, fonts, protocol text and values no one reads on a screen. Add here
/// only what is right in English on a Vietnamese phone.
const _sameInVietnamese = {
  'Miyori',
  'Miyori ♡',
  'Miyori · {}',
  'Miyori {}',
  'Miyori Plus',
  'Miyori-{}.jpg',
  'MIYORI / TWO PEOPLE',
  // The language picker names each language in itself.
  'English',
  // Font names, and the sample that measures one.
  'Fraunces',
  'Jakarta',
  'Baloo2',
  'Nunito',
  'Mali',
  'Ag',
  // Internal names, camera and server codes, a calendar file header.
  'End',
  'CloudSealed',
  'Duplicate',
  'Second factor required',
  'CameraAccessDenied',
  'CameraAccessDeniedWithoutPrompt',
  'CameraAccessRestricted',
  'CameraNotFound',
  'PRODID:-//Miyori//Couple Calendar//EN',
  // Defaults behind the lock prompts; every screen passes its own words.
  'Unlock your Miyori space',
  'Turn on the Miyori app lock',
  'Turn off the Miyori app lock',
  // Stored values compared in code.
  '{}Source',
  // Units.
  '{} GB',
  '{} MB',
  '{} KB',
  '{} KiB',
  '{} MiB',
  '{} / {} MB',
};

/// Files whose English sits beside its Vietnamese in the same record, or that
/// write only a report for support.
const _paired = [
  'lib/core/question_bank',
  'lib/core/challenge_catalog.dart',
  'lib/core/fortune_cookie.dart',
  'lib/core/date_ideas.dart',
  'lib/core/reminders.dart',
  // Words looked for in a recorder's error message.
  'lib/core/voice.dart',
  'lib/core/diagnostics.dart',
  'lib/ui/vi_labels.dart',
  'lib/ui/strings.dart',
];

/// Never shown: errors that `protect` answers with its own words, keys,
/// patterns, drawing data.
const _unseen = {
  'StateError',
  'HttpException',
  'RegExp',
  'MethodChannel',
  'Expando',
  'TextStyle',
  'rootBundle.load',
  'b.write',
  'batch.delete',
  'db.query',
};

final _accented = RegExp('[À-ỹđĐ]');
final _words = RegExp('[A-Z][a-z]|[a-z] [a-z]');
final _identifier = RegExp(r'^[a-z_]+[A-Za-z0-9_/{}.-]*$');

final _lower = RegExp('^[a-z ]+\$');

bool _forPeople(SourceString s) =>
    _words.hasMatch(s.text) &&
    !_accented.hasMatch(s.text) &&
    !_identifier.hasMatch(s.text) &&
    !_unseen.contains(s.call) &&
    !_sameInVietnamese.contains(s.text) &&
    !RegExp(r'^\s*<|^assets/|[=?] \?|LIKE').hasMatch(s.text) &&
    !_paired.any(s.file.startsWith) &&
    // English counting words beside the Vietnamese one.
    !(s.file == 'lib/ui/wrapped.dart' && _lower.hasMatch(s.text)) &&
    !(s.file == 'lib/ui/passport.dart' && s.call == 'interpolation');

/// The other half of a `vi ? … : …`, or a switch on the language.
bool _hasTwin(SourceString s) => RegExp(
  r"\bvi \?|\bvietnamese \?|vietnamese\) =>|, false\) =>|== 'vi'|== \x22\x22 \?|!vi\)",
).hasMatch(s.before);

const _widgets = {'Text', 'KineticText', 'TypeText'};
final _slot = RegExp(
  r'\b(labelText|hintText|helperText|errorText|tooltip|semanticLabel|semanticsLabel):',
);

void main() {
  sqfliteFfiInit();

  final strings = [
    for (final file in Directory(
      'lib',
    ).listSync(recursive: true).whereType<File>())
      if (file.path.endsWith('.dart')) ...readStrings(file),
  ];

  test('Every English text in the source has a Vietnamese one', () {
    expect(strings.length, greaterThan(5000));
    final missing = [
      for (final s in strings)
        if (_forPeople(s) &&
            !s.interpolated &&
            !_hasTwin(s) &&
            !miyoriViLabels.containsKey(s.text))
          '$s',
    ];
    expect(missing, isEmpty, reason: missing.join('\n'));
  });

  test('No English text goes to a widget without its translation', () {
    final raw = [
      for (final s in strings)
        if (s.file.startsWith('lib/ui/') || s.file == 'lib/main.dart')
          if (_forPeople(s) && !_hasTwin(s))
            if (_widgets.contains(s.call) ||
                s.call != 'context.miyoriLabel' &&
                    s.call != 'strings.label' &&
                    s.call != 'interpolation' &&
                    _slot.hasMatch(s.before) ||
                s.interpolated)
              if (!s.matched) '$s',
    ];
    expect(raw, isEmpty, reason: raw.join('\n'));
  });

  testWidgets('Every screen reads Vietnamese on a Vietnamese phone', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(420, 5000);
    addTearDown(tester.view.reset);
    final world = (await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('miyori-vi');
      final vault = await Vault.open(
        databaseFactoryFfi,
        dir.path,
        SecretKey(newKey()),
      );
      final world = World(vault);
      addTearDown(() async {
        world.dispose();
        await vault.db.close();
        await dir.delete(recursive: true);
      });
      await world.initialize(tick: false);
      await world.localSpace('An', 'Minh', DateTime(2024, 2, 14));
      await world.setting('language', 'vi');
      await world.setting('effects', 'off');
      final today = dayKey(DateTime.now());
      final later = dayKey(DateTime.now().add(const Duration(days: 3)));
      await world.save('goal', {
        'title': 'Sa Pa',
        'category': 'Travel',
        'priority': 'Soon',
        'date': later,
        'checklist': 'Vé tàu\nKhách sạn',
        'status': 'planned',
      }, id: 'goal');
      await world.save('goal', {
        'title': 'Hội An',
        'status': 'completed',
        'completed': today,
        'statusBy': world.me,
        'done': true,
      }, id: 'done');
      await world.save('event', {
        'title': 'Ăn tối',
        'date': today,
        'time': '19:00',
        'repeat': 'Weekly',
      }, id: 'event');
      await world.save('checkin', {
        'title': 'Happy',
        'date': today,
        'energy': 'High',
        'body': 'Vui',
      }, id: 'checkin');
      await world.save('memory', {
        'title': 'Đà Lạt',
        'date': today,
        'category': 'Travel',
      }, id: 'memory');
      await world.save('ping', {'title': 'Send a hug', 'symbol': '✿'});
      await world.save('milestone', {'title': 'Nhà mới', 'date': today});
      await world.save(
        'booth_local',
        {
          'title': 'Matching Pose',
          'instruction': '',
          'phase': 'firstCapturing',
          'frames': 4,
          'expires': '2099-01-01T00:00:00Z',
          'first': <String>[],
          'second': <String>[],
        },
        id: 'booth',
        personal: true,
      );
      return world;
    }))!;

    await tester.pumpWidget(Miyori(world: world, platform: false));
    await tester.pumpAndSettle();
    final english = <String>{};
    void read(String screen) {
      void look(String? text) {
        for (final part in (text ?? '').split(RegExp(r'\n| · '))) {
          final line = part.trim();
          if (_sameInVietnamese.contains(line)) continue;
          final vi = miyoriViLabels[line];
          if (vi != null && vi != line ||
              vi == null &&
                  !_accented.hasMatch(line) &&
                  _englishWords.hasMatch(line)) {
            english.add('$screen: $line');
          }
        }
      }

      for (final element in find.byType(RichText).evaluate()) {
        look((element.widget as RichText).text.toPlainText());
      }
      for (final element in find.byType(Tooltip).evaluate()) {
        look((element.widget as Tooltip).message);
      }
      for (final element in find.byType(Semantics).evaluate()) {
        final data = (element.widget as Semantics).properties;
        look(data.label);
        look(data.hint);
      }
    }

    read('Home');
    final navigator = tester.state<NavigatorState>(
      find.byType(Navigator).first,
    );
    for (final MapEntry(key: name, value: screen) in _screens.entries) {
      navigator.push(MaterialPageRoute<void>(builder: (_) => screen()));
      // Endless little loops keep some pages busy, so no pumpAndSettle.
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 250));
      }
      // The test font is wider than the app's, so a row may overflow here.
      final error = tester.takeException();
      if (error != null) {
        expect('$error', contains('overflowed'), reason: name);
      }
      read(name);
      navigator.pop();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
    }
    expect(english, isEmpty, reason: english.join('\n'));
    await tester.pumpWidget(const SizedBox.shrink());
    // sqflite gives up waiting for its real-time isolate after ten seconds.
    await tester.pump(const Duration(seconds: 30));
  });
}

final _englishWords = RegExp(
  r'\b(the|your|you|and|with|from|this|that|of|for|is|are|no|not|day|days|open|add|save|edit|choose|partner|together|today|new|about)\b',
  caseSensitive: false,
);

final _screens = <String, Widget Function()>{
  'Goals': () => const Goals(),
  'CalendarView': () => const CalendarView(),
  'Checkins': () => const Checkins(),
  'Booth': () => const Booth(),
  'LovePing': () => const LovePing(),
  'Letters': () => const Letters(),
  'Capsules': () => const Capsules(),
  'Galaxy': () => const Galaxy(),
  'TreeView': () => const TreeView(),
  'Avatars': () => const Avatars(),
  'DistanceView': () => const DistanceView(),
  'WidgetSettings': () => const platform.WidgetSettings(),
  'Memories': () => const Memories(),
  'CoupleJournal': () => const CoupleJournal(),
  'TogetherDirectory': () => const TogetherDirectory(),
  'MoodPage': () => const MoodPage(),
  'DailyQuestion': () => const DailyQuestion(),
  'QuestionLibrary': () => const QuestionLibrary(),
  'DatePlannerPage': () => const DatePlannerPage(),
  'OurFirsts': () => const OurFirsts(),
  'LoveCoupons': () => const LoveCoupons(),
  'PartnerCare': () => const PartnerCare(),
  'CouplePassport': () => const CouplePassport(),
  'VirtualGifts': () => const VirtualGifts(),
  'LoveFortuneCookie': () => const LoveFortuneCookie(),
  'LoveWrapped': () => const LoveWrapped(),
  'Challenges': () => const Challenges(),
  'RelationshipBookPage': () => const RelationshipBookPage(),
  'VoiceOfLovePage': () => const VoiceOfLovePage(),
  'ScrapbookLibrary': () => const ScrapbookLibrary(),
  'CoupleWallpapers': () => const CoupleWallpapers(),
  'CouplePlaylists': () => const CouplePlaylists(),
  'WishlistView': () => const WishlistView(),
  'DoodleEditor': () => const DoodleEditor(),
  'Paywall': () => const Paywall(),
  'TransferView': () => const TransferView(),
  'RelationshipTimeline': () => const RelationshipTimeline(),
  'CoupleRoom': () => const CoupleRoom(),
  'SharedNotes': () => const SharedNotes(),
  'ThumbKissPage': () => const ThumbKissPage(),
  'Reminders': () => platform.NotificationSettings(DeviceServices()),
  'SettingsView': () => SettingsView(DeviceServices()),
  'WorldDirectory': () => WorldDirectory(device: DeviceServices()),
  'CoupleExpenses': () => const CoupleExpenses(),
  'VoiceDiaryPage': () => const VoiceDiaryPage(),
  'NotificationSettings': () => const NotificationSettings(),
  'WidgetDesignEditor': () => const platform.WidgetDesignEditor(),
  'DashboardSettings': () => const DashboardSettings(),
  'HelpAbout': () => const HelpAbout(),
  'QuickActionsHelp': () => const QuickActionsHelp(),
  'CloudSpaceView': () => const CloudSpaceView(),
  'GoalDetail': () => const GoalDetail('goal'),
  'GoalDetail, done': () => const GoalDetail('done'),
  'EventDetail': () => EventDetail('event', dayKey(DateTime.now())),
  'CheckinDetail': () => const CheckinDetail('checkin'),
  'MemoryDetail': () => const MemoryDetail('memory'),
  'BoothSession': () => const BoothSession('booth'),
  'Gone goal': () => const GoalDetail('none'),
  'New goal': goalEditor,
  'New letter': writeLetter,
  'New memory': memoryEditor,
  'New event': eventEditor,
};
