import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:miyori/core/composition.dart';
import 'package:miyori/ui/camera_chibis.dart';

void main() {
  test('a print saved under a former template name still opens', () {
    final old = templateNamed('Sunday Polaroid');
    expect(old?.name, 'Sunday Snapshot');
    expect(old?.layout, PrintLayout.polaroid);
    expect(templateNamed('Sunday Snapshot'), old);
    expect(templateNamed('Silver Reel'), templates.first);
    expect(templateNamed('Gone'), isNull);
    expect(templateNamed(null), isNull);
  });

  test('no shown text carries the trademark', () {
    // Ids of saved data stay; they are written in lower case.
    final shown = RegExp("['\"][^'\"]*Polaroid");
    for (final file in Directory('lib').listSync(recursive: true)) {
      if (file is! File || !file.path.endsWith('.dart')) continue;
      for (final line in file.readAsLinesSync()) {
        if (line.contains('_formerTemplateNames')) continue;
        expect(shown.hasMatch(line), isFalse, reason: '${file.path}: $line');
      }
    }
  });

  test('chibis added in the booth stand inside what a print shows', () {
    for (final aspect in [9 / 16, 3 / 4, 16 / 9]) {
      final photo = Size(1000 * aspect, 1000);
      final rect = CameraChibiPlacement.forPrint(aspect).rectIn(photo);
      for (final count in [2, 4]) {
        final slot = PrintGeometry(PrintLayout.strip, count, 18).frame(0);
        // BoxFit.cover about the centre, as the print crops it.
        final shown = photo.width / (slot.width / slot.height);
        final bottom = 500 + (shown < 1000 ? shown / 2 : 500);
        expect(rect.bottom, lessThanOrEqualTo(bottom + .5), reason: '$aspect');
        expect(rect.top, greaterThan(1000 - bottom));
      }
    }
  });
}
