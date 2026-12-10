/// The bundled, bilingual Question of the Day library.
///
/// Every question has a stable integer [Question.id]. Ids are contiguous from
/// zero so the cloud catalog can address them directly: catalog version 1
/// covers ids 0 to 30 (the original prompts, in their original order) and
/// catalog version 2 covers the whole bank. Never renumber, reorder or remove
/// a question. Append new ones at the end and add a catalog version.
library;

import 'domain.dart';

part 'question_bank_everyday.dart';
part 'question_bank_memories.dart';
part 'question_bank_dreams.dart';
part 'question_bank_fun.dart';
part 'question_bank_deep.dart';
part 'question_bank_gratitude.dart';
part 'question_bank_love_languages.dart';
part 'question_bank_travel.dart';
part 'question_bank_home.dart';
part 'question_bank_food.dart';
part 'question_bank_growth.dart';
part 'question_bank_romance.dart';
part 'question_bank_family.dart';
part 'question_bank_money.dart';
part 'question_bank_would_you_rather.dart';
part 'question_bank_long_distance.dart';

enum QuestionCategory {
  everyday('Everyday'),
  memories('Memories'),
  dreams('Dreams & future'),
  fun('Fun & silly'),
  deep('Deep talk'),
  gratitude('Gratitude'),
  loveLanguages('Love languages'),
  travel('Travel'),
  home('Home & habits'),
  food('Food'),
  growth('Growing together'),
  romance('Romance'),
  family('Family & friends'),
  money('Money & plans'),
  wouldYouRather('Would you rather'),
  longDistance('Long distance');

  const QuestionCategory(this.label);

  /// English UI label. Vietnamese lives in `vi_labels.dart`.
  final String label;
}

/// How much openness a question asks for. Ordered from lightest to deepest.
enum Sensitivity {
  light('Easy'),
  medium('Thoughtful'),
  deep('Deep');

  const Sensitivity(this.label);
  final String label;
}

const _l = Sensitivity.light, _m = Sensitivity.medium, _d = Sensitivity.deep;

class Question {
  const Question(this.id, this.category, this.sensitivity, this.en, this.vi);

  final int id;
  final QuestionCategory category;
  final Sensitivity sensitivity;
  final String en, vi;

  String text(bool vietnamese) => vietnamese ? vi : en;
}

