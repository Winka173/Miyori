import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:miyori/ui/duo_scene.dart';
import 'package:miyori/ui/keobong.dart';
import 'package:miyori/ui/love_tree.dart' show treePainting;
import 'package:miyori/ui/wardrobe.dart';

const _dir = 'assets/illustrations/keobong';

/// Everything in assets/ is downloaded by every user. Drawings the app does
/// not show live in art/keobong/unshipped; move one back when code uses it.
void main() {
  test('every chibi the app can draw is shipped', () {
    final missing = <String>{};
    void check(String path) {
      if (!File(path).existsSync()) missing.add(path);
    }

    for (final long in [false, true]) {
      for (final costume in [null, ...costumes]) {
        final config = {
          'skin': 0,
          if (costume == null) 'clothes': 1,
          if (costume != null) 'costume': costume.id,
        };
        for (final full in [false, true]) {
          for (final blink in [false, true]) {
            for (final mood in ChibiMood.values) {
              for (final pose in ChibiPose.values) {
                Chibi(
                  config: config,
                  longHair: long,
                  mood: mood,
                  pose: pose,
                  full: full,
                  blink: blink,
                ).files().forEach(check);
              }
            }
          }
        }
        // The second drawing of the poses that have two.
        for (final pose in ChibiPose.values) {
          Chibi(
            config: config,
            longHair: long,
            pose: pose,
            full: true,
            step: 1,
          ).files().forEach(check);
        }
      }
    }
    for (var stage = 0; stage < 7; stage++) {
      for (final species in ['Orchard', 'Willow']) {
        final path = treePainting(stage, species);
        check(path);
        if (stage > 0) check(path.replaceFirst('.webp', '-leaf.webp'));
      }
    }
    for (final scene in duoScenes) {
      check(DuoScene.frame(scene, 0));
    }
    expect(missing, isEmpty);
  });

  test('every chibi named in the code is shipped', () {
    final missing = <String>{};
    final name = RegExp(
      r"'(?:\./)?((?:chibi-(?:an|minh)|duo/duo)-[a-z0-9-]+)'",
    );
    for (final file in Directory('lib').listSync(recursive: true)) {
      if (file is! File || !file.path.endsWith('.dart')) continue;
      for (final m in name.allMatches(file.readAsStringSync())) {
        if (!File('$_dir/${m[1]}.webp').existsSync()) missing.add(m[1]!);
      }
    }
    expect(missing, isEmpty);
  });

  test('the chibi drawings stay a small download', () {
    final bytes = Directory(_dir)
        .listSync(recursive: true)
        .whereType<File>()
        .fold(0, (sum, f) => sum + f.lengthSync());
    // 42 MB on 30/12/2026, after 106 MB of unused frames moved out.
    expect(bytes / 1e6, lessThan(55));
  });
}
