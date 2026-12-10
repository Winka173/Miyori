import 'domain.dart';

/// Preference key for the optional check-in streak. Off by default.
const checkinStreakSetting = 'checkinStreak';

/// Number of consecutive civil days, ending today, on which [owner] saved at
/// least one check-in.
///
/// Today does not break a streak: if there is no check-in yet today the count
/// ends yesterday, so the streak only resets once a whole day passes without
/// one. Deleted check-ins and other people's check-ins never count.
int checkinStreak(Iterable<Entry> checkins, String owner, DateTime now) {
  final days = {
    for (final entry in checkins)
      if (entry.kind == 'checkin' && !entry.deleted && entry.owner == owner)
        entry.date,
  };
  var day = civil(now);
  if (!days.contains(dayKey(day))) {
    day = day.subtract(const Duration(days: 1));
  }
  var count = 0;
  while (days.contains(dayKey(day))) {
    count++;
    day = DateTime.utc(day.year, day.month, day.day - 1);
  }
  return count;
}
