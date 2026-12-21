import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miyori/ui/keobong.dart';
import 'package:miyori/ui/motion.dart' show ChibiCelebration;

Widget _host(Chibi chibi, {bool still = false, int boop = 0}) => MaterialApp(
  home: MediaQuery(
    data: MediaQueryData(disableAnimations: still),
    child: Center(child: LivelyChibi(chibi, boop: boop)),
  ),
);

void main() {
  tearDown(() {
    LivelyChibi.debugPlayIdle = false;
    ChibiDoze.dozing.value = false;
  });
  test('no travelling character widgets or gait engines in lib', () {
    final retired = RegExp(
      r'\b(RoamingChibi|ChibiStage|ChibiStride|ChibiWalk|ChibiGait|ChibiFigure|ChibiMotion|ChibiPerch|PingArrival|HopIn|Duet|Grabbable|PoseSwap|HighFive|TryOn)\b',
    );
    for (final source in Directory(
      'lib',
    ).listSync(recursive: true).whereType<File>()) {
      if (source.path.endsWith('.dart')) {
        expect(
          retired.hasMatch(source.readAsStringSync()),
          isFalse,
          reason: source.path,
        );
      }
    }
  });

  testWidgets(
    'reduced motion stays static through timers, mood, tap and boop',
    (tester) async {
      LivelyChibi.debugPlayIdle = true;
      await tester.pumpWidget(_host(const Chibi(full: true), still: true));
      await tester.tap(find.byType(Chibi));
      ChibiDoze.dozing.value = true;
      await tester.pump(const Duration(seconds: 9));
      await tester.pumpWidget(
        _host(const Chibi(mood: ChibiMood.love), still: true, boop: 1),
      );
      expect(
        find.descendant(
          of: find.byType(LivelyChibi),
          matching: find.byType(Transform),
        ),
        findsNothing,
      );
      expect(find.byType(Chibi), findsOneWidget);
      expect(
        tester.widget<Chibi>(find.byType(Chibi)).sprite,
        endsWith('bust-love'),
      );
      expect(tester.hasRunningAnimations, isFalse);
    },
  );

  testWidgets(
    'rendered sprite centre stays within 2% of height, without rotation',
    (tester) async {
      for (final full in [true, false]) {
        final chibi = Chibi(full: full);
        await tester.pumpWidget(_host(chibi));
        final slot = tester.getCenter(find.byType(LivelyChibi));
        Matrix4 check({double lower = .94, double upper = 1.04}) {
          final box = tester.renderObject<RenderBox>(
            find
                .descendant(
                  of: find.byType(Chibi),
                  matching: find.byType(Image),
                )
                .first,
          );
          final centre = box.localToGlobal(box.size.center(Offset.zero));
          expect(
            (centre - slot).distance,
            lessThanOrEqualTo(.02 * box.size.height),
          );
          final m = box.getTransformTo(null);
          expect(m.entry(0, 1), 0);
          expect(m.entry(1, 0), 0);
          expect(m.entry(0, 0), inInclusiveRange(lower, upper));
          expect(m.entry(1, 1), inInclusiveRange(lower, upper));
          return m;
        }

        expect(check().entry(0, 0), closeTo(.94, .0001));
        for (var i = 0; i < 24; i++) {
          await tester.pump(const Duration(milliseconds: 10));
          check();
        }
        await tester.tap(find.byType(Chibi));
        await tester.pump();
        for (var i = 1; i <= 25; i++) {
          await tester.pump(const Duration(milliseconds: 10));
          final m = check(lower: .97, upper: 1.03);
          if (i == 9) {
            expect(m.entry(0, 0), closeTo(1.03, .0001));
            expect(m.entry(1, 1), closeTo(.97, .0001));
          }
        }
        expect(check().entry(0, 0), closeTo(1, .0001));
        await tester.pump(const Duration(milliseconds: 450));
        final breath = tester
            .widgetList<AnimatedBuilder>(find.byType(AnimatedBuilder))
            .map((w) => w.animation)
            .whereType<AnimationController>()
            .singleWhere(
              (a) => a.duration == const Duration(milliseconds: 3600),
            );
        breath.forward();
        await tester.pump();
        for (var i = 1; i <= 36; i++) {
          await tester.pump(const Duration(milliseconds: 100));
          final m = check(lower: 1, upper: 1.012);
          expect(m.entry(0, 0), 1);
          if (i == 18) expect(m.entry(1, 1), closeTo(1.012, .0001));
        }
        await tester.pumpWidget(const SizedBox());
      }
    },
  );

  testWidgets('full poses swap without two overlapping faces', (tester) async {
    for (final pose in [ChibiPose.sulk, ChibiPose.sorry, ChibiPose.hug]) {
      await tester.pumpWidget(_host(Chibi(full: true, pose: pose)));
      await tester.pump(const Duration(milliseconds: 60));
      expect(find.byType(Chibi), findsOneWidget);
      expect(tester.widget<Chibi>(find.byType(Chibi)).pose, pose);
    }
  });

  testWidgets('celebration stays within 2% even with a caption', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: ChibiCelebration(text: 'Together', onDone: () {}),
      ),
    );
    final actor = find.byType(Chibi);
    expect(tester.widget<Chibi>(actor).mood, ChibiMood.happy);
    expect(tester.widget<Chibi>(actor).full, isFalse);
    final center = tester.getCenter(actor);
    final limit = tester.getSize(actor).height * .02;
    for (var i = 0; i < 46; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      expect(
        (tester.getCenter(actor) - center).distance,
        lessThanOrEqualTo(limit),
      );
    }
  });

  testWidgets('blink lasts 120 ms and only base standing art plays the tilt', (
    tester,
  ) async {
    LivelyChibi.debugPlayIdle = true;
    for (final outfit in [null, 'hoodie', 'wedding']) {
      await tester.pumpWidget(
        _host(Chibi(full: true, config: {'costume': ?outfit})),
      );
      Chibi actor() => tester.widget<Chibi>(find.byType(Chibi));
      await tester.pump(const Duration(seconds: 4));
      expect(actor().sprite, endsWith('stand-2'));
      await tester.pump(const Duration(milliseconds: 119));
      expect(actor().blink, isTrue);
      await tester.pump(const Duration(milliseconds: 1));
      expect(actor().blink, isFalse);
      await tester.pump(const Duration(milliseconds: 3880));
      for (final frame in Chibi.tiltFrames) {
        expect(actor().tiltFrame, outfit == null ? frame : 0);
        await tester.pump(const Duration(microseconds: 62500));
      }
      expect(actor().tiltFrame, 0);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('expression fades over 180 ms with a four percent pop', (
    tester,
  ) async {
    await tester.pumpWidget(_host(const Chibi()));
    await tester.pumpAndSettle();
    await tester.pumpWidget(_host(const Chibi(mood: ChibiMood.love)));
    await tester.pump(const Duration(milliseconds: 90));
    expect(find.byType(Chibi), findsNWidgets(2));
    final box = tester.renderObject<RenderBox>(find.byType(Chibi).last);
    expect(box.getTransformTo(null).entry(0, 0), closeTo(1.04, .0001));
    await tester.pump(const Duration(milliseconds: 90));
    // Flutter disposes the fully transparent outgoing layer on the next tick.
    await tester.pump(const Duration(milliseconds: 1));
    expect(find.byType(Chibi), findsOneWidget);
  });
}
