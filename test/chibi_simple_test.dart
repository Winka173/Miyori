import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miyori/ui/keobong.dart';
import 'package:miyori/ui/motion.dart' show ChibiCelebration;
import 'package:miyori/ui/puppet.dart';

Widget _host(Chibi chibi, {bool still = false, int boop = 0}) => MaterialApp(
  home: MediaQuery(
    data: MediaQueryData(disableAnimations: still),
    child: Center(child: LivelyChibi(chibi, boop: boop)),
  ),
);

final _clouds = find.byWidgetPredicate(
  (w) => w is CustomPaint && w.painter is DressCloudPainter,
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

  test('the mesh bends the figure but never moves its feet', () {
    for (final full in [true, false]) {
      final size = Size(120, full ? 170 : 120);
      final rig = PuppetRig(
        size: size,
        face: Offset(60, full ? 73 : 65),
        faceWidth: 78,
        chin: full ? 96 : 92,
        full: full,
      );
      for (final side in [-1.0, 1.0]) {
        final pose = PuppetPose()
          ..tilt = .25 * side
          ..turn = side
          ..nod = 1
          ..lean = .05 * side
          ..sway = side
          ..breath = 1
          ..squash = .14;
        for (final x in [40.0, 60.0, 80.0]) {
          final foot = Offset(x, size.height);
          final at = rig.map(foot, pose);
          // Squash may spread the feet a little, never lift them.
          expect(at.dy, closeTo(size.height, .01));
          expect((at.dx - x).abs(), lessThan(size.width * .03));
        }
        final head = rig.map(rig.face, pose) - rig.face;
        expect(head.distance, lessThan(size.width * .25));
      }
      final rest = rig.map(const Offset(30, 40), PuppetPose());
      expect((rest - const Offset(30, 40)).distance, lessThan(.001));
    }
  });

  testWidgets('a tap bends the painting inside its slot and comes to rest', (
    tester,
  ) async {
    for (final full in [true, false]) {
      await tester.pumpWidget(_host(Chibi(full: full)));
      await tester.pumpAndSettle();
      final slot = tester.getRect(find.byType(LivelyChibi));
      for (var tap = 0; tap < 3; tap++) {
        await tester.tap(find.byType(LivelyChibi));
        for (var i = 0; i < 30; i++) {
          await tester.pump(const Duration(milliseconds: 50));
          expect(tester.getRect(find.byType(LivelyChibi)), slot);
          expect(find.byType(Chibi), findsOneWidget);
        }
        await tester.pumpAndSettle();
      }
      expect(tester.widget<Chibi>(find.byType(Chibi)).blink, isFalse);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('new clothes run up in front of the clouds, paint at once', (
    tester,
  ) async {
    Chibi actor() => tester.widget<Chibi>(find.byType(Chibi));
    await tester.pumpWidget(_host(const Chibi(full: true)));
    await tester.pumpAndSettle();
    await tester.pumpWidget(
      _host(const Chibi(full: true, config: {'costume': 'hoodie'})),
    );
    await tester.pump(const Duration(milliseconds: 200));
    // The old clothes stay until the new ones are decoded (at most 1.2 s).
    for (var i = 0; i < 24 && actor().costume == null; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
    expect(actor().costume?.id, 'hoodie');
    expect(_clouds, findsOneWidget);
    // Painted before the figure, so they can never cover it.
    final stack = tester.widget<Stack>(
      find
          .ancestor(of: find.byType(Puppet), matching: find.byType(Stack))
          .first,
    );
    expect(stack.children[1], isA<Puppet>());
    await tester.pumpAndSettle();
    expect(_clouds, findsNothing);
    // A skin tone keeps the shape: no cloud.
    await tester.pumpWidget(
      _host(const Chibi(full: true, config: {'costume': 'hoodie', 'skin': 5})),
    );
    await tester.pump(const Duration(milliseconds: 40));
    expect(actor().config['skin'], 5);
    expect(_clouds, findsNothing);
    await tester.pumpAndSettle();
    // Two quick choices end in the last one.
    for (final id in ['aodai', 'chef']) {
      await tester.pumpWidget(
        _host(Chibi(full: true, config: {'costume': id})),
      );
      await tester.pump(const Duration(milliseconds: 120));
    }
    await tester.pumpAndSettle();
    expect(actor().costume?.id, 'chef');
  });

  testWidgets('reduced motion changes clothes at once', (tester) async {
    await tester.pumpWidget(_host(const Chibi(full: true), still: true));
    await tester.pumpWidget(
      _host(
        const Chibi(full: true, config: {'costume': 'hoodie'}),
        still: true,
      ),
    );
    expect(tester.widget<Chibi>(find.byType(Chibi)).costume?.id, 'hoodie');
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('touching one makes the other smile', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Center(
          child: ChibiCouple(
            child: Row(
              children: [
                LivelyChibi(Chibi(), key: Key('a')),
                LivelyChibi(Chibi(longHair: true), key: Key('b')),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('a')));
    await tester.pump(const Duration(milliseconds: 260));
    await tester.pump(const Duration(milliseconds: 260));
    final other = tester.widget<Chibi>(
      find.descendant(
        of: find.byKey(const Key('b')),
        matching: find.byType(Chibi),
      ),
    );
    expect(other.mood, ChibiMood.happy);
    await tester.pumpAndSettle();
  });

  testWidgets('full poses swap without two overlapping faces', (tester) async {
    for (final pose in [ChibiPose.sulk, ChibiPose.sorry, ChibiPose.hug]) {
      await tester.pumpWidget(_host(Chibi(full: true, pose: pose)));
      await tester.pump(const Duration(milliseconds: 60));
      expect(find.byType(Chibi), findsOneWidget);
      expect(tester.widget<Chibi>(find.byType(Chibi)).pose, pose);
    }
  });

  testWidgets('the two celebrate above the notices at the bottom', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: ChibiCelebration(text: 'Together', onDone: () {}),
      ),
    );
    final actors = find.byType(Chibi);
    expect(actors, findsNWidgets(2));
    final height = tester.getSize(find.byType(MaterialApp)).height;
    final centre = tester.getCenter(actors.first);
    for (var i = 0; i < 50; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      expect(tester.getRect(actors.first).bottom, lessThan(height * .7));
      expect((tester.getCenter(actors.first) - centre).distance, lessThan(8));
    }
    await tester.pumpAndSettle();
  });

  testWidgets('a blink lasts 120 ms in any clothes', (tester) async {
    LivelyChibi.debugPlayIdle = true;
    for (final outfit in [null, 'hoodie', 'wedding']) {
      await tester.pumpWidget(
        _host(Chibi(full: true, config: {'costume': ?outfit})),
      );
      Chibi actor() => tester.widget<Chibi>(find.byType(Chibi));
      await tester.pump(const Duration(milliseconds: 2600));
      expect(actor().sprite, endsWith('stand-2'));
      await tester.pump(const Duration(milliseconds: 119));
      expect(actor().blink, isTrue);
      await tester.pump(const Duration(milliseconds: 1));
      expect(actor().blink, isFalse);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('a new mood opens its eyes after a blink', (tester) async {
    await tester.pumpWidget(_host(const Chibi()));
    await tester.pumpAndSettle();
    await tester.pumpWidget(_host(const Chibi(mood: ChibiMood.love)));
    await tester.pump(const Duration(milliseconds: 40));
    Chibi actor() => tester.widget<Chibi>(find.byType(Chibi));
    expect(actor().sprite, endsWith('bust-sleep'));
    await tester.pump(const Duration(milliseconds: 60));
    expect(actor().sprite, endsWith('bust-love'));
    await tester.pumpAndSettle();
  });
}
