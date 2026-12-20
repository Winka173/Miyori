import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miyori/ui/chibi_anchors.dart';
import 'package:miyori/ui/chibi_moments.dart' show highFiveGap, pingWalk;
import 'package:miyori/ui/chibi_poses.dart';
import 'package:miyori/ui/chibi_stage.dart';
import 'package:miyori/ui/chibi_walk.dart';
import 'package:miyori/ui/keobong.dart';

class _MissingLayerBundle extends CachingAssetBundle {
  _MissingLayerBundle(this.path);

  final String path;
  final loads = <String>[];

  @override
  Future<ByteData> load(String key) async {
    loads.add(key);
    final bytes = await rootBundle.load(key);
    if (key != 'AssetManifest.bin') return bytes;
    const codec = StandardMessageCodec();
    final manifest = Map<Object?, Object?>.of(
      codec.decodeMessage(bytes) as Map<Object?, Object?>,
    )..remove(path);
    return codec.encodeMessage(manifest)!;
  }
}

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
  VoidCallback? onPageBuild,
  VoidCallback? onStageBuild,
  bool still = false,
  bool field = false,
}) => MaterialApp(
  home: MediaQuery(
    data: MediaQueryData(size: const Size(400, 800), disableAnimations: still),
    child: Stack(
      children: [
        Builder(
          builder: (context) {
            onPageBuild?.call();
            return Scaffold(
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
            );
          },
        ),
        Positioned.fill(
          child: _CountedStage(key: stage, onBuild: onStageBuild),
        ),
      ],
    ),
  ),
);

class _CountedStage extends ChibiStage {
  const _CountedStage({super.key, this.onBuild})
    : super(
        visitor: const {'clothes': 1, 'pattern': 'dots', 'wearHead': 'bunny'},
        host: const {},
      );

  final VoidCallback? onBuild;

  @override
  ChibiStageState createState() => _CountedStageState();
}

class _CountedStageState extends ChibiStageState {
  @override
  Widget build(BuildContext context) {
    (widget as _CountedStage).onBuild?.call();
    return super.build(context);
  }
}

Future<void> _play(
  WidgetTester tester,
  ChibiStageState stage,
  ChibiMoment moment,
) async {
  await tester.runAsync(() async {
    expect(stage.play(moment), isTrue);
    expect(ChibiTraffic.busy.value, stage);
    await stage.prepared;
    expect(stage.playing, moment);
  });
}

