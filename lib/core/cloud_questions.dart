import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

import 'domain.dart';
import 'question_bank.dart';
import 'storage.dart';

class CloudQuestionDay {
  const CloudQuestionDay({
    required this.date,
    required this.prompt,
    this.catalog = 1,
    this.mine,
    this.partner,
    this.partnerSubmitted = false,
  });

  factory CloudQuestionDay.read(Json json) => CloudQuestionDay(
    date: json['day'] as String,
    prompt: json['prompt_id'] as int,
    catalog: json['catalog_version'] as int? ?? 1,
    mine: json['my_answer'] as String?,
    partner: json['my_answer'] == null
        ? null
        : json['partner_answer'] as String?,
    partnerSubmitted: json['partner_submitted'] == true,
  );

  final String date;
  final int prompt;

  /// The cloud catalog [prompt] belongs to: 1 for the original 31 prompts,
  /// 2 for the bundled bank. Old rows without a version are catalog 1.
  final int catalog;
  final String? mine, partner;

  /// The bundled question for this day, or null for an unknown catalog.
  Question? get question => catalogQuestion(catalog, prompt);
  final bool partnerSubmitted;

  CloudQuestionDay answered(String body) => CloudQuestionDay(
    date: date,
    prompt: prompt,
    catalog: catalog,
    mine: body,
    partner: partner,
    partnerSubmitted: partnerSubmitted,
  );
}

class QuestionDraft {
  const QuestionDraft({
    required this.body,
    required this.operation,
    required this.queued,
    this.attempts = 0,
    this.retryAt,
    this.problem,
  });

  QuestionDraft.read(Json data)
    : body = data['body'] as String,
      operation = data['operation'] as String,
      queued = data['queued'] as bool,
      attempts = data['attempts'] as int? ?? 0,
      retryAt = DateTime.tryParse(data['retryAt'] as String? ?? ''),
      problem = data['problem'] as String?;

  final String body, operation;
  final bool queued;
  final int attempts;
  final DateTime? retryAt;
  final String? problem;

  Json encode() => {
    'body': body,
    'operation': operation,
    'queued': queued,
    'attempts': attempts,
    'retryAt': retryAt?.toIso8601String(),
    'problem': problem,
  };
}

class CloudQuestions extends ChangeNotifier {
  CloudQuestions({
    required this.vault,
    required this.request,
    required this.wake,
  });

  final Vault vault;
  final Future<dynamic> Function(String, Json) request;
  final void Function(Duration) wake;
  final _drafts = <String, QuestionDraft>{};
  final _random = Random();
  Future<void> _writes = Future.value();
  Future<void>? _restore, _sync;
  String? _account, _room;
  int _generation = 0;
  bool _closed = false;
  bool _reconcileAgain = false;
  int viewers = 0;
  String? problem, sending, timezone;
  CloudQuestionDay? today;
  List<CloudQuestionDay> history = [];
  bool hasOlder = false;
  bool loading = false;

  bool get available => _room != null && !_closed;
  String? get coupleId => _room;
  String get _prefix => 'v3-questions/$_account/$_room/';
  QuestionDraft? draft(String day) => _drafts[day];
  Set<String> get draftDays => _drafts.keys.toSet();
  Future<void> get idle => _writes;
  bool _current(int generation) => !_closed && generation == _generation;

  void _changed() {
    if (!_closed) notifyListeners();
  }

  void scope(String? account, String? room) {
    if (_account == account && _room == room) return;
    _account = account;
    _room = room;
    _generation++;
    _drafts.clear();
    today = null;
    history = [];
    hasOlder = loading = false;
    problem = sending = timezone = null;
    _restore = _sync = null;
    _reconcileAgain = false;
    _changed();
  }

  Future<void> _loadDrafts(int generation) async {
    final prefix = _prefix;
    final data = await vault.settingsWithPrefix(prefix);
    if (!_current(generation)) return;
    _drafts.addEntries(
      data.entries.map(
        (row) => MapEntry(
          row.key.substring(prefix.length),
          QuestionDraft.read(Json.from(row.value as Map)),
        ),
      ),
    );
    _changed();
  }

  Future<void> _write(String day, QuestionDraft? draft, int generation) {
    final result = _writes.then((_) async {
      if (!_current(generation)) return;
      final key = '$_prefix$day';
      if (draft == null) {
        await vault.commit(deleteSettings: [key]);
      } else {
        await vault.commit(settings: {key: draft.encode()});
      }
      if (!_current(generation)) return;
      if (draft == null) {
        _drafts.remove(day);
      } else {
        _drafts[day] = draft;
      }
      _changed();
    });
    _writes = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }

