import 'package:intl/intl.dart' show NumberFormat;
import 'package:material_ui/material_ui.dart';

import '../core/device.dart';
import '../core/destination.dart';
import '../core/calendar.dart';
import '../core/domain.dart';
import '../core/inbox.dart';
import '../core/reminders.dart';
import 'booth.dart';
import 'cloud_counter_card.dart';
import 'cloud_space.dart' show CloudScope;
import 'connect.dart';
import 'couple_journal.dart';
import 'daily_question.dart';
import 'design.dart';
import 'firsts.dart';
import 'forms.dart';
import 'journal.dart';
import 'inbox.dart';
import 'plans.dart';
import 'platform_settings.dart';
import 'post.dart';
import 'strings.dart';
import 'transfer.dart';
import 'world_views.dart';

const dashboardSections = [
  'Daily ritual',
  'Upcoming',
  'Latest memories',
  'Recent activity',
  'Our world',
];

const _homeModules = <(String, IconData, Destination)>[
  ('Photobooth', Icons.camera_alt_outlined, Destination.booth),
  ('Memories', Icons.photo_album_outlined, Destination.memories),
  ('Calendar', Icons.event_outlined, Destination.calendar),
  ('Love Ping', Icons.send_outlined, Destination.ping),
  ('Our Galaxy', Icons.auto_awesome_outlined, Destination.galaxy),
  ('Relationship tree', Icons.park_outlined, Destination.tree),
  ('Bucket list', Icons.flag_outlined, Destination.goals),
  ('Widget Studio', Icons.widgets_outlined, Destination.widgets),
];

Set<String> _homeFavorites(Object? stored) => stored is List
    ? stored.whereType<String>().toSet()
    : {'booth', 'memories', 'calendar'};

List<String> _orderedDashboard(Object? value) => {
  if (value is List)
    ...value.whereType<String>().where(dashboardSections.contains),
  ...dashboardSections,
}.toList();
const milestoneKinds = [
  'First meeting',
  'First date',
  'First kiss',
  'First trip',
  'Anniversary',
  'Custom',
];

Widget milestoneEditor({Entry? entry, Json initial = const {}}) => EntryEditor(
  title: entry == null ? 'Add a milestone' : 'Edit milestone',
  kind: 'milestone',
  existing: entry,
  media: true,
  initial: {'date': dayKey(DateTime.now()), ...initial},
  fields: const [
    Field('title', 'Milestone name', required: true),
    Field('category', 'Kind', choices: milestoneKinds),
    Field('date', 'Milestone date', date: true, required: true),
    Field('body', 'How you remember it', lines: 4),
  ],
);

Future<void> _addMilestone(BuildContext context, DateTime start) async {
  final preset = await showDialog<(String, int, int)>(
    context: context,
    builder: (context) => SimpleDialog(
      title: const LocalizedText('Add a milestone'),
      children: [
        for (final (title, days, months) in const [
          ('One week together', 7, 0),
          ('30 days together', 30, 0),
          ('50 days together', 50, 0),
          ('100 days together', 100, 0),
          ('Six months together', 0, 6),
          ('One year together', 0, 12),
          ('Custom milestone', 0, 0),
        ])
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, (title, days, months)),
            child: LocalizedText(title),
          ),
      ],
    ),
  );
  if (preset == null || !context.mounted) return;
  final (name, days, months) = preset;
  if (days == 0 && months == 0) {
    await page(context, milestoneEditor());
    return;
  }
  await page(
    context,
    milestoneEditor(
      initial: {
        'title': context.miyoriLabel(name),
        'category': months == 12 ? 'Anniversary' : 'Custom',
        'date': dayKey(milestoneDay(start, days: days, months: months)),
      },
    ),
  );
}

Widget _counterSettings(Entry space) => EntryEditor(
  title: 'Counter settings',
  kind: 'space',
  existing: space,
  initial: const {'counterWording': 'Together since'},
  fields: const [
    Field('date', 'Relationship start date', date: true, required: true),
    Field(
      'counterWording',
      'Date heading',
      choices: ['Together since', 'Our day'],
    ),
    Field('anniversaryTitle', 'Anniversary name'),
  ],
  description: 'Changing the start date recalculates your time together and next anniversary. Encrypted backups include this date.',
  normalize: (data) {
    final date = parseCalendarDay(data['date']);
    if (date == null || date.isAfter(civil(DateTime.now()))) {
      throw const FormatException('Choose today or an earlier start date.');
    }
    return data;
  },
);

