import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:miyori/ui/duo_scene.dart';

void main() {
  test('every duo scene ships its four drawings', () {
    for (final scene in duoScenes) {
      for (var i = 0; i < 4; i++) {
        expect(
          File(DuoScene.frame(scene, i)).existsSync(),
          isTrue,
          reason: '$scene $i',
        );
      }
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
