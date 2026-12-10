/// Relationship Challenges and Guided Journeys (V2 §8.7).
///
/// The catalog is bundled and bilingual. Progress is one shared `challenge`
/// entry per started template: it records the civil day each step was ticked
/// or skipped, so it merges and transfers like any other shared record.
/// Streaks are encouragement only. Nothing is lost when a day is missed.
///
/// Never renumber or rename a template [ChallengeTemplate.id] or reorder its
/// steps: saved progress addresses steps by index.
library;

import 'calendar.dart';
import 'domain.dart';

part 'challenge_catalog.dart';

const challengeKind = 'challenge';

enum ChallengeType { challenge, journey }

/// Optional place in the app a step points to.
enum ChallengeLink { none, journal, question, calendar }

class ChallengeStep {
  const ChallengeStep(this.en, this.vi, {this.link = ChallengeLink.none});
  final String en, vi;
  final ChallengeLink link;
  String text(bool vi) => vi ? this.vi : en;
}

class ChallengeTemplate {
  const ChallengeTemplate({
    required this.id,
    required this.type,
    required this.titleEn,
    required this.titleVi,
    required this.summaryEn,
    required this.summaryVi,
    required this.steps,
  });
  final String id;
  final ChallengeType type;
  final String titleEn, titleVi, summaryEn, summaryVi;
  final List<ChallengeStep> steps;

  int get length => steps.length;
  bool get journey => type == ChallengeType.journey;
  String title(bool vi) => vi ? titleVi : titleEn;
  String summary(bool vi) => vi ? summaryVi : summaryEn;
}

ChallengeTemplate? challengeTemplate(Object? id) =>
    challengeCatalog.where((item) => item.id == id).firstOrNull;

enum ChallengeStatus {
  active,
  paused,
  completed,
  abandoned;

  static ChallengeStatus? parse(Object? value) =>
      values.where((status) => status.name == value).firstOrNull;
}

const _keys = {
  'title',
  'challengeId',
  'status',
  'date',
  'done',
  'skipped',
  'completed',
  'restarts',
};

bool _day(Object? value) {
  final day = parseCalendarDay(value);
  return day != null && day.year >= 1900 && day.year <= 2200;
}

/// Checks a `challenge` payload: a known template, a status, a civil start
/// day, ticked steps mapped to civil days, skipped step indexes and, when
/// completed, the completion day.
bool validChallenge(Json data) {
  final template = challengeTemplate(data['challengeId']);
  final status = ChallengeStatus.parse(data['status']);
  if (template == null ||
      status == null ||
      data['title'] != template.titleEn ||
      !_day(data['date']) ||
      !data.keys.every(_keys.contains)) {
    return false;
  }
  final done = data['done'] ?? const {};
  final skipped = data['skipped'] ?? const [];
  if (done is! Map ||
      skipped is! List ||
      done.length > template.length ||
      skipped.length > template.length) {
    return false;
  }
  final ticked = <int>{};
  for (final MapEntry(:key, :value) in done.entries) {
    final index = key is String ? int.tryParse(key) : null;
    if (index == null ||
        '$index' != key ||
        index < 0 ||
        index >= template.length ||
        !_day(value)) {
      return false;
    }
    ticked.add(index);
  }
  final passed = <int>{};
  for (final index in skipped) {
    if (index is! int ||
        index < 0 ||
        index >= template.length ||
        ticked.contains(index) ||
        !passed.add(index)) {
      return false;
    }
  }
  final restarts = data['restarts'];
  if (restarts != null &&
      (restarts is! int || restarts < 0 || restarts > 999)) {
    return false;
  }
  final finished =
      ticked.isNotEmpty && ticked.length + passed.length == template.length;
  final completed = data['completed'];
  if (status == ChallengeStatus.completed) {
    return finished && _day(completed);
  }
  return completed == null && !finished;
}

/// Read-only view of a `challenge` payload.
class ChallengeProgress {
  ChallengeProgress._(this.template, this.data);

  /// Null when the payload is invalid or names an unknown template.
  static ChallengeProgress? of(Json data) {
    if (!validChallenge(data)) return null;
    return ChallengeProgress._(challengeTemplate(data['challengeId'])!, data);
  }

  final ChallengeTemplate template;
  final Json data;

  ChallengeStatus get status => ChallengeStatus.parse(data['status'])!;
  String get started => data['date'] as String;
  String? get completedOn => data['completed'] as String?;
  int get restarts => data['restarts'] as int? ?? 0;
  Map<int, String> get done => {
    for (final MapEntry(:key, :value)
        in (data['done'] as Map? ?? const {}).entries)
      int.parse(key as String): value as String,
  };
  Set<int> get skipped => {...(data['skipped'] as List? ?? const []).cast()};

  bool isDone(int step) => done.containsKey(step);
  bool isSkipped(int step) => skipped.contains(step);
  int get doneCount => done.length;
  int get settled => done.length + skipped.length;
  double get fraction => settled / template.length;

