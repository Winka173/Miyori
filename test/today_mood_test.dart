import 'package:flutter_test/flutter_test.dart';
import 'package:miyori/core/domain.dart';
import 'package:miyori/core/today_mood.dart';

Json _row(
  String mood, {
  bool mine = false,
  String? act,
  int step = 0,
  bool pending = false,
  String? answer,
}) => {
  'mood': mood,
  'mine': mine,
  'soothe_act': act,
  'soothe_step': step,
  'soothe_at': pending || answer != null ? '2026-12-14T10:00:00Z' : null,
  'answer': answer,
  'answered_at': answer == null ? null : '2026-12-14T10:05:00Z',
};

void main() {
  test(
    'an angry mood asks for bigger acts and the third cannot be refused',
    () {
      var share = MoodShare.fromJson(_row('angry'));
      expect(share.upset, isTrue);
      expect(share.acts, ['sorry', 'sign']);
      share = MoodShare.fromJson(
        _row('angry', act: 'sorry', step: 1, pending: true),
      );
      expect(share.acts, isEmpty, reason: 'one act at a time');
      expect(share.lastChance, isFalse);
      share = MoodShare.fromJson(
        _row('angry', act: 'sorry', step: 1, answer: 'notyet'),
      );
      expect(share.acts, ['flowers', 'boba']);
      share = MoodShare.fromJson(
        _row('angry', act: 'boba', step: 2, answer: 'notyet'),
      );
      expect(share.acts, ['gift']);
      share = MoodShare.fromJson(
        _row('angry', act: 'gift', step: 3, pending: true),
      );
      expect(share.lastChance, isTrue);
      share = MoodShare.fromJson(
        _row('angry', act: 'gift', step: 3, answer: 'forgive'),
      );
      expect(share.settled, isTrue);
      expect(share.upset, isFalse);
      expect(share.acts, isEmpty);
    },
  );

  test('low moods take comfort acts; happy ones none', () {
    expect(MoodShare.fromJson(_row('tired')).acts, comfortActs);
    expect(MoodShare.fromJson(_row('missing')).acts, comfortActs);
    expect(MoodShare.fromJson(_row('happy')).acts, isEmpty);
    expect(
      MoodShare.fromJson(_row('sad', act: 'hug', step: 1, answer: 'thanks'))
          .upset,
      isFalse,
    );
    expect(moodLabel('missing'), 'Missing you');
    expect(moodLabel('angry'), 'Angry');
  });

  test('the hub reads today and sends the day with every write', () async {
    final calls = <(String, Json)>[];
    final hub = TodayMoods((action, [params = const {}]) async {
      calls.add((action, params));
      return {
        'today': '2026-12-14',
        'days': [
          {
            'day': '2026-12-14',
            'moods': [
              _row('happy', mine: true),
              _row('angry', act: 'sorry', step: 1, pending: true),
            ],
          },
          {
            'day': '2026-12-13',
            'moods': [_row('tired', mine: true)],
          },
        ],
      };
    });
    addTearDown(hub.dispose);
    await hub.refresh();
    expect(hub.mine!.mood, 'happy');
    expect(hub.partner!.angry, isTrue);
    expect(hub.partner!.pending, isTrue);
    expect(hub.days, hasLength(2));
    await hub.soothe('flowers');
    expect(calls[1].$1, 'soothe');
    expect(calls[1].$2, {'shared_day': '2026-12-14', 'act': 'flowers'});
    await hub.answer('forgive');
    expect(calls.map((c) => c.$1), contains('answer'));
    await hub.share('loved');
    expect(calls.where((c) => c.$1 == 'share').single.$2, {
      'shared_day': '2026-12-14',
      'preset': 'loved',
    });
  });

  test('a failed refresh keeps the last moods and flags the problem', () async {
    var fail = false;
    final hub = TodayMoods((action, [params = const {}]) async {
      if (fail) throw const FormatException('offline');
      return {
        'today': '2026-12-14',
        'days': [
          {
            'day': '2026-12-14',
            'moods': [_row('sad', mine: true)],
          },
        ],
      };
    });
    addTearDown(hub.dispose);
    await hub.refresh();
    fail = true;
    await hub.refresh();
    expect(hub.problem, isTrue);
    expect(hub.mine!.mood, 'sad');
    expect(hub.loading, isFalse);
  });

  test('the latest answer wins: a thank-you after a hug-it-out', () {
    final forgiven = MoodShare.fromJson({
      ..._row('angry', mine: true, act: 'gift', step: 3, answer: 'forgive'),
      'answered_at': '2026-12-14T09:00:00Z',
    });
    final thanked = MoodShare.fromJson({
      ..._row('tired', act: 'hug', step: 1, answer: 'thanks'),
      'answered_at': '2026-12-14T11:00:00Z',
    });
    expect(lastAnswered(forgiven, thanked), same(thanked));
    expect(lastAnswered(forgiven, null), same(forgiven));
    expect(lastAnswered(null, null), isNull);
  });
}
