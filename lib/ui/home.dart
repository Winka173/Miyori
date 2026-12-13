import 'package:intl/intl.dart' show NumberFormat;
import 'package:material_ui/material_ui.dart';

import '../core/device.dart';
import '../core/destination.dart';
import '../core/calendar.dart';
import '../core/domain.dart';
import '../core/inbox.dart';
import '../core/profile.dart';
import '../core/reminders.dart';
import 'booth.dart';
import 'chibi_moments.dart';
import 'cloud_counter_card.dart';
import 'cloud_space.dart' show CloudScope;
import 'connect.dart';
import 'couple_journal.dart';
import '../core/cloud_touch.dart';
import 'design.dart';
import 'firsts.dart';
import 'love_gestures.dart';
import 'today_card.dart';
import 'partner_care.dart';
import 'passport.dart';
import 'relationship_book.dart';
import 'scrapbook.dart';
import 'wallpaper.dart';
import 'wrapped.dart';
import 'forms.dart';
import 'haptics.dart';
import 'journal.dart';
import 'inbox.dart';
import 'plans.dart';
import 'platform_settings.dart';
import 'post.dart';
import 'strings.dart';
import 'transfer.dart';
import 'trash.dart';
import 'world_views.dart';
import '../core/cloud_avatar.dart';

const dashboardSections = [
  'Daily ritual',
  'Upcoming',
  'Latest memories',
  'Recent activity',
  'Our world',
];

