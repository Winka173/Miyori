import 'dart:convert';

import 'package:timezone/data/latest.dart' as zones;
import 'package:timezone/timezone.dart' as tz;
import 'package:uuid/enums.dart';

import 'domain.dart';

const calendarRepeat = ['None', 'Weekly', 'Monthly', 'Yearly'];
const occurrenceFields = [
  'title',
  'date',
  'time',
  'endTime',
  'endDays',
  'timezone',
  'location',
  'body',
  'notes',
];

void initializeCalendarZones() {
  if (!tz.timeZoneDatabase.isInitialized) zones.initializeTimeZones();
}

List<String> calendarZoneNames() {
  initializeCalendarZones();
  return {'UTC', ...tz.timeZoneDatabase.locations.keys}.toList()..sort();
}

int? calendarClockMinutes(String value) {
  final match = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(value.trim());
  if (match == null) return null;
  final hour = int.parse(match[1]!), minute = int.parse(match[2]!);
  return hour < 24 && minute < 60 ? hour * 60 + minute : null;
}

String calendarClock(int minutes) =>
    '${(minutes ~/ 60).toString().padLeft(2, '0')}:${(minutes % 60).toString().padLeft(2, '0')}';

tz.Location? _calendarZone(String name) {
  if (name.isEmpty) return null;
  if (name == 'UTC') return tz.UTC;
  initializeCalendarZones();
  return tz.timeZoneDatabase.locations[name];
}

DateTime _zonedTime(tz.Location location, DateTime day, int minutes) {
  final civilTime = DateTime.utc(
    day.year,
    day.month,
    day.day,
    minutes ~/ 60,
    minutes % 60,
  );
  DateTime? first;
  for (final offset in location.zones.map((zone) => zone.offset).toSet()) {
    final candidate = civilTime.subtract(offset);
    if (location.timeZone(candidate.millisecondsSinceEpoch).offset == offset &&
        (first == null || candidate.isBefore(first))) {
      first = candidate;
    }
  }
  // Future recurrences can fall in a spring clock gap. Resolve them using
  // the bundled tz rules. An explicitly entered gap is rejected by the editor.
  return first ??
      tz.TZDateTime(
        location,
        day.year,
        day.month,
        day.day,
        minutes ~/ 60,
        minutes % 60,
      ).toUtc();
}

DateTime calendarInstant(DateTime day, int minutes, String zoneName) {
  final zone = _calendarZone(zoneName);
  if (zone == null) {
    throw const FormatException('Choose a time zone from the list.');
  }
  final instant = _zonedTime(zone, day, minutes);
  final local = tz.TZDateTime.from(instant, zone);
  if (dayKey(local) != dayKey(day) ||
      local.hour * 60 + local.minute != minutes) {
    throw const FormatException(
      'This time falls in a daylight-saving gap. Choose another time.',
    );
  }
  return instant;
}

Json normalizeEventTiming(Json fields) {
  final start = parseCalendarDay(fields['date']);
  final endText = fields['endDate'] as String? ?? '';
  final end = endText.isEmpty ? start : parseCalendarDay(endText);
  if (start == null || end == null || end.isBefore(start)) {
    throw const FormatException(
      'Choose an end date on or after the start date.',
    );
  }
  final updated = {...fields}..remove('endDate');
  updated['endDays'] = '${end.difference(start).inDays}';
  if (updated.remove('timeMode') == 'All day') {
    return {...updated, 'time': '', 'endTime': '', 'timezone': ''};
  }
  final startMinutes = calendarClockMinutes(fields['time'] as String? ?? '');
  final endTime = fields['endTime'] as String? ?? '';
  final endMinutes = calendarClockMinutes(endTime);
  final zoneName = fields['timezone'] as String? ?? '';
  final zone = _calendarZone(zoneName);
  if (startMinutes == null || (endTime.isNotEmpty && endMinutes == null)) {
    throw const FormatException('Choose a start time and a valid end time.');
  }
  if (end.isAfter(start) && endMinutes == null) {
    throw const FormatException(
      'Choose an end time for a timed event that spans several days.',
    );
  }
  if (zoneName.isNotEmpty && zone == null) {
    throw const FormatException('Choose a time zone from the list.');
  }
  DateTime checkedTime(DateTime day, int minutes) {
    if (zone == null) {
      return DateTime.utc(
        day.year,
        day.month,
        day.day,
        minutes ~/ 60,
        minutes % 60,
      );
    }
    return calendarInstant(day, minutes, zone.name);
  }

  final first = checkedTime(start, startMinutes);
  if (endMinutes != null && !checkedTime(end, endMinutes).isAfter(first)) {
    throw const FormatException('The end time must be after the start time.');
  }
  return {
    ...updated,
    'time': calendarClock(startMinutes),
    'endTime': endMinutes == null ? '' : calendarClock(endMinutes),
    'timezone': zoneName,
  };
}

