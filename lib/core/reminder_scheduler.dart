import 'dart:convert';

import 'package:timezone/timezone.dart' as tz;

import 'domain.dart';
import 'model.dart';
import 'notification_prefs.dart';
import 'reminders.dart';

/// One local notification this device should hold.
class PlannedReminder {
  const PlannedReminder({
    required this.id,
    required this.reminder,
    required this.body,
    required this.actionId,
    required this.actionLabel,
  });

  /// Platform notification id, stable for one plan.
  final int id;
  final DeviceReminder reminder;
  final String body, actionId, actionLabel;
  String get title => 'Miyori';

  /// The deep link a tap opens. It names the record only by id; the screen it
  /// opens re-checks the record (and its opening time) against the clock.
  String get payload => reminder.destination.link;
}

/// Everything the device should have scheduled for one state of the world.
class ReminderPlan {
  const ReminderPlan({
    required this.permitted,
    required this.zone,
    required this.vietnamese,
    required this.privatePreview,
    required this.sounds,
    required this.vibrate,
    required this.items,
  });
  final bool permitted, vietnamese, privatePreview, sounds, vibrate;

  /// The device time zone name, so a zone change reschedules.
  final String zone;
  final List<PlannedReminder> items;

  /// Two plans with the same signature need no rescheduling. Times are UTC
  /// instants, so a daylight-saving change alone never reposts a notice.
  String get signature => jsonEncode([
    zone,
    permitted,
    privatePreview,
    sounds,
    vibrate,
    vietnamese,
    for (final item in items)
      [
        item.reminder.key,
        item.reminder.at.toUtc().toIso8601String(),
        item.payload,
      ],
  ]);
}

/// Computes the plan for [world] at [now]. Without permission nothing is
/// scheduled. With app lock on or generic previews chosen, every notice uses
/// the same generic text so the lock screen never names a category.
ReminderPlan planReminders(
  World world,
  DateTime now, {
  required bool permitted,
  required String zone,
  String? locale,
}) {
  final prefs = ReminderPreferences(world.preferences);
  final vietnamese = (world.language ?? locale ?? '').startsWith('vi');
  final visible = prefs.categoryVisible;
  final reminders = permitted
      ? deviceReminders(world, now)
      : const <DeviceReminder>[];
  return ReminderPlan(
    permitted: permitted,
    zone: zone,
    vietnamese: vietnamese,
    privatePreview: !visible,
    sounds: world.preferences['notificationSound'] == true,
    vibrate: world.preferences['notificationVibrate'] == true,
    items: [
      for (var index = 0; index < reminders.length; index++)
        () {
          final reminder = reminders[index];
          final action = reminderAction(
            reminder.category,
            vietnamese: vietnamese,
            showCategory: visible,
          );
          return PlannedReminder(
            id: index + 1,
            reminder: reminder,
            body: visible
                ? reminder.message(vietnamese: vietnamese)
                : vietnamese
                ? 'Có một lời nhắc mới.'
                : 'You have a reminder.',
            actionId: action.id,
            actionLabel: action.label,
          );
        }(),
    ],
  );
}

/// The wall-clock time a reminder fires in [zone]. The instant never moves,
/// so a capsule opens at the moment it was sealed for across DST changes.
tz.TZDateTime reminderTime(DateTime at, tz.Location zone) =>
    tz.TZDateTime.from(at, zone);

/// The platform side of local notifications.
abstract interface class ReminderNotifier {
  /// Removes every scheduled notice that has not fired yet.
  Future<void> cancelPending();

  /// Removes notices already in the notification shade.
  Future<void> cancelDelivered();

  Future<void> schedule(PlannedReminder item, ReminderPlan plan);
}

/// Keeps the device's scheduled notices equal to the latest plan. Creating,
/// editing, deleting or importing a capsule changes the plan, which replaces
/// the old schedule; an unchanged plan touches nothing, so app starts and
/// unrelated edits never repost notices.
class ReminderScheduler {
  ReminderScheduler(this.notifier);
  final ReminderNotifier notifier;
  String? _applied;

  /// Forces the next [apply] to reschedule (after a time zone reload).
  void reset() => _applied = null;

  /// Returns whether the schedule was rewritten.
  Future<bool> apply(ReminderPlan plan) async {
    final signature = plan.signature;
    if (signature == _applied) return false;
    _applied = null;
    await notifier.cancelPending();
    if (!plan.permitted) await notifier.cancelDelivered();
    for (final item in plan.items) {
      await notifier.schedule(item, plan);
    }
    _applied = signature;
    return true;
  }
}

/// Why a letter or capsule may open without a notice on this device.
enum ReadyNotice { on, permissionDenied, remindersOff, categoryOff }

/// Whether this device will post a notice when a [kind] (`letter` or
/// `capsule`) opens. [permitted] is the phone's notification permission, or
/// null when unknown. The in-app "Ready to open" state works either way.
ReadyNotice readyNotice(Json preferences, String kind, {bool? permitted}) {
  final prefs = ReminderPreferences(preferences);
  if (permitted == false) return ReadyNotice.permissionDenied;
  if (!prefs.enabled) return ReadyNotice.remindersOff;
  final category = kind == 'letter'
      ? ReminderCategory.letter
      : ReminderCategory.capsule;
  if (!prefs.allowed.contains(category.name) ||
      !NotificationPrefs.fromSettings(preferences)
          .allows(reminderNoticeCategory(category))) {
    return ReadyNotice.categoryOff;
  }
  return ReadyNotice.on;
}
