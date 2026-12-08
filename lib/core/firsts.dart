import 'calendar.dart';
import 'domain.dart';

const firstMomentKind = 'first_moment';
const firstSources = {'milestone', 'memory', 'journal'};

enum FirstMomentType {
  meeting('First meeting'),
  date('First date'),
  trip('First trip'),
  custom('An important first');

  const FirstMomentType(this.label);
  final String label;

  static FirstMomentType? parse(Object? value) =>
      values.where((type) => type.name == value).firstOrNull;
}

final _id = RegExp(r'^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$');

bool validFirstMoment(Json data, {bool cloud = false}) {
  final title = data['title'];
  final body = data['body'];
  final date = parseCalendarDay(data['date']);
  final type = FirstMomentType.parse(data['firstType']);
  if (title is! String ||
      title.trim().isEmpty ||
      title.runes.length > 140 ||
      body is! String ||
      body.runes.length > 2500 ||
      date == null ||
      date.year < 1900 ||
      date.year > 2200 ||
      type == null) {
    return false;
  }
  const base = {'title', 'body', 'date', 'firstType'};
  if (cloud) return data.keys.every(base.contains);

  final source = data['source'];
  final sourceKind = data['sourceKind'];
  final hasSource =
      data.containsKey('source') || data.containsKey('sourceKind');
  if (hasSource &&
      (source is! String ||
          !_id.hasMatch(source) ||
          !firstSources.contains(sourceKind))) {
    return false;
  }
  final attachments = data['media'];
  return data.keys.every({...base, 'source', 'sourceKind', 'media'}.contains) &&
      (attachments == null ||
          attachments is List &&
              attachments.length <= 8 &&
              attachments.every((file) => file is String));
}

Json? firstMomentCloudPayload(Json local) {
  if (!validFirstMoment(local) ||
      local.containsKey('source') ||
      local['media'] is List && (local['media'] as List).isNotEmpty) {
    return null;
  }
  return {...local}..remove('media');
}
