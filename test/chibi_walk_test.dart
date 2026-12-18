import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miyori/ui/chibi_moments.dart' show highFiveGap, pingWalk;
import 'package:miyori/ui/chibi_stage.dart';
import 'package:miyori/ui/chibi_walk.dart';
import 'package:miyori/ui/keobong.dart';

void _run(ChibiStride s, double seconds, [void Function()? each]) {
  for (var t = 0.0; t < seconds; t += 1 / 60) {
    s.advance(1 / 60);
    each?.call();
  }
}

/// A shell-like page: a card (ledge) with [above] over it and a bar
/// (counter) at the bottom, under a full-screen stage.
Widget _page({
  GlobalKey<ChibiStageState>? stage,
  Widget? above,
  bool still = false,
  bool field = false,
}) => MaterialApp(
  home: MediaQuery(
    data: MediaQueryData(size: const Size(400, 800), disableAnimations: still),
    child: Stack(
      children: [
        Scaffold(
          body: Column(
            children: [
              const SizedBox(height: 160),
              SizedBox(height: 80, child: above),
              const ChibiPerch(
                child: SizedBox(
                  height: 160,
                  width: 400,
                  child: ColoredBox(color: Color(0xffffe4ec)),
                ),
              ),
              if (field) const TextField(),
            ],
          ),
          bottomNavigationBar: const SizedBox(
            height: 96,
            child: Align(
              alignment: Alignment.bottomCenter,
              child: ChibiPerch(
                kind: ChibiPerchKind.counter,
                child: SizedBox(
                  height: 70,
                  width: 400,
                  child: ColoredBox(color: Colors.white),
                ),
              ),
            ),
          ),
        ),
        Positioned.fill(
          child: ChibiStage(key: stage, visitor: null, host: const {}),
        ),
      ],
    ),
  ),
);