DateTime? parseCalendarDay(Object? value) {
  if (value is! String || value.length != 10) return null;
  final date = DateTime.tryParse(value);
  return date != null && dayKey(date) == value ? civil(date) : null;
}

String eventRepeat(Entry event) {
  final value = event.data['repeat'];
  return calendarRepeat.contains(value) ? value as String : 'None';
}

class CalendarOccurrence {
  const CalendarOccurrence(this.event, this.original, this.day, this.override);

  final Entry event;
  final DateTime original, day;
  final Map<String, Object?> override;

  String get key => dayKey(original);
  String get title => value('title');
  String get timeZone => value('timezone');
  bool get allDay => value('time').trim().isEmpty;
  DateTime get endDay => day.add(Duration(days: _daySpan(value('endDays'))));
  DateTime get lastDay =>
      !allDay && value('endTime') == '00:00' && endDay.isAfter(day)
      ? endDay.subtract(const Duration(days: 1))
      : endDay;

  DateTime reminderOn(DateTime date) {
    final zone = _calendarZone(timeZone);
    final minutes = calendarClockMinutes(value('reminderTime')) ?? 9 * 60;
    return zone == null
        ? DateTime(date.year, date.month, date.day, minutes ~/ 60, minutes % 60)
        : _zonedTime(zone, date, minutes).toLocal();
  }

  String? get clock {
    final minutes = calendarClockMinutes(value('time'));
    return minutes == null ? null : calendarClock(minutes).replaceAll(':', '');
  }

  String value(String field) => switch (override[field] ?? event.data[field]) {
    final String text => text,
    _ => '',
  };
}

int _daySpan(Object? value) =>
    (int.tryParse('$value') ?? 0).clamp(0, 365 * 301);

String eventEndDate(Entry event) {
  final start = parseCalendarDay(event.date);
  final span = _daySpan(event.data['endDays']);
  return start == null || span == 0
      ? ''
      : dayKey(start.add(Duration(days: span)));
}

Map<String, Object?> eventExceptions(Entry event) =>
    switch (event.data['exceptions']) {
      final Map<String, Object?> value => value,
      _ => const {},
    };

CalendarOccurrence? eventOccurrence(Entry event, String original) {
  final anchor = parseCalendarDay(event.date),
      slot = parseCalendarDay(original);
  if (event.deleted ||
      anchor == null ||
      slot == null ||
      occurrences(anchor, eventRepeat(event), slot, slot).isEmpty) {
    return null;
  }
  final rule = eventExceptions(event)[original];
  final patch = rule is Map<String, Object?> ? rule : const <String, Object?>{};
  if (patch['cancelled'] == true) return null;
  return CalendarOccurrence(
    event,
    slot,
    parseCalendarDay(patch['date']) ?? slot,
    patch,
  );
}

List<CalendarOccurrence> calendarOccurrences(
  Iterable<Entry> events,
  DateTime from,
  DateTime to, {
  bool includeOverlaps = false,
}) {
  final start = civil(from), end = civil(to);
  final results = <CalendarOccurrence>[];
  for (final event in events) {
    final anchor = parseCalendarDay(event.date);
    if (anchor == null || event.deleted) continue;
    final earliest = includeOverlaps
        ? start.subtract(Duration(days: _daySpan(event.data['endDays'])))
        : start;
    final keys = {
      for (final date in occurrences(anchor, eventRepeat(event), earliest, end))
        dayKey(date),
      for (final exception in eventExceptions(event).entries)
        if (exception.value case final Map<String, Object?> fields
            when fields.containsKey('date') ||
                includeOverlaps && fields.containsKey('endDays'))
          exception.key,
    };
    for (final key in keys) {
      final slot = eventOccurrence(event, key);
      if (slot != null &&
          !slot.day.isAfter(end) &&
          !(includeOverlaps ? slot.lastDay : slot.day).isBefore(start)) {
        results.add(slot);
      }
    }
  }
  return results..sort((a, b) {
    final date = a.day.compareTo(b.day);
    if (date != 0) return date;
    final time = (a.clock ?? '').compareTo(b.clock ?? '');
    if (time != 0) return time;
    final event = a.event.id.compareTo(b.event.id);
    return event == 0 ? a.key.compareTo(b.key) : event;
  });
}