  Future<void> save(String day, String answer, {required bool submit}) async {
    if (!available ||
        sending == day ||
        today == null ||
        !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(day)) {
      throw const FormatException('This question is unavailable.');
    }
    final body = answer.trim();
    if (body.isEmpty || body.runes.length > 1200) {
      throw const FormatException('Enter an answer up to 1,200 characters.');
    }
    final generation = _generation;
    await (_restore ??= _loadDrafts(generation));
    if (!_current(generation)) return;
    if (sending == day) {
      throw const FormatException('This question is unavailable.');
    }
    final existing = _drafts[day];
    final operation = existing?.body == body ? existing!.operation : uuid.v4();
    await _write(
      day,
      QuestionDraft(body: body, operation: operation, queued: submit),
      generation,
    );
    if (submit && _current(generation)) wake(Duration.zero);
  }

  Future<void> discard(String day) async {
    if (!available || sending == day) return;
    await _write(day, null, _generation);
  }

  Future<void> changeTimezone(String zone) async {
    final room = _room;
    if (room == null) return;
    await request('question_timezone', {'room': room, 'zone': zone});
    if (_room == room) wake(Duration.zero);
  }

  Future<void> refresh() {
    if (!available) return Future.value();
    if (_sync != null) {
      _reconcileAgain = true;
      return _sync!;
    }
    final generation = _generation;
    return _sync = _reconcile(generation).whenComplete(() {
      if (!_current(generation)) return;
      _sync = null;
      if (_reconcileAgain) {
        _reconcileAgain = false;
        wake(Duration.zero);
      }
    });
  }

  Future<void> _reconcile(int generation) async {
    try {
      await (_restore ??= _loadDrafts(generation));
      if (!_current(generation)) return;
      for (final day in _drafts.keys.toList()) {
        if (!_current(generation)) return;
        final draft = _drafts[day];
        if (draft == null || !draft.queued) continue;
        if (draft.retryAt?.isAfter(DateTime.now()) == true) {
          wake(draft.retryAt!.difference(DateTime.now()));
        } else {
          await _send(generation, day, draft);
        }
      }
      if (_current(generation) && viewers > 0) await _page(generation);
    } catch (_) {
      if (!_current(generation)) return;
      _restore = null;
      problem = 'Shared questions could not be refreshed.';
      _changed();
    }
  }

  Future<void> _send(int generation, String day, QuestionDraft draft) async {
    sending = day;
    _changed();
    try {
      final result = await request('question_submit', {
        'room': _room!,
        'answer_day': day,
        'operation': draft.operation,
        'response': draft.body,
        'catalog': questionCatalog,
      }) as Map;
      if (!_current(generation)) return;
      final status = result['status'];
      if (status == 'submitted') {
        // The day shows the answer before its draft goes, or the page would
        // ask for it again until the next refresh.
        if (today?.date == day) today = today!.answered(draft.body.trim());
        history = [
          for (final item in history)
            item.date == day ? item.answered(draft.body.trim()) : item,
        ];
        await _write(day, null, generation);
      } else {
        await _write(
          day,
          QuestionDraft(
            body: draft.body,
            operation: draft.operation,
            queued: false,
            problem: status == 'conflict'
                ? 'An answer was already sent from another device. This draft is still here.'
                : 'This question is no longer accepting answers. Your draft is still here.',
          ),
          generation,
        );
      }
    } catch (_) {
      if (!_current(generation)) return;
      final attempts = draft.attempts + 1;
      final delay = Duration(
        seconds: (2 << attempts.clamp(1, 5)) + _random.nextInt(4),
      );
      await _write(
        day,
        QuestionDraft(
          body: draft.body,
          operation: draft.operation,
          queued: attempts < 5,
          attempts: attempts,
          retryAt: attempts < 5 ? DateTime.now().add(delay) : null,
          problem: attempts < 5 ? null : 'Answer paused. Try sending again.',
        ),
        generation,
      );
      if (_current(generation) && attempts < 5) wake(delay);
    } finally {
      if (_current(generation)) {
        sending = null;
        _changed();
      }
    }
  }

  Future<void> older() => _page(_generation, older: true);

  Future<void> _page(int generation, {bool older = false}) async {
    if (!available || loading || older && (!hasOlder || history.isEmpty)) {
      return;
    }
    loading = true;
    _changed();
    try {
      final data = await request('question_list', {
        'room': _room!,
        'catalog': questionCatalog,
        if (older) 'before_day': history.last.date,
      }) as Map;
      if (!_current(generation)) return;
      final date = data['today'] as String;
      final entries = (data['days'] as List)
          .map((row) => CloudQuestionDay.read(Json.from(row as Map)))
          .toList();
      if (!older) {
        today =
            entries.where((item) => item.date == date).firstOrNull ??
            CloudQuestionDay(
              date: date,
              prompt: data['prompt_id'] as int,
              catalog: data['catalog_version'] as int? ?? 1,
            );
      }
      timezone = data['timezone'] as String;
      history = [
        if (older) ...history,
        ...entries.where((item) => item.date != date),
      ];
      hasOlder = entries.length == 30;
      problem = null;
    } catch (_) {
      if (_current(generation)) {
        problem = 'Shared questions could not be refreshed.';
      }
    } finally {
      if (_current(generation)) {
        loading = false;
        _changed();
      }
    }
  }

  @override
  void dispose() {
    _closed = true;
    scope(null, null);
    super.dispose();
  }
}
