import 'dart:io';
import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/calendar.dart';
import '../core/date_ideas.dart';
import '../core/domain.dart';
import '../core/event_reminders.dart';
import 'design.dart';
import 'field_dialog.dart';
import 'kept.dart';
import 'strings.dart';
import 'forms.dart';
import 'home.dart' show MilestoneDetail;
import 'journal.dart';
import 'trash.dart';
import 'wishlist.dart' show WishlistView;
import 'world_views.dart' show TreeView;

const goalCategories = [
  'Travel',
  'Food',
  'Adventure',
  'Entertainment',
  'Personal growth',
  'Relationship',
  'Photography',
  'Everyday activities',
  'Anniversary',
  'Dates',
  'Learning',
  'Home',
  'Fitness & wellbeing',
  'Creative',
  'Milestones',
  'Other',
];
Widget goalEditor({
  Entry? entry,
  String? idea,
  Json initial = const {},
  String? id,
}) => EntryEditor(
  title: entry == null ? 'A new adventure' : 'Edit adventure',
  kind: 'goal',
  existing: entry,
  id: id,
  initial: {'title': ?idea, ...initial},
  media: true,
  visibility: true,
  fields: const [
    Field('title', 'What would you like to do?', required: true),
    Field('body', 'Why it matters', lines: 3),
    Field('date', 'Target date', date: true),
    Field('reminder', 'Reminder date', date: true),
    Field('location', 'Where'),
    Field('budget', 'Estimated budget'),
    Field('category', 'Category', choices: goalCategories),
    Field('customCategory', 'Custom category'),
    Field('priority', 'Priority', choices: ['Someday', 'Soon', 'Important']),
    Field('checklist', 'Checklist, one step per line', lines: 4),
  ],
);

class Goals extends StatefulWidget {
  const Goals({super.key});

  @override
  State<Goals> createState() => _GoalsState();
}

enum _GoalView { list, board, upcoming }

class _GoalsState extends State<Goals> {
  _GoalView view = _GoalView.list;
  String query = '', category = 'All categories', sort = 'Recent';
  bool favorites = false;

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final goals = world.list('goal');
    final open = goals.where((e) => GoalStatus.of(e).canPlan).toList();
    final completed = goals
        .where((e) => GoalStatus.of(e) == GoalStatus.completed)
        .length;
    String categoryOf(Entry e) {
      final custom = e.data['customCategory']?.toString().trim() ?? '';
      return custom.isNotEmpty ? custom : e.data['category']?.toString() ?? '';
    }

    bool pinned(Entry e) => world.preferences['favorite/${e.id}'] == true;
    final categories = {for (final goal in goals) categoryOf(goal)}
      ..remove('')
      ..remove('All categories');
    final today = dayKey(DateTime.now());
    final filtered =
        goals.where((goal) {
          final status = GoalStatus.of(goal);
          if (view == _GoalView.list && status == GoalStatus.archived) {
            return false;
          }
          if (view == _GoalView.upcoming &&
              (!status.canPlan || goal.date.compareTo(today) < 0)) {
            return false;
          }
          if (favorites && !pinned(goal)) return false;
          if (categories.contains(category) && categoryOf(goal) != category) {
            return false;
          }
          final keywords = [
            goal.title,
            goal.body,
            goal.data['location'],
            categoryOf(goal),
          ].join(' ').toLowerCase();
          return keywords.contains(query.toLowerCase());
        }).toList()..sort((a, b) {
          if (view == _GoalView.upcoming) return a.date.compareTo(b.date);
          if (pinned(a) != pinned(b)) return pinned(a) ? -1 : 1;
          if (sort == 'Name') {
            return a.title.toLowerCase().compareTo(b.title.toLowerCase());
          }
          if (sort == 'Target date') {
            return (a.date.isEmpty ? '9999' : a.date).compareTo(
              b.date.isEmpty ? '9999' : b.date,
            );
          }
          return b.updated.compareTo(a.updated);
        });

