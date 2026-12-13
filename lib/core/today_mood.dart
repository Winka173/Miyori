import 'dart:async';

import 'package:flutter/foundation.dart';

import 'cloud_account.dart';
import 'domain.dart';

/// Today's mood (Home). Each person picks one mood a day; paired couples
/// share it through the cloud check-in ledger (migrations 0012 and 0052),
/// and the partner can soothe a low mood with a chibi act:
/// - angry: [angryActs], one step at a time. "Not yet" asks for the next,
///   bigger step; the third act cannot be refused.
/// - sad, tired, stressed, lonely, missing: [comfortActs], thanked.
const todayMoods = [
  'happy',
  'loved',
  'excited',
  'missing',
  'tired',
  'stressed',
  'sad',
  'angry',
];

/// Moods the partner can soothe (matches `miyori_v3_checkin_soothe`).
const lowMoods = {
  'angry',
  'sad',
  'tired',
  'stressed',
  'lonely',
  'missing',
  'anxious',
  'overwhelmed',
};

/// Sorry acts by step: the first try, after one "not yet", after two.
const angryActs = [
  ['sorry', 'sign'],
  ['flowers', 'boba'],
  ['gift'],
];
const comfortActs = ['hug', 'tea', 'visit'];

/// English label of a mood preset (translated through `vi_labels.dart`).
String moodLabel(String mood) => switch (mood) {
  'missing' => 'Missing you',
  'unsure' => 'Not sure',
  _ => '${mood[0].toUpperCase()}${mood.substring(1)}',
};

/// The share answered last today (forgiven or thanked), if any.
MoodShare? lastAnswered(MoodShare? a, MoodShare? b) {
  final at = a?.answeredAt, bt = b?.answeredAt;
  if (at == null) return bt == null ? null : b;
  if (bt == null) return a;
  return bt.isAfter(at) ? b : a;
}

/// One person's shared mood today.
@immutable
class MoodShare {
  const MoodShare({
    required this.mood,
    required this.mine,
    this.act,
    this.step = 0,
    this.pending = false,
    this.answer,
    this.answeredAt,
  });

  factory MoodShare.fromJson(Json json) => MoodShare(
    mood: json['mood'] as String,
    mine: json['mine'] == true,
    act: json['soothe_act'] as String?,
    step: (json['soothe_step'] as num?)?.toInt() ?? 0,
    pending: json['soothe_at'] != null && json['answer'] == null,
    answer: json['answer'] as String?,
    answeredAt: DateTime.tryParse(json['answered_at'] as String? ?? ''),
  );

  final String mood;
  final bool mine;

  /// The partner's latest act for this mood, its step (1-3), whether it
  /// waits for an answer, and the answer: forgive, notyet or thanks.
  final String? act;
  final int step;
  final bool pending;
  final String? answer;
  final DateTime? answeredAt;

  bool get low => lowMoods.contains(mood);
  bool get angry => mood == 'angry';

  /// Soothed for today: forgiven or thanked.
  bool get settled => answer == 'forgive' || answer == 'thanks';

  /// Still upset: a low mood nobody settled yet.
  bool get upset => low && !settled;

  /// Acts the partner may send now (empty while one waits for an answer).
  List<String> get acts {
    if (!upset || pending) return const [];
    if (!angry) return comfortActs;
    return step < angryActs.length ? angryActs[step] : const [];
  }

  /// The third angry act cannot be refused.
  bool get lastChance => angry && step >= angryActs.length;
}

typedef MoodRequest = Future<dynamic> Function(String action, [Json params]);

/// Today's two moods for one cloud space, kept fresh by the `checkins`
/// realtime hint. Unpaired, only your own mood is kept, on this device.
class TodayMoods extends ChangeNotifier {
  TodayMoods(this._request, {Stream<void>? hints}) {
    _hints = hints?.listen((_) => unawaited(refresh()));
  }

  static final _hubs = Expando<TodayMoods>('miyori-today-moods');

  /// The hub for a paired [account] (null without a cloud space).
  static TodayMoods? of(CloudAccount account) {
    final ledger = account.plans;
    if (!account.paired || ledger == null) return null;
    final known = _hubs[ledger];
    if (known != null) return known;
    final hub = TodayMoods(
      (action, [params = const {}]) =>
          account.checkinRequest(ledger, action, params),
      hints: account.checkinsChanged,
    );
    // Mirrors the two moods of the day for widgets and the unpaired view.
    hub.addListener(() {
      final day = hub.today;
      if (day == null) return;
      for (final (key, share) in [
        ('todayMood', hub.mine),
        ('partnerMood', hub.partner),
      ]) {
        final saved = account.world.preferences[key];
        final mood = share?.mood;
        final same = saved is Map && saved['day'] == day
            ? saved['mood'] == mood
            : mood == null;
        if (!same) {
          unawaited(account.world.setting(key, {'day': day, 'mood': ?mood}));
        }
      }
    });
    unawaited(hub.refresh());
    return _hubs[ledger] = hub;
  }

  final MoodRequest _request;
  StreamSubscription<void>? _hints;
  String? today;
  MoodShare? mine, partner;
  List<Json> days = const [];
  bool loading = false, problem = false, busy = false;
  bool _closed = false;
  int _requests = 0;

  Future<void> refresh() async {
    final request = ++_requests;
    loading = true;
    _notify();
    try {
      final result = Json.from(await _request('list') as Map);
      if (request != _requests || _closed) return;
      today = result['today'] as String;
      days = [for (final day in result['days'] as List) Json.from(day as Map)];
      final current = days.where((d) => d['day'] == today).firstOrNull;
      final moods = [
        for (final m in (current?['moods'] as List?) ?? const [])
          MoodShare.fromJson(Json.from(m as Map)),
      ];
      mine = moods.where((m) => m.mine).firstOrNull;
      partner = moods.where((m) => !m.mine).firstOrNull;
      problem = false;
    } catch (_) {
      if (request != _requests || _closed) return;
      problem = true;
    } finally {
      if (request == _requests && !_closed) {
        loading = false;
        _notify();
      }
    }
  }

  Future<void> _write(String action, Json params) async {
    final day = today;
    if (day == null || busy) return;
    busy = true;
    _notify();
    try {
      await _request(action, {'shared_day': day, ...params});
    } finally {
      busy = false;
      await refresh();
    }
  }

  Future<void> share(String mood) => _write('share', {'preset': mood});
  Future<void> clear() => _write('revoke', const {});
  Future<void> soothe(String act) => _write('soothe', {'act': act});
  Future<void> answer(String reply) => _write('answer', {'reply': reply});

  void _notify() {
    if (!_closed) notifyListeners();
  }

  @override
  void dispose() {
    _closed = true;
    unawaited(_hints?.cancel());
    super.dispose();
  }
}