void main() {
  group('ChibiStride', () {
    test('turns on the spot before it walks', () {
      final s = ChibiStride(size: 40)..walkTo(const Offset(200, 0));
      expect(s.phase, StridePhase.turning);
      _run(s, ChibiStride.turnTime * .9, () {
        expect(s.position.dx, 0);
      });
      _run(s, .2);
      expect(s.yaw, 1);
      expect(s.position.dx, greaterThan(0));
    });

    test('a reversal turns round, never slides backwards', () {
      final s = ChibiStride(size: 40)..walkTo(const Offset(300, 0));
      _run(s, 1.2);
      expect(s.phase, StridePhase.walking);
      final turnedAt = s.position.dx;
      s.walkTo(const Offset(0, 0));
      var last = s.position.dx;
      var everFacedLeft = false;
      while (s.moving) {
        s.advance(1 / 60);
        final x = s.position.dx;
        expect(x, lessThanOrEqualTo(last + 1e-9), reason: 'moved back');
        if (x < last) {
          // Only moves left once it fully faces left.
          expect(s.yaw, -1);
          everFacedLeft = true;
        }
        last = x;
      }
      expect(everFacedLeft, isTrue);
      expect(s.position.dx, 0);
      expect(turnedAt, greaterThan(0));
    });

    test('settles on arrival and turns back to the camera', () {
      final s = ChibiStride(size: 40)..walkTo(const Offset(-60, 0));
      _run(s, 4);
      expect(s.position, const Offset(-60, 0));
      expect(s.phase, StridePhase.idle);
      expect(s.yaw, 0);
    });

    test('keeps facing the way it walked when asked', () {
      final s = ChibiStride(size: 40)
        ..walkTo(const Offset(80, 0), faceCamera: false);
      _run(s, 4);
      expect(s.yaw, 1);
    });

    test('the legs alternate and the body dips at each contact', () {
      final stride = ChibiGait.stride(40);
      final a = ChibiGait.walking(distance: stride * .5, heading: 1, size: 40);
      final b = ChibiGait.walking(distance: stride * 1.5, heading: 1, size: 40);
      expect(a.legSwing.sign, -b.legSwing.sign);
      final passing = ChibiGait.walking(distance: stride, heading: 1, size: 40);
      expect(passing.bob, greaterThan(a.bob));
      expect(a.squash, lessThan(passing.squash));
      expect(a.lean, greaterThan(0));
    });
  });

  group('ChibiFigure', () {
    testWidgets('splits the legs only for a walking base sprite', (
      tester,
    ) async {
      Future<int> clips(Widget chibi) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Center(
              child: ChibiFigure(
                chibi,
                gait: ChibiGait.walking(distance: 8, heading: 1, size: 60),
              ),
            ),
          ),
        );
        return find.byType(ClipRect).evaluate().length;
      }

      expect(await clips(Chibi.of(null, full: true, size: 60)), 3);
      expect(
        await clips(Chibi.of(const {'costume': 'aodai'}, full: true, size: 60)),
        0,
      );
      expect(
        await clips(Chibi.of(null, full: true, size: 60, pose: ChibiPose.sit)),
        0,
      );
    });
  });

  group('ChibiDirector', () {
    final t0 = DateTime(2026, 12, 18, 9);
    test('one greeting a day', () {
      final d = ChibiDirector(greetedDay: '2026-12-17');
      expect(d.owesGreeting('2026-12-18'), isTrue);
      d.greetedDay = '2026-12-18';
      expect(d.owesGreeting('2026-12-18'), isFalse);
    });

    test('ambient moments wait for the gap and their own cooldown', () {
      final d = ChibiDirector(random: Random(1));
      expect(d.ready(ChibiMoment.peek, t0), isTrue);
      d.played(ChibiMoment.peek, t0);
      final soon = t0.add(const Duration(seconds: 30));
      expect(d.ready(ChibiMoment.barWalk, soon), isFalse);
      expect(d.pick(soon, {ChibiMoment.barWalk, ChibiMoment.peek}), isNull);
      final later = t0.add(const Duration(seconds: 90));
      expect(d.ready(ChibiMoment.barWalk, later), isTrue);
      expect(d.ready(ChibiMoment.peek, later), isFalse);
      expect(
        d.pick(later, {ChibiMoment.barWalk, ChibiMoment.peek}),
        ChibiMoment.barWalk,
      );
      // The nap answers an idle app: only its own cooldown applies.
      expect(d.ready(ChibiMoment.nap, soon), isTrue);
      d.played(ChibiMoment.nap, soon);
      expect(
        d.ready(ChibiMoment.nap, soon.add(const Duration(minutes: 5))),
        isFalse,
      );
      // Greetings and naps are never picked as ambient moments.
      expect(
        d.pick(t0.add(const Duration(hours: 1)), {ChibiMoment.greet}),
        isNull,
      );
    });

    test('quiet under reduced motion, typing, off or in the background', () {
      bool q({
        bool still = false,
        bool enabled = true,
        bool typing = false,
        bool resumed = true,
      }) => chibiQuiet(
        still: still,
        enabled: enabled,
        typing: typing,
        resumed: resumed,
      );
      expect(q(), isFalse);
      expect(q(still: true), isTrue);
      expect(q(enabled: false), isTrue);
      expect(q(typing: true), isTrue);
      expect(q(resumed: false), isTrue);
      expect(chibiTyping(keyboard: true), isTrue);
    });
  });

  group('ChibiStage', () {
    testWidgets('greets behind the bar, then frees the stage and ticker', (
      tester,
    ) async {
      final stage = GlobalKey<ChibiStageState>();
      await tester.pumpWidget(_page(stage: stage));
      expect(stage.currentState!.play(ChibiMoment.meet), isTrue);
      expect(ChibiTraffic.busy.value, isNotNull);
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byType(ChibiFigure), findsNWidgets(2));
      // Drawn behind the bar: clipped at its top edge.
      expect(find.byType(ClipPath), findsNWidgets(2));
      for (var i = 0; i < 400 && stage.currentState!.playing != null; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(stage.currentState!.playing, isNull);
      expect(ChibiTraffic.busy.value, isNull);
      expect(tester.binding.transientCallbackCount, 0);
    });

    testWidgets('sits on a clear card edge and peeks over it', (tester) async {
      final stage = GlobalKey<ChibiStageState>();
      await tester.pumpWidget(_page(stage: stage));
      expect(stage.currentState!.play(ChibiMoment.ledgeSit), isTrue);
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(find.byType(ChibiFigure), findsOneWidget);
      // Disposal mid-moment stops the ticker.
      await tester.pumpWidget(const SizedBox());
      expect(tester.binding.transientCallbackCount, 0);
      expect(ChibiTraffic.busy.value, isNull);
    });

    testWidgets('never perches where it would cover text or a button', (
      tester,
    ) async {
      final stage = GlobalKey<ChibiStageState>();
      await tester.pumpWidget(
        _page(
          stage: stage,
          above: Align(
            alignment: Alignment.bottomCenter,
            child: Row(
              children: [
                const Expanded(child: Text('Coming up, coming up, coming up')),
                TextButton(onPressed: () {}, child: const Text('Calendar')),
              ],
            ),
          ),
        ),
      );
      expect(stage.currentState!.play(ChibiMoment.ledgeSit), isFalse);
      expect(stage.currentState!.play(ChibiMoment.nap), isFalse);
      expect(stage.currentState!.play(ChibiMoment.peek), isFalse);
      // The tab bar lane is still free.
      expect(stage.currentState!.play(ChibiMoment.barWalk), isTrue);
    });

    testWidgets('plays nothing under Reduce Motion', (tester) async {
      final stage = GlobalKey<ChibiStageState>();
      await tester.pumpWidget(_page(stage: stage, still: true));
      for (final moment in ChibiMoment.values) {
        expect(stage.currentState!.play(moment), isFalse);
      }
      expect(find.byType(ChibiFigure), findsNothing);
    });

    testWidgets('typing ends a moment and blocks the next', (tester) async {
      final stage = GlobalKey<ChibiStageState>();
      await tester.pumpWidget(_page(stage: stage, field: true));
      expect(stage.currentState!.play(ChibiMoment.barWalk), isTrue);
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(find.byType(TextField));
      await tester.pump();
      expect(stage.currentState!.playing, isNull);
      expect(stage.currentState!.play(ChibiMoment.peek), isFalse);
    });
  });

  group('scripted walks', () {
    test('the Love Ping walks in facing left and out facing right', () {
      var last = double.infinity;
      for (var t = 0.0; t < .30; t += .01) {
        final (away, gait) = pingWalk(t);
        expect(away, lessThanOrEqualTo(last));
        expect(gait.yaw, -1);
        last = away;
      }
      // Turning happens in place.
      for (final t in [.35, .38, .79, .82]) {
        expect(pingWalk(t).$1, 0);
      }
      last = 0;
      for (var t = .85; t <= 1; t += .01) {
        final (away, gait) = pingWalk(t);
        expect(away, greaterThanOrEqualTo(last));
        expect(gait.yaw, 1);
        last = away;
      }
    });

    test('the high five turns before closing in', () {
      expect(highFiveGap(0), highFiveGap(.11));
      expect(highFiveGap(.3), lessThan(highFiveGap(.12)));
      expect(highFiveGap(.4), closeTo(0, 1e-9));
    });
  });

  test('loops stay off under flutter test', () {
    expect(KeoBong.loops, isFalse);
  });
}
