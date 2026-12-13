import 'package:flutter_test/flutter_test.dart';
import 'package:miyori/core/domain.dart';
import 'package:miyori/ui/today_card.dart';

void main() {
  final now = DateTime(2026, 12, 13, 9);
  String ago(int days) => dayKey(now.subtract(Duration(days: days)));

  test('counts done days and forgives one missed day', () {
    expect(ritualStreak({ago(0), ago(1), ago(2)}, now), 3);
    // Yesterday missed: still alive, missed days do not count.
    expect(ritualStreak({ago(0), ago(2), ago(3)}, now), 3);
  });

  test('two missed days in a row end the streak', () {
    expect(ritualStreak({ago(0), ago(3), ago(4)}, now), 1);
  });

  test('today not done yet does not break it', () {
    expect(ritualStreak({ago(1), ago(2)}, now), 2);
    expect(ritualStreak(<String>{}, now), 0);
  });
}
