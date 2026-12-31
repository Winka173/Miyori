import 'calendar.dart';
import 'coupons.dart';
import 'destination.dart';
import 'domain.dart';
import 'event_reminders.dart';
import 'letters_capsules.dart';
import 'memories.dart';
import 'model.dart';
import 'notification_prefs.dart';

enum ReminderCategory {
  anniversary,
  milestone,
  calendar,
  goal,
  checkin,
  letter,
  capsule,
  memories,
  coupon,
}

class DeviceReminder {
  const DeviceReminder(this.key, this.category, this.at, this.destination);
  final String key;
  final ReminderCategory category;
  final DateTime at;
  final AppDestination destination;

  String message({bool vietnamese = false}) => switch ((category, vietnamese)) {
    (ReminderCategory.anniversary, false) => 'An anniversary reminder',
    (ReminderCategory.anniversary, true) => 'Lời nhắc ngày kỷ niệm',
    (ReminderCategory.milestone, false) =>
      'A relationship milestone is coming up',
    (ReminderCategory.milestone, true) => 'Sắp đến một cột mốc của hai ta',
    (ReminderCategory.calendar, false) => 'An event is coming up',
    (ReminderCategory.calendar, true) => 'Sắp đến một sự kiện',
    (ReminderCategory.goal, false) => 'A plan is coming up',
    (ReminderCategory.goal, true) => 'Sắp đến ngày đã hẹn',
    (ReminderCategory.checkin, false) => 'How do you feel today?',
    (ReminderCategory.checkin, true) => 'Hôm nay bạn thấy sao?',
    (ReminderCategory.letter, false) => 'A letter is ready to open',
    (ReminderCategory.letter, true) => 'Đã đến lúc mở thư',
    (ReminderCategory.capsule, false) => 'A capsule is ready to open',
    (ReminderCategory.capsule, true) => 'Đã đến lúc mở hộp thời gian',
    (ReminderCategory.memories, false) => 'A memory from this day',
    (ReminderCategory.memories, true) => 'Một kỷ niệm ngày này năm trước',
    (ReminderCategory.coupon, false) => 'A love coupon expires soon',
    (ReminderCategory.coupon, true) => 'Một phiếu yêu thương sắp hết hạn',
  };
}

class ReminderPreferences {
  ReminderPreferences(Json values)
    : enabled = values['notifications'] == true,
      showCategory = values['notificationPreview'] != 'generic',
      allowed = Set<String>.from(
        values['reminderCategories'] as List? ??
            [
              'anniversary',
              'milestone',
              'calendar',
              'goal',
              'letter',
              'capsule',
            ],
      ),
      checkinMinute = (values['checkinMinute'] as int? ?? 19 * 60).clamp(
        0,
        1439,
      ),
      locked = values['appLock'] == true,
      quiet = values['quietHours'] == true,
      quietStart = (values['quietStart'] as int? ?? 22 * 60).clamp(0, 1439),
      quietEnd = (values['quietEnd'] as int? ?? 8 * 60).clamp(0, 1439);
  final bool enabled, showCategory, quiet, locked;

  /// Whether a notice may name its category. App lock always hides it.
  bool get categoryVisible => showCategory && !locked;
  final Set<String> allowed;
  final int checkinMinute, quietStart, quietEnd;

  DateTime nextAllowed(DateTime at) {
    if (!quiet || quietStart == quietEnd) return at;
    final minute = at.hour * 60 + at.minute;
    final goesPastMidnight = quietStart > quietEnd;
    final blocked = goesPastMidnight
        ? minute >= quietStart || minute < quietEnd
        : minute >= quietStart && minute < quietEnd;
    if (!blocked) return at;
    return DateTime(
      at.year,
      at.month,
      at.day + (goesPastMidnight && minute >= quietStart ? 1 : 0),
      quietEnd ~/ 60,
      quietEnd % 60,
    );
  }
}

int? milestoneReminderLead(World world, Entry milestone) {
  final value = world.preferences['milestoneLead/${milestone.id}'];
  return value is int && value >= 0 && value <= 365 ? value : null;
}

DateTime _morningBefore(DateTime date, int lead) =>
    DateTime(date.year, date.month, date.day - lead, 9);

/// How late Android may post an inexact alarm, with some room.
const reminderGrace = Duration(minutes: 75);

