// Review frames of the chibi locomotion and moments, written to
// review-shots/chibi-motion/ (git-ignored). Run on demand:
//   flutter test --no-pub test/chibi_motion_shots_test.dart
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miyori/ui/chibi_moments.dart' show highFiveGait, pingWalk;
import 'package:miyori/ui/chibi_poses.dart';
import 'package:miyori/ui/chibi_stage.dart';
import 'package:miyori/ui/chibi_walk.dart';
import 'package:miyori/ui/keobong.dart';

final _out = Directory(
  Platform.environment['MIYORI_CHIBI_SHOTS_DIR'] ?? 'review-shots/chibi-motion',
);

Future<void> _shot(
  WidgetTester tester,
  String name,
  Widget child, {
  Size size = const Size(720, 200),
}) async {
  final key = GlobalKey();
  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Center(
        child: RepaintBoundary(
          key: key,
          child: SizedBox.fromSize(
            size: size,
            child: ColoredBox(color: const Color(0xfffff6f3), child: child),
          ),
        ),
      ),
    ),
  );
  await tester.runAsync(() async {
    await ChibiPoses.assets(rootBundle);
  });
  await tester.pump();
  await tester.runAsync(() async {
    for (final element in find.byType(Image).evaluate()) {
      final image = (element.widget as Image).image;
      await precacheImage(image, element);
    }
  });
  await tester.pump();
  await tester.runAsync(() async {
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 1.5);
    try {
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      _out.createSync(recursive: true);
      File('${_out.path}/$name.png')
          .writeAsBytesSync(bytes!.buffer.asUint8List());
    } finally {
      image.dispose();
    }
  });
}

Widget _row(List<Widget> figures) => Row(
  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
  crossAxisAlignment: CrossAxisAlignment.end,
  children: figures,
);

void main() {
  testWidgets('walk cycle and turn frames', (tester) async {
    final chibi = Chibi.of(null, full: true, size: 96);
    // A turn from the camera to the right, then eight frames of one stride.
    await _shot(
      tester,
      '01-turn',
      _row([
        for (final t in [0.0, .25, .5, .75, 1.0])
          ChibiFigure(chibi, gait: ChibiGait.turning(0, 1, t)),
        for (final t in [0.0, .5, 1.0])
          ChibiFigure(chibi, gait: ChibiGait.turning(1, -1, t)),
      ]),
      size: const Size(900, 190),
    );
    final stride = ChibiGait.stride(96);
    await _shot(
      tester,
      '02-walk-right',
      _row([
        for (var i = 0; i < 8; i++)
          ChibiFigure(
            chibi,
            gait: ChibiGait.walking(
              distance: stride * i / 4,
              heading: 1,
              size: 96,
            ),
          ),
      ]),
      size: const Size(900, 190),
    );
    final minh = Chibi.of(null, partner: true, full: true, size: 96);
    await _shot(
      tester,
      '03-walk-left-minh',
      _row([
        for (var i = 0; i < 8; i++)
          ChibiFigure(
            minh,
            gait: ChibiGait.walking(
              distance: stride * i / 4,
              heading: -1,
              size: 96,
            ),
          ),
      ]),
      size: const Size(900, 190),
    );
  });

  testWidgets('love ping and high five frames', (tester) async {
    final heart = Chibi.of(
      null,
      partner: true,
      full: true,
      size: 76,
      pose: ChibiPose.heart,
    );
    await _shot(
      tester,
      '04-ping',
      _row([
        for (final t in [.05, .15, .32, .43, .52, .58, .69, .76, .9])
          ChibiFigure(
            heart,
            gait: pingWalk(t).$2,
            travelMotion: t < .4 ? ChibiMotion.carry : null,
            alternateTravelMotion: t < .22 ? ChibiMotion.jogHeart : null,
            gesture: t < .4 || t >= .78
                ? null
                : t < .55
                ? ChibiMotion.heartHands
                : ChibiMotion.blowKiss,
            gestureFrame: t < .55
                ? ((t - .40) / .15 * 2).floor()
                : ((t - .55) / .23 * 3).floor(),
          ),
      ]),
      size: const Size(800, 190),
    );
    final me = Chibi.of(null, full: true, size: 66);
    await _shot(
      tester,
      '05-high-five-left',
      _row([
        for (final t in [0.0, .06, .12, .2, .3, .38, .5, .62, .72, .9])
          ChibiFigure(me, gait: highFiveGait(t, 66)),
      ]),
      size: const Size(800, 170),
    );
  });

  for (final width in [360.0, 1440.0]) {
    testWidgets('stage moments at $width', (tester) async {
      tester.view
        ..physicalSize = Size(width, width < 600 ? 740 : 900)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final stage = GlobalKey<ChibiStageState>();
      final page = GlobalKey();
      await tester.pumpWidget(_scene(stage, page, width));
      await _decode(tester);
      final w = width.toInt();
      Future<void> frames(
        ChibiMoment moment,
        List<int> ms, {
        VoidCallback? before,
        void Function(int i)? at,
      }) async {
        before?.call();
        await tester.runAsync(() async {
          expect(stage.currentState!.play(moment), isTrue, reason: '$moment');
          await stage.currentState!.prepared;
          expect(stage.currentState!.playing, moment);
        });
        var clock = 0;
        for (var i = 0; i < ms.length; i++) {
          while (clock < ms[i]) {
            await tester.pump(const Duration(milliseconds: 20));
            clock += 20;
          }
          at?.call(i);
          await _decode(tester);
          await _grab(tester, page, '${moment.name}-$w-$i');
        }
        for (var i = 0; i < 900 && stage.currentState!.playing != null; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }
      }

      await frames(ChibiMoment.meet, [120, 260, 600, 1500, 2600, 3400, 5200]);
      await frames(ChibiMoment.greet, [500, 1300, 2300, 3200]);
      await frames(ChibiMoment.barWalk, [600, 1300]);
      await frames(ChibiMoment.heartChase, [800, 1600, 2400, 3200]);
      await frames(ChibiMoment.ledgeSit, [
        250,
        570,
        900,
        2000,
        4200,
        7000,
        8600,
      ]);
      await frames(ChibiMoment.peek, [200, 600, 1300, 2000]);
      ChibiDoze.dozing.value = true;
      await frames(
        ChibiMoment.nap,
        [600, 1600, 3000, 3700, 4200, 4700, 5100],
        at: (i) {
          if (i == 3) ChibiDoze.dozing.value = false;
        },
      );
    });
  }
}

