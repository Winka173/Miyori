import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

import 'domain.dart';
import 'storage.dart';

enum LoveSignal {
  hug('Send a hug', 'A hug', '✿'),
  kiss('Send a kiss', 'A kiss', '♡'),
  miss('Missing you', 'Missing you', '☾'),
  thinking('Thinking of you', 'Thinking of you', '✦'),
  love('I love you', 'I love you', '♥'),
  morning('Good morning', 'Good morning', '☀'),
  night('Good night', 'Good night', '☽'),
  proud('Proud of you', 'Proud of you', '★'),
  call('Call me?', 'Call me?', '☏'),
  coming('On my way', 'On my way', '➜');

  const LoveSignal(this.action, this.title, this.symbol);
  final String action, title, symbol;

  /// Unknown codes (from a newer app) read as a gentle "thinking of you".
  static LoveSignal parse(Object? code) =>
      values.asNameMap()[code] ?? LoveSignal.thinking;
}

/// Longest optional note on a Love Ping, in Unicode code points. The server
/// enforces the same bound (migration 0025).
const loveNoteLimit = 80;

final _unsafe = RegExp(
  r'[\u0000-\u001f\u007f-\u009f\u200e\u200f\u202a-\u202e\u2066-\u2069]',
);

/// Removes control and bidirectional override characters, folds runs of
/// spaces and trims. Returns null for an empty note and throws when the
/// cleaned note is longer than [loveNoteLimit].
String? cleanLoveNote(String? text) {
  if (text == null) return null;
  final cleaned = text
      .replaceAll(_unsafe, ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  if (cleaned.isEmpty) return null;
  if (cleaned.runes.length > loveNoteLimit) {
    throw const FormatException('Keep your note to 80 characters.');
  }
  return cleaned;
}

class LovePingRecord {
  LovePingRecord(Json json)
    : id = json['id'] as String,
      signal = LoveSignal.parse(json['signal']),
      note = _note(json['note']),
      instant = DateTime.parse(
        (json['released_at'] ?? json['send_at']) as String,
      ),
      mine = json['mine'] == true || json['send_at'] != null,
      reply = json['reply_to'] as String?,
      zone = json['intended_zone'] as String?;

  final String id;
  final LoveSignal signal;
  final DateTime instant;
  final bool mine;
  final String? reply, zone;

  /// The sender's optional short note, cleaned again for display.
  final String? note;

  static String? _note(Object? value) {
    if (value is! String) return null;
    try {
      return cleanLoveNote(value);
    } on FormatException {
      return null;
    }
  }
}

class QueuedLove {
  const QueuedLove({
    required this.id,
    required this.signal,
    required this.added,
    this.reply,
    this.deliverAt,
    this.zone,
    this.note,
    this.problem,
    this.attempts = 0,
    this.nextAttempt,
  });

  QueuedLove.read(Json data)
    : id = data['id'] as String,
      signal = LoveSignal.parse(data['signal']),
      added = DateTime.parse(data['added'] as String),
      note = data['note'] as String?,
      reply = data['reply'] as String?,
      deliverAt = DateTime.tryParse(data['deliverAt'] as String? ?? ''),
      zone = data['zone'] as String?,
      problem = data['problem'] as String?,
      attempts = data['attempts'] as int? ?? 0,
      nextAttempt = DateTime.tryParse(data['nextAttempt'] as String? ?? '');

  final String id;
  final LoveSignal signal;
  final DateTime added;
  final String? reply, zone, note, problem;
  final DateTime? deliverAt, nextAttempt;
  final int attempts;

  Json encode() => {
    'id': id,
    'signal': signal.name,
    'added': added.toIso8601String(),
    'reply': reply,
    'deliverAt': deliverAt?.toIso8601String(),
    'zone': zone,
    'note': note,
    'problem': problem,
    'attempts': attempts,
    'nextAttempt': nextAttempt?.toIso8601String(),
  };

  QueuedLove withRetry({
    int attempts = 0,
    DateTime? nextAttempt,
    String? problem,
  }) => QueuedLove(
    id: id,
    signal: signal,
    added: added,
    reply: reply,
    deliverAt: deliverAt,
    zone: zone,
    note: note,
    attempts: attempts,
    nextAttempt: nextAttempt,
    problem: problem,
  );
}

class CloudLove extends ChangeNotifier {
  CloudLove({required this.vault, required this.request, required this.wake});
  final Vault vault;
  final Future<dynamic> Function(String, Json) request;
  final void Function(Duration) wake;
  final _random = Random();
  final _queue = <String, QueuedLove>{};
  String? _account, _room;
  int _generation = 0;
  Future<void> _writes = Future.value();
  Future<void>? _restore, _sync;
  bool _closed = false, _again = false;
  int viewers = 0;
  bool hasOlder = false, loading = false;
  String? sending, problem;
  List<LovePingRecord> recent = [], scheduled = [];

  String? get coupleId => _room;
  bool get available => _room != null && !_closed;
  Iterable<QueuedLove> get pending => _queue.values;
  Future<void> get idle => _writes;
  String get _prefix => 'v3-love/$_account/$_room/';
  bool _valid(int generation) => !_closed && generation == _generation;

  void _changed() {
    if (!_closed) notifyListeners();
  }

  void scope(String? account, String? room) {
    if (_account == account && _room == room) return;
    _account = account;
    _room = room;
    _generation++;
    _queue.clear();
    recent = [];
    scheduled = [];
    _restore = _sync = null;
    hasOlder = loading = _again = false;
    sending = problem = null;
    _changed();
  }

  Future<void> _load(int generation) async {
    final stored = await vault.settingsWithPrefix(_prefix);
    if (!_valid(generation)) return;
    for (final data in stored.values) {
      final item = QueuedLove.read(Json.from(data as Map));
      _queue[item.id] = item;
    }
    _changed();
  }

  Future<void> _write(
    String id,
    QueuedLove? item,
    int generation, {
    bool adding = false,
  }) {
    final write = _writes.then((_) async {
      if (!_valid(generation)) return;
      if (adding && _queue.length >= 12) {
        throw const FormatException('Send or discard a queued ping first.');
      }
      if (!adding && !_queue.containsKey(id)) return;
      final key = '$_prefix$id';
      if (item == null) {
        await vault.commit(deleteSettings: [key]);
      } else {
        await vault.commit(settings: {key: item.encode()});
      }
      if (!_valid(generation)) return;
      if (item == null) {
        _queue.remove(id);
      } else {
        _queue[id] = item;
      }
      _changed();
    });
    _writes = write.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return write;
  }

  Future<void> add(
    LoveSignal signal, {
    String? reply,
    DateTime? deliverAt,
    String? zone,
    String? note,
  }) async {
    if (!available) throw const FormatException('Love Ping is unavailable.');
    final message = cleanLoveNote(note);
    final generation = _generation;
    final now = DateTime.now().toUtc();
    if ((deliverAt == null) != (zone == null) ||
        (deliverAt != null &&
            (reply != null ||
                !deliverAt.isAfter(now) ||
                deliverAt.isAfter(now.add(const Duration(days: 30)))))) {
      throw const FormatException('Choose a future time within 30 days.');
    }
    await (_restore ??= _load(generation));
    if (!_valid(generation)) return;
    final item = QueuedLove(
      id: uuid.v4(),
      signal: signal,
      added: now,
      reply: reply,
      deliverAt: deliverAt?.toUtc(),
      zone: zone,
      note: message,
    );
    await _write(item.id, item, generation, adding: true);
    if (_valid(generation)) wake(Duration.zero);
  }

  Future<void> retry(QueuedLove item) async {
    if (sending == item.id || item.problem == null) return;
    await _write(item.id, item.withRetry(), _generation);
    wake(Duration.zero);
  }

  Future<void> discard(QueuedLove item) async {
    if (sending != item.id) await _write(item.id, null, _generation);
  }

  Future<void> cancel(LovePingRecord item) async {
    final room = _room;
    final generation = _generation;
    if (room == null || !scheduled.any((ping) => ping.id == item.id)) return;
    final cancelled = await request('ping_cancel', {
      'room': room,
      'ping': item.id,
    });
    if (!_valid(generation)) return;
    wake(Duration.zero);
    if (cancelled != true) {
      throw const FormatException('This ping has already gone out.');
    }
    scheduled = scheduled.where((ping) => ping.id != item.id).toList();
    _changed();
  }

  Future<void> refresh() {
    if (!available) return Future.value();
    if (_sync != null) {
      _again = true;
      return _sync!;
    }
    final generation = _generation;
    return _sync = _reconcile(generation).whenComplete(() {
      if (!_valid(generation)) return;
      _sync = null;
      if (_again) {
        _again = false;
        wake(Duration.zero);
      }
    });
  }

  Future<void> _reconcile(int generation) async {
    try {
      await (_restore ??= _load(generation));
      if (!_valid(generation)) return;
      for (final id in _queue.keys.toList()) {
        await _writes;
        if (!_valid(generation)) return;
        final item = _queue[id];
        if (item == null || item.problem != null) continue;
        final wait = item.nextAttempt?.difference(DateTime.now());
        if (wait != null && wait > Duration.zero) {
          wake(wait);
        } else {
          await _send(item, generation);
        }
      }
      if (_valid(generation) && viewers > 0) await _page(generation);
    } catch (_) {
      if (!_valid(generation)) return;
      _restore = null;
      problem = 'Love Ping could not be refreshed.';
      _changed();
    }
  }

  Future<void> _send(QueuedLove item, int generation) async {
    sending = item.id;
    _changed();
    try {
      final response = await request('ping_send', {
        'room': _room!,
        'operation': item.id,
        'preset': item.signal.name,
        if (item.reply != null) 'reply': item.reply,
        if (item.deliverAt != null)
          'delivery_time': item.deliverAt!.toIso8601String(),
        if (item.zone != null) 'zone': item.zone,
        if (item.note != null) 'message': item.note,
      }) as Map;
      if (!_valid(generation)) return;
      final message = switch (response['status']) {
        'sent' || 'scheduled' || 'cancelled' || 'replied' => null,
        'rate' => 'Too many pings. Wait before trying again.',
        'expired' => 'The scheduled time has passed.',
        'scheduled_limit' => 'Cancel a scheduled ping before adding another.',
        _ => 'This ping could not be sent.',
      };
      await _write(
        item.id,
        message == null ? null : item.withRetry(problem: message),
        generation,
      );
    } catch (_) {
      if (!_valid(generation)) return;
      final attempts = item.attempts + 1;
      final delay = Duration(
        seconds: (3 << attempts.clamp(1, 5)) + _random.nextInt(4),
      );
      await _write(
        item.id,
        item.withRetry(
          attempts: attempts,
          nextAttempt: attempts < 5 ? DateTime.now().add(delay) : null,
          problem: attempts < 5 ? null : 'This ping could not be sent.',
        ),
        generation,
      );
      if (_valid(generation) && attempts < 5) wake(delay);
    } finally {
      if (_valid(generation)) {
        sending = null;
        _changed();
      }
    }
  }

  Future<void> older() => _page(_generation, older: true);

  Future<void> _page(int generation, {bool older = false}) async {
    if (!available || loading || (older && (!hasOlder || recent.isEmpty))) {
      return;
    }
    loading = true;
    _changed();
    try {
      final payload = await request('ping_list', {
        'room': _room!,
        'presets': 2,
        if (older) 'before_time': recent.last.instant.toUtc().toIso8601String(),
        if (older) 'before_id': recent.last.id,
      }) as Map;
      if (!_valid(generation)) return;
      final page = (payload['recent'] as List)
          .map((item) => LovePingRecord(Json.from(item as Map)))
          .toList();
      recent = [if (older) ...recent, ...page];
      scheduled = (payload['scheduled'] as List)
          .map((item) => LovePingRecord(Json.from(item as Map)))
          .toList();
      hasOlder = page.length == 30;
      problem = null;
    } catch (_) {
      if (_valid(generation)) problem = 'Love Ping could not be refreshed.';
    } finally {
      if (_valid(generation)) {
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