Json occurrencePatch(CalendarOccurrence slot, Json fields) => {
  for (final field in occurrenceFields)
    if (fields[field] case final String value
        when value !=
            (field == 'date'
                ? slot.key
                : slot.event.data[field] ?? (field == 'endDays' ? '0' : '')))
      field: value,
};

String exportOccurrence(CalendarOccurrence slot, DateTime stamp) {
  String day(DateTime value) => dayKey(value).replaceAll('-', '');
  String escape(String value) => value
      .replaceAll(r'\', r'\\')
      .replaceAll(RegExp(r'\r\n?|\n'), r'\n')
      .replaceAll(';', r'\;')
      .replaceAll(',', r'\,');
  final utc = stamp
      .toUtc()
      .toIso8601String()
      .split('.')
      .first
      .replaceAll(RegExp(r'[-:]'), '');
  final start = day(slot.day);
  final startMinutes = calendarClockMinutes(slot.value('time'));
  if (startMinutes == null && !slot.allDay) {
    throw const FormatException(
      'Use a local time such as 19:30, or leave the time blank for an all-day event.',
    );
  }
  final description = [
    slot.value('body'),
    slot.value('notes'),
  ].where((e) => e.isNotEmpty).join('\n\n');
  final uid = uuid.v5(
    Namespace.url.value,
    'miyori-calendar:${slot.event.id}/${slot.key}',
  );
  final zone = _calendarZone(slot.timeZone);
  if (startMinutes != null && slot.timeZone.isNotEmpty && zone == null) {
    throw const FormatException('The event time zone is unavailable.');
  }
  DateTime instant(DateTime date, int minute) => zone == null
      ? DateTime.utc(date.year, date.month, date.day, minute ~/ 60, minute % 60)
      : _zonedTime(zone, date, minute);
  String dateTimeLine(String key, DateTime date) {
    final value = date
        .toIso8601String()
        .split('.')
        .first
        .replaceAll(RegExp(r'[-:]'), '');
    return '$key:$value${zone == null ? '' : 'Z'}';
  }

  final endMinutes = calendarClockMinutes(slot.value('endTime'));
  final begins = startMinutes == null ? null : instant(slot.day, startMinutes);
  DateTime? ends;
  if (startMinutes != null && endMinutes != null) {
    final startTime = begins!;
    ends = instant(slot.endDay, endMinutes);
    if (!ends.isAfter(startTime)) {
      final duration =
          slot.endDay.difference(slot.day).inDays * 1440 +
          endMinutes -
          startMinutes;
      if (duration <= 0) {
        throw const FormatException(
          'The end time must be after the start time.',
        );
      }
      // A recurring start can fall inside a clock gap. Keep its scheduled duration.
      ends = startTime.add(Duration(minutes: duration));
    }
  }
  final lines = [
    'BEGIN:VCALENDAR',
    'VERSION:2.0',
    'PRODID:-//Miyori//Couple Calendar//EN',
    'BEGIN:VEVENT',
    'UID:$uid',
    'DTSTAMP:${utc}Z',
    if (begins == null) ...[
      'DTSTART;VALUE=DATE:$start',
      'DTEND;VALUE=DATE:${day(slot.endDay.add(const Duration(days: 1)))}',
    ] else ...[
      dateTimeLine('DTSTART', begins),
      if (ends != null) dateTimeLine('DTEND', ends),
    ],
    'SUMMARY:${escape(slot.title)}',
    if (slot.value('location').isNotEmpty)
      'LOCATION:${escape(slot.value('location'))}',
    if (description.isNotEmpty) 'DESCRIPTION:${escape(description)}',
    'END:VEVENT',
    'END:VCALENDAR',
  ];
  final folded = StringBuffer();
  for (final line in lines) {
    var length = 0;
    for (final point in line.runes) {
      final character = String.fromCharCode(point);
      final bytes = utf8.encode(character).length;
      if (length + bytes > 75) {
        folded.write('\r\n ');
        length = 1;
      }
      folded.write(character);
      length += bytes;
    }
    folded.write('\r\n');
  }
  return folded.toString();
}