/// The 31 original prompts. Cloud catalog version 1 indexes these by position,
/// so their ids, order and English text must never change.
const _legacy = <Question>[
  Question(
    0,
    QuestionCategory.everyday,
    _l,
    'What small thing made you think of us today?',
    'Hôm nay có điều nhỏ nào làm bạn nghĩ đến hai ta?',
  ),
  Question(
    1,
    QuestionCategory.memories,
    _l,
    'If we could keep one sound from our time together, what would it be?',
    'Nếu giữ lại một âm thanh từ những ngày bên nhau, bạn sẽ chọn âm thanh nào?',
  ),
  Question(
    2,
    QuestionCategory.everyday,
    _l,
    'What is an ordinary moment with me that you never get tired of?',
    'Khoảnh khắc bình thường nào bên mình mà bạn chẳng bao giờ thấy chán?',
  ),
  Question(
    3,
    QuestionCategory.home,
    _m,
    'What place feels a little more like home when we are there together?',
    'Có nơi nào khi hai ta cùng đến lại thấy thân thuộc như ở nhà?',
  ),
  Question(
    4,
    QuestionCategory.home,
    _l,
    'How would you set up a slow Sunday for the two of us?',
    'Bạn muốn hai ta tận hưởng một Chủ nhật thong thả như thế nào?',
  ),
  Question(
    5,
    QuestionCategory.fun,
    _l,
    'What would you send me if you could mail a smell?',
    'Nếu gửi được một mùi hương qua bưu điện, bạn sẽ gửi mình mùi gì?',
  ),
  Question(
    6,
    QuestionCategory.deep,
    _m,
    'When did you last feel especially understood by me?',
    'Gần đây nhất, khi nào bạn thấy mình thật sự hiểu bạn?',
  ),
  Question(
    7,
    QuestionCategory.growth,
    _l,
    'What is something you would like to get better at together?',
    'Bạn muốn hai ta cùng giỏi hơn ở việc gì?',
  ),
  Question(
    8,
    QuestionCategory.memories,
    _l,
    'If we made a postcard from this week, what would be on the front?',
    'Nếu làm một tấm bưu thiếp về tuần này, bạn sẽ đặt hình gì lên mặt trước?',
  ),
  Question(
    9,
    QuestionCategory.travel,
    _l,
    'What snack belongs in our emergency bag for long trips?',
    'Món ăn vặt nào nhất định phải có trong túi đồ cho chuyến đi xa của hai ta?',
  ),
  Question(
    10,
    QuestionCategory.gratitude,
    _l,
    'What is a small favor from me that stayed with you?',
    'Việc nhỏ nào mình làm cho bạn mà bạn vẫn nhớ?',
  ),
  Question(
    11,
    QuestionCategory.everyday,
    _l,
    'What is one thing we can make more time for this month?',
    'Tháng này, hai ta có thể dành thêm thời gian cho điều gì?',
  ),
  Question(
    12,
    QuestionCategory.fun,
    _l,
    'What would we put on the first track of a playlist for this season?',
    'Bài nào nên mở đầu danh sách nhạc của hai ta mùa này?',
  ),
  Question(
    13,
    QuestionCategory.dreams,
    _l,
    'Which picture have we never taken that you want to take together?',
    'Có tấm ảnh nào bạn muốn hai ta chụp chung mà vẫn chưa chụp?',
  ),
  Question(
    14,
    QuestionCategory.memories,
    _l,
    'What detail about our first few conversations do you remember?',
    'Bạn nhớ nhất chi tiết nào trong những lần đầu hai ta trò chuyện?',
  ),
  Question(
    15,
    QuestionCategory.loveLanguages,
    _l,
    'What is an easy way I could make your next busy day better?',
    'Mình có thể làm điều gì thật đơn giản để ngày bận rộn tới của bạn nhẹ nhàng hơn?',
  ),
  Question(
    16,
    QuestionCategory.dreams,
    _m,
    'If our future selves left us a note tonight, what would it say?',
    'Nếu hai ta của tương lai để lại một mẩu giấy tối nay, trên đó sẽ viết gì?',
  ),
  Question(
    17,
    QuestionCategory.fun,
    _l,
    'Which of our inside jokes still makes you laugh at the wrong time?',
    'Câu đùa riêng nào của hai ta vẫn khiến bạn bật cười sai lúc?',
  ),
  Question(
    18,
    QuestionCategory.travel,
    _l,
    'What is a place nearby you would like to see with me?',
    'Có chỗ nào gần đây mà bạn muốn đi cùng mình?',
  ),
  Question(
    19,
    QuestionCategory.home,
    _l,
    'What little habit have we picked up from each other?',
    'Hai ta đã vô tình học được thói quen nhỏ nào của nhau?',
  ),
  Question(
    20,
    QuestionCategory.gratitude,
    _l,
    'What would you like to celebrate that we almost overlooked?',
    'Có điều gì suýt bị bỏ qua mà bạn muốn hai ta ăn mừng?',
  ),
  Question(
    21,
    QuestionCategory.food,
    _l,
    'What would the two of us make for someone coming over for dinner?',
    'Nếu có khách đến ăn tối, hai ta sẽ cùng làm món gì?',
  ),
  Question(
    22,
    QuestionCategory.everyday,
    _l,
    'What small part of your day would you like to share with me more often?',
    'Bạn muốn kể cho mình nghe phần nhỏ nào trong ngày của bạn thường xuyên hơn?',
  ),
  Question(
    23,
    QuestionCategory.memories,
    _l,
    'Which moment from the last year would you put in a tiny frame?',
    'Nếu có một khung ảnh bé xíu, bạn sẽ đặt khoảnh khắc nào của năm qua vào đó?',
  ),
  Question(
    24,
    QuestionCategory.growth,
    _m,
    'What is a question you would like us to ask each other again next year?',
    'Năm sau, bạn muốn hai ta hỏi lại nhau câu gì?',
  ),
  Question(
    25,
    QuestionCategory.romance,
    _l,
    'What would be a lovely surprise on a day with no plans?',
    'Trong một ngày chưa có kế hoạch, điều bất ngờ nào sẽ làm bạn vui?',
  ),
  Question(
    26,
    QuestionCategory.deep,
    _m,
    'What do you notice about me that I probably do not notice about myself?',
    'Bạn để ý điều gì ở mình mà có lẽ chính mình chưa nhận ra?',
  ),
  Question(
    27,
    QuestionCategory.home,
    _l,
    'What is one thing we could make together this weekend?',
    'Cuối tuần này hai ta có thể làm một thứ gì cùng nhau?',
  ),
  Question(
    28,
    QuestionCategory.everyday,
    _l,
    'What are you looking forward to in our next conversation?',
    'Bạn mong điều gì ở lần trò chuyện tới của hai ta?',
  ),
  Question(
    29,
    QuestionCategory.travel,
    _l,
    'If we could bring something from a past trip into our home, what would it be?',
    'Nếu đem một thứ từ chuyến đi cũ về nhà, bạn sẽ chọn gì?',
  ),
  Question(
    30,
    QuestionCategory.romance,
    _l,
    'What do you like about the way we say goodbye?',
    'Bạn thích điều gì trong cách hai ta chào tạm biệt?',
  ),
];

