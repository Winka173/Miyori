/// Love Wrapped (V2 §8.6): monthly and yearly recaps computed on-device.
///
/// Every number comes from records already in the space. Nothing is stored,
/// ranked or compared with anyone else. Periods are civil months or years, and
/// entries fall into one by their civil `date` (or, without one, the local day
/// of their last edit), so travelling across time zones never moves a record
/// into another month.
library;

import 'calendar.dart';
import 'challenges.dart';
import 'domain.dart';
import 'firsts.dart';
import 'passport.dart';
import 'storage.dart' show isVideo;
import 'virtual_gifts.dart';

/// Kinds a recap reads. Pass entries of these kinds to [buildWrapped].
const wrappedKinds = [
  'memory',
  'journal',
  'checkin',
  'goal',
  'event',
  'daily_answer',
  firstMomentKind,
  passportKind,
  virtualGiftKind,
  challengeKind,
];

class WrappedPeriod implements Comparable<WrappedPeriod> {
  const WrappedPeriod.month(this.year, int this.month)
    : assert(month >= 1 && month <= 12);
  const WrappedPeriod.year(this.year) : month = null;

  /// The month or year containing [now]'s civil day on this device.
  factory WrappedPeriod.containing(DateTime now, {bool yearly = false}) =>
      yearly
      ? WrappedPeriod.year(now.year)
      : WrappedPeriod.month(now.year, now.month);

  final int year;
  final int? month;
  bool get yearly => month == null;

  String get prefix => yearly
      ? year.toString().padLeft(4, '0')
      : '${year.toString().padLeft(4, '0')}-${month.toString().padLeft(2, '0')}';

  DateTime get first => DateTime.utc(year, month ?? 1);
  DateTime get last =>
      yearly ? DateTime.utc(year, 12, 31) : DateTime.utc(year, month! + 1, 0);
  int get days => last.difference(first).inDays + 1;

  bool contains(String day) =>
      parseCalendarDay(day) != null && day.startsWith('$prefix-');

  WrappedPeriod get previous => yearly
      ? WrappedPeriod.year(year - 1)
      : month == 1
      ? WrappedPeriod.month(year - 1, 12)
      : WrappedPeriod.month(year, month! - 1);
  WrappedPeriod get next => yearly
      ? WrappedPeriod.year(year + 1)
      : month == 12
      ? WrappedPeriod.month(year + 1, 1)
      : WrappedPeriod.month(year, month! + 1);

  @override
  int compareTo(WrappedPeriod other) => first.compareTo(other.first);
  @override
  bool operator ==(Object other) =>
      other is WrappedPeriod && other.year == year && other.month == month;
  @override
  int get hashCode => Object.hash(year, month);
  @override
  String toString() => prefix;
}

/// A short, privacy-aware highlight: [title] is user-written text.
typedef WrappedHighlight = ({String id, String title, String date});

class WrappedRecap {
  const WrappedRecap({
    required this.period,
    required this.daysTogether,
    required this.activeDays,
    required this.memories,
    required this.photos,
    required this.journal,
    required this.checkins,
    required this.moods,
    required this.goalsCompleted,
    required this.dates,
    required this.plans,
    required this.questions,
    required this.firsts,
    required this.passport,
    required this.places,
    required this.giftsSent,
    required this.giftsReceived,
    required this.challengeSteps,
    required this.challengesCompleted,
    required this.featuredMemory,
  });

  final WrappedPeriod period;

  /// Days of the period since the relationship began, up to today.
  final int daysTogether;

  /// Distinct civil days with at least one counted record.
  final int activeDays;
  final int memories, photos, journal, checkins;

  /// Check-in mood names and how often each was chosen, most frequent first.
  final List<(String, int)> moods;
  final int goalsCompleted, dates, plans, questions;
  final List<WrappedHighlight> firsts, passport;

  /// Distinct "city, country" names from passport visits.
  final List<String> places;
  final int giftsSent, giftsReceived, challengeSteps, challengesCompleted;
  final WrappedHighlight? featuredMemory;

  String? get topMood => moods.firstOrNull?.$1;
  int get gifts => giftsSent + giftsReceived;
  int get total =>
      memories +
      journal +
      checkins +
      goalsCompleted +
      plans +
      questions +
      firsts.length +
      passport.length +
      gifts +
      challengeSteps;
  bool get isEmpty => total == 0;
}

const _maxHighlights = 12;

