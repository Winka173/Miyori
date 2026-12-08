import 'package:material_ui/material_ui.dart';

import '../core/device.dart';
import '../core/coupons.dart';
import '../core/domain.dart';
import '../core/model.dart';
import '../core/reminders.dart';
import '../core/widget_snapshot.dart';
import 'avatar_art.dart';
import 'design.dart';
import 'strings.dart';
import 'forms.dart';

class WidgetSettings extends StatelessWidget {
  const WidgetSettings({super.key});
  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final enabled = world.preferences['widget'] == true;
    final locked = world.preferences['appLock'] == true;
    final albums = world
        .list('album')
        .where((entry) => !entry.isPrivate)
        .toList();
    final selectedAlbum = world.preferences['widgetMemoryAlbum'];
    const widgetPoses = ['Hugging', 'Side by side', 'Holding hands'];
    final pose = world.preferences['widgetAvatarPose'];
    return Frame(
      title: context.miyoriLabel('Widget Studio'),
      children: [
        const LocalizedText(
          'Touch and hold your home screen, open the widget picker and select a Miyori widget. Widgets refresh when you save changes and when the system schedules an update.',
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const LocalizedText('Let widgets show local data'),
          subtitle: const LocalizedText(
            'Turn this off to clear the snapshot on your home screen.',
          ),
          value: enabled,
          onChanged: (value) => world.setting('widget', value),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const LocalizedText('Show names and selected titles'),
          subtitle: LocalizedText(
            locked ? 'App lock keeps names and titles off your widgets.' : 'Home-screen widgets can display shared event, memory and goal titles. Lock-screen layouts stay generic.',
          ),
          value:
              enabled && !locked && world.preferences['widgetDetail'] == true,
          onChanged: enabled && !locked
              ? (value) => world.setting('widgetDetail', value)
              : null,
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const LocalizedText('Show photos and avatars'),
          subtitle: LocalizedText(
            locked ? 'App lock keeps pictures off your widgets.' : 'Your selected memory photo and couple artwork can appear on the home screen.',
          ),
          value: widgetVisualsAllowed(world),
          onChanged: enabled && !locked
              ? (value) => world.setting('widgetVisuals', value)
              : null,
        ),
        if (enabled) ...[
          DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: albums.any((entry) => entry.id == selectedAlbum)
                ? selectedAlbum as String
                : '',
            decoration: InputDecoration(
              labelText: context.miyoriLabel('Memories widget album'),
            ),
            items: [
              const DropdownMenuItem(
                value: '',
                child: LocalizedText('All shared memories'),
              ),
              for (final album in albums)
                DropdownMenuItem(
                  value: album.id,
                  child: Text(album.title, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (value) =>
                world.setting('widgetMemoryAlbum', value ?? ''),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const LocalizedText('Rotate the highlighted memory daily'),
            subtitle: LocalizedText(
              Theme.of(context).platform == TargetPlatform.android
                  ? 'The widget changes memories on the next system refresh, even when Miyori is closed.'
                  : 'Selects a highlight for the current date when Miyori refreshes widget data.',
            ),
            value: world.preferences['widgetMemoryRotate'] == true,
            onChanged: (value) => world.setting('widgetMemoryRotate', value),
          ),
          if (widgetVisualsAllowed(world))
            DropdownButtonFormField<String>(
              initialValue: widgetPoses.contains(pose)
                  ? pose as String
                  : widgetPoses.first,
              decoration: InputDecoration(
                labelText: context.miyoriLabel('Couple widget pose'),
              ),
              items: [
                for (final value in widgetPoses)
                  DropdownMenuItem(value: value, child: LocalizedText(value)),
              ],
              onChanged: (value) =>
                  world.setting('widgetAvatarPose', value ?? widgetPoses.first),
            ),
        ],
        Section(context.miyoriLabel('Widget gallery')),
        for (final surface in WidgetSurface.values)
          if (!surface.androidOnly ||
              Theme.of(context).platform == TargetPlatform.android)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.widgets_outlined),
              title: LocalizedText(surface.title),
              onTap: () => page(context, _WidgetPreview(surface)),
              trailing: Theme.of(context).platform == TargetPlatform.android
                  ? IconButton(
                      tooltip: MiyoriStrings.of(context)
                          .addWidget(surface.title),
                      icon: const Icon(Icons.add_to_home_screen),
                      onPressed: () => protect(context, () async {
                        final opened = await DeviceServices.widgetChannel
                            .invokeMethod<bool>('pin', {
                              'section': surface.name,
                            });
                        if (opened != true && context.mounted) {
                          note(
                            context,
                            'Open the widget picker from your home screen to add this widget.',
                          );
                        }
                      }),
                    )
                  : null,
              subtitle: LocalizedText(switch (surface) {
                WidgetSurface.counter =>
                  'Days since your saved relationship date',
                WidgetSurface.checkin => 'Today’s check-in status',
                WidgetSurface.calendar => 'Upcoming locally saved events',
                WidgetSurface.ping =>
                  'Opens Love Ping so you can choose a message',
                WidgetSurface.memories => 'Shared memory count or latest title',
                WidgetSurface.goals =>
                  'Active goal count or the latest goal title',
                WidgetSurface.tree => 'Count of saved moments in your tree',
                WidgetSurface.avatar =>
                  'Couple names when you choose to show them',
                WidgetSurface.calendarAge =>
                  'Calendar years, months and days together',
                WidgetSurface.anniversary => 'Time until your next anniversary',
                WidgetSurface.question =>
                  'Opens the daily question and can show your completion',
                WidgetSurface.galaxy => 'Number of shared stars in your Galaxy',
                WidgetSurface.firsts => 'The moment you selected in Our Firsts',
                WidgetSurface.coupon =>
                  'The title and status of your selected coupon',
                WidgetSurface.couponExpiry =>
                  'Days until your selected coupon expires',
              }),
            ),
      ],
    );
  }
}

