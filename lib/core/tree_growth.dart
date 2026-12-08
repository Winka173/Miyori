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

Json addGrowth(
  Json preferences,
  Iterable<Entry> entries,
  Entry? space,
  DateTime now,
) {
  if (space == null || space.deleted) return preferences;
  final previous = preferences['treeGrowth'];
  final today = civil(now);
  final added = <String, GrowthMark>{};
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
  if (added.isEmpty) return preferences;
  return {
    ...preferences,
    'treeGrowth': {
      if (previous is Map<String, dynamic>) ...previous,
      ...encodeGrowth(added.values),
    },
  };
}