class Home extends StatelessWidget {
  const Home({super.key, required this.device, this.openLink});
  final DeviceServices device;
  final void Function(String)? openLink;
  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final strings = MiyoriStrings.of(context);
    final colors = Theme.of(context).colorScheme;
    final start = DateTime.tryParse(world.relationshipStart) ?? DateTime.now();
    final now = DateTime.now();
    final favorites = _homeFavorites(world.preferences['homeFavorites']);
    final today = dayKey(now);
    final together = Together(start, now);
    final age = together.calendarAge;
    final cards = _orderedDashboard(world.preferences['dashboardOrder']);
    final hidden = List<String>.from(
      world.preferences['dashboardHidden'] as List? ?? [],
    );
    final counter = world.preferences['counter'] as String? ?? 'Days';
    final upcoming = calendarOccurrences(
      world.list('event'),
      now,
      civil(now).add(const Duration(days: 95)),
    );
    final milestones =
        world
            .list('milestone')
            .where(
              (entry) =>
                  entry.date.compareTo(today) >= 0 &&
                  entry.data['celebrated'] != true,
            )
            .toList()
          ..sort((a, b) => a.date.compareTo(b.date));
    final nextMilestone = milestones.firstOrNull;
    final memories = world.list('memory');
    final checked = world
        .list('checkin')
        .any((e) => e.owner == world.me && e.date == today);
    final active = world
        .list('booth')
        .where(
          (e) =>
              !SessionPhase.values.byName(e.data['phase'] as String).terminal,
        )
        .firstOrNull;
    final unread = openLink == null ? 0 : inboxUnread(world);
    final activity = openLink == null || hidden.contains('Recent activity')
        ? const <ActivityItem>[]
        : recentActivity(world).take(3);
    final sharedGoals = world.list('goal').where((entry) => !entry.isPrivate);
    final finished = sharedGoals
        .where((entry) => GoalStatus.of(entry) == GoalStatus.completed)
        .length;
    final recentPing = world
        .list('ping')
        .where((e) => e.owner != world.me)
        .firstOrNull;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Miyori'),
        actions: [
          if (openLink != null)
            IconButton(
              tooltip: strings.activity(unread),
              icon: Badge(
                isLabelVisible: unread > 0,
                label: Text(unread > 99 ? '99+' : '$unread'),
                child: const Icon(Icons.notifications_none),
              ),
              onPressed: () => page(context, Inbox(open: openLink!)),
            ),
          IconButton(
            tooltip: context.miyoriLabel('Customize home'),
            icon: const Icon(Icons.tune_outlined),
            onPressed: () => page(context, const DashboardSettings()),
          ),
          IconButton(
            tooltip: strings.settings,
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => page(context, SettingsView(device)),
          ),
        ],
      ),
      body: Content(
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      strings.hello(world.myName),
                      style: Theme.of(context).textTheme.headlineLarge,
                    ),
                    Text(MaterialLocalizations.of(context).formatFullDate(now)),
                  ],
                ),
              ),
              Tooltip(
                message: context.miyoriLabel('Couple avatars'),
                child: InkWell(
                  borderRadius: BorderRadius.circular(20),
                  onTap: () => page(context, const Avatars()),
                  child: SizedBox(
                    width: 76,
                    height: 58,
                    child: AvatarArt(
                      config: Json.from(
                        world.profile?.data['avatar'] as Map? ?? {},
                      ),
                      other: Json.from(
                        world.partner?.data['avatar'] as Map? ??
                            {'clothes': 1, 'skin': 2},
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Scene(
            height: 250,
            artwork: SceneArtwork.sweetheart,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${world.myName} & ${world.partnerName}',
                  style: const TextStyle(
                    color: apricot,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 12),
                Semantics(
                  label: switch (counter) {
                    'Calendar' =>
                      '${strings.calendarAge(age.years, age.months, age.days, spoken: true)} ${context.miyoriLabel('together')}',
                    'Weeks' =>
                      '${strings.weeksTogether(together.days ~/ 7)} ${context.miyoriLabel('together')}',
                    _ => strings.daysTogether(together.days),
                  },
                  excludeSemantics: true,
                  child: AnimatedSwitcher(
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : const Duration(milliseconds: 350),
                    child: Text(
                      counter == 'Calendar'
                          ? strings.calendarAge(age.years, age.months, age.days)
                          : counter == 'Weeks'
                          ? strings.weeksTogether(together.days ~/ 7)
                          : NumberFormat.decimalPattern(strings.language)
                                .format(together.days),
                      key: ValueKey('$counter/${together.days}'),
                      style: Theme.of(context).textTheme.displayLarge!
                          .copyWith(color: paper),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: ExcludeSemantics(
                    child: Text(
                      context.miyoriLabel(switch (counter) {
                        'Days' when together.days == 1 => 'day together',
                        'Days' => 'days together',
                        _ => 'together',
                      }),
                      style: const TextStyle(color: paper),
                    ),
                  ),
                ),
                FilledButton.tonalIcon(
                  icon: const Icon(Icons.auto_awesome_outlined),
                  label: Text(
                    strings.anniversaryCountdown(
                      together.countdown,
                      world.space?.data['anniversaryTitle'] as String?,
                    ),
                  ),
                  onPressed: () => page(context, const RelationshipTimeline()),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Panel(
            color: Color.alphaBlend(
              SweetheartPop.tangerine.withValues(alpha: .19),
              colors.surface,
            ),
            onTap: () => createJournalEntry(context),
            child: Row(
              children: [
                Icon(Icons.edit_note, color: colors.primary, size: 30),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      LocalizedText(
                        'Write in Our Journal',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      const LocalizedText(
                        'A thought, a photo, or how you feel.',
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right),
              ],
            ),
          ),
          if (openLink != null && favorites.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 12, bottom: 12),
              child: Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final (label, icon, destination) in _homeModules)
                    if (favorites.contains(destination.name))
                      OutlinedButton.icon(
                        icon: Icon(icon),
                        label: LocalizedText(label),
                        onPressed: () =>
                            openLink!(AppDestination(destination).link),
                      ),
                ],
              ),
            ),
          if (nextMilestone != null) ...[
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.celebration_outlined),
              title: Text(nextMilestone.title),
              subtitle: Text(
                '${context.miyoriLabel('Upcoming milestone')} · ${displayDate(context, nextMilestone.date)}',
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => page(context, MilestoneDetail(nextMilestone.id)),
            ),
            const SizedBox(height: 8),
          ],
          Panel(
            onTap: () => page(context, const TransferView()),
            child: const Row(
              children: [
                Icon(Icons.folder_copy_outlined),
                SizedBox(width: 10),
                Expanded(child: LocalizedText('Share or back up your world')),
                Icon(Icons.chevron_right),
              ],
            ),
          ),
          if (active != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Panel(
                onTap: () => page(context, BoothSession(active.id)),
                child: Row(
                  children: [
                    const Icon(Icons.camera_outlined),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        '${context.miyoriLabel('In the booth')} · ${active.title}',
                      ),
                    ),
                    const Icon(Icons.chevron_right),
                  ],
                ),
              ),
            ),
          if (recentPing != null && recentPing.date == today)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Panel(
                onTap: () => page(context, const LovePing()),
                child: Text('${world.partnerName} · ${recentPing.title}'),
              ),
            ),
          for (final card in cards.where((e) => !hidden.contains(e)))
            ...switch (card) {
              'Daily ritual' => [
                const Section('A moment for you', localize: true),
                Panel(
                  color: colors.primaryContainer,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        context.miyoriLabel(
                          checked
                              ? 'Today’s check-in is saved'
                              : 'How are you, really?',
                        ),
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        children: [
                          FilledButton.tonalIcon(
                            icon: const Icon(Icons.spa_outlined),
                            label: const LocalizedText('Check in'),
                            onPressed: () => page(context, const Checkins()),
                          ),
                          OutlinedButton.icon(
                            icon: const Icon(Icons.send_outlined),
                            label: const LocalizedText('Love Ping'),
                            onPressed: () => page(context, const LovePing()),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Panel(
                  onTap: () => page(context, const DailyQuestion()),
                  color: colors.tertiaryContainer,
                  child: Row(
                    children: [
                      Icon(
                        Icons.chat_bubble_outline,
                        color: colors.onTertiaryContainer,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          context.miyoriLabel('Question of the day'),
                          style: Theme.of(context).textTheme.titleLarge
                              ?.copyWith(color: colors.onTertiaryContainer),
                        ),
                      ),
                      const Icon(Icons.chevron_right),
                    ],
                  ),
                ),
              ],
              'Upcoming' => [
                Section(
                  'Coming up',
                  localize: true,
                  action: TextButton(
                    onPressed: () => page(context, const CalendarView()),
                    child: const LocalizedText('Calendar'),
                  ),
                ),
                if (upcoming.isEmpty)
                  Panel(
                    child: ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.event_available_outlined),
                      title: const LocalizedText('Plan something together'),
                      onTap: () => page(context, eventEditor()),
                    ),
                  ),
                for (final event in upcoming.take(3))
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.event_outlined),
                    title: Text(event.title),
                    subtitle: Text(
                      MaterialLocalizations.of(context)
                          .formatMediumDate(event.day),
                    ),
                    onTap: () =>
                        page(context, EventDetail(event.event.id, event.key)),
                  ),
              ],
              'Latest memories' => [
                Section(
                  'Latest memories',
                  localize: true,
                  action: TextButton(
                    onPressed: () => page(context, const Memories()),
                    child: const LocalizedText('Scrapbook'),
                  ),
                ),
                if (memories.isEmpty)
                  const Empty(
                    'A page just for you',
                    'Add the first story to your scrapbook.',
                    Icons.photo_album_outlined,
                    localize: true,
                  )
                else
                  MemoryPrint(memories.first),
              ],
              'Recent activity' => [
                if (activity.isNotEmpty && openLink != null) ...[
                  Section(
                    'Recent activity',
                    localize: true,
                    action: TextButton(
                      onPressed: () => page(context, Inbox(open: openLink!)),
                      child: const LocalizedText('See activity'),
                    ),
                  ),
                  for (final item in activity)
                    RecentActivityTile(item, open: openLink!),
                ],
              ],
              'Our world' => [
                const Section('A world that grows with you', localize: true),
                Panel(
                  onTap: () => page(context, const Galaxy()),
                  child: const ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.auto_awesome_outlined),
                    title: LocalizedText('See your stars'),
                    trailing: Icon(Icons.chevron_right),
                  ),
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.park_outlined),
                  title: const LocalizedText('Relationship tree'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => page(context, const TreeView()),
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.flag_outlined),
                  title: const LocalizedText('Bucket list'),
                  subtitle: sharedGoals.isEmpty
                      ? null
                      : Text(
                          strings.adventuresCompleted(
                            finished,
                            sharedGoals.length,
                          ),
                        ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => page(context, const Goals()),
                ),
              ],
              _ => <Widget>[],
            },
        ],
      ),
    );
  }
}