/// Every bundled question, ordered by id (the list index equals the id).
const questionBank = <Question>[
  ..._legacy,
  ..._everyday,
  ..._memories,
  ..._dreams,
  ..._fun,
  ..._deep,
  ..._gratitude,
  ..._loveLanguages,
  ..._travel,
  ..._home,
  ..._food,
  ..._growth,
  ..._romance,
  ..._family,
  ..._money,
  ..._wouldYouRather,
  ..._longDistance,
];

/// Catalog version 1: the original 31 prompts.
const legacyCatalogSize = 31;

/// The newest catalog version this client understands.
const questionCatalog = 2;

Question? questionById(int id) =>
    id >= 0 && id < questionBank.length ? questionBank[id] : null;

/// The prompt a cloud catalog assigns to [id], or null when it is unknown.
Question? catalogQuestion(int catalog, int id) => switch (catalog) {
  1 when id >= 0 && id < legacyCatalogSize => questionBank[id],
  2 => questionById(id),
  _ => null,
};

/// The first civil day of the question calendar. Day offsets count from here.
final questionEpoch = DateTime.utc(2026, 12, 1);

int _dayIndex(String day) =>
    civil(DateTime.parse(day)).difference(questionEpoch).inDays;

// Constants shared with `miyori_cloud.question_prompt_v2` in
// supabase/migrations/202612100023_miyori_v3_question_catalog.sql.
const _cloudStride = 389, _cloudCycleShift = 97;

/// The catalog version 2 prompt the cloud assigns to [day]. Mirrors the SQL
/// function so drafts for unassigned days show the same question.
int cloudPromptForDay(String day, [int size = 0]) {
  final n = size == 0 ? questionBank.length : size;
  final k = _dayIndex(day);
  final r = k % n;
  final cycle = (k - r) ~/ n;
  return (r * _cloudStride + cycle * _cloudCycleShift) % n;
}

/// The user's local choices for the daily question.
class QuestionPrefs {
  const QuestionPrefs({
    this.off = const {},
    this.max = Sensitivity.deep,
    this.favorites = const {},
    this.skipped = const {},
  });

  factory QuestionPrefs.read(Object? raw) {
    if (raw is! Map) return const QuestionPrefs();
    Set<int> ids(Object? value) => {
      if (value is List)
        for (final item in value)
          if (item is int && questionById(item) != null) item,
    };
    return QuestionPrefs(
      off: {
        if (raw['off'] case final List names)
          for (final value in QuestionCategory.values)
            if (names.contains(value.name)) value,
      },
      max:
          Sensitivity.values
              .where((value) => value.name == raw['max'])
              .firstOrNull ??
          Sensitivity.deep,
      favorites: ids(raw['favorites']),
      skipped: ids(raw['skipped']),
    );
  }

  /// Categories turned off.
  final Set<QuestionCategory> off;

  /// The deepest sensitivity that may be offered.
  final Sensitivity max;
  final Set<int> favorites;

  /// Questions skipped from the daily slot. They are not offered again until
  /// every other eligible question has been skipped.
  final Set<int> skipped;

  bool allows(Question question) =>
      !off.contains(question.category) &&
      question.sensitivity.index <= max.index;

  QuestionPrefs copyWith({
    Set<QuestionCategory>? off,
    Sensitivity? max,
    Set<int>? favorites,
    Set<int>? skipped,
  }) => QuestionPrefs(
    off: off ?? this.off,
    max: max ?? this.max,
    favorites: favorites ?? this.favorites,
    skipped: skipped ?? this.skipped,
  );

