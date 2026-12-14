import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:miyori/core/pet.dart';
import 'package:miyori/ui/pet.dart';

void main() {
  PetPose at({
    bool fed = true,
    bool upset = false,
    bool low = false,
    bool forgiven = false,
    int hour = 12,
  }) =>
      petPose(fed: fed, upset: upset, low: low, forgiven: forgiven, hour: hour);

  test('Mochi reads what the two share', () {
    expect(at(), PetPose.sit);
    expect(at(fed: false), PetPose.hungry);
    expect(at(upset: true), PetPose.sad);
    expect(at(low: true, fed: false), PetPose.sad);
    expect(at(forgiven: true, upset: false), PetPose.happy);
    // Night: it sleeps, fed or not; a sulk still keeps it up.
    expect(at(hour: 23, fed: false), PetPose.sleep);
    expect(at(hour: 3), PetPose.sleep);
    expect(at(hour: 23, upset: true), PetPose.sad);
    expect(at(hour: 6, fed: false), PetPose.hungry);
  });

  test('every pose ships its two drawings', () {
    for (final pose in PetPose.values) {
      for (var i = 0; i < 2; i++) {
        expect(
          File(PetMochi.frame(pose, i)).existsSync(),
          isTrue,
          reason: '${pose.name} $i',
        );
      }
    }
  });
}