class DashboardSettings extends StatelessWidget {
  const DashboardSettings({super.key});
  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final order = _orderedDashboard(world.preferences['dashboardOrder']);
    final favorites = _homeFavorites(world.preferences['homeFavorites']);
    final hidden = List<String>.from(
      world.preferences['dashboardHidden'] as List? ?? [],
    );
    return Frame(
      localizeTitle: true,
      title: 'Customize home',
      children: [
        const Section('Home favorites', localize: true),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final (label, icon, destination) in _homeModules)
              FilterChip(
                avatar: Icon(icon, size: 18),
                label: LocalizedText(label),
                selected: favorites.contains(destination.name),
                onSelected: (enabled) {
                  final next = {...favorites};
                  if (enabled) {
                    next.add(destination.name);
                  } else {
                    next.remove(destination.name);
                  }
                  world.setting('homeFavorites', next.toList());
                },
              ),
          ],
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField(
          initialValue: world.preferences['counter'] as String? ?? 'Days',
          decoration: InputDecoration(
            labelText: context.miyoriLabel('Count together in'),
          ),
          items: ['Days', 'Calendar', 'Weeks']
              .map((e) => DropdownMenuItem(value: e, child: LocalizedText(e)))
              .toList(),
          onChanged: (value) => world.setting('counter', value ?? 'Days'),
        ),
        const Section('Dashboard sections', localize: true),
        for (var i = 0; i < order.length; i++)
          Row(
            children: [
              Expanded(
                child: CheckboxListTile(
                  title: LocalizedText(order[i]),
                  value: !hidden.contains(order[i]),
                  onChanged: (value) {
                    final next = {...hidden};
                    if (value == true) {
                      next.remove(order[i]);
                    } else {
                      next.add(order[i]);
                    }
                    world.setting('dashboardHidden', next.toList());
                  },
                ),
              ),
              IconButton(
                tooltip: MiyoriStrings.of(context).moveUp(order[i]),
                onPressed: i == 0
                    ? null
                    : () {
                        final next = [...order];
                        final moved = next.removeAt(i);
                        next.insert(i - 1, moved);
                        world.setting('dashboardOrder', next);
                      },
                icon: const Icon(Icons.arrow_upward),
              ),
            ],
          ),
      ],
    );
  }
}

