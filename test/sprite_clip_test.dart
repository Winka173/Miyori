import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:miyori/ui/sprite_clip.dart';

const _manifestPath = 'F:/HandyDev/miyori-art/d3/compact/manifest.json';

SpriteClipManifest _load() {
  final f = File(_manifestPath);
  if (f.existsSync()) return SpriteClipManifest.parse(f.readAsStringSync());
  return SpriteClipManifest.parse(
    '{"canvas":[600,850],"ground_y":829.6,"views":["front","side-right"],'
    '"beauty_scale":0.55,"mask_scale":0.5,"clips":{'
    '"walk":{"fps":16,"loop":true,"frames_per_view":2,"offsets":{'
    '"front":[[10,20,30,40],[11,21,31,41]],'
    '"side-right":[[10,20,30,40],[11,21,31,41]]}},'
    '"idle":{"fps":12,"loop":true,"frames_per_view":2,"offsets":{'
    '"front":[[1,2,3,4],[1,2,3,4]]}}}}',
  );
}

void main() {
  final m = _load();

  test('manifest parses geometry, clips and offsets', () {
    expect(m.canvas, const Size(600, 850));
    expect(m.groundY, closeTo(829.6, 0.01));
    expect(m.clips['walk']!.fps, 16);
    expect(m.clips['idle']!.fps, 12);
    final walk = m.clips['walk']!;
    for (final view in walk.offsets.values) {
      expect(view.length, walk.frameCount);
    }
    expect(walk.offsets['front']!.first.width, greaterThan(0));
    for (final motion in ChibiMotion.values) {
      if (File(_manifestPath).existsSync()) {
        expect(m.clips.containsKey(motion.clip), isTrue, reason: motion.clip);
      }
    }
  });

  test('frame paths follow the pack naming', () {
    expect(
      m.framePath('a', 'walk', 'side-right', 3),
      'a/walk/side-right/an3d-walk-side-right-0003.webp',
    );
    expect(
      m.framePath('a', 'walk', 'front', 12, mask: 'skin'),
      'a/walk/front/an3d-walk-front-0012-skin.webp',
    );
  });

  test('frame index timing at 12, 16 and 24 fps', () {
    SpriteClipInfo info(int fps) => SpriteClipInfo(
      name: 'x',
      fps: fps,
      loop: true,
      frameCount: 100,
      offsets: const {},
    );
    expect(info(12).frameAt(const Duration(milliseconds: 83)), 0);
    expect(info(12).frameAt(const Duration(milliseconds: 84)), 1);
    expect(info(16).frameAt(const Duration(milliseconds: 62)), 0);
    expect(info(16).frameAt(const Duration(milliseconds: 63)), 1);
    expect(info(16).frameAt(const Duration(seconds: 1)), 16);
    expect(info(24).frameAt(const Duration(milliseconds: 41)), 0);
    expect(info(24).frameAt(const Duration(milliseconds: 42)), 1);
    expect(info(24).frameAt(const Duration(seconds: 1)), 24);
  });

  test('loop wraps, one-shot holds the last frame and reports done', () {
    const info = SpriteClipInfo(
      name: 'x',
      fps: 10,
      loop: true,
      frameCount: 5,
      offsets: {},
    );
    expect(info.frameAt(const Duration(milliseconds: 500)), 0);
    expect(info.frameAt(const Duration(milliseconds: 650)), 1);
    expect(info.frameAt(const Duration(milliseconds: 650), loop: false), 4);
    expect(info.isDone(const Duration(milliseconds: 499)), isFalse);
    expect(info.isDone(const Duration(milliseconds: 500)), isTrue);
  });

  test('mirrored offsets flip about the canvas centre, y unchanged', () {
    const canvas = Size(600, 850);
    const box = Rect.fromLTWH(100, 200, 50, 600);
    final plain = SpriteGeometry.destRect(box, 0.5, canvas);
    final flipped = SpriteGeometry.destRect(box, 0.5, canvas, mirrored: true);
    expect(plain, const Rect.fromLTWH(50, 100, 25, 300));
    expect(flipped.left, (600 - 150) * 0.5);
    expect(flipped.top, plain.top);
    expect(flipped.size, plain.size);
    expect(plain.center.dx + flipped.center.dx, closeTo(300, 0.001));
  });

  Future<ui.Image> tiny() async {
    final r = ui.PictureRecorder();
    Canvas(r).drawRect(
      const Rect.fromLTWH(0, 0, 4, 4),
      Paint()..color = const Color(0xFFFF0000),
    );
    return r.endRecording().toImage(4, 4);
  }

  Future<void> pumpPlayer(WidgetTester t, {required bool reduced}) async {
    final a = await t.runAsync(tiny);
    final b = await t.runAsync(tiny);
    final cache = SpriteFrameCache(load: (clip, view) async => [a!, b!]);
    addTearDown(cache.clear);
    await t.pumpWidget(
      MediaQuery(
        data: MediaQueryData(disableAnimations: reduced),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Align(
            alignment: Alignment.topLeft,
            child: SpriteClipPlayer(
              manifest: m,
              cache: cache,
              controller: SpriteClipController(motion: ChibiMotion.walk),
              height: 170,
            ),
          ),
        ),
      ),
    );
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await t.pump();
  }

  testWidgets('reduced motion shows frame 0 and starts no ticker', (t) async {
    await pumpPlayer(t, reduced: true);
    expect(t.getSize(find.byType(SpriteClipPlayer)), const Size(120, 170));
    expect(t.binding.transientCallbackCount, 0);
    await t.pump(const Duration(seconds: 1));
    expect(t.binding.transientCallbackCount, 0);
  });

  testWidgets('normal motion runs one ticker', (t) async {
    await pumpPlayer(t, reduced: false);
    expect(t.binding.transientCallbackCount, 1);
  });

  test(
    'cache keeps only the clip in use and the next, evicting the rest',
    () async {
      final loaded = <String>[];
      final cache = SpriteFrameCache(
        load: (clip, view) async {
          loaded.add('$clip/$view');
          return <ui.Image>[];
        },
      );
      await cache.prepare('walk', 'front');
      await cache.prepare('turn', 'front');
      expect(cache.residentKeys, ['walk/front', 'turn/front']);
      await cache.prepare('jump', 'front');
      expect(cache.residentKeys, ['turn/front', 'jump/front']);
      // Re-preparing a resident clip does not decode it again.
      await cache.prepare('turn', 'front');
      expect(loaded, ['walk/front', 'turn/front', 'jump/front']);
      expect(cache.residentKeys, ['jump/front', 'turn/front']);
      cache.clear();
      expect(cache.residentKeys, isEmpty);
    },
  );
}
