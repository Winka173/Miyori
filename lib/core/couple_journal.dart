import 'domain.dart';
import 'storage.dart';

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
  if (type == JournalType.doodle && !entry.deleted) {
    final paper = data['paper'], strokes = data['strokes'];
    if (paper is! int ||
        paper < 0 ||
        paper > 3 ||
        strokes is! List ||
        strokes.isEmpty ||
        strokes.length > 72 ||
        entry.media.length != 1) {
      return false;
    }
    for (final stroke in strokes) {
      if (stroke is! Map) return false;
      final width = stroke['width'],
          color = stroke['color'],
          points = stroke['points'];
      if (width is! num ||
          !width.isFinite ||
          width <= 0 ||
          width > .12 ||
          color != null && (color is! int || color < 0 || color > 0xffffffff) ||
          points is! List ||
          points.isEmpty ||
          points.length > 280 ||
          points.any(
            (point) =>
                point is! List ||
                point.length != 2 ||
                point.any(
                  (axis) =>
                      axis is! num || !axis.isFinite || axis < 0 || axis > 1,
                ),
          )) {
        return false;
      }
    }
  }
  for (final key in ['tags', 'place', 'weather', 'mood', 'timeZone']) {
    final value = data[key];
    if (value != null && (value is! String || value.length > 512)) return false;
  }
  return data['archived'] == null || data['archived'] is bool;
}