class MilestoneDetail extends StatelessWidget {
  const MilestoneDetail(this.id, {super.key});
  final String id;

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final item = world.entry(id);
    if (item == null || item.deleted) {
      return Frame(
        title: context.miyoriLabel('Milestone'),
        children: const [LocalizedText('This milestone is unavailable.')],
      );
    }
    final today = dayKey(DateTime.now());
    final reached = item.date.compareTo(today) <= 0;
    final celebrated = item.data['celebrated'] == true;
    final lead = milestoneReminderLead(world, item);
    final reminderPrefs = ReminderPreferences(world.preferences);
    return Frame(
      title: item.title,
      actions: [
        IconButton(
          tooltip: context.miyoriLabel('Edit milestone'),
          icon: const Icon(Icons.edit_outlined),
          onPressed: () => page(context, milestoneEditor(entry: item)),
        ),
        IconButton(
          tooltip: context.miyoriLabel('Delete milestone'),
          icon: const Icon(Icons.delete_outline),
          onPressed: () async {
            final approved = await confirm(
              context,
              'Delete this milestone?',
              'This removes the milestone from your timeline and Galaxy.',
              'Delete',
            );
            if (!approved || !context.mounted) return;
            await protect(context, () async {
              await world.save(
                item.kind,
                item.data,
                id: id,
                deleted: true,
                expectedOperation: item.operation,
              );
              if (context.mounted) Navigator.pop(context);
            });
          },
        ),
      ],
      children: [
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(celebrated ? Icons.auto_awesome : Icons.event_outlined),
          title: Text(displayDate(context, item.date)),
          subtitle: LocalizedText(
            celebrated
                ? 'Celebrated'
                : reached
                ? 'Ready to celebrate'
                : 'Upcoming milestone',
          ),
        ),
        if (item.body.isNotEmpty) Text(item.body),
        for (final name in item.media)
          AspectRatio(
            aspectRatio: 1.5,
            child: MediaTile(item, name, full: true),
          ),
        if (reached && !celebrated)
          FilledButton.icon(
            icon: const Icon(Icons.celebration_outlined),
            label: const LocalizedText('Celebrate this milestone'),
            onPressed: () => protect(context, () async {
              await world.save(
                item.kind,
                {'celebrated': true},
                id: id,
                merge: true,
                expectedOperation: item.operation,
              );
              if (context.mounted) {
                note(context, 'Here’s to another moment together!');
              }
            }),
          ),
        if (!celebrated && item.date.compareTo(today) >= 0)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.notifications_outlined),
            title: const LocalizedText('Remind on this device'),
            subtitle: LocalizedText(
              reminderPrefs.enabled &&
                      reminderPrefs.allowed.contains('milestone')
                  ? 'At 9:00 AM, subject to quiet hours.'
                  : 'Enable milestone reminders in Settings to receive this reminder.',
            ),
            trailing: Text(MiyoriStrings.of(context).reminderLead(lead)),
            onTap: () => chooseReminderLead(
              context,
              world: world,
              key: 'milestoneLead/$id',
              current: lead,
              canTurnOff: true,
            ),
          ),
        CalendarRecordAction(item),
        OutlinedButton.icon(
          icon: const Icon(Icons.collections_bookmark_outlined),
          label: const LocalizedText('Keep in Our Firsts'),
          onPressed: () => openFirstFromSource(context, item),
        ),
        if (reached && !item.isPrivate)
          OutlinedButton.icon(
            icon: const Icon(Icons.auto_awesome_outlined),
            label: const LocalizedText('View in Galaxy'),
            onPressed: () => page(context, Galaxy(initialStar: id)),
          ),
      ],
    );
  }
}

