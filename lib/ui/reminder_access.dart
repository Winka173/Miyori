import 'package:material_ui/material_ui.dart';

import '../core/reminder_scheduler.dart';
import 'design.dart';
import 'strings.dart';

/// Hands the phone's notification permission (as `DeviceServices` last saw
/// it) to screens below. Absent or null means unknown, and nothing is shown.
class ReminderAccessScope extends InheritedNotifier<ValueNotifier<bool?>> {
  const ReminderAccessScope({
    super.key,
    required ValueNotifier<bool?> access,
    required super.child,
  }) : super(notifier: access);

  static bool? of(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<ReminderAccessScope>()
      ?.notifier
      ?.value;
}

/// Explains, next to sealed letters or capsules, why no notice will arrive
/// when they open and where to turn it on. Ready items still show in the app.
class ReadyNoticeHint extends StatelessWidget {
  const ReadyNoticeHint(this.kind, {super.key});

  /// `letter` or `capsule`.
  final String kind;

  @override
  Widget build(BuildContext context) {
    final permitted = ReminderAccessScope.of(context);
    if (permitted == null) return const SizedBox.shrink();
    final state = readyNotice(
      WorldScope.of(context).preferences,
      kind,
      permitted: permitted,
    );
    final detail = switch (state) {
      ReadyNotice.on => null,
      ReadyNotice.permissionDenied => 'Notifications for Miyori are off on this phone. To get a notice, allow them in your phone’s Settings › Apps › Miyori › Notifications.',
      ReadyNotice.remindersOff =>
        'Local reminders are off. Turn them on in Settings › Reminders.',
      ReadyNotice.categoryOff => 'Reminders for letters and capsules are off. Turn them on in Settings › Reminders.',
    };
    if (detail == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Panel(
        child: ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.notifications_off_outlined),
          title: const LocalizedText('No notice when it opens'),
          subtitle: Text(
            '${context.miyoriLabel(detail)} ${context.miyoriLabel('It will still show here as Ready to open.')}',
          ),
        ),
      ),
    );
  }
}
