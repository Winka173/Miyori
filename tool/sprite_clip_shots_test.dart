// Dev-only contact sheet: renders walk-side, turn and jump frames through the
// SpriteClipPlayer to review-shots/an3d/. Run by hand:
//   flutter test --no-pub tool/sprite_clip_shots_test.dart
// Reads the pack straight from F:\HandyDev\miyori-art\d3\compact.
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:miyori/ui/sprite_clip.dart';

const _root = 'F:/HandyDev/miyori-art/d3/compact';

class _FileBundle implements SpriteBundle {
  @override
  Future<Uint8List> bytes(String path) => File(path).readAsBytes();
  @override
  Future<String> text(String path) => File(path).readAsString();
}

void main() {
  testWidgets('an3d contact frames', (t) async {
    final manifest = SpriteClipManifest.parse(
      File('$_root/manifest.json').readAsStringSync(),
    );
    final cache = SpriteFrameCache.fromBundle(
      _FileBundle(),
      manifest,
      _root,
      maxClips: 1,
    );
    final out = Directory('review-shots/an3d')..createSync(recursive: true);
    final cases = [
      (ChibiMotion.walk, 'side-right', false, 'walk-side'),
      (ChibiMotion.walk, 'side-right', true, 'walk-side-mirrored'),
      (ChibiMotion.turn, 'three-quarter-right', false, 'turn'),
      (ChibiMotion.jump, 'front', false, 'jump'),
    ];
    for (final (motion, view, mirrored, name) in cases) {
      final info = manifest.clips[motion.clip]!;
      final frames = (await t.runAsync(
        () => cache.prepare(motion.clip, view),
      ))!;
      for (final i in [0, info.frameCount ~/ 4, info.frameCount ~/ 2]) {
        final key = GlobalKey();
        await t.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: Align(
              alignment: Alignment.topLeft,
              child: RepaintBoundary(
                key: key,
                child: Container(
                  color: const Color(0xFFFFF1E6),
                  child: CustomPaint(
                    size: const Size(300, 425),
                    painter: _One(manifest, info, view, frames[i], i, mirrored),
                  ),
                ),
              ),
            ),
          ),
        );
        final boundary =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final bytes = await t.runAsync(() async {
          final img = await boundary.toImage();
          return (await img.toByteData(format: ui.ImageByteFormat.png))!;
        });
        File('${out.path}/$name-$i.png')
            .writeAsBytesSync(bytes!.buffer.asUint8List());
      }
    }
    cache.clear();
  });
}

class _One extends CustomPainter {
  _One(this.m, this.info, this.view, this.image, this.i, this.mirrored);
  final SpriteClipManifest m;
  final SpriteClipInfo info;
  final String view;
  final ui.Image image;
  final int i;
  final bool mirrored;

  @override
  void paint(Canvas c, Size size) {
    final s = SpriteGeometry.scaleFor(m.canvas, size.height);
    final dst = SpriteGeometry.destRect(
      info.offsets[view]![i],
      s,
      m.canvas,
      mirrored: mirrored,
    );
    c.drawLine(
      Offset(0, m.groundY * s),
      Offset(size.width, m.groundY * s),
      Paint()..color = const Color(0x55000000),
    );
    c.save();
    if (mirrored) {
      c.translate(dst.left + dst.right, 0);
      c.scale(-1, 1);
    }
    c.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      dst,
      Paint()..filterQuality = FilterQuality.medium,
    );
    c.restore();
  }

  @override
  bool shouldRepaint(_One o) => false;
}