class RelationshipTimeline extends StatelessWidget {
  const RelationshipTimeline({super.key});
  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final space = world.space!;
    final strings = MiyoriStrings.of(context);
    final cloud = CloudScope.maybeOf(context);
    final start = world.relationshipStart;
    final relationshipDate = strings.relationshipDate(
      displayDate(context, start),
      ourDay: space.data['counterWording'] == 'Our day',
    );
    final together = Together(DateTime.parse(start), DateTime.now());
    return Frame(
      localizeTitle: true,
      title: 'Our timeline',
      fab: FloatingActionButton.extended(
        label: const LocalizedText('Milestone'),
        icon: const Icon(Icons.add),
        onPressed: () => _addMilestone(context, DateTime.parse(start)),
      ),
      children: [
        Scene(
          height: 175,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                relationshipDate,
                style: Theme.of(context).textTheme.headlineLarge!
                    .copyWith(color: paper),
              ),
              Text(
                strings.daysTogether(together.days),
                style: const TextStyle(color: paper),
              ),
            ],
          ),
        ),
        Wrap(
          spacing: 8,
          children: [
            OutlinedButton.icon(
              icon: const Icon(Icons.ios_share),
              label: const LocalizedText('Share anniversary card'),
              onPressed: () => page(
                context,
                Keepsake(
                  title: '${world.myName} & ${world.partnerName}',
                  subtitle:
                      '${strings.daysTogether(together.days)} · $relationshipDate',
                ),
              ),
            ),
            TextButton(
              onPressed: () => page(context, _counterSettings(space)),
              child: const LocalizedText('Counter settings'),
            ),
          ],
        ),
        if (cloud?.paired == true) ...[
          const SizedBox(height: 12),
          CloudCounterCard(cloud!),
        ],
        const Section('Moments along the way', localize: true),
        if (world.timeline.isEmpty)
          const Empty(
            'The story begins here',
            'Add a first date, first kiss, or another moment worth keeping.',
            Icons.timeline_outlined,
            localize: true,
          ),
        for (final item in world.timeline)
          ListTile(
            leading: Icon(switch (item.kind) {
              'milestone' => Icons.auto_awesome_outlined,
              'memory' => Icons.photo_outlined,
              'goal' => Icons.flag_outlined,
              _ => Icons.inventory_2_outlined,
            }),
            title: Text(item.title),
            subtitle: Text(displayDate(context, item.date)),
            onTap: () => page(context, switch (item.kind) {
              'memory' => MemoryDetail(item.id),
              'goal' => GoalDetail(item.id),
              'capsule' => CapsuleDetail(item.id),
              _ => MilestoneDetail(item.id),
            }),
          ),
      ],
    );
  }
}