const _moduleTones = <Destination, CandyTone>{
  Destination.booth: CandyTone.rose,
  Destination.memories: CandyTone.butter,
  Destination.calendar: CandyTone.sky,
  Destination.ping: CandyTone.rose,
  Destination.galaxy: CandyTone.lavender,
  Destination.tree: CandyTone.mint,
  Destination.goals: CandyTone.butter,
  Destination.widgets: CandyTone.sky,
};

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
  description: 'Changing the start date recalculates your time together and next anniversary. Who can see it: you, and your partner once you share a transfer package with them or publish the counter in Cloud space. Encrypted backups include this date, and home-screen widgets you add can show it.',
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
    final active = world
        .list('booth')
        .where(
          (e) =>
              !SessionPhase.values.byName(e.data['phase'] as String).terminal,
        )
        .firstOrNull;
    final alerts = CloudScope.maybeOf(context)?.alerts;
    final unread = openLink == null
        ? 0
        : inboxUnread(
            world,
            remoteCount: alerts?.signedIn == true ? alerts!.unread : 0,
            remoteEvents: alerts?.unreadEvents ?? const {},
          );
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
    MiyoriFeedback.attach(world.preferences);
    // Someone checked in "Angry" today: the two drift apart under a grey
    // cloud until a love ping is sent either way after it.
    final angry = world
        .list('checkin')
        .where((e) => e.date == today && e.title == 'Angry')
        .fold<Entry?>(
          null,
          (last, e) =>
              last == null || e.updated.isAfter(last.updated) ? e : last,
        );
    final love = CloudScope.maybeOf(context)?.love;
    final madeUp =
        angry != null &&
        (world.list('ping').any((p) => p.updated.isAfter(angry.updated)) ||
            (love?.recent.any((p) => p.instant.isAfter(angry.updated)) ??
                false));
    final sulk = angry == null || madeUp
        ? null
        : angry.owner == world.me
        ? _Sulk.me
        : _Sulk.partner;
    // Big days get a full celebration once: 100, 200, 300, 365, 500, 1000
    // days and every anniversary.
    final days = together.days;
    final milestoneKey = together.countdown == 0 && days >= 365
        ? 'celebrated/anniversary-${now.year}'
        : const {100, 200, 300, 365, 500, 1000, 1500, 2000}.contains(days)
        ? 'celebrated/days-$days'
        : null;
    if (openLink != null &&
        milestoneKey != null &&
        world.preferences[milestoneKey] != true) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!context.mounted || world.preferences[milestoneKey] == true) {
          return;
        }
        await world.setting(milestoneKey, true);
        if (context.mounted) {
          celebrate(
            context,
            text: milestoneKey.contains('anniversary')
                ? 'Happy anniversary!'
                : strings.daysTogether(days),
          );
        }
      });
    }
    return Scaffold(
      appBar: AppBar(
        title: customSpaceTitle(world.space)
            ? Tooltip(
                message: context.miyoriLabel('Relationship name'),
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => renameRelationship(context),
                  child: Text(
                    world.spaceTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              )
            : const Text('Miyori'),
        actions: [
          if (openLink != null)
            IconButton(
              tooltip: strings.activity(unread),
              icon: Badge(
                isLabelVisible: unread > 0,
                // The tooltip already says how many are unread; the bare
                // number alone would replace it for screen readers.
                label: ExcludeSemantics(
                  child: Text(unread > 99 ? '99+' : '$unread'),
                ),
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
      // Pull down for hearts; with a partner it also syncs the space.
      body: BalloonRefresh(
        onRefresh: () async {
          flyHearts(context, count: 6);
          final cloud = CloudScope.maybeOf(context);
          if (cloud != null && cloud.paired && !cloud.refreshing) {
            await cloud.refresh();
          }
        },
        child: Content(
          children: [
            Text(
              strings.hello(world.myName),
              style: Theme.of(context).textTheme.headlineLarge,
            ),
            Text(
              MaterialLocalizations.of(context).formatFullDate(now),
              style: TextStyle(color: colors.onSurfaceVariant),
            ),
            const SizedBox(height: 4),
            // Double-tap the couple for a heart, hold to let hearts stream.
            HoldHearts(
              child: LoveTap(
                onLove: () async {
                  if (world.preferences['heartHintSeen'] != true) {
                    await world.setting('heartHintSeen', true);
                  }
                  return true;
                },
                child: _TogetherNow(
                  builder: (context, bothHere) => _LoveHero(
                    together: bothHere,
                    sulk: bothHere ? null : sulk,
                    me: world.profile?.data['avatar'] as Json?,
                    partner: partnerAvatar(world),
                    names: '${world.myName} & ${world.partnerName}',
                    semantic: switch (counter) {
                      'Calendar' =>
                        '${strings.calendarAge(age.years, age.months, age.days, spoken: true)} ${context.miyoriLabel('together')}',
                      'Weeks' =>
                        '${strings.weeksTogether(together.days ~/ 7)} ${context.miyoriLabel('together')}',
                      _ => strings.daysTogether(together.days),
                    },
                    value: counter == 'Calendar'
                        ? strings.calendarAge(age.years, age.months, age.days)
                        : counter == 'Weeks'
                        ? strings.weeksTogether(together.days ~/ 7)
                        : NumberFormat.decimalPattern(strings.language)
                              .format(together.days),
                    big: counter == 'Days',
                    valueKey: '$counter/${together.days}',
                    unit: context.miyoriLabel(switch (counter) {
                      'Days' when together.days == 1 => 'day together',
                      'Days' => 'days together',
                      _ => 'together',
                    }),
                    countdown: strings.anniversaryCountdown(
                      together.countdown,
                      world.space?.data['anniversaryTitle'] as String?,
                    ),
                    progress: (1 - together.countdown / 365).clamp(0.0, 1.0),
                    onAvatars: () => page(context, const Avatars()),
                    onTimeline: () =>
                        page(context, const RelationshipTimeline()),
                  ),
                ),
              ),
            ),
            // Gestures are invisible until someone tells you; the hint goes
            // away after the first double-tap.
            if (world.preferences['heartHintSeen'] != true)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  context.miyoriLabel(
                    'Double-tap us for a heart, or hold for a shower of them',
                  ),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: colors.onSurfaceVariant,
                    fontSize: 12.5,
                  ),
                ),
              ),
            const SizedBox(height: Content.blockSpacing),
            Panel(
              tone: CandyTone.butter,
              stitched: true,
              onTap: () => createJournalEntry(context),
              child: Row(
                children: [
                  const _Blob(
                    color: Color(0xffffe08a),
                    child: Icon(Icons.edit_note_rounded, size: 30),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        LocalizedText(
                          'Write in Our Journal',
                          style: Theme.of(context).textTheme.titleLarge
                              ?.copyWith(
                                color: CandyColors.of(
                                  context,
                                  tone: CandyTone.butter,
                                ).onTone,
                              ),
                        ),
                        const LocalizedText(
                          'A thought, a photo, or how you feel.',
                        ),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_right_rounded),
                ],
              ),
            ),
            if (openLink != null && favorites.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 16, bottom: 8),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 12,
                  alignment: WrapAlignment.spaceAround,
                  children: [
                    for (final (label, icon, destination) in _homeModules)
                      if (favorites.contains(destination.name))
                        _QuickAction(
                          label: label,
                          icon: icon,
                          tone: _moduleTones[destination] ?? CandyTone.primary,
                          onTap: () =>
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
              Panel(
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
            if (recentPing != null && recentPing.date == today)
              Panel(
                onTap: () => page(context, const LovePing()),
                child: Text('${world.partnerName} · ${recentPing.title}'),
              ),
            for (final card in cards.where((e) => !hidden.contains(e)))
              ...switch (card) {
                'Daily ritual' => [
                  const Section('A moment for you', localize: true),
                  const TodayTogether(),
                  const OnThisDay(),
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
                        leading: const CandyIcon(
                          Icons.event_available_outlined,
                          size: 36,
                        ),
                        title: const LocalizedText('Plan something together'),
                        onTap: () => page(context, eventEditor()),
                      ),
                    ),
                  for (final event in upcoming.take(3))
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const CandyIcon(Icons.event_outlined, size: 36),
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
                      art: 'journal',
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
                      leading: CandyIcon(Icons.auto_awesome_outlined, size: 36),
                      title: LocalizedText('See your stars'),
                      trailing: Icon(Icons.chevron_right),
                    ),
                  ),
                  // Same card as the stars row above, so the three line up.
                  Panel(
                    onTap: () => page(context, const TreeView()),
                    child: const ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: CandyIcon(Icons.park_outlined, size: 36),
                      title: LocalizedText('Relationship tree'),
                      trailing: Icon(Icons.chevron_right),
                    ),
                  ),
                  Panel(
                    onTap: () => page(context, const Goals()),
                    child: ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const CandyIcon(Icons.flag_outlined, size: 36),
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
                    ),
                  ),
                ],
                _ => <Widget>[],
              },
          ],
        ),
      ),
    );
  }
}

