import 'calendar.dart';
import 'domain.dart';

const passportKind = 'passport';
const passportSources = {'journal', 'memory'};

enum PassportStamp {
  sunrise('Sunrise stamp'),
  mountain('Mountain stamp'),
  blossom('Blossom stamp'),
  arch('City arch stamp');

  const PassportStamp(this.label);
  final String label;
  static PassportStamp? parse(Object? value) =>
      values.where((stamp) => stamp.label == value).firstOrNull;
}

final _recordId = RegExp(r'^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$');

bool validPassport(Json data, {bool cloud = false}) {
  final date = parseCalendarDay(data['date']);
  final stamp = PassportStamp.parse(data['stamp']);
  const fields = {'title', 'country', 'city', 'date', 'body', 'stamp'};
  if (date == null || date.year < 1900 || date.year > 2200 || stamp == null) {
    return false;
  }
  for (final key in ['title', 'country', 'city', 'body']) {
    final value = data[key];
    if (value is! String ||
        value.runes.length > (key == 'body' ? 1800 : 120) ||
        key != 'body' && value.trim().isEmpty) {
      return false;
    }
  }
  if (cloud) return data.keys.every(fields.contains);
  final id = data['source'];
  if ((id != null || data['sourceKind'] != null) &&
      (id is! String ||
          !_recordId.hasMatch(id) ||
          !passportSources.contains(data['sourceKind']))) {
    return false;
  }
  final media = data['media'];
  return data.keys.every(
        {...fields, 'media', 'source', 'sourceKind'}.contains,
      ) &&
      (media == null ||
          media is List &&
              media.length <= 8 &&
              media.every((item) => item is String));
}

Json? passportCloudPayload(Json data) {
  if (!validPassport(data) ||
      data['source'] != null ||
      data['media'] is List && (data['media'] as List).isNotEmpty) {
    return null;
  }
  return {...data}..remove('media');
}
