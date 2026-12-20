import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miyori/core/cloud_avatar.dart';
import 'package:miyori/core/model.dart';
import 'package:miyori/core/storage.dart';
import 'package:miyori/ui/chibi_moments.dart';
import 'package:miyori/ui/design.dart';
import 'package:miyori/ui/icon_motion.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<World> _world(WidgetTester tester) async {
  final root = (await tester.runAsync(
    () => Directory.systemTemp.createTemp('miyori-cm-'),
  ))!;
  final world = (await tester.runAsync(() async {
    final vault = await Vault.open(
      databaseFactoryFfi,
      '${root.path}/w',
      SecretKey(newKey()),
    );
    final world = World(vault);
    await world.initialize(tick: false);
    await world.localSpace('An', 'Minh', DateTime(2024));
    return world;
  }))!;
  addTearDown(() async {
    world.dispose();
    await tester.runAsync(() async {
      await world.vault.db.close();
      await root.delete(recursive: true);
    });
  });
  return world;
}

Widget _app(World world, Widget home) => WorldScope(
  world: world,
  child: MaterialApp(theme: miyoriTheme(Brightness.light), home: home),
);

void main() {
  testWidgets('a welcome chibi keeps its width through the idle turn', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: LivelyChibi(Chibi(pose: ChibiPose.wave, full: true, size: 140)),
      ),
    );
    final builders = find.descendant(
      of: find.byType(LivelyChibi),
      matching: find.byType(AnimatedBuilder),
    );
    final turn = tester
        .widgetList<AnimatedBuilder>(builders)
        .singleWhere(
          (builder) =>
              builder.animation is AnimationController &&
              (builder.animation as AnimationController).duration ==
                  const Duration(milliseconds: 360),
        );
    final controller = turn.animation as AnimationController;
    for (final value in [0.0, .49, .5, .51, 1.0, .5, 0.0]) {
      controller.value = value;
      await tester.pump();
      final transform = tester
          .widget<Transform>(
            find
                .descendant(
                  of: find.byWidget(turn),
                  matching: find.byType(Transform),
                )
                .first,
          )
          .transform;
      expect(transform.entry(0, 0).abs(), greaterThanOrEqualTo(.75));
      expect(transform.entry(0, 0).isNegative, value >= .5);
    }
    await tester.pumpWidget(const SizedBox());
  });

  test('a person without a shared avatar looks the same on both phones', () {
    // Binh's own phone draws "me", An's phone draws "partner": same name,
    // same look.
    expect(defaultAvatar('Binh'), defaultAvatar(' binh '));
    expect(defaultAvatar('Binh'), isNot(equals(defaultAvatar('An'))));
    expect(defaultAvatar('An')['hair'], anyOf(0, 2));
  });

  test('chibis dress for the day only when no hat is chosen', () {
    expect(hatForToday(DateTime(2026, 12, 24, 10)), 'santa');
    expect(hatForToday(DateTime(2026, 10, 31, 10)), 'witch');
    expect(hatForToday(DateTime(2027, 2, 7, 10)), 'marigold');
    expect(hatForToday(DateTime(2026, 6, 3, 10)), isNull);
    expect(hatForToday(DateTime(2026, 6, 3, 23), asleep: true), 'nightcap');
    expect(hatForToday(DateTime(2026, 6, 3, 10), anniversary: true), 'party');
    final christmas = DateTime(2026, 12, 25);
    expect(dressForToday(null, christmas)?['wearHead'], 'santa');
    expect(
      dressForToday({'wearHead': 'beret'}, christmas)?['wearHead'],
      'beret',
    );
    expect(
      dressForToday({'costume': 'winter'}, christmas)?['wearHead'],
      isNull,
    );
  });

  testWidgets('a feature tile pops its icon, then opens the page with the '
      'icon in its title', (tester) async {
    final world = await _world(tester);
    await tester.pumpWidget(
      _app(
        world,
        const Scaffold(
          body: SingleChildScrollView(
            child: FeatureGrid([
              (
                'Love letters',
                Icons.mail_rounded,
                Frame(title: 'Love letters', children: [Text('inside')]),
                CandyTone.rose,
              ),
            ]),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(PopIcon), findsOneWidget);

    await tester.tap(find.text('Love letters'));
    await tester.pump(const Duration(milliseconds: 100));
    // Not open yet: the icon and the chibi play first.
    expect(find.text('inside'), findsNothing);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();
    expect(find.text('inside'), findsOneWidget);
    // The tile's icon now sits in the page title.
    expect(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.byType(CandyIcon),
      ),
      findsOneWidget,
    );
  });

  testWidgets('balloon pull refreshes only past the line', (tester) async {
    final world = await _world(tester);
    var refreshed = 0;
    await tester.pumpWidget(
      _app(
        world,
        Scaffold(
          body: BalloonRefresh(
            onRefresh: () async => refreshed++,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              children: [
                for (var i = 0; i < 30; i++)
                  SizedBox(height: 60, child: Text('row $i')),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.drag(find.text('row 1'), const Offset(0, 60));
    await tester.pumpAndSettle();
    expect(refreshed, 0);

    await tester.drag(find.text('row 1'), const Offset(0, 400));
    await tester.pumpAndSettle();
    expect(refreshed, 1);
  });

  testWidgets('answer pair says who answered and the high five settles', (
    tester,
  ) async {
    final world = await _world(tester);
    await tester.pumpWidget(
      _app(
        world,
        const Scaffold(
          body: Column(
            children: [AnswerPair(mine: false, partner: true), HighFive()],
          ),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('Answered'), findsOneWidget);
    expect(find.text('Not yet'), findsOneWidget);
    expect(find.text('An'), findsOneWidget);
    expect(find.text('Minh'), findsOneWidget);
  });

  testWidgets('a mood face acts once when picked', (tester) async {
    var active = false;
    late StateSetter set;
    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) {
            set = setState;
            return MoodMotion(
              mood: 'Angry',
              active: active,
              child: const SizedBox(width: 54, height: 54),
            );
          },
        ),
      ),
    );
    set(() => active = true);
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.hasRunningAnimations, isTrue);
    await tester.pumpAndSettle();
    expect(tester.hasRunningAnimations, isFalse);
  });
}
