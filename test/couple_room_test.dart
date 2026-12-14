import 'dart:io';
import 'dart:ui' show Rect;

import 'package:flutter_test/flutter_test.dart';
import 'package:miyori/ui/couple_room.dart';

void main() {
  test('room.json gives five frames inside the picture and a floor', () {
    final room = RoomLayout.parse(
      File('assets/illustrations/keobong/room/room.json').readAsStringSync(),
    );
    expect(room.frames, hasLength(5));
    const canvas = Rect.fromLTWH(0, 0, 1200, 900);
    for (final frame in room.frames) {
      expect(canvas.intersect(frame), frame);
      expect(frame.top, lessThan(room.floorTop));
    }
    expect(room.floorTop, lessThan(room.floorBottom));
    expect(room.sofa.top, lessThan(room.floorTop));
  });

  test('frames keep chosen photos and fill the rest with the newest', () {
    bool here(String name) => name != 'gone.jpg';
    expect(fillFrames(const [], ['a', 'b'], 3, here), ['a', 'b', null]);
    expect(fillFrames(const [null, 'b'], ['a', 'b', 'c'], 3, here), [
      'a',
      'b',
      'c',
    ]);
    // A chosen photo that left the device gives its frame back.
    expect(fillFrames(const ['gone.jpg', 'c'], ['a', 'c'], 2, here), [
      'a',
      'c',
    ]);
  });
}