    return Frame(
      title: context.miyoriLabel('Bucket list'),
      actions: [
        // Wishes share the bucket list's tile.
        IconButton(
          tooltip: context.miyoriLabel('Love Wishlist'),
          icon: const Icon(Icons.card_giftcard_rounded),
          onPressed: () => page(context, const WishlistView()),
        ),
        const TrashButton(kind: 'goal', title: 'Bucket list trash'),
      ],
      fab: FloatingActionButton.extended(
        label: const LocalizedText('Add a goal'),
        icon: const Icon(Icons.add),
        onPressed: () => page(context, goalEditor()),
      ),
      children: [
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              LocalizedText(
                'Places to go, things to try',
                style: Theme.of(context).textTheme.headlineMedium,
              ),
              const SizedBox(height: 10),
              Text(
                MiyoriStrings.of(context)
                    .adventuresCompleted(completed, goals.length),
              ),
              const SizedBox(height: 5),
              LinearProgressIndicator(
                value: goals.isEmpty ? 0 : completed / goals.length,
                borderRadius: BorderRadius.circular(8),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          children: [
            OutlinedButton.icon(
              icon: const Icon(Icons.shuffle),
              label: const LocalizedText('Pick a goal'),
              onPressed: open.isEmpty
                  ? null
                  : () => page(
                      context,
                      GoalDetail(open[Random().nextInt(open.length)].id),
                    ),
            ),
            OutlinedButton.icon(
              icon: const Icon(Icons.lightbulb_outline),
              label: const LocalizedText('Weekend ideas'),
              onPressed: () => page(
                context,
                Frame(
                  title: 'Weekend ideas',
                  localizeTitle: true,
                  children: [
                    for (final idea in dateIdeaCatalog)
                      ListTile(
                        title: Text(idea.title(MiyoriStrings.of(context).vi)),
                        trailing: const Icon(Icons.add_circle_outline),
                        onTap: () => page(
                          context,
                          goalEditor(
                            idea: idea.title(MiyoriStrings.of(context).vi),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            OutlinedButton.icon(
              icon: const Icon(Icons.near_me_outlined),
              label: const LocalizedText('Explore nearby'),
              onPressed: () => protect(context, () async {
                final location = world
                    .list('location')
                    .where((e) => e.owner == world.me)
                    .firstOrNull
                    ?.title;
                final strings = MiyoriStrings.of(context);
                final places = strings.label('parks cafes museums');
                final query = location == null
                    ? (strings.vi ? '$places gần đây' : '$places near me')
                    : (strings.vi
                          ? '$places gần $location'
                          : '$places near $location');
                if (!await launchUrl(
                  Uri.https('www.google.com', '/maps/search/', {
                    'api': '1',
                    'query': query,
                  }),
                  mode: LaunchMode.externalApplication,
                )) {
                  throw StateError('Maps unavailable.');
                }
              }),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          children: [
            for (final option in _GoalView.values)
              ChoiceChip(
                label: LocalizedText(switch (option) {
                  _GoalView.list => 'List',
                  _GoalView.board => 'Board',
                  _GoalView.upcoming => 'Upcoming',
                }),
                selected: view == option,
                onSelected: (_) => setState(() => view = option),
              ),
            FilterChip(
              showCheckmark: false,
              avatar: ChipMark(
                selected: favorites,
                icon: Icons.push_pin_outlined,
              ),
              label: const LocalizedText('Pinned'),
              selected: favorites,
              onSelected: (value) => setState(() => favorites = value),
            ),
          ],
        ),
        const SizedBox(height: 8),
        TextField(
          decoration: InputDecoration(
            labelText: context.miyoriLabel('Search adventures'),
            prefixIcon: Icon(Icons.search),
          ),
          onChanged: (value) => setState(() => query = value.trim()),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 12,
          children: [
            SizedBox(
              width: min(MediaQuery.sizeOf(context).width - 48, 200),
              child: DropdownButton<String>(
                isExpanded: true,
                value: categories.contains(category)
                    ? category
                    : 'All categories',
                items: ['All categories', ...categories]
                    .map(
                      (value) => DropdownMenuItem(
                        value: value,
                        child: Text(
                          context.miyoriLabel(value),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    )
                    .toList(),
                onChanged: (value) => setState(() => category = value!),
              ),
            ),
            if (view != _GoalView.upcoming)
              DropdownButton<String>(
                value: sort,
                items: ['Recent', 'Name', 'Target date']
                    .map(
                      (value) => DropdownMenuItem(
                        value: value,
                        child: LocalizedText(value),
                      ),
                    )
                    .toList(),
                onChanged: (value) => setState(() => sort = value!),
              ),
          ],
        ),
        if (goals.isEmpty)
          const Empty(
            'Something to look forward to',
            'Add an adventure you would like to share.',
            Icons.explore_outlined,
            localize: true,
          )
        else if (filtered.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 24),
            child: LocalizedText('No adventures match this view.'),
          )
        else if (view == _GoalView.board) ...[
          for (final status in GoalStatus.values)
            if (filtered.any((goal) => GoalStatus.of(goal) == status))
              Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    LocalizedText(
                      status.label,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    for (final goal in filtered.where(
                      (e) => GoalStatus.of(e) == status,
                    ))
                      goalRow(context, goal, pinned(goal)),
                  ],
                ),
              ),
        ] else ...[
          for (final goal in filtered.where(
            (e) => GoalStatus.of(e) != GoalStatus.completed,
          ))
            Kept(
              id: goal.id,
              view: view,
              child: goalRow(context, goal, pinned(goal)),
            ),
          if (filtered.any((e) => GoalStatus.of(e) == GoalStatus.completed))
            const Section('Adventures we’ve had', localize: true),
          for (final goal in filtered.where(
            (e) => GoalStatus.of(e) == GoalStatus.completed,
          ))
            Kept(
              id: goal.id,
              view: view,
              child: goalRow(context, goal, pinned(goal)),
            ),
        ],
      ],
    );
  }

  Widget goalRow(BuildContext context, Entry item, bool pinned) => ListTile(
    leading: Icon(
      GoalStatus.of(item) == GoalStatus.completed
          ? Icons.check_circle_outline
          : Icons.flag_outlined,
    ),
    title: Text(item.title),
    subtitle: Text(
      [
        context.miyoriLabel(GoalStatus.of(item).label),
        if ((item.data['category'] as String? ?? '').isNotEmpty)
          context.miyoriLabel(item.data['category'] as String),
        if (item.date.isNotEmpty) displayDate(context, item.date),
        if (item.isPrivate) context.miyoriLabel('Personal'),
      ].join(' · '),
    ),
    trailing: pinned
        ? Icon(
            Icons.push_pin_outlined,
            semanticLabel: context.miyoriLabel('Pinned'),
          )
        : null,
    onTap: () => page(context, GoalDetail(item.id)),
  );
}

class GoalDetail extends StatelessWidget {
  const GoalDetail(this.id, {super.key});
  final String id;
  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final item = world.entry(id);
    if (item == null || item.deleted) {
      return const Frame(title: 'Adventure', localizeTitle: true, children: []);
    }
    final status = GoalStatus.of(item);
    final done = status == GoalStatus.completed;
    final pinned = world.preferences['favorite/${item.id}'] == true;
    final by = item.data['statusBy'];
    final linkedMemory = [
      ...world.list('memory'),
      ...world.list('memory', trash: true),
    ].where((entry) => entry.data['goalSource'] == id).firstOrNull;
    final linkedEvent = world
        .list('event')
        .where((entry) => entry.data['goalSource'] == id)
        .firstOrNull;
    final steps = (item.data['checklist'] as String? ?? '')
        .split('\n')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toSet();
    final checked = List<String>.from(item.data['checked'] as List? ?? []);
    return Frame(
      title: item.title,
      localizeTitle: false,
      actions: [
        IconButton(
          tooltip: context.miyoriLabel(pinned ? 'Unpin goal' : 'Pin goal'),
          onPressed: () => protect(
            context,
            () => world.setting('favorite/${item.id}', !pinned),
          ),
          icon: Icon(pinned ? Icons.push_pin : Icons.push_pin_outlined),
        ),
        IconButton(
          tooltip: context.miyoriLabel('Edit goal'),
          onPressed: () => page(context, goalEditor(entry: item)),
          icon: const Icon(Icons.edit_outlined),
        ),
        IconButton(
          tooltip: context.miyoriLabel('Delete goal'),
          icon: const Icon(Icons.delete_outline),
          onPressed: () async {
            final approved = await confirm(
              context,
              'Delete this goal?',
              'This moves the goal to Trash. You can restore it from the Bucket list.',
              'Delete',
            );
            if (!approved || !context.mounted) return;
            final removed = await moveToTrash(
              context,
              item,
              'Goal moved to trash.',
            );
            if (removed != null && context.mounted) Navigator.pop(context);
          },
        ),
      ],
      children: [
        if (item.body.isNotEmpty) Text(item.body),
        for (final key in ['location', 'priority', 'customCategory', 'budget'])
          if ((item.data[key] as String? ?? '').isNotEmpty)
            Text(
              key == 'priority'
                  ? context.miyoriLabel(item.data[key] as String)
                  : item.data[key] as String,
            ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: LocalizedText(status.label),
          subtitle: by == null
              ? null
              : Text(
                  MiyoriStrings.of(context).updatedBy(
                    by == world.me ? world.myName : world.partnerName,
                  ),
                ),
          trailing: PopupMenuButton<GoalStatus>(
            tooltip: context.miyoriLabel('Change status'),
            icon: const Icon(Icons.more_horiz),
            onSelected: (next) async {
              if (next == GoalStatus.completed) {
                final saved = await page<Entry>(context, _CompleteGoal(item));
                if (saved != null && context.mounted) {
                  offerUndo(
                    context,
                    'Adventure completed.',
                    before: item,
                    after: saved,
                  );
                }
                return;
              }
              await protect(context, () async {
                final saved = await world.save(
                  'goal',
                  {'status': next.name, 'done': false, 'statusBy': world.me},
                  id: id,
                  merge: true,
                  expectedOperation: item.operation,
                );
                if (context.mounted) {
                  offerUndo(
                    context,
                    'Status changed.',
                    before: item,
                    after: saved,
                  );
                }
              });
            },
            itemBuilder: (_) => [
              for (final next in GoalStatus.values)
                if (status != next)
                  PopupMenuItem(value: next, child: LocalizedText(next.label)),
            ],
          ),
        ),
        for (final name in item.media)
          AspectRatio(aspectRatio: 1.6, child: MediaTile(item, name)),
        if (steps.isNotEmpty)
          const Section('Steps along the way', localize: true),
        for (final step in steps)
          CheckboxListTile(
            title: Text(step),
            value: checked.contains(step),
            onChanged: (value) => protect(context, () async {
              final next = {...checked};
              if (value == true) {
                next.add(step);
              } else {
                next.remove(step);
              }
              await world.update(item, {'checked': next.toList()});
            }),
          ),
        if (status.canPlan)
          FilledButton.icon(
            icon: const Icon(Icons.celebration_outlined),
            label: const LocalizedText('Mark complete'),
            onPressed: () async {
              final saved = await page<Entry>(context, _CompleteGoal(item));
              if (saved != null && context.mounted) {
                tapFeedback(context);
                offerUndo(
                  context,
                  'Adventure completed.',
                  before: item,
                  after: saved,
                );
              }
            },
          ),
        if (done) ...[
          if (item.data['completed'] is String && item.data['completed'] != '')
            Text(
              '${context.miyoriLabel('Completed')} ${displayDate(context, item.data['completed'] as String)}',
            ),
          if ((item.data['completionNote'] as String? ?? '').isNotEmpty)
            Text(item.data['completionNote'] as String),
          if (!item.isPrivate)
            Wrap(
              spacing: 8,
              children: [
                TextButton.icon(
                  onPressed: () => page(context, const TreeView()),
                  icon: const Icon(Icons.park_outlined),
                  label: const LocalizedText('View tree growth'),
                ),
              ],
            ),
          OutlinedButton.icon(
            icon: const Icon(Icons.edit_outlined),
            label: const LocalizedText('Edit completion'),
            onPressed: () => page(context, _CompleteGoal(item)),
          ),
          OutlinedButton.icon(
            icon: const Icon(Icons.ios_share),
            label: const LocalizedText('Share achievement'),
            onPressed: () => page(
              context,
              Keepsake(
                title: item.title,
                subtitle: context.miyoriLabel('An adventure we made happen.'),
              ),
            ),
          ),
          OutlinedButton(
            onPressed: () => page(
              context,
              linkedMemory != null
                  ? MemoryDetail(linkedMemory.id, trash: linkedMemory.deleted)
                  : memoryEditor(
                      id: world.singleton('goal-memory', id),
                      personal: item.isPrivate,
                      initial: {
                        'title': item.title,
                        'body': item.data['completionNote'] ?? item.body,
                        'date':
                            item.data['completed'] ?? dayKey(DateTime.now()),
                        'media': item.media,
                        'goalSource': id,
                      },
                    ),
            ),
            child: LocalizedText(
              linkedMemory == null ? 'Keep in Memories' : 'Open saved memory',
            ),
          ),
          OutlinedButton(
            onPressed: () => page(
              context,
              linkedEvent != null
                  ? EventDetail(linkedEvent.id, linkedEvent.date)
                  : eventEditor(
                      id: world.singleton('goal-celebration', id),
                      personal: item.isPrivate,
                      initial: {
                        'title': MiyoriStrings.of(context)
                            .celebrate(item.title),
                        'category': 'Other',
                        'goalSource': id,
                      },
                    ),
            ),
            child: LocalizedText(
              linkedEvent == null ? 'Plan a celebration' : 'Open celebration',
            ),
          ),
        ],
        Thread(item),
      ],
    );
  }
}

class _CompleteGoal extends StatelessWidget {
  const _CompleteGoal(this.goal);
  final Entry goal;

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    return EntryEditor(
      title: 'Remember this adventure',
      kind: 'goal_completion',
      existing: goal,
      initial: {'completed': dayKey(DateTime.now())},
      media: true,
      fields: const [
        Field('completed', 'Completion date', date: true, required: true),
        Field('completionNote', 'What made it special?', lines: 4),
      ],
      onSave: (data, _, _) async {
        final saved = await world.save(
          'goal',
          {
            'completed': data['completed'],
            'completionNote': data['completionNote'],
            'media': data['media'],
            'status': GoalStatus.completed.name,
            'done': true,
            'statusBy': world.me,
          },
          id: goal.id,
          merge: true,
          expectedOperation: goal.operation,
        );
        if (context.mounted) celebrate(context, text: 'Adventure complete!');
        return saved;
      },
    );
  }
}

const _eventFields = [
  Field('title', 'Event name', required: true),
  Field('date', 'Start date', date: true, required: true),
  Field('timeMode', 'Schedule', choices: ['All day', 'Timed'], required: true),
  Field(
    'time',
    'Start time',
    pick: _pickEventClock,
    visibleWhen: ('timeMode', 'Timed'),
  ),
  Field('endDate', 'End date (optional)', date: true, clearable: true),
  Field(
    'endTime',
    'End time (optional)',
    pick: _pickEventClock,
    clearable: true,
    visibleWhen: ('timeMode', 'Timed'),
  ),
  Field(
    'timezone',
    'Time zone (device local by default)',
    pick: pickCalendarZone,
    visibleWhen: ('timeMode', 'Timed'),
  ),
  Field('location', 'Location'),
  Field('body', 'Plans', lines: 4),
  Field('notes', 'Notes', lines: 3),
];

Future<String?> _pickEventClock(BuildContext context, String current) async {
  final minutes = calendarClockMinutes(current) ?? 19 * 60;
  final chosen = await showTimePicker(
    context: context,
    builder: pickerRoom,
    initialTime: TimeOfDay(hour: minutes ~/ 60, minute: minutes % 60),
  );
  return chosen == null
      ? null
      : calendarClock(chosen.hour * 60 + chosen.minute);
}

Future<String?> pickCalendarZone(
  BuildContext context,
  String current, {
  bool allowDeviceTime = true,
}) => showModalBottomSheet<String>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (_) => _EventZoneSheet(current, allowDeviceTime: allowDeviceTime),
);

class _EventZoneSheet extends StatefulWidget {
  const _EventZoneSheet(this.selected, {required this.allowDeviceTime});
  final String selected;
  final bool allowDeviceTime;

  @override
  State<_EventZoneSheet> createState() => _EventZoneSheetState();
}

class _EventZoneSheetState extends State<_EventZoneSheet> {
  final zones = calendarZoneNames();
  String search = '';
  // The field keeps its text and focus when it joins the list.
  final _field = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final localOption = widget.allowDeviceTime ? 1 : 0;
    final matches = zones
        .where(
          (zone) => zone.replaceAll('_', ' ').toLowerCase().contains(search),
        )
        .toList();
    final media = MediaQuery.of(context);
    // With the keyboard open on a phone held sideways only one field's height
    // is left: the field then scrolls together with what it found.
    final short =
        media.size.height - media.viewInsets.bottom - media.viewPadding.top <
        260;
    final field = TextField(
      key: _field,
      decoration: InputDecoration(
        labelText: context.miyoriLabel('Search time zones'),
        prefixIcon: const Icon(Icons.search),
      ),
      onChanged: (value) => setState(
        () => search = value.trim().replaceAll('_', ' ').toLowerCase(),
      ),
    );
    final lead = short ? 1 : 0;
    return Padding(
      padding: EdgeInsets.only(bottom: media.viewInsets.bottom),
      child: FractionallySizedBox(
        heightFactor: short ? 1 : .85,
        child: Padding(
          padding: EdgeInsets.fromLTRB(16, short ? 0 : 16, 16, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!short) field,
              Expanded(
                child: ListView.builder(
                  padding: short ? const EdgeInsets.only(top: 12) : null,
                  itemCount: max(1, matches.length) + localOption + lead,
                  itemBuilder: (context, row) {
                    if (row < lead) return field;
                    final index = row - lead;
                    if (index == 0 && widget.allowDeviceTime) {
                      return ListTile(
                        title: const LocalizedText('Device local time'),
                        selected: widget.selected.isEmpty,
                        onTap: () => Navigator.pop(context, ''),
                      );
                    }
                    if (matches.isEmpty) {
                      return const ListTile(
                        title: LocalizedText('No matching time zones.'),
                      );
                    }
                    final zone = matches[index - localOption];
                    return ListTile(
                      title: Text(zone.replaceAll('_', ' ')),
                      selected: widget.selected == zone,
                      onTap: () => Navigator.pop(context, zone),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Widget eventEditor({
  Entry? entry,
  Json initial = const {},
  String? id,
  bool? personal,
}) => Builder(
  builder: (context) => EntryEditor(
    title: entry == null ? 'Plan a day' : 'Edit a day',
    kind: 'event',
    existing: entry,
    id: id,
    personal: personal,
    initial: {
      'date': dayKey(DateTime.now()),
      'timeMode':
          calendarClockMinutes(
                '${entry?.data['time'] ?? initial['time'] ?? ''}',
              ) ==
              null
          ? 'All day'
          : 'Timed',
      if (entry != null) 'endDate': eventEndDate(entry),
      if (entry != null)
        'extraReminders': _leadsText(
          context,
          eventReminderLeads(WorldScope.of(context).preferences, entry.id),
        ),
      'linkedRecord': _linkLabel(context, entry?.data ?? initial),
      ...initial,
    },
    description: 'Reminders are saved on this device only, so your partner sets their own. They follow your reminder settings and quiet hours.',
    visibility: true,
    media: true,
    fields: const [
      ..._eventFields,
      Field(
        'category',
        'Occasion',
        choices: [
          'Anniversary',
          'Birthday',
          'Date',
          'Travel',
          'Bucket list',
          'Personal reminder',
          'Milestone',
          'Other',
        ],
      ),
      Field(
        'color',
        'Event color',
        choices: ['Rose', 'Lavender', 'Mint', 'Apricot'],
      ),
      Field('repeat', 'Repeat', choices: calendarRepeat),
      Field(
        'participants',
        'Participants',
        choices: ['Both partners', 'Event creator', 'Creator’s partner'],
      ),
      Field('reminder', 'First reminder date', date: true, clearable: true),
      Field(
        'reminderTime',
        'Reminder time (09:00 by default)',
        pick: _pickEventClock,
        clearable: true,
      ),
      Field(
        'extraReminders',
        'More reminders on this device',
        pick: _pickLeads,
        clearable: true,
      ),
      Field(
        'linkedRecord',
        'Linked goal or memory',
        pick: _pickLink,
        clearable: true,
      ),
    ],
    normalize: normalizeEventTiming,
    onSave: (data, personal, _) async {
      final world = WorldScope.of(context);
      final values = {...data};
      final leads = _parseLeads(
        context,
        values.remove('extraReminders') as String? ?? '',
      );
      if (leads == null) {
        throw const FormatException('Choose reminder times from the list.');
      }
      final link = (values.remove('linkedRecord') as String? ?? '').trim();
      if (link != _linkLabel(context, entry?.data ?? initial)) {
        values
          ..remove('goalSource')
          ..remove('memorySource');
        if (link.isNotEmpty) {
          final target = _linkable(context)
              .where((record) => _recordLabel(context, record) == link)
              .firstOrNull;
          if (target == null) {
            throw const FormatException(
              'Choose the goal or memory to link again.',
            );
          }
          values['${target.kind}Source'] = target.id;
        }
      }
      final Entry saved;
      if (entry == null) {
        saved = await world.save('event', values, id: id, personal: personal);
      } else {
        final changedSchedule =
            entry.date != values['date'] ||
            eventRepeat(entry) != (values['repeat'] ?? 'None');
        if (changedSchedule && eventExceptions(entry).isNotEmpty) {
          if (!context.mounted ||
              !await confirm(
                context,
                'Change the series schedule?',
                'This clears changes and skipped dates saved for the old schedule.',
                'Change schedule',
              )) {
            throw const FormatException('Your series changes are still here.');
          }
          values.remove('exceptions');
        }
        saved = await world.save(
          'event',
          values,
          id: entry.id,
          personal: personal,
          expectedOperation: entry.operation,
        );
      }
      final key = eventRemindersKey(saved.id);
      if (leads.isNotEmpty || world.preferences.containsKey(key)) {
        await world.setting(key, leads);
      }
      return saved;
    },
  ),
);

const _leadLabels = {
  0: 'On the day',
  1: '1 day before',
  2: '2 days before',
  3: '3 days before',
  7: '1 week before',
  14: '2 weeks before',
  30: '30 days before',
};

String _leadsText(BuildContext context, Iterable<int> leads) => [
  for (final lead in leads)
    if (_leadLabels[lead] case final label?) context.miyoriLabel(label),
].join(', ');

List<int>? _parseLeads(BuildContext context, String text) {
  if (text.trim().isEmpty) return const [];
  final byLabel = {
    for (final option in _leadLabels.entries) ...{
      option.value: option.key,
      context.miyoriLabel(option.value): option.key,
    },
  };
  final values = <int>[];
  for (final part in text.split(',')) {
    final lead = byLabel[part.trim()];
    if (lead == null) return null;
    values.add(lead);
  }
  return cleanEventReminderLeads(values);
}

Future<String?> _pickLeads(BuildContext context, String current) async {
  final chosen = {...?_parseLeads(context, current)};
  final saved = await showDialog<Set<int>>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        title: const LocalizedText('More reminders'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const LocalizedText(
                'Choose up to five. They use the reminder time above.',
              ),
              for (final option in _leadLabels.entries)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: chosen.contains(option.key),
                  title: LocalizedText(option.value),
                  onChanged:
                      !chosen.contains(option.key) &&
                          chosen.length >= eventReminderLimit
                      ? null
                      : (value) => setState(() {
                          if (value == true) {
                            chosen.add(option.key);
                          } else {
                            chosen.remove(option.key);
                          }
                        }),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const LocalizedText('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, chosen),
            child: const LocalizedText('Save'),
          ),
        ],
      ),
    ),
  );
  if (saved == null || !context.mounted) return null;
  return _leadsText(context, saved.toList()..sort());
}

/// Goals and memories an event can point to.
List<Entry> _linkable(BuildContext context) {
  final world = WorldScope.of(context);
  return [
    ...world.list('goal'),
    ...world.list('memory'),
  ].where((record) => record.title.trim().isNotEmpty).toList();
}

String _recordLabel(BuildContext context, Entry record) =>
    '${context.miyoriLabel(record.kind == 'goal' ? 'Adventure' : 'Memory')}: ${record.title.trim()}';

String _linkLabel(BuildContext context, Json data) {
  final world = WorldScope.of(context);
  for (final kind in ['goal', 'memory']) {
    if (data['${kind}Source'] case final String source) {
      final record = world.entry(source);
      if (record != null && record.kind == kind && !record.deleted) {
        return _recordLabel(context, record);
      }
    }
  }
  return '';
}

Future<String?> _pickLink(BuildContext context, String current) =>
    showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) {
        final records = _linkable(context);
        return FractionallySizedBox(
          heightFactor: .7,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              const Section('Link a goal or memory', localize: true),
              if (records.isEmpty)
                const LocalizedText('Add a goal or memory first.'),
              for (final record in records)
                ListTile(
                  leading: Icon(
                    record.kind == 'goal'
                        ? Icons.flag_outlined
                        : Icons.photo_outlined,
                  ),
                  title: Text(record.title),
                  subtitle: record.date.isEmpty
                      ? null
                      : Text(displayDate(context, record.date)),
                  selected: _recordLabel(context, record) == current,
                  onTap: () =>
                      Navigator.pop(context, _recordLabel(context, record)),
                ),
            ],
          ),
        );
      },
    );

class CalendarRecordAction extends StatelessWidget {
  const CalendarRecordAction(this.record, {super.key});
  final Entry record;

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final fromEvent = record.data['eventSource'];
    final original = fromEvent is String ? world.entry(fromEvent) : null;
    if (original != null && !original.deleted && original.kind == 'event') {
      final day = record.data['eventOccurrence'] as String? ?? original.date;
      return OutlinedButton.icon(
        icon: const Icon(Icons.event_outlined),
        label: const LocalizedText('Open related event'),
        onPressed: () => page(context, EventDetail(original.id, day)),
      );
    }
    final relation = '${record.kind}Source';
    final linked = world
        .list('event')
        .where((event) => event.data[relation] == record.id)
        .firstOrNull;
    return OutlinedButton.icon(
      icon: const Icon(Icons.event_outlined),
      label: LocalizedText(
        linked == null ? 'Plan a date from this moment' : 'Open related event',
      ),
      onPressed: () => page(
        context,
        linked == null
            ? eventEditor(
                id: world.singleton('event-${record.kind}', record.id),
                personal: record.isPrivate,
                initial: {
                  'title': record.title,
                  'body': record.body,
                  if (record.kind == 'milestone') 'date': record.date,
                  'category': record.kind == 'milestone' ? 'Milestone' : 'Date',
                  relation: record.id,
                },
              )
            : EventDetail(linked.id, linked.date),
      ),
    );
  }
}

class CalendarView extends StatefulWidget {
  const CalendarView({super.key});
  @override
  State<CalendarView> createState() => _CalendarViewState();
}

class _CalendarViewState extends State<CalendarView> {
  DateTime month = DateTime.now();
  String selected = dayKey(DateTime.now());
  bool agenda = false;

  void shiftMonth(int direction) {
    final next = DateTime(month.year, month.month + direction, 1);
    final day = parseCalendarDay(selected)?.day ?? 1;
    final lastDay = DateTime(next.year, next.month + 1, 0).day;
    setState(() {
      month = next;
      selected = dayKey(DateTime(next.year, next.month, min(day, lastDay)));
    });
  }

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final tab = SegmentedButton<bool>(
      segments: const [
        ButtonSegment(value: false, label: LocalizedText('Month')),
        ButtonSegment(value: true, label: LocalizedText('Agenda')),
      ],
      selected: {agenda},
      onSelectionChanged: (value) => setState(() => agenda = value.single),
    );
    final addEvent = FloatingActionButton.extended(
      label: const LocalizedText('Plan a day'),
      icon: const Icon(Icons.add),
      onPressed: () => page(
        context,
        eventEditor(
          initial: {'date': agenda ? dayKey(DateTime.now()) : selected},
        ),
      ),
    );
    if (agenda) {
      final today = civil(DateTime.now());
      final upcoming = calendarOccurrences(
        world.list('event'),
        today,
        today.add(const Duration(days: 89)),
        includeOverlaps: true,
      );
      return Frame(
        title: context.miyoriLabel('Calendar'),
        actions: const [TrashButton(kind: 'event', title: 'Calendar trash')],
        fab: addEvent,
        children: [
          Center(child: tab),
          Section(context.miyoriLabel('Next 90 days')),
          if (upcoming.isEmpty)
            const LocalizedText('No plans in the next 90 days.'),
          for (var index = 0; index < upcoming.length; index++) ...[
            if (index == 0 || upcoming[index - 1].day != upcoming[index].day)
              Section(
                displayDate(context, dayKey(upcoming[index].day)),
                localize: false,
              ),
            _CalendarEventTile(upcoming[index]),
          ],
        ],
      );
    }
    final bounds = (
      DateTime(month.year, month.month, 1),
      DateTime(month.year, month.month + 1, 0),
    );
    final events = <String, List<CalendarOccurrence>>{};
    for (final occurrence in calendarOccurrences(
      world.list('event'),
      bounds.$1,
      bounds.$2,
      includeOverlaps: true,
    )) {
      final first = civil(bounds.$1);
      final last = civil(bounds.$2);
      for (
        var day = occurrence.day.isBefore(first) ? first : occurrence.day;
        !day.isAfter(last) && !day.isAfter(occurrence.lastDay);
        day = day.add(const Duration(days: 1))
      ) {
        events.putIfAbsent(dayKey(day), () => []).add(occurrence);
      }
    }
    final start = DateTime.tryParse(world.relationshipStart);
    final anniversary = start == null ? null : inYear(start, month.year);
    final memories = world
        .list('memory')
        .where((e) => e.date == selected)
        .toList();
    final availability = world
        .list('availability')
        .where((e) => e.date == selected);
    final mine = availability.where((e) => e.owner == world.me).firstOrNull;
    return Frame(
      title: context.miyoriLabel('Calendar'),
      actions: const [TrashButton(kind: 'event', title: 'Calendar trash')],
      fab: addEvent,
      children: [
        Center(child: tab),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            IconButton(
              tooltip: context.miyoriLabel('Previous month'),
              icon: const Icon(Icons.chevron_left),
              onPressed: () => shiftMonth(-1),
            ),
            TextButton(
              onPressed: () => setState(() {
                month = DateTime.now();
                selected = dayKey(month);
              }),
              child: const LocalizedText('Today'),
            ),
            IconButton(
              tooltip: context.miyoriLabel('Next month'),
              icon: const Icon(Icons.chevron_right),
              onPressed: () => shiftMonth(1),
            ),
          ],
        ),
        MonthGrid(
          month: month,
          selected: selected,
          onDay: (value) => setState(() => selected = dayKey(value)),
          counts: {
            for (final memory in world.list('memory')) memory.date: 1,
            if (anniversary != null) dayKey(anniversary): 1,
            for (final row in events.entries) row.key: row.value.length,
          },
        ),
        Section(
          displayDate(context, selected),
          localize: false,
          action: IconButton(
            tooltip: context.miyoriLabel('Suggest a date night'),
            icon: const Icon(Icons.casino_outlined),
            onPressed: () => page(
              context,
              eventEditor(
                initial: {
                  'date': selected,
                  'title':
                      dateIdeaCatalog[Random().nextInt(dateIdeaCatalog.length)]
                          .title(MiyoriStrings.of(context).vi),
                  'category': 'Date',
                },
              ),
            ),
          ),
        ),
        if (anniversary != null && dayKey(anniversary) == selected)
          const ListTile(
            leading: Icon(Icons.celebration_outlined),
            title: LocalizedText('Our anniversary'),
          ),
        for (final item in events[selected] ?? const <CalendarOccurrence>[])
          _CalendarEventTile(item),
        if (!events.containsKey(selected))
          const LocalizedText('No plans for this day.'),
        Section(context.miyoriLabel('Availability')),
        Wrap(
          spacing: 8,
          children: [
            for (final value in ['Free', 'Busy', 'Maybe'])
              ChoiceChip(
                label: Text(MiyoriStrings.of(context).availability(value)),
                selected: mine?.title == value,
                onSelected: (_) => protect(context, () async {
                  await world.save(
                    'availability',
                    {'title': value, 'date': selected},
                    id: world.singleton(
                      'availability',
                      '${world.me}/$selected',
                    ),
                  );
                }),
              ),
          ],
        ),
        for (final item in availability.where((e) => e.owner != world.me))
          Text(
            '${world.partnerName} · ${MiyoriStrings.of(context).availability(item.title).toLowerCase()}',
          ),
        if (memories.isNotEmpty)
          Section(context.miyoriLabel('Memories from this day')),
        for (final item in memories)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: MemoryPrint(item),
          ),
      ],
    );
  }
}

