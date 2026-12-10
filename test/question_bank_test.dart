import 'package:flutter_test/flutter_test.dart';
import 'package:miyori/core/cloud_questions.dart';
import 'package:miyori/core/domain.dart';
import 'package:miyori/core/question_bank.dart';
import 'package:miyori/ui/daily_question.dart';

/// The original prompts, exactly as cloud catalog version 1 shipped them.
const _legacy = [
  'What small thing made you think of us today?',
  'If we could keep one sound from our time together, what would it be?',
  'What is an ordinary moment with me that you never get tired of?',
  'What place feels a little more like home when we are there together?',
  'How would you set up a slow Sunday for the two of us?',
  'What would you send me if you could mail a smell?',
  'When did you last feel especially understood by me?',
  'What is something you would like to get better at together?',
  'If we made a postcard from this week, what would be on the front?',
  'What snack belongs in our emergency bag for long trips?',
  'What is a small favor from me that stayed with you?',
  'What is one thing we can make more time for this month?',
  'What would we put on the first track of a playlist for this season?',
  'Which picture have we never taken that you want to take together?',
  'What detail about our first few conversations do you remember?',
  'What is an easy way I could make your next busy day better?',
  'If our future selves left us a note tonight, what would it say?',
  'Which of our inside jokes still makes you laugh at the wrong time?',
  'What is a place nearby you would like to see with me?',
  'What little habit have we picked up from each other?',
  'What would you like to celebrate that we almost overlooked?',
  'What would the two of us make for someone coming over for dinner?',
  'What small part of your day would you like to share with me more often?',
  'Which moment from the last year would you put in a tiny frame?',
  'What is a question you would like us to ask each other again next year?',
  'What would be a lovely surprise on a day with no plans?',
  'What do you notice about me that I probably do not notice about myself?',
  'What is one thing we could make together this weekend?',
  'What are you looking forward to in our next conversation?',
  'If we could bring something from a past trip into our home, what would it be?',
  'What do you like about the way we say goodbye?',
];

String _day(int offset) =>
    dayKey(DateTime.utc(2026, 12, 1).add(Duration(days: offset)));