class WorldDirectory extends StatelessWidget {
  const WorldDirectory({super.key, required this.device});
  final DeviceServices device;
  @override
  Widget build(BuildContext context) => Frame(
    localizeTitle: true,
    title: 'Us',
    children: [
      Scene(
        height: 166,
        child: LocalizedText(
          'Room for us',
          style: Theme.of(context).textTheme.headlineLarge!
              .copyWith(color: paper),
        ),
      ),
      const Section('Make a moment', localize: true),
      for (final item in <(String, IconData, Widget)>[
        ('Photobooth', Icons.camera_alt_outlined, const Booth()),
        ('Memories', Icons.photo_album_outlined, const Memories()),
        ('Our Journal', Icons.menu_book_outlined, const CoupleJournal()),
        ('Our Galaxy', Icons.auto_awesome_outlined, const Galaxy()),
        ('Relationship tree', Icons.park_outlined, const TreeView()),
        ('Time capsules', Icons.inventory_2_outlined, const Capsules()),
        ('Love letters', Icons.mail_outline, const Letters()),
        ('Bucket list', Icons.flag_outlined, const Goals()),
        ('Calendar', Icons.event_outlined, const CalendarView()),
        ('Daily check-in', Icons.spa_outlined, const Checkins()),
        (
          'Question of the day',
          Icons.chat_bubble_outline,
          const DailyQuestion(),
        ),
        ('Love Ping', Icons.send_outlined, const LovePing()),
        ('Distance', Icons.place_outlined, const DistanceView()),
        ('Couple avatars', Icons.face_outlined, const Avatars()),
        (
          'Relationship timeline',
          Icons.timeline_outlined,
          const RelationshipTimeline(),
        ),
        ('Settings', Icons.settings_outlined, SettingsView(device)),
      ])
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(item.$2),
          title: LocalizedText(item.$1),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => page(context, item.$3),
        ),
    ],
  );
}