class _CalendarEventTile extends StatelessWidget {
  const _CalendarEventTile(this.slot);
  final CalendarOccurrence slot;

  @override
  Widget build(BuildContext context) {
    final color = switch (slot.value('color')) {
      'Lavender' => CandyTone.lavender.fill,
      'Mint' => CandyTone.mint.fill,
      'Apricot' => CandyTone.butter.fill,
      _ => CandyTone.rose.fill,
    };
    final category = slot.value('category');
    final details = [
      slot.allDay ? context.miyoriLabel('All day') : slot.value('time'),
      if (slot.timeZone.isNotEmpty) slot.timeZone.replaceAll('_', ' '),
      context.miyoriLabel(category == 'Date' ? 'Date night' : category),
      slot.value('location'),
    ].where((e) => e.isNotEmpty).join(' · ');
    return ListTile(
      leading: CircleAvatar(
        backgroundColor: color,
        foregroundColor: KeoBong.line,
        child: Icon(switch (category) {
          'Anniversary' || 'Milestone' => Icons.celebration_outlined,
          'Birthday' => Icons.cake_outlined,
          'Date' => Icons.local_cafe_outlined,
          'Travel' => Icons.flight_takeoff_outlined,
          'Bucket list' => Icons.flag_outlined,
          'Personal reminder' => Icons.notification_important_outlined,
          _ => Icons.event_outlined,
        }),
      ),
      title: Text(slot.title),
      subtitle: details.isEmpty ? null : Text(details),
      onTap: () => page(context, EventDetail(slot.event.id, slot.key)),
    );
  }
}