class _Blob extends StatelessWidget {
  const _Blob({required this.color, required this.child});
  final Color color;
  final Widget child;
  @override
  Widget build(BuildContext context) => Container(
    width: 52,
    height: 48,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: color.withValues(alpha: .55),
      borderRadius: const BorderRadius.all(Radius.elliptical(26, 24)),
    ),
    child: IconTheme.merge(
      data: const IconThemeData(color: KeoBong.line),
      child: child,
    ),
  );
}

class _QuickAction extends StatelessWidget {
  const _QuickAction({
    required this.label,
    required this.icon,
    required this.tone,
    required this.onTap,
  });
  final String label;
  final IconData icon;
  final CandyTone tone;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => SizedBox(
    width: 82,
    child: Column(
      children: [
        CandyCard(
          tone: tone,
          radius: 22,
          padding: const EdgeInsets.all(12),
          onTap: onTap,
          child: Icon(
            icon,
            size: 30,
            color: Theme.of(context).brightness == Brightness.dark
                ? CandyColors.of(context, tone: tone).onTone
                : KeoBong.line,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          context.miyoriLabel(label),
          textAlign: TextAlign.center,
          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
        ),
      ],
    ),
  );
}

/// Home hero: the couple's chibis peek over a candy card holding the
/// together counter.
bool get _sleepy {
  final hour = DateTime.now().hour;
  return hour >= 23 || hour < 6;
}

/// Joins the couple's "together now" channel while Home is shown, only when
/// this person turned on "Show when we're both here", and tells [builder]
/// whether the partner has Miyori open too (they must have it on as well).
class _TogetherNow extends StatefulWidget {
  const _TogetherNow({required this.builder});
  final Widget Function(BuildContext context, bool together) builder;
  @override
  State<_TogetherNow> createState() => _TogetherNowState();
}

class _TogetherNowState extends State<_TogetherNow> {
  CloudTouch? _touch;
  bool _together = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final world = WorldScope.of(context);
    final allowed = world.preferences[togetherSetting] == true;
    final touch = allowed ? CloudScope.maybeOf(context)?.touch() : null;
    if (!identical(touch, _touch)) {
      _touch
        ?..removeListener(_changed)
        ..detach(this);
      _touch = touch
        ?..addListener(_changed)
        ..attach(this, kiss: false);
      _changed();
    }
  }

