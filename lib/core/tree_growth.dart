import 'backup.dart' show isRecordId;
import 'domain.dart';

const growthThresholds = [0, 1, 3, 6, 10, 16, 24];
const growthStages = [
  'Seed',
  'Sprout',
  'Young plant',
  'Small tree',
  'Growing tree',
  'Mature tree',
  'Blooming tree',
];

/// One short explanation per entry in [growthStages].
const growthStageNotes = [
  'A seed waiting for your first shared moment.',
  'Your first shared moment has sprouted.',
  'A few moments together give it its first leaves.',
  'Branches form as your story fills in.',
  'Steady moments keep the canopy growing.',
  'Years of shared moments make it strong.',
  'Your tree is in full bloom.',
];

/// Device preference that decides whether new events join Galaxy and Tree
/// on their own (`automatic`) or wait in the New moments tray (`ask`).
const momentApprovalKey = 'momentApproval';
const momentDismissedKey = 'dismissedMoments';

/// Instant at which this installation started asking before adding moments.
/// Sources that were already visible before it keep their legacy star.
const momentReviewSinceKey = 'momentReviewSince';

bool automaticMoments(Json preferences) =>
    preferences[momentApprovalKey] == 'automatic';

Set<String> dismissedMoments(Json preferences) => {
  ...(preferences[momentDismissedKey] as List? ?? const []).whereType<String>(),
};

DateTime? momentReviewSince(Json preferences) =>
    DateTime.tryParse(preferences[momentReviewSinceKey] as String? ?? '');

typedef GrowthMark = ({String source, String kind, String day, String? owner});

List<GrowthMark> readGrowth(Object? value) {
  if (value is! Map) return [];
  final marks = <GrowthMark>[];
  for (final entry in value.entries) {
    final key = entry.key;
    final data = entry.value;
    if (key is! String || data is! Map) continue;
    final kind = data['kind'], day = data['day'], owner = data['owner'];
    if (day is! String || day.length != 10) continue;
    final parsed = DateTime.tryParse(day);
    if (parsed == null || dayKey(parsed) != day) continue;
    if (kind == 'anniversary') {
      if (!RegExp(r'^anniversary/\d{4}$').hasMatch(key)) continue;
      marks.add((source: key, kind: 'anniversary', day: day, owner: null));
    } else if ((kind == 'goal' || kind == 'memory' || kind == 'milestone') &&
        owner is String &&
        isRecordId(key) &&
        isRecordId(owner)) {
      marks.add((source: key, kind: kind as String, day: day, owner: owner));
    }
  }
  return marks..sort((a, b) {
    final byDay = a.day.compareTo(b.day);
    return byDay == 0 ? a.source.compareTo(b.source) : byDay;
  });
}

Json encodeGrowth(Iterable<GrowthMark> marks) => {
  for (final mark in marks)
    mark.source: {'kind': mark.kind, 'day': mark.day, 'owner': ?mark.owner},
};

/// Events that qualify for a growth mark and are not in the ledger yet.
Map<String, GrowthMark> growthCandidates(
  Json preferences,
  Iterable<Entry> entries,
  Entry? space,
  DateTime now,
) {
  final added = <String, GrowthMark>{};
  if (space == null || space.deleted) return added;
  final previous = preferences['treeGrowth'];
  final today = civil(now);
  bool seen(String key) => previous is Map && previous.containsKey(key);
  for (final entry in entries) {
    if (entry.deleted || entry.isPrivate || seen(entry.id)) continue;
    final eligible = switch (entry.kind) {
      'goal' => GoalStatus.of(entry) == GoalStatus.completed,
      'milestone' => entry.date.compareTo(dayKey(today)) <= 0,
      'memory' => entry.data['goalSource'] == null,
      _ => false,
    };
    if (eligible) {
      added[entry.id] = (
        source: entry.id,
        kind: entry.kind,
        day: entry.kind == 'milestone' ? entry.date : dayKey(entry.updated),
        owner: entry.owner,
      );
    }
  }
  final start = DateTime.tryParse(space.date);
  if (start != null && start.year >= 1) {
    for (var year = start.year + 1; year <= today.year; year++) {
      final key = 'anniversary/$year';
      final date = inYear(start, year);
      if (!seen(key) && !date.isAfter(today)) {
        added[key] = (
          source: key,
          kind: 'anniversary',
          day: dayKey(date),
          owner: null,
        );
      }
    }
  }
  return added;
}

/// Records qualifying events in the growth ledger when the user chose
/// automatic moments. In the default Ask mode nothing is added silently:
/// [pendingGrowth] lists the events for the New moments tray instead.
Json addGrowth(
  Json preferences,
  Iterable<Entry> entries,
  Entry? space,
  DateTime now,
) {
  final stamped = preferences[momentReviewSinceKey] is String
      ? preferences
      : {...preferences, momentReviewSinceKey: now.toUtc().toIso8601String()};
  if (!automaticMoments(stamped)) return stamped;
  final dismissed = dismissedMoments(stamped);
  final added = growthCandidates(stamped, entries, space, now)
    ..removeWhere((key, _) => dismissed.contains(key));
  return acceptGrowth(stamped, added.values);
}

/// Qualifying events waiting for the user's approval (Ask mode only).
List<GrowthMark> pendingGrowth(
  Json preferences,
  Iterable<Entry> entries,
  Entry? space,
  DateTime now,
) {
  if (automaticMoments(preferences)) return const [];
  final dismissed = dismissedMoments(preferences);
  return growthCandidates(
      preferences,
      entries,
      space,
      now,
    ).values.where((mark) => !dismissed.contains(mark.source)).toList()
    ..sort((a, b) => b.day.compareTo(a.day));
}

/// Adds approved marks to the ledger. Existing marks keep their first date.
Json acceptGrowth(Json preferences, Iterable<GrowthMark> marks) {
  final previous = preferences['treeGrowth'];
  final added = {
    for (final mark in marks)
      if (previous is! Map || !previous.containsKey(mark.source))
        mark.source: mark,
  };
  if (added.isEmpty) return preferences;
  return {
    ...preferences,
    'treeGrowth': {
      if (previous is Map) ...Map<String, dynamic>.from(previous),
      ...encodeGrowth(added.values),
    },
  };
}

/// Hides moments from the tray without adding them. Dismissing is
/// reversible from the tray's dismissed list.
Json dismissMoments(Json preferences, Iterable<String> keys) {
  final next = {...dismissedMoments(preferences), ...keys}.toList();
  return {
    ...preferences,
    momentDismissedKey: next.length > 2000
        ? next.sublist(next.length - 2000)
        : next,
  };
}

Json restoreMoments(Json preferences, Iterable<String> keys) {
  final remove = keys.toSet();
  return {
    ...preferences,
    momentDismissedKey: dismissedMoments(preferences)
        .where((key) => !remove.contains(key))
        .toList(),
  };
}
