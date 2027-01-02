import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:miyori/core/cloud_love.dart';
import 'package:miyori/ui/duo_scene.dart';
import 'package:miyori/ui/love_signal_art.dart';

void main() {
  test('every duo scene ships the drawing that is shown', () {
    for (final scene in duoScenes) {
      expect(
        File(DuoScene.frame(scene, 0)).existsSync(),
        isTrue,
        reason: scene,
      );
      if (DuoScene.second.contains(scene)) {
        expect(
          File(DuoScene.frame(scene, 1)).existsSync(),
          isTrue,
          reason: '$scene, second drawing',
        );
      }
    }
  });

  test('every Love Ping has its painting', () {
    for (final signal in LoveSignal.values) {
      final art = File(loveSignalPainting(signal));
      expect(art.existsSync(), isTrue, reason: signal.name);
    }
  });

  test('the scene of the day is an everyday one, the same all day', () {
    final seen = <String>{};
    for (var d = 0; d < 40; d++) {
      final day = DateTime(2026, 12, 1).add(Duration(days: d));
      final scene = duoOfDay(day);
      expect(scene, isNot(duoScenes.first));
      expect(duoOfDay(day.add(const Duration(hours: 20))), scene);
      seen.add(scene);
    }
    expect(seen, hasLength(duoScenes.length - 1));
  });

  test('the drawn pair only stands for a short- and a long-haired couple', () {
    expect(duoFlip({'hair': 0}, {'hair': 1}), isNull);
    expect(duoFlip({'hair': 2}, {'hair': 3}), isNull);
    expect(duoFlip({'hair': 0}, {'hair': 2}), isFalse);
    expect(duoFlip({'hair': 3}, {'hair': 1}), isTrue);
  });
}