class EventDetail extends StatelessWidget {
  const EventDetail(this.id, this.date, {super.key});
  final String id, date;
  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final item = world.entry(id);
    final slot = item == null || item.deleted
        ? null
        : eventOccurrence(item, date);
    if (item == null || slot == null) {
      return const Frame(
        title: 'Event',
        localizeTitle: true,
        children: [
          LocalizedText('This occurrence is no longer on the calendar.'),
        ],
      );
    }
    final repeating = eventRepeat(item) != 'None';
    final attachedRecords = [
      for (final source in ['memory', 'goal', 'milestone'])
        if (item.data['${source}Source'] case final String sourceId)
          if (world.entry(sourceId) case final related?
              when related.kind == source && !related.deleted)
            related,
    ];
    final linkedMemory =
        [...world.list('memory'), ...world.list('memory', trash: true)]
            .where(
              (entry) =>
                  entry.data['eventSource'] == id &&
                  entry.data['eventOccurrence'] == slot.key,
            )
            .firstOrNull;
    final creator = item.owner == world.me ? world.myName : world.partnerName;
    final creatorsPartner = item.owner == world.me
        ? world.partnerName
        : world.myName;
    Future<Entry> saveException(Json? fields) {
      final changes = {...eventExceptions(item)};
      if (fields == null) {
        changes[date] = {'cancelled': true};
      } else {
        final patch = occurrencePatch(slot, fields);
        if (patch.isEmpty) {
          changes.remove(date);
        } else {
          changes[date] = patch;
        }
      }
      return world.save(
        'event',
        {'exceptions': changes},
        id: item.id,
        merge: true,
        expectedOperation: item.operation,
      );
    }

