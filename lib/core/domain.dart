import 'dart:math';

import 'package:uuid/uuid.dart';

const uuid = Uuid();
typedef Json = Map<String, dynamic>;

String dayKey(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
DateTime civil(DateTime date) => DateTime.utc(date.year, date.month, date.day);
DateTime inYear(DateTime value, int year) => DateTime.utc(
  year,
  value.month,
  min(value.day, DateTime.utc(year, value.month + 1, 0).day),
);

DateTime milestoneDay(DateTime start, {int days = 0, int months = 0}) {
  final month = DateTime.utc(start.year, start.month + months);
  return DateTime.utc(
    month.year,
    month.month,
    min(start.day, DateTime.utc(month.year, month.month + 1, 0).day) + days,
  );
}

class Together {
  Together(DateTime start, DateTime today)
    : start = civil(start),
      today = civil(today);
  final DateTime start;
  final DateTime today;
  int get days => max(0, today.difference(start).inDays);
  DateTime get anniversary {
    final thisYear = inYear(start, today.year);
    return thisYear.isBefore(today) || thisYear == start
        ? inYear(start, today.year + 1)
        : thisYear;
  }

  int get countdown => anniversary.difference(today).inDays;
  ({int years, int months, int days}) get calendarAge {
    var years = max(0, today.year - start.year);
    if (inYear(start, start.year + years).isAfter(today)) {
      years = max(0, years - 1);
    }
    final anchor = inYear(start, start.year + years);
    DateTime monthAt(int delta) {
      final month = DateTime.utc(anchor.year, anchor.month + delta);
      return DateTime.utc(
        month.year,
        month.month,
        min(start.day, DateTime.utc(month.year, month.month + 1, 0).day),
      );
    }

    var months = 0;
    while (months < 11 && !monthAt(months + 1).isAfter(today)) {
      months++;
    }
    return (
      years: years,
      months: months,
      days: max(
        0,
        today.difference(months == 0 ? anchor : monthAt(months)).inDays,
      ),
    );
  }
}

class Entry {
  const Entry({
    required this.id,
    required this.kind,
    required this.owner,
    required this.data,
    required this.updated,
    required this.operation,
    this.scope = 'shared',
    this.releaseAt,
    this.revision = 0,
    this.dirty = true,
    this.deleted = false,
    this.ancestors = const [],
  });

  final String id, kind, owner, scope, operation;
  final Json data;
  final DateTime updated;
  final DateTime? releaseAt;
  final int revision;
  final bool dirty, deleted;
  final List<String> ancestors;

  String get title => data['title'] as String? ?? '';
  String get body => data['body'] as String? ?? '';
  String get date => data['date'] as String? ?? dayKey(updated.toLocal());
  List<String> get media => List<String>.from(data['media'] as List? ?? []);
  bool get isPrivate => scope == 'private';

  bool sealed(DateTime now) => releaseAt?.isAfter(now.toUtc()) ?? false;
  Entry acknowledged(int revision) =>
      Entry.fromJson({...toJson(), 'revision': revision, 'dirty': false});

  Json toJson() => {
    'id': id,
    'kind': kind,
    'owner': owner,
    'scope': scope,
    'data': data,
    'operation': operation,
    'updated': updated.toUtc().toIso8601String(),
    'release_at': releaseAt?.toUtc().toIso8601String(),
    'revision': revision,
    'dirty': dirty,
    'deleted': deleted,
    if (ancestors.isNotEmpty) 'ancestors': ancestors,
  };

  factory Entry.fromJson(Json json) => Entry(
    id: json['id'] as String,
    kind: json['kind'] as String,
    owner: json['owner'] as String,
    scope: json['scope'] as String,
    data: Json.from(json['data'] as Map),
    operation: json['operation'] as String,
    updated: DateTime.parse(json['updated'] as String),
    releaseAt: DateTime.tryParse(json['release_at'] as String? ?? ''),
    revision: json['revision'] as int,
    dirty: json['dirty'] as bool? ?? false,
    deleted: json['deleted'] as bool? ?? false,
    ancestors: List<String>.from(json['ancestors'] as List? ?? const []),
  );
}

enum SessionPhase {
  created,
  waiting,
  joined,
  firstCapturing,
  firstSubmitted,
  secondCapturing,
  bothCompleted,
  processing,
  completed,
  expired,
  cancelled;

  bool get terminal => [completed, expired, cancelled].contains(this);

  bool allows(SessionPhase next, {required bool isHost}) {
    if (terminal) return false;
    if (next == expired) return true;
    if (next == cancelled) return isHost;
    return switch (this) {
      created => isHost && next == waiting,
      waiting => !isHost && next == joined,
      joined => isHost && next == firstCapturing,
      firstCapturing => isHost && next == firstSubmitted,
      firstSubmitted => !isHost && next == secondCapturing,
      secondCapturing => !isHost && next == bothCompleted,
      bothCompleted => next == processing,
      processing => next == completed,
      _ => false,
    };
  }
}

double distanceKm(double latA, double lonA, double latB, double lonB) {
  double rad(double angle) => angle * pi / 180;
  final a =
      pow(sin(rad(latB - latA) / 2), 2) +
      cos(rad(latA)) * cos(rad(latB)) * pow(sin(rad(lonB - lonA) / 2), 2);
  return 12742 * asin(sqrt(a.clamp(0, 1)));
}

Iterable<DateTime> occurrences(
  DateTime date,
  String repeat,
  DateTime from,
  DateTime to,
) sync* {
  final first = civil(date), start = civil(from), end = civil(to);
  if (repeat == 'None' || repeat.isEmpty) {
    if (!first.isBefore(start) && !first.isAfter(end)) yield first;
    return;
  }
  final lower = first.isAfter(start) ? first : start;
  if (lower.isAfter(end)) return;
  switch (repeat) {
    case 'Weekly':
      for (
        var day = lower.add(
          Duration(days: (first.weekday - lower.weekday) % 7),
        );
        !day.isAfter(end);
        day = day.add(const Duration(days: 7))
      ) {
        yield day;
      }
    case 'Monthly':
      for (
        var month = DateTime.utc(lower.year, lower.month);
        !month.isAfter(end);
        month = DateTime.utc(month.year, month.month + 1)
      ) {
        final last = DateTime.utc(month.year, month.month + 1, 0).day;
        final day = DateTime.utc(month.year, month.month, min(first.day, last));
        if (!day.isBefore(lower) && !day.isAfter(end)) yield day;
      }
    case 'Yearly':
      for (var year = lower.year; year <= end.year; year++) {
        final day = inYear(first, year);
        if (!day.isBefore(lower) && !day.isAfter(end)) yield day;
      }
  }
}

enum GoalStatus {
  idea('Idea'),
  planned('Planned'),
  inProgress('In progress'),
  completed('Completed'),
  paused('Paused'),
  archived('Archived');

  const GoalStatus(this.label);
  final String label;

  bool get canPlan => this == idea || this == planned || this == inProgress;

  static GoalStatus of(Entry goal) {
    return values
            .where((status) => status.name == goal.data['status'])
            .firstOrNull ??
        (goal.data['done'] == true ? completed : idea);
  }
}

/// Records of features the app no longer has. They stay in the vault, in
/// backups and in the cloud mirror, but no screen lists them.
const retiredKinds = {'checkin', 'notes', 'expense', 'galaxy', 'star'};
