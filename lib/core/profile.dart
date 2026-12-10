import 'calendar.dart';
import 'domain.dart';

/// Default relationship title. Older spaces store exactly this string, so it
/// is treated as "not customised" and shown localised.
const defaultSpaceTitle = 'Our little world';
const spaceTitleLimit = 60;

/// Cleans a relationship title. Returns null when it is invalid; an empty
/// input resets to [defaultSpaceTitle].
String? cleanSpaceTitle(Object? value) {
  if (value is! String) return null;
  final title = value.trim().replaceAll(RegExp(r'\s+'), ' ');
  if (title.isEmpty) return defaultSpaceTitle;
  if (title.length > spaceTitleLimit ||
      RegExp(r'[\u0000-\u001f\u007f]').hasMatch(title)) {
    return null;
  }
  return title;
}

bool customSpaceTitle(Entry? space) {
  final title = space?.title.trim() ?? '';
  return title.isNotEmpty && title != defaultSpaceTitle;
}

/// Optional profile fields added after the first release. Both are optional:
/// profiles without them stay valid.
bool validProfileExtras(Json data, {DateTime? today}) {
  final birthday = data['birthday'];
  if (birthday != null && birthday != '') {
    final day = parseCalendarDay(birthday);
    final now = civil(today ?? DateTime.now());
    if (day == null || day.year < 1900 || day.isAfter(now)) return false;
  }
  final zone = data['timeZone'];
  if (zone != null && zone != '') {
    if (zone is! String || !calendarZoneNames().contains(zone)) return false;
  }
  return true;
}

/// Removes empty optional fields so older readers see the same shape.
Json normalizeProfile(Json data) {
  final next = {...data};
  for (final key in ['birthday', 'timeZone']) {
    final value = next[key];
    if (value is String && value.trim().isEmpty) next.remove(key);
  }
  if (!validProfileExtras(next)) {
    throw const FormatException(
      'Check the birthday and time zone. A birthday cannot be in the future.',
    );
  }
  return next;
}