/// Builds the recap of [period] from [entries] as [me] sees them.
///
/// Deleted records never count. Private records count only for their owner.
/// Records still sealed by a release time, and invalid payloads of validated
/// kinds, are skipped. [today] is the device's current instant. [start] is the
/// relationship start day (`yyyy-mm-dd`), if known.
WrappedRecap buildWrapped(
  Iterable<Entry> entries, {
  required String me,
  required WrappedPeriod period,
  required DateTime today,
  String? start,
}) {
  final seen = <String>{};
  final visible = [
    for (final entry in entries)
      if (!entry.deleted &&
          (!entry.isPrivate || entry.owner == me) &&
          !entry.sealed(today) &&
          entry.data['sealed'] != true &&
          seen.add(entry.id))
        entry,
  ];
  final active = <String>{};
  bool inPeriod(String day) {
    if (!period.contains(day)) return false;
    active.add(day);
    return true;
  }

  var memories = 0, photos = 0, journal = 0, checkins = 0;
  var goals = 0, dates = 0, plans = 0, sent = 0, received = 0;
  var steps = 0, completedChallenges = 0;
  final moods = <String, int>{};
  final questionDays = <String>{};
  final firsts = <WrappedHighlight>[], passport = <WrappedHighlight>[];
  final places = <String>{};
  Entry? featured;
  int photoCount(Entry entry) =>
      entry.media.where((name) => !isVideo(name)).length;

  for (final entry in visible) {
    switch (entry.kind) {
      case 'memory':
        if (!inPeriod(entry.date)) continue;
        memories++;
        final count = photoCount(entry);
        photos += count;
        if (!entry.isPrivate &&
            entry.title.trim().isNotEmpty &&
            (featured == null ||
                count > photoCount(featured) ||
                count == photoCount(featured) &&
                    entry.date.compareTo(featured.date) > 0)) {
          featured = entry;
        }
      case 'journal':
        if (!inPeriod(entry.date)) continue;
        journal++;
        photos += photoCount(entry);
      case 'checkin':
        if (!inPeriod(entry.date)) continue;
        checkins++;
        final mood = entry.title.trim();
        if (mood.isNotEmpty && mood.runes.length <= 40) {
          moods[mood] = (moods[mood] ?? 0) + 1;
        }
      case 'goal':
        final done =
            entry.data['done'] == true || entry.data['status'] == 'completed';
        final day = entry.data['completed'];
        if (done && inPeriod(day is String && day.isNotEmpty ? day : '')) {
          goals++;
        }
      case 'event':
        if (!inPeriod(entry.date)) continue;
        plans++;
        if (entry.data['category'] == 'Date') dates++;
      case 'daily_answer':
        if (inPeriod(entry.date)) questionDays.add(entry.date);
      case firstMomentKind:
        if (validFirstMoment(entry.data) && inPeriod(entry.date)) {
          firsts.add((id: entry.id, title: entry.title, date: entry.date));
        }
      case passportKind:
        if (validPassport(entry.data) && inPeriod(entry.date)) {
          passport.add((id: entry.id, title: entry.title, date: entry.date));
          final city = (entry.data['city'] as String).trim();
          final country = (entry.data['country'] as String).trim();
          places.add('$city, $country');
        }
      case virtualGiftKind:
        if (validVirtualGift(entry.data) && inPeriod(entry.date)) {
          if (entry.owner == me) {
            sent++;
          } else {
            received++;
          }
        }
      case challengeKind:
        final progress = ChallengeProgress.of(entry.data);
        if (progress == null) continue;
        for (final day in progress.done.values) {
          if (inPeriod(day)) steps++;
        }
        if (progress.completedOn case final day? when inPeriod(day)) {
          completedChallenges++;
        }
    }
  }

  int byDate(WrappedHighlight a, WrappedHighlight b) =>
      a.date.compareTo(b.date);
  final now = civil(today);
  final begin = parseCalendarDay(start);
  var together = 0;
  if (begin != null) {
    final from = begin.isAfter(period.first) ? begin : period.first;
    final to = now.isBefore(period.last) ? now : period.last;
    if (!to.isBefore(from)) together = to.difference(from).inDays + 1;
  }
  final mood = moods.entries.toList()
    ..sort((a, b) {
      final count = b.value.compareTo(a.value);
      return count == 0 ? a.key.compareTo(b.key) : count;
    });
  return WrappedRecap(
    period: period,
    daysTogether: together,
    activeDays: active.length,
    memories: memories,
    photos: photos,
    journal: journal,
    checkins: checkins,
    moods: [for (final item in mood) (item.key, item.value)],
    goalsCompleted: goals,
    dates: dates,
    plans: plans,
    questions: questionDays.length,
    firsts: (firsts..sort(byDate)).take(_maxHighlights).toList(),
    passport: (passport..sort(byDate)).take(_maxHighlights).toList(),
    places: places.take(_maxHighlights).toList(),
    giftsSent: sent,
    giftsReceived: received,
    challengeSteps: steps,
    challengesCompleted: completedChallenges,
    featuredMemory: switch (featured) {
      final entry? => (id: entry.id, title: entry.title, date: entry.date),
      null => null,
    },
  );
}

/// Periods worth offering, newest first: from the earliest dated record (or
/// [start]) up to the period containing [today], at most [limit] of them.
List<WrappedPeriod> wrappedPeriods(
  Iterable<Entry> entries, {
  required DateTime today,
  required bool yearly,
  String? start,
  int limit = 120,
}) {
  final current = WrappedPeriod.containing(today, yearly: yearly);
  var earliest = parseCalendarDay(start);
  for (final entry in entries) {
    if (entry.deleted) continue;
    final day = parseCalendarDay(entry.date);
    if (day != null && (earliest == null || day.isBefore(earliest))) {
      earliest = day;
    }
  }
  final first = earliest == null
      ? current
      : WrappedPeriod.containing(earliest, yearly: yearly);
  final periods = <WrappedPeriod>[];
  for (
    var period = current;
    period.compareTo(first) >= 0 && periods.length < limit;
    period = period.previous
  ) {
    periods.add(period);
  }
  return periods;
}