class _WidgetPreview extends StatelessWidget {
  const _WidgetPreview(this.surface);
  final WidgetSurface surface;

  @override
  Widget build(BuildContext context) {
    final date = DateTime.now();
    final world = WorldScope.of(context);
    final row = widgetSnapshot(world, date)[surface.name] as Json?;
    final calendar = row?['upcoming'] as List? ?? const [];
    final start = DateTime.tryParse(row?['start'] as String? ?? '');
    final count = row?['count'] as int? ?? 0;
    final headline = row == null
        ? 'Open Miyori'
        : row['text'] as String? ??
              switch (surface) {
                WidgetSurface.counter when start != null =>
                  '${Together(start, date).days} days together',
                WidgetSurface.counter => 'Open Miyori',
                WidgetSurface.checkin =>
                  row['checked'] == true
                      ? 'Checked in today'
                      : 'Check in today',
                WidgetSurface.calendar =>
                  row['date'] is String
                      ? displayDate(context, row['date'] as String)
                      : 'No upcoming events',
                WidgetSurface.ping => 'Open Love Ping',
                WidgetSurface.memories => '$count shared memories',
                WidgetSurface.goals => '$count active goals',
                WidgetSurface.tree => '$count shared moments',
                WidgetSurface.avatar => 'Our little world',
                WidgetSurface.calendarAge when start != null =>
                  switch (Together(start, date).calendarAge) {
                    (
                      years: final years,
                      months: final months,
                      days: final days,
                    ) =>
                      MiyoriStrings.of(context)
                          .calendarAge(years, months, days, spoken: true),
                  },
                WidgetSurface.anniversary when start != null =>
                  MiyoriStrings.of(
                    context,
                  ).anniversaryCountdown(Together(start, date).countdown, null),
                WidgetSurface.calendarAge ||
                WidgetSurface.anniversary => 'Open Miyori',
                WidgetSurface.question =>
                  row['checked'] == true
                      ? 'Today’s answer is saved'
                      : 'Open today’s question',
                WidgetSurface.galaxy => MiyoriStrings.of(
                  context,
                ).widgetStars(count),
                WidgetSurface.firsts => 'Open Our Firsts',
                WidgetSurface.coupon ||
                WidgetSurface.couponExpiry => 'Open Love Coupons',
              };
    final more = [
      if (surface == WidgetSurface.coupon ||
          surface == WidgetSurface.couponExpiry)
        if (row?['status'] case final String status)
          if (couponStatus({'status': status, 'expiry': row?['date']}, date)
              case final value?)
            context.miyoriLabel(value.label),
      if (surface == WidgetSurface.couponExpiry && row?['date'] is String)
        displayDate(context, row!['date'] as String),
      if (surface == WidgetSurface.firsts && row?['date'] is String)
        displayDate(context, row!['date'] as String),
      if (row?['anniversary'] case final String anniversary)
        'Next anniversary · ${displayDate(context, anniversary)}',
      if (row?['partnerChecked'] case final bool checked)
        checked
            ? 'Your partner checked in'
            : 'No shared check-in from your partner',
      for (final item in calendar.skip(1).take(2).whereType<Map>())
        if (item['date'] case final String day)
          [
            if (item['text'] case final String title) title,
            displayDate(context, day),
          ].join(' · '),
    ];
    Widget? picture;
    if (widgetVisualsAllowed(world)) {
      if (surface == WidgetSurface.avatar) {
        picture = AvatarArt(
          config: Json.from(world.profile?.data['avatar'] as Map? ?? {}),
          other: Json.from(
            world.partner?.data['avatar'] as Map? ?? {'clothes': 1, 'skin': 2},
          ),
          pose: world.preferences['widgetAvatarPose'] as String? ?? 'Hugging',
        );
      } else if (surface == WidgetSurface.memories) {
        final name = widgetMemory(world, date)?.media.firstOrNull;
        if (name != null) {
          picture = Image.file(
            world.vault.thumbnail(name),
            fit: BoxFit.contain,
            errorBuilder: (_, _, _) => const SizedBox.shrink(),
          );
        }
      }
    }
    Widget card(double width, {bool expanded = false}) => Align(
      alignment: Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: width),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: ink,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  context.miyoriLabel(surface.title),
                  style: Theme.of(context).textTheme.labelLarge
                      ?.copyWith(color: apricot),
                ),
                const SizedBox(height: 8),
                Text(
                  row?['text'] is String
                      ? headline
                      : context.miyoriLabel(headline),
                  style: Theme.of(context).textTheme.titleLarge
                      ?.copyWith(color: paper),
                ),
                if (picture != null)
                  SizedBox(height: expanded ? 96 : 62, child: picture),
                if (expanded)
                  for (final detail in more)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(detail, style: const TextStyle(color: paper)),
                    ),
              ],
            ),
          ),
        ),
      ),
    );
    return Frame(
      title: context.miyoriLabel(surface.title),
      children: [
        Section(context.miyoriLabel('Compact')),
        card(204),
        Section(context.miyoriLabel('Expanded')),
        card(380, expanded: true),
        if (row == null)
          const Text(
            'Enable widget data in Settings to preview your saved information.',
          ),
      ],
    );
  }
}

