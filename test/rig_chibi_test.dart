import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:miyori/ui/rig_chibi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('both rigs load and every layer they name ships as art', () async {
    for (final who in ['an', 'minh']) {
      final rig = await ChibiRig.load(who);
      expect(rig, isNotNull, reason: who);
      for (final part in rig!.order) {
        expect(
          File(ChibiRig.path(who, part)).existsSync(),
          isTrue,
          reason: '$who $part',
        );
      }
      for (final mouth in ['m', 'e', 'open', 'o', 'wide']) {
        expect(File(ChibiRig.path(who, 'mouth-$mouth')).existsSync(), isTrue);
      }
    }
  });

  test('the mouth opens wider as the voice gets louder', () {
    expect(rigMouthFor(0, true), 'mouth-m');
    expect(rigMouthFor(.05, false), 'mouth-m');
    expect(
      {rigMouthFor(.2, true), rigMouthFor(.2, false)},
      {'mouth-e', 'mouth-m'},
    );
    expect(
      {rigMouthFor(.5, true), rigMouthFor(.5, false)},
      {'mouth-open', 'mouth-e'},
    );
    expect(
      {rigMouthFor(.9, true), rigMouthFor(.9, false)},
      {'mouth-o', 'mouth-wide'},
    );
  });

  test('loudness is kept on the controller for the lip-sync', () {
    final rig = RigController()
      ..talking = true
      ..loudness = .7;
    expect(rig.talking, isTrue);
    expect(rig.loudness, .7);
    rig.dispose();
  });
}
