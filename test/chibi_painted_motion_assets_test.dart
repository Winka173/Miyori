import 'dart:io';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:miyori/ui/chibi_anchors.dart';
import 'package:miyori/ui/chibi_poses.dart';

const _dir = 'assets/illustrations/keobong';
const _motions = {
  ChibiMotion.walkSide: 12,
  ChibiMotion.paintedTurn: 7,
  ChibiMotion.jump: 14,
  ChibiMotion.leanLeft: 9,
  ChibiMotion.leanRight: 9,
  ChibiMotion.headTilt: 9,
  ChibiMotion.settle: 6,
};

void main() {
  test(
    'painted base motion packs have full-size layers and wardrobe anchors',
    () async {
      var bytes = 0;
      for (final who in ['an', 'minh']) {
        for (final motion in _motions.entries) {
          expect(motion.key.frameCount, motion.value);
          for (var i = 0; i < motion.value; i++) {
            final key = '$who-${motion.key.frameName(i)}';
            final anchor = chibiAnchors[key];
            expect(anchor, hasLength(7), reason: key);
            expect(
              anchor!.every((value) => value.isFinite),
              isTrue,
              reason: key,
            );
            expect(anchor[0], inExclusiveRange(0, 600), reason: key);
            expect(anchor[2], greaterThan(0), reason: key);
            expect(anchor[3], greaterThan(0), reason: key);
            expect(anchor[4], lessThan(anchor[6]), reason: key);
            for (final layer in ['', '-skin', '-outfit']) {
              final path = '$_dir/chibi-$key$layer.webp';
              bytes += File(path).lengthSync();
              final buffer = await ImmutableBuffer.fromFilePath(path);
              try {
                final image = await ImageDescriptor.encoded(buffer);
                try {
                  expect(image.width, 600, reason: path);
                  expect(image.height, 850, reason: path);
                } finally {
                  image.dispose();
                }
              } finally {
                buffer.dispose();
              }
            }
          }
        }
      }
      expect(bytes, lessThanOrEqualTo(14000000));
    },
  );
}