Future<void> chooseReminderLead(
  BuildContext context, {
  required World world,
  required String key,
  required int? current,
  bool canTurnOff = false,
}) async {
  final selected = await showDialog<int>(
    context: context,
    builder: (context) => SimpleDialog(
      title: const LocalizedText('When to remind'),
      children: [
        for (final (value, label) in [
          if (canTurnOff) (-1, 'Off'),
          (0, 'On the day'),
          (1, 'One day before'),
          (7, 'One week before'),
          (-2, 'Custom…'),
        ])
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, value),
            child: LocalizedText(label),
          ),
      ],
    ),
  );
  if (selected == null || !context.mounted) return;
  int? days = selected;
  if (selected == -2) {
    final value = await askText(
      context,
      'Custom reminder',
      'Days before (0–365)',
      initial: current?.toString(),
      number: true,
    );
    if (!context.mounted || value == null) return;
    days = int.tryParse(value);
    if (days == null || days < 0 || days > 365) {
      note(context, 'Enter a number between 0 and 365.');
      return;
    }
  }
  await protect(context, () => world.setting(key, days!));
}

class NotificationSettings extends StatelessWidget {
  const NotificationSettings(this.device, {super.key});
  final DeviceServices device;

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final prefs = ReminderPreferences(world.preferences);
    Future<void> time(String key, int minutes) async {
      final result = await showTimePicker(
        context: context,
        initialTime: TimeOfDay(hour: minutes ~/ 60, minute: minutes % 60),
      );
      if (result != null) {
        await world.setting(key, result.hour * 60 + result.minute);
      }
    }

    String formatted(int minutes) =>
        TimeOfDay(hour: minutes ~/ 60, minute: minutes % 60).format(context);