/// The reminders after [now], or after [since] when that is given: a reminder
/// that is due but not posted yet still counts then.
List<DeviceReminder> deviceReminders(
  World world,
  DateTime now, {
  DateTime? since,
}) {
  final after = since ?? now;
  final prefs = ReminderPreferences(world.preferences);
  final space = world.space;
  if (!prefs.enabled || space == null) return [];
  final items = <DeviceReminder>[];
  final notices = NotificationPrefs.fromSettings(world.preferences);
  void add(
    String key,
    ReminderCategory category,
    DateTime at,
    Destination route, [
    Entry? entry,
    String? occurrence,
  ]) {
    if (!prefs.allowed.contains(category.name) ||
        !notices.allows(reminderNoticeCategory(category))) {
      return;
    }
    final scheduled = prefs.nextAllowed(at);
    if (!scheduled.isAfter(after)) return;
    items.add(
      DeviceReminder(
        key,
        category,
        scheduled,
        AppDestination(
          route,
          target: entry?.id,
          space: space.id,
          occurrence: occurrence,
        ),
      ),
    );
  }

  final start = DateTime.tryParse(world.relationshipStart);
  // The server sends the same-day anniversary notice when cloud push covers
  // it; the device keeps only earlier lead reminders then.
  final remoteAnniversary =
      world.preferences[remoteAnniversaryKey] == true &&
      (world.preferences['anniversaryLead'] as int? ?? 0) == 0;
  if (start != null && !remoteAnniversary) {
    final lead = (world.preferences['anniversaryLead'] as int? ?? 0).clamp(
      0,
      365,
    );
    var date = Together(start, now).anniversary;
    if (!prefs.nextAllowed(_morningBefore(date, lead)).isAfter(after)) {
      date = inYear(start, date.year + 1);
    }
    add(
      'anniversary/${dayKey(date)}',
      ReminderCategory.anniversary,
      _morningBefore(date, lead),
      Destination.counter,
    );
  }
  for (final milestone in world.list('milestone')) {
    final lead = milestoneReminderLead(world, milestone);
    final date = parseCalendarDay(milestone.date);
    if (lead == null || date == null || milestone.data['celebrated'] == true) {
      continue;
    }
    add(
      'milestone/${milestone.id}',
      ReminderCategory.milestone,
      _morningBefore(date, lead),
      Destination.milestone,
      milestone,
    );
  }
  for (final coupon in world.list(couponKind)) {
    final expiry = parseCalendarDay(coupon.data['expiry']);
    final state = couponStatus(coupon.data, now);
    if (expiry == null ||
        world.preferences['couponReminder/${coupon.id}'] != true ||
        state != CouponStatus.available && state != CouponStatus.requested) {
      continue;
    }
    add(
      'coupon/${coupon.id}',
      ReminderCategory.coupon,
      _morningBefore(expiry, 1),
      Destination.coupon,
      coupon,
    );
  }
  if (prefs.allowed.contains('memories') &&
      world.preferences['appLock'] != true) {
    final dates = <DateTime>{};
    for (final memory in world.list('memory')) {
      final original = DateTime.tryParse(memory.date);
      if (original == null) continue;
      for (final year in [now.year, now.year + 1]) {
        final day = inYear(original, year);
        if (canResurfaceMemory(world, memory, day)) dates.add(day);
      }
    }
    final upcoming = dates.map((date) => _morningBefore(date, 0)).where((date) {
      final scheduled = prefs.nextAllowed(date);
      return scheduled.isAfter(after) && dayKey(scheduled) == dayKey(date);
    }).toList()..sort();
    if (upcoming.isNotEmpty) {
      final day = upcoming.first;
      add(
        'memory-day/${dayKey(day)}',
        ReminderCategory.memories,
        day,
        Destination.onThisDay,
      );
    }
  }
  for (final event in world.list('goal')) {
    final date = DateTime.tryParse(event.data['reminder'] as String? ?? '');
    if (date == null || !GoalStatus.of(event).canPlan) continue;
    add(
      event.id,
      ReminderCategory.goal,
      DateTime(date.year, date.month, date.day, 9),
      Destination.goal,
      event,
    );
  }
  for (final event in world.list('event')) {
    final reminder = parseCalendarDay(event.data['reminder']);
    final start = parseCalendarDay(event.date);
    if (reminder == null || start == null) continue;
    final offset = reminder.difference(start);
    final first = civil(now).subtract(offset + const Duration(days: 1));
    final last = first.add(const Duration(days: 367));
    final slots = eventRepeat(event) == 'None'
        ? [?eventOccurrence(event, event.date)]
        : calendarOccurrences([event], first, last);
    for (final slot in slots) {
      final day = slot.day.add(offset);
      add(
        '${event.id}/${slot.key}',
        ReminderCategory.calendar,
        slot.reminderOn(day),
        Destination.event,
        event,
        slot.key,
      );
    }
  }
  // Extra lead times chosen on this device (see event_reminders.dart).
  for (final event in world.list('event')) {
    final leads = eventReminderLeads(world.preferences, event.id);
    if (leads.isEmpty || parseCalendarDay(event.date) == null) continue;
    final first = civil(now);
    final slots = eventRepeat(event) == 'None'
        ? [?eventOccurrence(event, event.date)]
        : calendarOccurrences(
            [event],
            first,
            first.add(Duration(days: 367 + leads.last)),
          );
    for (final slot in slots) {
      for (final lead in leads) {
        add(
          '${event.id}/${slot.key}/lead$lead',
          ReminderCategory.calendar,
          slot.reminderOn(slot.day.subtract(Duration(days: lead))),
          Destination.event,
          event,
          slot.key,
        );
      }
    }
  }
  for (final entry in [...world.list('letter'), ...world.list('capsule')]) {
    final at = entry.releaseAt;
    // Past-due records already show as ready in the app, so no late notice
    // is posted for them; only the opening person is notified.
    if (at == null ||
        !at.isAfter(after.toUtc()) ||
        entry.data['sealed'] == true ||
        !releaseNotifiesMe(entry, world.me)) {
      continue;
    }
    final letter = entry.kind == 'letter';
    add(
      entry.id,
      letter ? ReminderCategory.letter : ReminderCategory.capsule,
      at.toLocal(),
      letter ? Destination.letter : Destination.capsule,
      entry,
    );
  }
  // Today's mood (mirrored into preferences) counts like a check-in.
  final todayMood = world.preferences['todayMood'];
  final completed = {
    ...world
        .list('checkin')
        .where((e) => e.owner == world.me)
        .map((e) => e.date),
    if (todayMood is Map && todayMood['mood'] != null)
      todayMood['day'] as String,
  };
  if (prefs.allowed.contains(ReminderCategory.checkin.name)) {
    for (var offset = since == null ? 0 : -1; offset < 14; offset++) {
      final day = DateTime(
        now.year,
        now.month,
        now.day + offset,
        prefs.checkinMinute ~/ 60,
        prefs.checkinMinute % 60,
      );
      if (completed.contains(dayKey(day))) continue;
      add(
        'checkin/${dayKey(day)}',
        ReminderCategory.checkin,
        day,
        Destination.checkin,
      );
    }
  }
  items.sort((a, b) => a.at.compareTo(b.at));
  return items.take(48).toList();
}

/// Notification action ids. Each action routes through an existing
/// destination, so the app never needs a separate action handler.
const reminderOpenAction = 'miyori_open';
const reminderCheckinAction = 'miyori_checkin_now';

/// iOS categories that carry the same buttons as the Android actions.
const reminderCategoryId = 'miyori_reminder';
const checkinCategoryId = 'miyori_checkin';

/// The single action button shown on a reminder. A generic preview keeps the
/// generic "Open" label so the button never reveals the category.
({String id, String label}) reminderAction(
  ReminderCategory category, {
  bool vietnamese = false,
  bool showCategory = true,
}) => category == ReminderCategory.checkin && showCategory
    ? (
        id: reminderCheckinAction,
        label: vietnamese ? 'Chọn cảm xúc' : 'Pick a mood',
      )
    : (id: reminderOpenAction, label: vietnamese ? 'Mở' : 'Open');

/// The destination a notification tap or action button should open.
String? notificationLink(String? payload, String? actionId) {
  if (payload == null) return null;
  final parsed = AppDestination.parse(payload);
  if (parsed == null) return payload;
  if (actionId == reminderCheckinAction) {
    return AppDestination(Destination.checkin, space: parsed.space).link;
  }
  return payload;
}