    final response = world
        .list('response')
        .where((e) => e.data['parent'] == id && e.date == date);
    final mine = response.where((e) => e.owner == world.me).firstOrNull;
    return Frame(
      title: slot.title,
      localizeTitle: false,
      actions: [
        if (repeating)
          PopupMenuButton<String>(
            tooltip: context.miyoriLabel('Recurring event options'),
            itemBuilder: (_) => [
              const PopupMenuItem(
                value: 'edit',
                child: LocalizedText('Edit this occurrence'),
              ),
              const PopupMenuItem(
                value: 'series',
                child: LocalizedText('Edit entire series'),
              ),
              if (item.owner == world.me)
                const PopupMenuItem(
                  value: 'skip',
                  child: LocalizedText('Skip this occurrence'),
                ),
            ],
            onSelected: (action) async {
              switch (action) {
                case 'edit':
                  await page(
                    context,
                    EntryEditor(
                      title: 'Edit this occurrence',
                      kind: 'event',
                      id: world.singleton(
                        'event-occurrence',
                        '${item.id}/$date',
                      ),
                      initial: {
                        for (final field in occurrenceFields)
                          field: field == 'date'
                              ? dayKey(slot.day)
                              : slot.value(field),
                        'timeMode': slot.allDay ? 'All day' : 'Timed',
                        'endDate': slot.endDay == slot.day
                            ? ''
                            : dayKey(slot.endDay),
                      },
                      fields: _eventFields,
                      normalize: normalizeEventTiming,
                      onSave: (data, _, _) => saveException(data),
                    ),
                  );
                case 'series':
                  await page(context, eventEditor(entry: item));
                case 'skip':
                  if (await confirm(
                        context,
                        'Skip this occurrence?',
                        'The other dates in the series stay on the calendar.',
                        'Skip date',
                      ) &&
                      context.mounted) {
                    await protect(context, () async {
                      await saveException(null);
                    });
                  }
              }
            },
          )
        else
          IconButton(
            tooltip: context.miyoriLabel('Edit event'),
            icon: const Icon(Icons.edit_outlined),
            onPressed: () => page(context, eventEditor(entry: item)),
          ),
        if (item.owner == world.me)
          IconButton(
            tooltip: context.miyoriLabel('Delete event'),
            icon: const Icon(Icons.delete_outline),
            onPressed: () async {
              if (!await confirm(
                context,
                'Delete this event?',
                'This moves all occurrences to Trash. You can restore the event from the Calendar.',
                'Delete event',
              )) {
                return;
              }
              if (!context.mounted) return;
              final removed = await moveToTrash(
                context,
                item,
                'Event moved to trash.',
              );
              if (removed != null && context.mounted) Navigator.pop(context);
            },
          ),
      ],
      children: [
        Section(
          slot.day == slot.lastDay
              ? displayDate(context, dayKey(slot.day))
              : '${displayDate(context, dayKey(slot.day))} – ${displayDate(context, dayKey(slot.lastDay))}',
          localize: false,
        ),
        if (slot.allDay)
          const LocalizedText('All day')
        else ...[
          Text(
            [
              slot.value('time'),
              if (slot.value('endTime').isNotEmpty)
                slot.day == slot.endDay
                    ? slot.value('endTime')
                    : '${displayDate(context, dayKey(slot.endDay))} ${slot.value('endTime')}',
            ].join(' – '),
          ),
          Text(
            slot.timeZone.isEmpty
                ? context.miyoriLabel('Device local time')
                : slot.timeZone.replaceAll('_', ' '),
          ),
        ],
        for (final key in ['location', 'body', 'notes', 'repeat'])
          if (slot.value(key).isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                key == 'repeat'
                    ? context.miyoriLabel(slot.value(key))
                    : slot.value(key),
              ),
            ),
        if (!item.isPrivate)
          Text(switch (slot.value('participants')) {
            'Event creator' => creator,
            'Creator’s partner' => creatorsPartner,
            _ => '${world.myName} & ${world.partnerName}',
          }),
        for (final name in item.media)
          AspectRatio(aspectRatio: 1.6, child: MediaTile(item, name)),
        OutlinedButton.icon(
          icon: const Icon(Icons.ios_share),
          label: const LocalizedText('Share calendar file'),
          onPressed: () => protect(context, () async {
            final approved = await confirm(
              context,
              'Share this occurrence?',
              'The calendar file includes the event name, date, location and notes that are set. The receiving calendar handles the import.',
              'Share file',
            );
            if (!approved || !context.mounted) return;
            final temporary = await getTemporaryDirectory();
            final file = File('${temporary.path}/miyori-${uuid.v4()}.ics');
            try {
              await file.writeAsString(
                exportOccurrence(slot, DateTime.now()),
                flush: true,
              );
              if (context.mounted) await shareFile(context, file.path);
            } finally {
              if (await file.exists()) await file.delete();
            }
          }),
        ),
        if (!item.isPrivate) ...[
          Section(context.miyoriLabel('Can you make it?')),
          Wrap(
            spacing: 8,
            children: [
              for (final value in ['Going', 'Maybe', 'Can’t go'])
                ChoiceChip(
                  label: Text(context.miyoriLabel(value)),
                  selected: mine?.title == value,
                  onSelected: (_) => protect(context, () async {
                    await world.save(
                      'response',
                      {'title': value, 'parent': id, 'date': date},
                      id: world.singleton('response', '$id/${world.me}/$date'),
                    );
                  }),
                ),
            ],
          ),
          for (final r in response.where((e) => e.owner != world.me))
            Text('${world.partnerName} · ${r.title}'),
        ],
        OutlinedButton(
          onPressed: () => page(
            context,
            linkedMemory == null
                ? memoryEditor(
                    id: world.singleton('event-memory', '$id/${slot.key}'),
                    personal: item.isPrivate,
                    initial: {
                      'title': slot.title,
                      'body': slot.value('body'),
                      'date': dayKey(slot.day),
                      'media': item.media,
                      'location': slot.value('location'),
                      'eventSource': id,
                      'eventOccurrence': slot.key,
                    },
                  )
                : MemoryDetail(linkedMemory.id, trash: linkedMemory.deleted),
          ),
          child: Text(
            context.miyoriLabel(
              linkedMemory == null ? 'Turn into a memory' : 'Open saved memory',
            ),
          ),
        ),
        for (final record in attachedRecords)
          OutlinedButton.icon(
            icon: const Icon(Icons.link),
            label: LocalizedText(switch (record.kind) {
              'goal' => 'Open adventure',
              'milestone' => 'Open milestone',
              _ => 'Open memory',
            }),
            onPressed: () => page(context, switch (record.kind) {
              'goal' => GoalDetail(record.id),
              'milestone' => MilestoneDetail(record.id),
              _ => MemoryDetail(record.id),
            }),
          ),
      ],
    );
  }
}