    return Frame(
      title: context.miyoriLabel('Reminders'),
      children: [
        const LocalizedText(
          'Your device schedules these reminders. Miyori sends no remote notification to your partner.',
        ),
        FutureBuilder<bool>(
          future: device.permissionGranted(),
          builder: (_, state) => ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.lock_outline),
            title: LocalizedText(
              state.data == true
                  ? 'Device permission granted'
                  : 'Device permission needed',
            ),
            subtitle: state.data == true
                ? null
                : const LocalizedText(
                    'You can make changes in your phone’s notification settings.',
                  ),
          ),
        ),
        SwitchListTile(
          title: const LocalizedText('Enable local reminders'),
          value: prefs.enabled,
          onChanged: (enabled) => protect(context, () async {
            if (!enabled ||
                await device.permissionGranted() ||
                await device.requestPermission()) {
              await world.setting('notifications', enabled);
            } else if (context.mounted) {
              note(
                context,
                'Allow notifications in your phone settings to use reminders.',
              );
            }
          }),
        ),
        for (final category in ReminderCategory.values)
          SwitchListTile(
            title: LocalizedText(switch (category) {
              ReminderCategory.anniversary => 'Anniversary',
              ReminderCategory.milestone => 'Milestones',
              ReminderCategory.calendar => 'Calendar',
              ReminderCategory.goal => 'Bucket list',
              ReminderCategory.checkin => 'Daily check-in',
              ReminderCategory.letter => 'Scheduled letters',
              ReminderCategory.capsule => 'Time Capsule',
              ReminderCategory.memories => 'On this day',
              ReminderCategory.coupon => 'Coupon expiry',
            }),
            value: prefs.allowed.contains(category.name),
            onChanged: prefs.enabled
                ? (enabled) {
                    final next = {...prefs.allowed};
                    if (enabled) {
                      next.add(category.name);
                    } else {
                      next.remove(category.name);
                    }
                    world.setting('reminderCategories', next.toList());
                  }
                : null,
          ),
        if (prefs.allowed.contains('anniversary'))
          ListTile(
            title: const LocalizedText('Anniversary reminder timing'),
            trailing: Text(
              MiyoriStrings.of(
                context,
              ).reminderLead(world.preferences['anniversaryLead'] as int? ?? 0),
            ),
            onTap: () => chooseReminderLead(
              context,
              world: world,
              key: 'anniversaryLead',
              current: world.preferences['anniversaryLead'] as int? ?? 0,
            ),
          ),
        if (prefs.allowed.contains('checkin'))
          ListTile(
            title: const LocalizedText('Check-in reminder time'),
            trailing: Text(formatted(prefs.checkinMinute)),
            onTap: () => time('checkinMinute', prefs.checkinMinute),
          ),
        SwitchListTile(
          title: const LocalizedText('Quiet hours'),
          subtitle: const LocalizedText(
            'A reminder due during quiet hours is moved to the end of the quiet period.',
          ),
          value: prefs.quiet,
          onChanged: (value) => world.setting('quietHours', value),
        ),
        if (prefs.quiet) ...[
          ListTile(
            title: const LocalizedText('Quiet hours start'),
            trailing: Text(formatted(prefs.quietStart)),
            onTap: () => time('quietStart', prefs.quietStart),
          ),
          ListTile(
            title: const LocalizedText('Quiet hours end'),
            trailing: Text(formatted(prefs.quietEnd)),
            onTap: () => time('quietEnd', prefs.quietEnd),
          ),
        ],
        SwitchListTile(
          title: const LocalizedText('Include reminder category'),
          subtitle: const LocalizedText(
            'Personal content stays inside Miyori.',
          ),
          value: prefs.showCategory,
          onChanged: (value) => world.setting(
            'notificationPreview',
            value ? 'category' : 'generic',
          ),
        ),
        SwitchListTile(
          title: const LocalizedText('Reminder sound'),
          value: world.preferences['notificationSound'] == true,
          onChanged: (value) => world.setting('notificationSound', value),
        ),
        if (Theme.of(context).platform == TargetPlatform.android)
          SwitchListTile(
            title: const LocalizedText('App icon badge'),
            subtitle: LocalizedText(
              world.preferences['appLock'] == true
                  ? 'App lock hides the unread indicator.'
                  : 'Show an indicator for unread imports on supported launchers.',
            ),
            value: world.preferences['launcherActivityBadge'] == true,
            onChanged: (enabled) => protect(context, () async {
              if (!enabled ||
                  await device.permissionGranted() ||
                  await device.requestPermission()) {
                await world.setting('launcherActivityBadge', enabled);
              } else if (context.mounted) {
                note(
                  context,
                  'Allow notifications in your phone settings to use the app icon badge.',
                );
              }
            }),
          ),
        if (Theme.of(context).platform == TargetPlatform.android)
          SwitchListTile(
            title: const LocalizedText('Vibration'),
            value: world.preferences['notificationVibrate'] == true,
            onChanged: (value) => world.setting('notificationVibrate', value),
          ),
      ],
    );
  }
}