void main() {
  test('profile frames follow distance and repeat after two steps', () {
    final stride = ChibiGait.stride(40);
    for (var i = 0; i < 12; i++) {
      final gait = ChibiGait.walking(
        distance: stride * (i + .5) / 3,
        heading: -1,
        size: 40,
      );
      expect(gait.walkFrame, i % 6);
    }
    expect(ChibiGait.turning(0, 1, 1).walkFrame, isNull);
    expect(
      ChibiGait.walking(distance: 3, heading: 0, size: 40).walkFrame,
      isNull,
    );
  });

  test(
    'motion poses are bundled with their masks and wardrobe anchors',
    () async {
      final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
      final assets = manifest.listAssets().toSet();
      for (final who in ['an', 'minh']) {
        for (final outfit in ChibiPoses.outfits) {
          for (final pose in ChibiPoses.poses) {
            final sprite = ChibiPoses.sprite(who, outfit, pose);
            for (final suffix in ['', '-skin', '-outfit']) {
              expect(assets, contains('$sprite$suffix.webp'));
            }
            expect(chibiAnchors['$who-$outfit-$pose'], isNotNull);
          }
        }
      }
      expect(ChibiPoses.hasWalk(assets, 'an', 'default'), isTrue);
      assets.remove(
        '${ChibiPoses.sprite('an', 'default', 'walk-4')}-skin.webp',
      );
      expect(ChibiPoses.hasWalk(assets, 'an', 'default'), isFalse);
      expect(ChibiPoses.hasWalk(assets, 'minh', 'aodai'), isFalse);

      final carry = ChibiPoses.sprite('an', 'default', 'carry-2');
      expect(
        ChibiPoses.hasMotion(assets, 'an', 'default', ChibiMotion.carry),
        isTrue,
      );
      assets.remove('$carry-outfit.webp');
      expect(
        ChibiPoses.hasMotion(assets, 'an', 'default', ChibiMotion.carry),
        isFalse,
      );
    },
  );

  test('backlog cycles require every frame and layer', () async {
    final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
    final assets = manifest.listAssets().toSet();
    for (final who in ['an', 'minh']) {
      for (final outfit in ChibiPoses.coreOutfits) {
        for (final motion in ChibiMotion.values) {
          if ((motion.tabPeek || motion.isPaintedBase) && outfit != 'default') {
            continue;
          }
          expect(
            ChibiPoses.hasMotion(assets, who, outfit, motion),
            isTrue,
            reason: '$who $outfit ${motion.name}',
          );
        }
      }
      for (final expression in ChibiExpression.values) {
        expect(expression.availableIn(assets, who), isTrue);
      }
    }
    for (final prop in ChibiProp.values) {
      expect(assets, contains(prop.path));
    }
    for (final motion in ChibiPairMotion.values) {
      for (final outfit in ['default', 'couple']) {
        expect(motion.availableIn(assets, outfit), isTrue);
      }
      expect(
        motion.availableIn(
          {...assets}
            ..remove(motion.path('default', motion.frames - 1, '-minh-skin')),
          'default',
        ),
        isFalse,
      );
    }
    for (final motion in MochiMotion.values) {
      expect(motion.availableIn(assets), isTrue);
      expect(
        motion.availableIn({...assets}..remove(motion.path(motion.frames - 1))),
        isFalse,
      );
    }
  });

  group('ChibiStride', () {
    test('base stride advances at 24 fps and settles straight to front', () {
      final stride = ChibiStride(size: 40, yaw: -1)..painted = true;
      stride.walkTo(const Offset(-40, 0));
      expect(stride.gait.paintedPose, (ChibiMotion.walkSide, 0, true));
      stride.advance(.126);
      expect(stride.gait.paintedPose, (ChibiMotion.walkSide, 3, true));
      expect(stride.position.dx, closeTo(-.126 * ChibiGait.speed(40), 1e-6));
      stride.advance(.6);
      expect(stride.gait.paintedPose, (ChibiMotion.settle, 0, true));
      stride.advance(.24);
      expect(stride.gait.paintedPose, (ChibiMotion.settle, 5, true));
      stride.advance(.011);
      expect(stride.phase, StridePhase.idle);
      expect(stride.gait.paintedPose, isNull);
      expect(stride.yaw, 0);
    });
    test('depth travel keeps its direction through settling', () {
      final stride = ChibiStride(size: 40)..walkTo(const Offset(0, -6));
      stride.advance(.02);
      expect(stride.gait.depth, -1);
      expect(stride.gait.depthFrame, isNotNull);
      expect(stride.gait.walkFrame, isNull);
      stride.advance(.5);
      expect(stride.phase, StridePhase.settling);
      expect(stride.gait.depth, -1);
      stride.advance(.5);
      stride.walkTo(const Offset(0, 6));
      stride.advance(.02);
      expect(stride.gait.depth, 1);
    });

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

    test('the last stride settles continuously at 120 Hz', () {
      final s = ChibiStride(size: 40, yaw: 1)
        ..walkTo(const Offset(60, 0), faceCamera: false);
      var previous = s.gait;
      while (s.phase == StridePhase.walking) {
        previous = s.gait;
        s.advance(1 / 120);
      }
      expect(s.phase, StridePhase.settling);
      final arrival = s.gait;
      expect(arrival.walkFrame, isNotNull);
      expect(arrival.walkBlend, 1);
      expect(arrival.legSwing, closeTo(previous.legSwing, .04));
      s.advance(1 / 120);
      expect(s.gait.walkFrame, arrival.walkFrame);
      expect(s.gait.walkBlend, inExclusiveRange(0, 1));
      expect(s.gait.legSwing.abs(), lessThan(arrival.legSwing.abs()));
      expect(s.gait.legSwing.abs(), greaterThan(0));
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
              child: ChibiFigure(chibi, gait: const ChibiGait(legSwing: .2)),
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

    testWidgets('mirrors the active profile frame in the walking widget', (
      tester,
    ) async {
      final asset = ChibiMotion.walkSide.sprite('an', 'default', 2);
      await tester.runAsync(() async {
        await tester.pumpWidget(
          MaterialApp(
            home: Center(
              child: ChibiFigure(
                Chibi.of(const {'skin': 4, 'clothes': 7}, full: true, size: 60),
                gait: ChibiGait.walking(distance: 11, heading: -1, size: 60),
              ),
            ),
          ),
        );
        await ChibiPoses.assets(rootBundle);
      });
      await tester.pumpAndSettle();

      final layers = tester.widgetList<Image>(find.byType(Image)).map((image) {
        final provider = image.image as ResizeImage;
        return (provider.imageProvider as AssetImage).assetName;
      });
      expect(
        layers,
        containsAll(['$asset.webp', '$asset-skin.webp', '$asset-outfit.webp']),
      );
      expect(
        find.byWidgetPredicate(
          (widget) => widget is Transform && widget.transform.entry(0, 0) == -1,
        ),
        findsOneWidget,
      );
    });

    testWidgets('uses the matching depth walk instead of the profile walk', (
      tester,
    ) async {
      for (final (heading, pose) in [
        (-1.0, 'back-walk'),
        (1.0, 'front-walk'),
      ]) {
        await tester.runAsync(() async {
          await tester.pumpWidget(
            MaterialApp(
              home: Center(
                child: ChibiFigure(
                  Chibi.of(null, full: true, size: 60),
                  gait: ChibiGait.walking(
                    distance: 1,
                    heading: 0,
                    depth: heading,
                    size: 60,
                  ),
                ),
              ),
            ),
          );
          await ChibiPoses.assets(rootBundle);
        });
        await tester.pumpAndSettle();
        final image = tester.widget<Image>(find.byType(Image));
        final provider = image.image as ResizeImage;
        expect(
          (provider.imageProvider as AssetImage).assetName,
          '${ChibiPoses.sprite('an', 'default', '$pose-1')}.webp',
        );
      }
    });

    testWidgets('bakes a tinted profile at the requested decode size', (
      tester,
    ) async {
      await tester.runAsync(() async {
        final path = ChibiPoses.sprite('an', 'default', 'walk-2');
        Future<ui.Image> bake(Map<String, Object?> config) async {
          final pose = await Chibi.of(
            config,
            full: true,
            size: 40,
          ).composePose(ImageConfiguration(bundle: rootBundle), 80, path: path);
          addTearDown(pose.image.dispose);
          return pose.image;
        }

        final plain = await bake({});
        final dressed = await bake({
          'skin': 4,
          'clothes': 7,
          'pattern': 'dots',
          'wearHead': 'beanie',
        });
        expect(plain.width, 80);
        expect(plain.height, 114);
        expect(dressed.width, 80);
        final first = (await plain.toByteData())!.buffer.asUint8List();
        final second = (await dressed.toByteData())!.buffer.asUint8List();
        expect(second, isNot(equals(first)));
      });
    });

    testWidgets('uses the painted carry layers for sideways delivery', (
      tester,
    ) async {
      await tester.runAsync(() async {
        await tester.pumpWidget(
          MaterialApp(
            home: Center(
              child: ChibiFigure(
                Chibi.of(null, full: true, size: 60, pose: ChibiPose.heart),
                gait: ChibiGait.walking(distance: 1, heading: -1, size: 60),
                travelMotion: ChibiMotion.carry,
              ),
            ),
          ),
        );
        await ChibiPoses.assets(rootBundle);
      });
      await tester.pumpAndSettle();
      final paths = tester.widgetList<Image>(find.byType(Image)).map((image) {
        final provider = image.image as ResizeImage;
        return (provider.imageProvider as AssetImage).assetName;
      });
      expect(
        paths,
        contains('${ChibiPoses.sprite('an', 'default', 'carry-1')}.webp'),
      );
    });

    testWidgets(
      'falls back for the whole cycle when a later layer is missing',
      (tester) async {
        final stage = GlobalKey<ChibiStageState>();
        final path = ChibiMotion.walkSide.sprite('minh', 'default', 11);
        final bundle = _MissingLayerBundle('$path-outfit.webp');
        await tester.pumpWidget(
          DefaultAssetBundle(
            bundle: bundle,
            child: _page(stage: stage),
          ),
        );
        await _play(tester, stage.currentState!, ChibiMoment.barWalk);
        expect(
          bundle.loads,
          contains('assets/illustrations/keobong/chibi-minh-stand.webp'),
        );
        expect(bundle.loads.where((name) => name.contains('-walk-')), isEmpty);
      },
    );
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
      await _play(tester, stage.currentState!, ChibiMoment.meet);
      await tester.pump(const Duration(milliseconds: 600));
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
      await _play(tester, stage.currentState!, ChibiMoment.ledgeSit);
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(stage.currentState!.playing, ChibiMoment.ledgeSit);
      // Disposal mid-moment stops the ticker.
      await tester.pumpWidget(const SizedBox());
      expect(tester.binding.transientCallbackCount, 0);
      expect(ChibiTraffic.busy.value, isNull);
    });

    testWidgets('moment ticks paint without rebuilding the page or stage', (
      tester,
    ) async {
      var pageBuilds = 0, stageBuilds = 0;
      final stage = GlobalKey<ChibiStageState>();
      await tester.pumpWidget(
        _page(
          stage: stage,
          onPageBuild: () => pageBuilds++,
          onStageBuild: () => stageBuilds++,
        ),
      );
      await _play(tester, stage.currentState!, ChibiMoment.peek);
      final pageBefore = pageBuilds, stageBefore = stageBuilds;
      for (var i = 0; i < 32; i++) {
        await tester.pump(const Duration(microseconds: 8333));
        expect(pageBuilds, pageBefore);
        expect(stageBuilds, stageBefore);
        expect(tester.binding.transientCallbackCount, 1);
      }
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.descendant(
          of: find.byKey(stage),
          matching: find.byType(RepaintBoundary),
        ),
      );
      final edge = tester.getTopLeft(find.byType(ChibiPerch).first).dy.round();
      await tester.runAsync(() async {
        final image = await boundary.toImage();
        try {
          final data = (await image.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          ))!;
          final bytes = data.buffer.asUint8List(
            data.offsetInBytes,
            data.lengthInBytes,
          );
          var pixelsAbove = 0, pixelsBelow = 0;
          for (var i = 3; i < bytes.length; i += 4) {
            if (bytes[i] == 0) continue;
            if (i ~/ (image.width * 4) < edge) {
              pixelsAbove++;
            } else {
              pixelsBelow++;
            }
          }
          expect(pixelsAbove, greaterThan(0));
          expect(pixelsBelow, 0);
        } finally {
          image.dispose();
        }
      });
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
      await _play(tester, stage.currentState!, ChibiMoment.barWalk);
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
      await _play(tester, stage.currentState!, ChibiMoment.barWalk);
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