  void _changed() {
    final together = _touch?.partnerOnline ?? false;
    if (together == _together || !mounted) return;
    if (together) MiyoriFeedback.light(context);
    setState(() => _together = together);
  }

  @override
  void dispose() {
    _touch
      ?..removeListener(_changed)
      ..detach(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _together);
}

/// Which chibi is sulking on Home today, if any.
enum _Sulk { me, partner }

class _LoveHero extends StatelessWidget {
  const _LoveHero({
    this.together = false,
    this.sulk,
    required this.me,
    required this.partner,
    required this.names,
    required this.semantic,
    required this.value,
    required this.big,
    required this.valueKey,
    required this.unit,
    required this.countdown,
    required this.progress,
    required this.onAvatars,
    required this.onTimeline,
  });
  final Json? me, partner;

  /// Both of you have Miyori open right now: the chibis lean in and hug.
  final bool together;

  /// One of you checked in "Angry": the two lean away from each other.
  final _Sulk? sulk;
  final String names, semantic, value, valueKey, unit, countdown;
  final bool big;
  final double progress;
  final VoidCallback onAvatars, onTimeline;

  static const _peek = 104.0;
  static const _overlap = 22.0;

  Widget _paw(Json? avatar, {double? left, double? right}) {
    final skin =
        Chibi.skins[((avatar?['skin'] as num?)?.toInt() ?? 2).clamp(0, 5)];
    return Positioned(
      left: left,
      right: right,
      top: _peek - _overlap - 8,
      child: Container(
        width: 22,
        height: 14,
        decoration: BoxDecoration(
          color: skin,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: KeoBong.line, width: 2.2),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final still = KeoBong.still(context);
    return LayoutBuilder(
      builder: (context, box) => _stack(context, scheme, still, box.maxWidth),
    );
  }

  Widget _stack(
    BuildContext context,
    ColorScheme scheme,
    bool still,
    double width,
  ) {
    // Together, the two meet in the middle whatever the screen width.
    final inward = width.isFinite
        ? (width / 2 - _peek + 6).clamp(14.0, 400.0)
        : 58.0;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        const Positioned(
          left: -20,
          right: -20,
          top: 0,
          height: 150,
          child: SkyDecor([
            CloudDeco(Offset(-.04, .1), 120),
            CloudDeco(Offset(.7, .02), 130),
            CloudDeco(Offset(.4, .28), 70),
            SparkleDeco(Offset(.9, .72), 9),
            SparkleDeco(Offset(.12, .78), 6),
            SparkleDeco(Offset(.36, .12), 5, white: true),
          ]),
        ),
        AnimatedPositioned(
          duration: still ? Duration.zero : const Duration(milliseconds: 650),
          curve: Curves.elasticOut,
          left: together
              ? inward
              : sulk != null
              ? 0
              : 14,
          top: 0,
          child: Tooltip(
            message: context.miyoriLabel('Couple avatars'),
            child: _Lean(
              away: sulk != null,
              left: true,
              cloud: sulk == _Sulk.me,
              child: LivelyChibi(
                // Late at night the two of you doze off.
                Chibi.of(
                  me,
                  size: _peek,
                  mood: together
                      ? ChibiMood.happy
                      : _sleepy
                      ? ChibiMood.sleep
                      : ChibiMood.smile,
                ),
                lean: 1,
                onTap: onAvatars,
              ),
            ),
          ),
        ),
        AnimatedPositioned(
          duration: still ? Duration.zero : const Duration(milliseconds: 650),
          curve: Curves.elasticOut,
          right: together
              ? inward
              : sulk != null
              ? 0
              : 14,
          top: 0,
          child: _Lean(
            away: sulk != null,
            left: false,
            cloud: sulk == _Sulk.partner,
            child: LivelyChibi(
              Chibi.of(
                partner,
                partner: true,
                mood: together
                    ? ChibiMood.happy
                    : _sleepy
                    ? ChibiMood.sleep
                    : ChibiMood.happy,
                size: _peek,
              ),
              delay: const Duration(milliseconds: 1300),
              lean: -1,
              onTap: onAvatars,
            ),
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          top: together ? 18 : 34,
          height: 40,
          child: together
              ? Semantics(
                  label: context.miyoriLabel('You are both here right now'),
                  child: const Center(child: PulsingHeart(size: 30)),
                )
              : sulk != null
              ? const SizedBox.shrink()
              : const SkyDecor([HeartDeco(Offset(.5, .5), 15)]),
        ),
        Padding(
          padding: const EdgeInsets.only(top: _peek - _overlap),
          child: CandyCard(
            padding: const EdgeInsets.fromLTRB(18, 22, 18, 16),
            child: Column(
              children: [
                Text(
                  names,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: scheme.onSurfaceVariant,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                Semantics(
                  label: semantic,
                  excludeSemantics: true,
                  child: AnimatedSwitcher(
                    duration: still
                        ? Duration.zero
                        : const Duration(milliseconds: 350),
                    child: Shine(
                      key: ValueKey(valueKey),
                      child: RollingNumber(value, size: big ? 76 : 34),
                    ),
                  ),
                ),
                ExcludeSemantics(
                  child: Text(
                    unit,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                const SizedBox(height: 14),
                Semantics(
                  button: true,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: onTimeline,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Column(
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  countdown,
                                  style: TextStyle(
                                    color: scheme.onSurfaceVariant,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 13,
                                  ),
                                ),
                              ),
                              Icon(
                                Icons.chevron_right_rounded,
                                color: scheme.primary,
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          ExcludeSemantics(child: _HeartProgress(progress)),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        _paw(me, left: 36),
        _paw(me, left: 82),
        _paw(partner, right: 82),
        _paw(partner, right: 36),
      ],
    );
  }
}

class _HeartProgress extends StatelessWidget {
  const _HeartProgress(this.value);
  final double value;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, box) => SizedBox(
        height: 22,
        child: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.centerLeft,
          children: [
            Container(
              height: 12,
              decoration: BoxDecoration(
                color: scheme.primaryContainer,
                borderRadius: BorderRadius.circular(6),
              ),
            ),
            Container(
              height: 12,
              width: box.maxWidth * value,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(6),
                gradient: const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0xfff58ca8), KeoBong.strawberry],
                ),
              ),
            ),
            Positioned(
              left: (box.maxWidth * value - 12).clamp(0, box.maxWidth - 24),
              child: const SizedBox(
                width: 24,
                height: 22,
                child: SkyDecor([
                  HeartDeco(Offset(.5, .5), 10, color: Colors.white),
                ]),
              ),
            ),
          ],
        ),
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
              'This moves the milestone to Trash. You can restore it from Our timeline.',
              'Delete',
            );
            if (!approved || !context.mounted) return;
            final removed = await moveToTrash(
              context,
              item,
              'Milestone moved to trash.',
            );
            if (removed != null && context.mounted) Navigator.pop(context);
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
              final saved = await world.save(
                item.kind,
                {'celebrated': true},
                id: id,
                merge: true,
                expectedOperation: item.operation,
              );
              if (context.mounted) {
                offerUndo(
                  context,
                  'Here’s to another moment together!',
                  before: item,
                  after: saved,
                );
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
      actions: const [TrashButton(kind: 'milestone', title: 'Milestone trash')],
      fab: FloatingActionButton.extended(
        label: const LocalizedText('Milestone'),
        icon: const Icon(Icons.add),
        onPressed: () => _addMilestone(context, DateTime.parse(start)),
      ),
      children: [
        Scene(
          artwork: SceneArtwork.timeline,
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
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final colors = Theme.of(context).colorScheme;
    final start = DateTime.tryParse(world.relationshipStart);
    return Frame(
      localizeTitle: true,
      title: 'Us',
      children: [
        SizedBox(
          height: 200,
          child: Stack(
            alignment: Alignment.bottomCenter,
            children: [
              const Positioned.fill(
                child: SkyDecor([
                  CloudDeco(Offset(-.06, .12), 110),
                  CloudDeco(Offset(.76, .04), 110),
                  HeartDeco(Offset(.5, .14), 13),
                  HeartDeco(Offset(.41, .06), 6, color: Color(0xfff7a1b4)),
                  HeartDeco(Offset(.59, .05), 7, color: Color(0xfff9c2cf)),
                  SparkleDeco(Offset(.3, .3), 6),
                  SparkleDeco(Offset(.72, .34), 5),
                ]),
              ),
              Positioned(
                bottom: 2,
                child: Container(
                  width: 260,
                  height: 30,
                  decoration: BoxDecoration(
                    color: colors.primaryContainer,
                    borderRadius: const BorderRadius.all(
                      Radius.elliptical(130, 15),
                    ),
                  ),
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  LivelyChibi(
                    Chibi.of(
                      world.profile?.data['avatar'] as Json?,
                      mood: ChibiMood.happy,
                      pose: ChibiPose.wave,
                      full: true,
                      size: 108,
                    ),
                    lean: 1,
                    hop: true,
                  ),
                  const SizedBox(width: 6),
                  LivelyChibi(
                    Chibi.of(
                      partnerAvatar(world),
                      partner: true,
                      mood: ChibiMood.happy,
                      pose: ChibiPose.heart,
                      full: true,
                      size: 108,
                    ),
                    delay: const Duration(milliseconds: 1500),
                    lean: -1,
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Text(
          '${world.myName} & ${world.partnerName}',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.headlineMedium,
        ),
        if (start != null)
          Text(
            '${context.miyoriLabel('Together since')} ${MaterialLocalizations.of(context).formatMediumDate(start)}',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: colors.onSurfaceVariant,
              fontWeight: FontWeight.w800,
            ),
          ),
        // Us is the couple and what they keep; doing things together lives
        // in Together, so no tile appears on both tabs.
        const Section('Our profile', localize: true),
        FeatureGrid([
          (
            'Couple avatars',
            Icons.face_rounded,
            const Avatars(),
            CandyTone.butter,
          ),
          (
            'Love languages',
            Icons.volunteer_activism_rounded,
            const PartnerCare(),
            CandyTone.primary,
          ),
          (
            'Distance',
            Icons.place_rounded,
            const DistanceView(),
            CandyTone.sky,
          ),
          (
            MiyoriStrings.of(context).settings,
            Icons.settings_rounded,
            SettingsView(device),
            CandyTone.primary,
          ),
        ]),
        const Section('Keepsakes', localize: true),
        const FeatureGrid([
          ('Photobooth', Icons.camera_alt_rounded, Booth(), CandyTone.rose),
          ('Memories', Icons.photo_album_rounded, Memories(), CandyTone.butter),
          (
            'Photo Scrapbook',
            Icons.collections_rounded,
            ScrapbookLibrary(),
            CandyTone.butter,
          ),
          (
            'Relationship Book',
            Icons.auto_stories_rounded,
            RelationshipBookPage(),
            CandyTone.rose,
          ),
          (
            'Our Firsts',
            Icons.collections_bookmark_rounded,
            OurFirsts(),
            CandyTone.lavender,
          ),
          (
            'Couple Passport',
            Icons.local_post_office_rounded,
            CouplePassport(),
            CandyTone.sky,
          ),
          (
            'Time capsules',
            Icons.inventory_2_rounded,
            Capsules(),
            CandyTone.sky,
          ),
          (
            'Our Galaxy',
            Icons.auto_awesome_rounded,
            Galaxy(),
            CandyTone.lavender,
          ),
          ('Relationship tree', Icons.park_rounded, TreeView(), CandyTone.mint),
          (
            'Relationship timeline',
            Icons.timeline_rounded,
            RelationshipTimeline(),
            CandyTone.primary,
          ),
          (
            'Love Wrapped',
            Icons.celebration_rounded,
            LoveWrapped(),
            CandyTone.lavender,
          ),
          (
            'Couple Wallpapers',
            Icons.wallpaper_rounded,
            CoupleWallpapers(),
            CandyTone.sky,
          ),
        ]),
      ],
    );
  }
}

/// Tilts a hero chibi away from the other one while they sulk, with a grey
/// cloud over the one who is upset. Springs back when they make up.
class _Lean extends StatelessWidget {
  const _Lean({
    required this.away,
    required this.left,
    required this.cloud,
    required this.child,
  });
  final bool away, left, cloud;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final still = KeoBong.still(context);
    return Stack(
      clipBehavior: Clip.none,
      alignment: Alignment.topCenter,
      children: [
        AnimatedRotation(
          turns: away ? (left ? -.03 : .03) : 0,
          alignment: Alignment.bottomCenter,
          duration: still ? Duration.zero : const Duration(milliseconds: 600),
          curve: Curves.elasticOut,
          child: child,
        ),
        if (cloud) const Positioned(top: -26, child: SulkCloud(size: 42)),
      ],
    );
  }
}