void main() {
  group('question bank', () {
    test('holds at least 1,000 unique, contiguous, bilingual questions', () {
      expect(questionBank.length, greaterThanOrEqualTo(1000));
      final english = <String>{}, vietnamese = <String>{};
      for (var i = 0; i < questionBank.length; i++) {
        final question = questionBank[i];
        expect(question.id, i, reason: 'ids are contiguous list indexes');
        expect(question.en.trim(), isNotEmpty);
        expect(question.vi.trim(), isNotEmpty);
        expect(question.en, isNot(contains(r'$')));
        expect(question.vi, isNot(contains(r'$')));
        expect(question.vi, isNot(question.en), reason: '${question.id}');
        expect(QuestionCategory.values, contains(question.category));
        expect(Sensitivity.values, contains(question.sensitivity));
        expect(
          english.add(foldQuestionText(question.en)),
          isTrue,
          reason: 'duplicate English at ${question.id}',
        );
        expect(
          vietnamese.add(foldQuestionText(question.vi)),
          isTrue,
          reason: 'duplicate Vietnamese at ${question.id}',
        );
      }
      for (final category in QuestionCategory.values) {
        expect(
          questionBank.where((q) => q.category == category).length,
          greaterThanOrEqualTo(60),
          reason: category.name,
        );
      }
    });

    test('keeps the 31 catalog version 1 prompts first and unchanged', () {
      for (var i = 0; i < _legacy.length; i++) {
        expect(questionBank[i].en, _legacy[i]);
        expect(catalogQuestion(1, i)?.en, _legacy[i]);
      }
      expect(catalogQuestion(1, 31), isNull);
      expect(catalogQuestion(2, questionBank.length - 1), isNotNull);
      expect(catalogQuestion(2, questionBank.length), isNull);
      expect(catalogQuestion(3, 0), isNull);
    });

    test('mirrors the SQL catalog 2 prompt and covers a cycle once', () {
      final n = questionBank.length;
      expect(n, 1071, reason: 'update the v2 migration when the bank grows');
      expect(cloudPromptForDay('2026-12-01'), 0);
      expect(cloudPromptForDay('2026-12-02'), 389);
      expect(cloudPromptForDay('2029-11-06'), 97);
      expect(
        {for (var k = 0; k < n; k++) cloudPromptForDay(_day(k))}.length,
        n,
      );
      expect(
        {for (var k = -n; k < 0; k++) cloudPromptForDay(_day(k))}.length,
        n,
      );
    });

    test('reads cloud days through their catalog version', () {
      final old = CloudQuestionDay.read({'day': '2026-12-08', 'prompt_id': 7});
      expect(old.catalog, 1);
      expect(old.question?.en, _legacy[7]);
      final bank = CloudQuestionDay.read({
        'day': '2026-12-08',
        'prompt_id': 900,
        'catalog_version': 2,
      });
      expect(bank.question, same(questionBank[900]));
      expect(
        CloudQuestionDay.read({
          'day': '2026-12-08',
          'prompt_id': 900,
          'catalog_version': 1,
        }).question,
        isNull,
      );
    });

    test('searches both languages without Vietnamese marks', () {
      final legacy = searchQuestions('slow sunday');
      expect(legacy.map((q) => q.id), contains(4));
      expect(
        searchQuestions('chu nhat thong tha').map((q) => q.id),
        contains(4),
      );
      final travel = searchQuestions('', category: QuestionCategory.travel);
      expect(
        travel,
        everyElement(
          predicate<Question>((q) => q.category == QuestionCategory.travel),
        ),
      );
      expect(searchQuestions('', only: {3, 9}).map((q) => q.id), [3, 9]);
    });
  });

  group('daily selection', () {
    test('is deterministic and never repeats within a cycle', () {
      expect(dailyQuestion('2026-12-20').id, dailyQuestion('2026-12-20').id);
      final n = questionBank.length;
      final seen = {for (var k = 0; k < n; k++) dailyQuestion(_day(k)).id};
      expect(seen.length, n);
      expect(questionFor('2026-12-07'), isNot(questionFor('2026-12-08')));
    });

    test('respects category filters and the sensitivity ceiling', () {
      final prefs = QuestionPrefs(
        off: {...QuestionCategory.values}..remove(QuestionCategory.food),
        max: Sensitivity.light,
      );
      final eligible = questionBank.where(prefs.allows).length;
      expect(eligible, greaterThan(10));
      final picked = <int>{};
      for (var k = 0; k < eligible; k++) {
        final question = dailyQuestion(_day(k), prefs);
        expect(question.category, QuestionCategory.food);
        expect(question.sensitivity, Sensitivity.light);
        picked.add(question.id);
      }
      expect(picked.length, eligible, reason: 'no repeats until exhausted');
    });

    test('skip shows the next eligible question without repeating it', () {
      const day = '2027-01-15';
      final first = dailyQuestion(day);
      final tomorrow = dailyQuestion('2027-01-16');
      final skipped = const QuestionPrefs().skip(first.id);
      final replacement = dailyQuestion(day, skipped);
      expect(replacement.id, isNot(first.id));
      expect(replacement.id, tomorrow.id);
      expect(dailyQuestion('2027-01-16', skipped).id, isNot(replacement.id));
      for (var k = 0; k < 400; k++) {
        expect(dailyQuestion(_day(k), skipped).id, isNot(first.id));
      }
    });

    test('falls back when every eligible question was skipped', () {
      final only = QuestionPrefs(
        off: {...QuestionCategory.values}..remove(QuestionCategory.food),
        max: Sensitivity.light,
      );
      final all = only.copyWith(
        skipped: {
          for (final q in questionBank)
            if (only.allows(q)) q.id,
        },
      );
      expect(only.allows(dailyQuestion('2027-02-02', all)), isTrue);
    });

    test('stores preferences round-trip and ignores bad values', () {
      final prefs = const QuestionPrefs()
          .toggleFavorite(12)
          .toggleFavorite(40)
          .toggleFavorite(12)
          .skip(5)
          .copyWith(off: {QuestionCategory.money}, max: Sensitivity.medium);
      final read = QuestionPrefs.read(prefs.encode());
      expect(read.favorites, {40});
      expect(read.skipped, {5});
      expect(read.off, {QuestionCategory.money});
      expect(read.max, Sensitivity.medium);
      final junk = QuestionPrefs.read({
        'off': ['nope', 3],
        'max': 'extreme',
        'favorites': [-1, 'x', 999999, 2],
      });
      expect(junk.off, isEmpty);
      expect(junk.max, Sensitivity.deep);
      expect(junk.favorites, {2});
      expect(QuestionPrefs.read(null).favorites, isEmpty);
    });

    test('the local day follows the device clock in the shared format', () {
      final now = DateTime(2026, 12, 31, 23, 59);
      expect(localQuestionDay(now), '2026-12-31');
      expect(localQuestionDay(now), matches(RegExp(r'^\d{4}-\d{2}-\d{2}$')));
    });
  });
}