  /// The first step neither ticked nor skipped, or null when all are settled.
  int? get nextStep {
    for (var i = 0; i < template.length; i++) {
      if (!isDone(i) && !isSkipped(i)) return i;
    }
    return null;
  }

  Set<String> get _days => done.values.toSet();

  /// Consecutive civil days ending today with at least one ticked step.
  /// A day that has not happened yet never breaks it: with nothing ticked
  /// today the count ends yesterday.
  int streak(DateTime now) {
    final days = _days;
    var day = civil(now);
    if (!days.contains(dayKey(day))) {
      day = DateTime.utc(day.year, day.month, day.day - 1);
    }
    var count = 0;
    while (days.contains(dayKey(day))) {
      count++;
      day = DateTime.utc(day.year, day.month, day.day - 1);
    }
    return count;
  }

  /// The longest run of consecutive days with a ticked step.
  int get bestStreak {
    final days = _days.map(parseCalendarDay).nonNulls.toList()..sort();
    var best = 0, run = 0;
    DateTime? previous;
    for (final day in days) {
      run = previous != null && day.difference(previous).inDays == 1
          ? run + 1
          : 1;
      if (run > best) best = run;
      previous = day;
    }
    return best;
  }
}

/// A new, active run of [template] starting on [today]'s civil day.
Json startChallenge(ChallengeTemplate template, DateTime today) => {
  'title': template.titleEn,
  'challengeId': template.id,
  'status': ChallengeStatus.active.name,
  'date': dayKey(today),
  'done': <String, String>{},
  'skipped': <int>[],
};

ChallengeProgress _progress(Json data) =>
    ChallengeProgress.of(data) ??
    (throw const FormatException('This challenge could not be read.'));

Json _settle(Json next, DateTime today) {
  final template = challengeTemplate(next['challengeId'])!;
  final done = next['done'] as Map;
  final skipped = next['skipped'] as List;
  final finished =
      done.isNotEmpty && done.length + skipped.length == template.length;
  return finished
      ? {
          ...next,
          'status': ChallengeStatus.completed.name,
          'completed': dayKey(today),
        }
      : ({...next}..remove('completed'));
}

Json _activeOnly(Json data) {
  final progress = _progress(data);
  if (progress.status != ChallengeStatus.active) {
    throw const FormatException('Resume this challenge to update its steps.');
  }
  return data;
}

/// Ticks [step] on [today]. Completes the run when every step is settled.
Json tickStep(Json data, int step, DateTime today) {
  final progress = _progress(_activeOnly(data));
  if (step < 0 || step >= progress.template.length) {
    throw const FormatException('This step is not part of the challenge.');
  }
  return _settle({
    ...data,
    'done': {
      for (final MapEntry(:key, :value) in progress.done.entries) '$key': value,
      '$step': dayKey(today),
    },
    'skipped': [...progress.skipped.where((index) => index != step)],
  }, today);
}

/// Skips [step] without ticking it. Skipping is always allowed.
Json skipStep(Json data, int step, DateTime today) {
  final progress = _progress(_activeOnly(data));
  if (step < 0 || step >= progress.template.length) {
    throw const FormatException('This step is not part of the challenge.');
  }
  final next = _settle({
    ...data,
    'done': {
      for (final MapEntry(:key, :value) in progress.done.entries)
        if (key != step) '$key': value,
    },
    'skipped': {...progress.skipped, step}.toList()..sort(),
  }, today);
  if ((next['done'] as Map).isEmpty &&
      (next['skipped'] as List).length == progress.template.length) {
    throw const FormatException('Tick at least one step to finish.');
  }
  return next;
}

/// Clears [step] so it can be ticked again later.
Json clearStep(Json data, int step) {
  final progress = _progress(_activeOnly(data));
  return {
    ...data,
    'done': {
      for (final MapEntry(:key, :value) in progress.done.entries)
        if (key != step) '$key': value,
    },
    'skipped': [...progress.skipped.where((index) => index != step)],
  };
}

Json pauseChallenge(Json data) => {
  ..._activeOnly(data),
  'status': ChallengeStatus.paused.name,
};

Json resumeChallenge(Json data) {
  final progress = _progress(data);
  if (progress.status != ChallengeStatus.paused) {
    throw const FormatException('Only a paused challenge can be resumed.');
  }
  return {...data, 'status': ChallengeStatus.active.name};
}

/// Starts the same template again from step one on [today].
Json restartChallenge(Json data, DateTime today) {
  final progress = _progress(data);
  return {
    ...startChallenge(progress.template, today),
    'restarts': (progress.restarts + 1).clamp(0, 999),
  };
}

/// Archives an unfinished run. It stays readable and can be restarted.
Json abandonChallenge(Json data) {
  final progress = _progress(data);
  if (progress.status == ChallengeStatus.completed) {
    throw const FormatException('A finished challenge stays finished.');
  }
  return {...data, 'status': ChallengeStatus.abandoned.name};
}