  QuestionPrefs toggleFavorite(int id) => copyWith(
    favorites: favorites.contains(id)
        ? ({...favorites}..remove(id))
        : {...favorites, id},
  );

  QuestionPrefs skip(int id) => copyWith(skipped: {...skipped, id});

  Json encode() => {
    'off': [for (final category in off) category.name],
    'max': max.name,
    'favorites': favorites.toList()..sort(),
    'skipped': skipped.toList()..sort(),
  };
}

const _shuffleSeed = 0x4D69796F;

/// A small, platform-independent PRNG (mulberry32) so shuffles never depend
/// on the Dart runtime's `Random` implementation.
class _Mulberry {
  _Mulberry(int seed) : _state = seed & 0xFFFFFFFF;
  int _state;

  int next(int bound) {
    _state = (_state + 0x6D2B79F5) & 0xFFFFFFFF;
    var t = _state;
    t = _imul(t ^ (t >> 15), t | 1);
    t ^= (t + _imul(t ^ (t >> 7), t | 61)) & 0xFFFFFFFF;
    t = (t ^ (t >> 14)) & 0xFFFFFFFF;
    return t % bound;
  }

  static int _imul(int a, int b) =>
      ((a & 0xFFFFFFFF) * (b & 0xFFFFFFFF)) & 0xFFFFFFFF;
}

final _cycles = <int, List<int>>{};

/// The whole bank in the deterministic order of shuffle [cycle].
List<int> questionCycle(int cycle) => _cycles.putIfAbsent(cycle, () {
  if (_cycles.length > 64) _cycles.clear();
  final order = [for (var id = 0; id < questionBank.length; id++) id];
  final random = _Mulberry(_shuffleSeed ^ (cycle * 0x9E3779B1));
  for (var i = order.length - 1; i > 0; i--) {
    final j = random.next(i + 1);
    final swap = order[i];
    order[i] = order[j];
    order[j] = swap;
  }
  return order;
});

/// The local daily question for the civil [day] (`YYYY-MM-DD`).
///
/// The days walk through a seeded shuffle of the bank, one question each, so
/// nothing repeats until every eligible question has had its day; then a new
/// shuffle starts. Filtered and skipped questions are left out of the walk,
/// which makes a skip reveal the next eligible question.
Question dailyQuestion(
  String day, [
  QuestionPrefs prefs = const QuestionPrefs(),
]) {
  var eligible = <int>{
    for (final question in questionBank)
      if (prefs.allows(question) && !prefs.skipped.contains(question.id))
        question.id,
  };
  if (eligible.isEmpty) {
    // Everything eligible was skipped: start over with the full selection.
    eligible = {
      for (final question in questionBank)
        if (prefs.allows(question)) question.id,
    };
  }
  if (eligible.isEmpty) eligible = {for (final q in questionBank) q.id};
  var k = _dayIndex(day);
  if (k < 0) k = -k - 1;
  final n = eligible.length;
  final cycle = k ~/ n;
  var position = k % n;
  for (final id in questionCycle(cycle)) {
    if (!eligible.contains(id)) continue;
    if (position == 0) return questionBank[id];
    position--;
  }
  throw StateError('Unreachable: the shuffle covers the whole bank.');
}

/// Library search across both languages, ignoring case and Vietnamese marks.
List<Question> searchQuestions(
  String query, {
  QuestionCategory? category,
  Set<int>? only,
}) {
  final needle = foldQuestionText(query.trim());
  return [
    for (final question in questionBank)
      if ((category == null || question.category == category) &&
          (only == null || only.contains(question.id)) &&
          (needle.isEmpty ||
              foldQuestionText(question.en).contains(needle) ||
              foldQuestionText(question.vi).contains(needle)))
        question,
  ];
}

const _marks = {
  'a': 'àáạảãâầấậẩẫăằắặẳẵ',
  'e': 'èéẹẻẽêềếệểễ',
  'i': 'ìíịỉĩ',
  'o': 'òóọỏõôồốộổỗơờớợởỡ',
  'u': 'ùúụủũưừứựửữ',
  'y': 'ỳýỵỷỹ',
  'd': 'đ',
};

final _fold = {
  for (final entry in _marks.entries)
    for (final rune in entry.value.runes) rune: entry.key,
};

String foldQuestionText(String text) {
  final buffer = StringBuffer();
  for (final rune in text.toLowerCase().runes) {
    buffer.write(_fold[rune] ?? String.fromCharCode(rune));
  }
  return buffer.toString();
}
