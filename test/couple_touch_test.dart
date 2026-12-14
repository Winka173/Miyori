import 'package:flutter_test/flutter_test.dart';
import 'package:miyori/core/cloud_touch.dart';
import 'package:miyori/ui/couple_touch.dart';

void main() {
  test('chibi touches read only the known kinds', () {
    expect(boopKind({'kind': 'pat'}), 'pat');
    expect(
      boopKind({
        'payload': {'kind': 'tickle'},
      }),
      'tickle',
    );
    expect(boopKind({'kind': 'slap'}), isNull);
    expect(boopKind({'kind': 3}), isNull);
    expect(boopKind(const {}), isNull);
  });

  test('holding tells listeners once per change', () {
    final hold = HugHold();
    addTearDown(hold.dispose);
    var calls = 0;
    hold.addListener(() => calls++);
    hold.holding = true;
    hold.holding = true;
    hold.holding = false;
    expect(calls, 2);
  });
}
