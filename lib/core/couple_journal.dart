import 'domain.dart';
import 'doodle.dart';
import 'storage.dart';
import 'voice.dart';

enum JournalType {
  diary('Diary'),
  moment('Quick Moment'),
  scrapbook('Photo Scrapbook'),
  voice('Voice Diary'),
  mood('Mood Diary'),
  doodle('Doodle');

  const JournalType(this.label);
  final String label;
  static JournalType? parse(Object? value) =>
      values.where((type) => type.name == value).firstOrNull;
}

bool validJournal(Entry entry) {
  final data = entry.data;
  final type = JournalType.parse(data['entryType']);
  final created = data['createdAt'];
  if (type == null ||
      created is! String ||
      DateTime.tryParse(created) == null ||
      data['date'] is! String ||
      entry.title.isEmpty ||
      entry.title.length > 170 ||
      entry.body.length > 12000 ||
      entry.media.length > 8) {
    return false;
  }
  if (type == JournalType.moment &&
      !entry.deleted &&
      entry.media.every(isVideo)) {
    return false;
  }
  // Older voice entries made with the generic editor carry no recording.
  if (type == JournalType.voice &&
      !entry.deleted &&
      (data.containsKey(voiceDurationKey) ||
          data.containsKey(voiceWaveformKey)) &&
      !validVoiceAudio(data)) {
    return false;
  }
  if (type == JournalType.doodle &&
      !entry.deleted &&
      !validDoodle(data, entry.media)) {
    return false;
  }
  for (final key in ['tags', 'place', 'weather', 'mood', 'timeZone']) {
    final value = data[key];
    if (value != null && (value is! String || value.length > 512)) return false;
  }
  return data['archived'] == null || data['archived'] is bool;
}

/// Device preference holding the last Journal filter.
const journalFilterSetting = 'journalFilter';

/// Moods offered by the Journal editor, in display order.
const journalMoods = [
  'Happy',
  'Loved',
  'Calm',
  'Grateful',
  'Tired',
  'Sad',
  'Anxious',
  'Not sure',
];

final _civilDay = RegExp(r'^\d{4}-\d{2}-\d{2}$');

/// Lower-cased, trimmed tags of a Journal entry.
Set<String> journalTags(Entry entry) => switch (entry.data['tags']) {
  final String tags =>
    tags
        .split(',')
        .map((tag) => tag.trim().toLowerCase())
        .where((tag) => tag.isNotEmpty && tag.length <= 40)
        .take(24)
        .toSet(),
  _ => const {},
};

/// Distinct tags across [entries], sorted, at most [limit].
List<String> journalTagsIn(Iterable<Entry> entries, {int limit = 40}) =>
    (entries.expand(journalTags).toSet().toList()..sort()).take(limit).toList();

/// Distinct moods across [entries], in editor order then alphabetical.
List<String> journalMoodsIn(Iterable<Entry> entries) {
  final found = {
    for (final entry in entries)
      if (entry.data['mood'] case final String mood
          when mood.trim().isNotEmpty && mood != 'None')
        mood,
  };
  return [
    ...journalMoods.where(found.contains),
    ...(found.difference(journalMoods.toSet()).toList()..sort()).take(16),
  ];
}

/// The combined Journal filter. Search text is not part of it.
class JournalFilter {
  const JournalFilter({
    this.types = const {},
    this.moods = const {},
    this.tags = const {},
    this.author = 'Everyone',
    this.favorites = false,
    this.photos = false,
    this.private = false,
    this.from,
    this.to,
  });

  final Set<JournalType> types;
  final Set<String> moods, tags;

  /// `Everyone`, `Mine` or `Partner`.
  final String author;
  final bool favorites, photos, private;

  /// Inclusive civil-day bounds.
  final String? from, to;

  static const authors = ['Everyone', 'Mine', 'Partner'];

  bool get isEmpty => activeCount == 0;

  int get activeCount =>
      types.length +
      moods.length +
      tags.length +
      (author == 'Everyone' ? 0 : 1) +
      (favorites ? 1 : 0) +
      (photos ? 1 : 0) +
      (private ? 1 : 0) +
      (from != null || to != null ? 1 : 0);

  bool matches(Entry entry, {required String me, bool favorite = false}) {
    if (types.isNotEmpty &&
        !types.any((type) => type.name == entry.data['entryType'])) {
      return false;
    }
    if (moods.isNotEmpty && !moods.contains(entry.data['mood'])) return false;
    if (tags.isNotEmpty && !journalTags(entry).any(tags.contains)) {
      return false;
    }
    if (author != 'Everyone' && (author == 'Mine') != (entry.owner == me)) {
      return false;
    }
    if (favorites && !favorite) return false;
    if (photos && !entry.media.any((name) => !isVideo(name))) {
      return false;
    }
    if (private && !entry.isPrivate) return false;
    if (from != null && entry.date.compareTo(from!) < 0) return false;
    if (to != null && entry.date.compareTo(to!) > 0) return false;
    return true;
  }

  JournalFilter copyWith({
    Set<JournalType>? types,
    Set<String>? moods,
    Set<String>? tags,
    String? author,
    bool? favorites,
    bool? photos,
    bool? private,
    String? from,
    String? to,
    bool clearDates = false,
  }) => JournalFilter(
    types: types ?? this.types,
    moods: moods ?? this.moods,
    tags: tags ?? this.tags,
    author: author ?? this.author,
    favorites: favorites ?? this.favorites,
    photos: photos ?? this.photos,
    private: private ?? this.private,
    from: clearDates ? null : from ?? this.from,
    to: clearDates ? null : to ?? this.to,
  );

  Json toJson() => {
    if (types.isNotEmpty) 'types': [for (final type in types) type.name],
    if (moods.isNotEmpty) 'moods': moods.toList(),
    if (tags.isNotEmpty) 'tags': tags.toList(),
    if (author != 'Everyone') 'author': author,
    if (favorites) 'favorites': true,
    if (photos) 'photos': true,
    if (private) 'private': true,
    'from': ?from,
    'to': ?to,
  };

  /// Reads a stored filter, dropping anything malformed or oversized.
  factory JournalFilter.fromJson(Object? value) {
    if (value is! Map) return const JournalFilter();
    Set<String> strings(Object? list, {int length = 40}) => list is List
        ? list
              .whereType<String>()
              .where((item) => item.isNotEmpty && item.length <= length)
              .take(24)
              .toSet()
        : const {};
    String? day(Object? text) =>
        text is String && _civilDay.hasMatch(text) ? text : null;
    final author = value['author'];
    var from = day(value['from']), to = day(value['to']);
    if (from != null && to != null && from.compareTo(to) > 0) {
      (from, to) = (to, from);
    }
    return JournalFilter(
      types: {
        for (final name in strings(value['types'])) ?JournalType.parse(name),
      },
      moods: strings(value['moods']),
      tags: strings(value['tags']).map((tag) => tag.toLowerCase()).toSet(),
      author: authors.contains(author) ? author as String : 'Everyone',
      favorites: value['favorites'] == true,
      photos: value['photos'] == true,
      private: value['private'] == true,
      from: from,
      to: to,
    );
  }
}