Future<void> _decode(WidgetTester tester) async {
  await tester.runAsync(() async {
    for (final element in find.byType(Image).evaluate()) {
      await precacheImage((element.widget as Image).image, element);
    }
  });
  await tester.pump();
}

Future<void> _grab(WidgetTester tester, GlobalKey key, String name) async {
  await tester.runAsync(() async {
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage();
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    _out.createSync(recursive: true);
    File('${_out.path}/$name.png')
        .writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

/// A Home-like page: a greeting, a card with clear room above it, a section
/// title with a button over a second card, and the floating tab bar.
Widget _scene(GlobalKey<ChibiStageState> stage, GlobalKey page, double width) {
  Widget card(String text, double height) => ChibiPerch(
    child: Container(
      height: height,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: const Color(0xfff7b7c3), width: 2),
      ),
      alignment: Alignment.topLeft,
      child: Text(text),
    ),
  );
  final gutter = width < 600 ? 20.0 : (width - 740) / 2;
  return MaterialApp(
    debugShowCheckedModeBanner: false,
    home: RepaintBoundary(
      key: page,
      child: Stack(
        children: [
          Scaffold(
            backgroundColor: const Color(0xfffff6f3),
            appBar: AppBar(title: const Text('Miyori')),
            body: ListView(
              padding: EdgeInsets.symmetric(horizontal: gutter),
              children: [
                const Text('Hello An', style: TextStyle(fontSize: 28)),
                const SizedBox(height: 90),
                card('Today we feel', 150),
                const SizedBox(height: 26),
                Row(
                  children: [
                    const Expanded(child: Text('Coming up')),
                    TextButton(onPressed: () {}, child: const Text('Calendar')),
                  ],
                ),
                card('Movie night', 110),
              ],
            ),
            bottomNavigationBar: FloatingNavBar(
              selected: 0,
              onSelected: (_) {},
              mascot: Chibi.of(null, mood: ChibiMood.happy, size: 34),
              items: const [
                FloatingNavItem('Home', Icons.home_outlined, Icons.home),
                FloatingNavItem(
                  'Journal',
                  Icons.menu_book_outlined,
                  Icons.menu_book,
                ),
                FloatingNavItem(
                  'Together',
                  Icons.favorite_border,
                  Icons.favorite,
                ),
                FloatingNavItem('Us', Icons.people_outline, Icons.people),
              ],
            ),
          ),
          Positioned.fill(
            child: ChibiStage(key: stage, visitor: null, host: const {}),
          ),
        ],
      ),
    ),
  );
}
