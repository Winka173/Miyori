import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../core/date_ideas.dart';
import '../core/domain.dart';
import '../core/model.dart';
import 'cloud_space.dart';
import 'design.dart';
import 'expenses.dart';
import 'forms.dart';
import 'plans.dart';
import 'playlist.dart';
import 'strings.dart';

/// One idea as the planner shows it: a catalog idea, a custom idea, or a
/// shared Date Jar pick whose custom idea is not on this device.
typedef DatePlannerItem = ({
  String id,
  String title,
  String notes,
  Set<DateCategory> categories,
  DateCost cost,
  DateLength length,
  String price,
  Entry? record,
});

/// Catalog ideas first, then the custom ideas visible to this person.
List<DatePlannerItem> datePlannerItems(World world, {required bool vi}) => [
  for (final idea in dateIdeaCatalog)
    (
      id: idea.id,
      title: idea.title(vi),
      notes: idea.notes(vi),
      categories: idea.categories,
      cost: idea.cost,
      length: idea.length,
      price: vi ? idea.priceVi : '',
      record: null,
    ),
  for (final entry in world.list(dateIdeaKind))
    if (validDateIdea(entry.data))
      _custom(entry, customDateIdeaTags(entry.data)),
];

DatePlannerItem _custom(
  Entry entry,
  ({Set<DateCategory> categories, DateCost cost, DateLength length}) tags,
) => (
  id: entry.id,
  title: entry.title,
  notes: entry.body,
  categories: tags.categories,
  cost: tags.cost,
  length: tags.length,
  price: entry.data['cost'] as String? ?? '',
  record: entry,
);

/// The couple's shared Date Jar picks, keyed by idea id.
Map<String, Entry> sharedDateJar(World world) => {
  for (final pick in world.list(dateJarKind))
    if (validDateJarPick(pick.data)) pick.data['idea'] as String: pick,
};

Set<String> _stored(World world, String key) =>
    (world.preferences[key] as List? ?? const []).whereType<String>().toSet();

DatePlannerItem? _resolve(World world, String id, {required bool vi}) {
  final found = datePlannerItems(
    world,
    vi: vi,
  ).where((item) => item.id == id).firstOrNull;
  if (found != null) return found;
  final pick = sharedDateJar(world)[id];
  if (pick == null) return null;
  return (
    id: id,
    title: pick.title,
    notes: '',
    categories: const <DateCategory>{},
    cost: DateCost.free,
    length: DateLength.short,
    price: '',
    record: null,
  );
}

class DatePlannerPage extends StatefulWidget {
  const DatePlannerPage({super.key});
  @override
  State<DatePlannerPage> createState() => _DatePlannerPageState();
}

class _DatePlannerPageState extends State<DatePlannerPage> {
  static const _tabs = ['Explore ideas', 'Date Jar', 'Favorites'];
  String tab = _tabs.first;
  DateCategory? category;
  DateCost? cost;
  DateLength? length;
  String? drawn;

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final vi = MiyoriStrings.of(context).vi;
    final jar = _stored(world, 'dateJar');
    final shared = sharedDateJar(world);
    final starred = _stored(world, 'favoriteDateIdeas');
    final all = datePlannerItems(world, vi: vi);
    final known = {for (final item in all) item.id};
    final orphans = [
      for (final id in shared.keys)
        if (!known.contains(id)) ?_resolve(world, id, vi: vi),
    ];
    bool matches(DatePlannerItem item) =>
        (category == null || item.categories.contains(category)) &&
        (cost == null || item.cost == cost) &&
        (length == null || item.length == length);
    final items = [...all, if (tab == 'Date Jar') ...orphans].where((item) {
      if (!matches(item)) return false;
      return switch (tab) {
        'Date Jar' => jar.contains(item.id) || shared.containsKey(item.id),
        'Favorites' => starred.contains(item.id),
        _ => true,
      };
    }).toList();
    final filtered = category != null || cost != null || length != null;

    return Frame(
      title: 'Date Planner',
      localizeTitle: true,
      actions: [
        // The shared calendar lives here (it had its own tile before).
        IconButton(
          tooltip: context.miyoriLabel('Calendar'),
          icon: const Icon(Icons.event_rounded),
          onPressed: () => page(context, const CalendarView()),
        ),
        IconButton(
          tooltip: context.miyoriLabel('New date idea'),
          icon: const Icon(Icons.add),
          onPressed: () => page(context, dateIdeaEditor()),
        ),
      ],
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            for (final label in _tabs)
              ChoiceChip(
                label: LocalizedText(label),
                selected: tab == label,
                onSelected: (_) => setState(() => tab = label),
              ),
          ],
        ),
        const Section('Category', localize: true),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final option in DateCategory.values)
              FilterChip(
                label: LocalizedText(option.label),
                selected: category == option,
                onSelected: (selected) =>
                    setState(() => category = selected ? option : null),
              ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Row(
            children: [
              Expanded(
                child: _Choice<DateCost>(
                  label: 'Cost',
                  value: cost,
                  options: DateCost.values,
                  name: (option) => option.label,
                  onChanged: (value) => setState(() => cost = value),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _Choice<DateLength>(
                  label: 'Duration',
                  value: length,
                  options: DateLength.values,
                  name: (option) => option.label,
                  onChanged: (value) => setState(() => length = value),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            CandyButton(
              icon: const Icon(Icons.shuffle),
              label: const LocalizedText('Draw a date idea'),
              onPressed: items.isEmpty
                  ? null
                  : () {
                      final choices = items.length < 2
                          ? items
                          : items.where((item) => item.id != drawn).toList();
                      final idea = choices[Random().nextInt(choices.length)];
                      drawn = idea.id;
                      tapFeedback(context);
                      page(context, DateIdeaDetail(idea.id));
                    },
            ),
            if (filtered)
              TextButton(
                onPressed: () =>
                    setState(() => category = cost = length = null),
                child: const LocalizedText('Reset filters'),
              ),
          ],
        ),
        const SizedBox(height: 8),
        if (items.isEmpty)
          Empty(
            tab == 'Date Jar'
                ? 'Your Date Jar is empty'
                : 'No matching date ideas',
            'Save an idea, change your filters, or add one of your own.',
            Icons.local_cafe_outlined,
            localize: true,
          ),
        for (final item in items)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: CandyCard(
              padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
              tone: shared.containsKey(item.id)
                  ? CandyTone.rose
                  : item.record == null
                  ? CandyTone.primary
                  : CandyTone.lavender,
              onTap: () => page(context, DateIdeaDetail(item.id)),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.title,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          [
                            context.miyoriLabel(item.cost.label),
                            context.miyoriLabel(item.length.label),
                          ].join(' · '),
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  if (shared.containsKey(item.id))
                    Tooltip(
                      message: context.miyoriLabel('In our shared jar'),
                      child: const Icon(Icons.favorite, size: 20),
                    )
                  else if (jar.contains(item.id))
                    Tooltip(
                      message: context.miyoriLabel('In your Date Jar'),
                      child: const Icon(Icons.bookmark, size: 20),
                    ),
                  const Icon(Icons.chevron_right),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _Choice<T> extends StatelessWidget {
  const _Choice({
    required this.label,
    required this.value,
    required this.options,
    required this.name,
    required this.onChanged,
  });
  final String label;
  final T? value;
  final List<T> options;
  final String Function(T) name;
  final ValueChanged<T?> onChanged;

  @override
  Widget build(BuildContext context) => DropdownButtonFormField<int>(
    key: ValueKey((label, value)),
    initialValue: value == null ? -1 : options.indexOf(value as T),
    isExpanded: true,
    decoration: InputDecoration(labelText: context.miyoriLabel(label)),
    items: [
      const DropdownMenuItem(value: -1, child: LocalizedText('All')),
      for (final (index, option) in options.indexed)
        DropdownMenuItem(value: index, child: LocalizedText(name(option))),
    ],
    onChanged: (index) =>
        onChanged(index == null || index < 0 ? null : options[index]),
  );
}

/// Details and actions for one idea. Rebuilds from the current World, so it
/// stays correct while the idea, the jar or the cloud mirror change.
class DateIdeaDetail extends StatefulWidget {
  const DateIdeaDetail(this.id, {super.key});
  final String id;
  @override
  State<DateIdeaDetail> createState() => _DateIdeaDetailState();
}

class _DateIdeaDetailState extends State<DateIdeaDetail> {
  bool _busy = false;

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    await protect(context, action);
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _toggle(World world, String key, {required bool on}) {
    final values = _stored(world, key);
    return world.setting(
      key,
      {
        ...values.where((value) => value != widget.id),
        if (on) widget.id,
      }.toList(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final account = CloudScope.maybeOf(context);
    final ledger = account?.plans;
    final cloud = ledger != null && !ledger.closed;
    final vi = MiyoriStrings.of(context).vi;
    final item = _resolve(world, widget.id, vi: vi);
    if (item == null) {
      return const Frame(
        title: 'Date Planner',
        localizeTitle: true,
        children: [LocalizedText('This item is unavailable')],
      );
    }
    final inJar = _stored(world, 'dateJar').contains(item.id);
    final starred = _stored(world, 'favoriteDateIdeas').contains(item.id);
    final pick = sharedDateJar(world)[item.id];
    final record = item.record;
    final source = 'date-idea/${item.id}';
    final event = world
        .list('event')
        .where((entry) => entry.data['dateIdeaSource'] == source)
        .firstOrNull;
    final goal = world
        .list('goal')
        .where((entry) => entry.data['dateIdeaSource'] == source)
        .firstOrNull;
    final mine = record != null && record.owner == world.me;
    final synced = record != null && ledger?.row(record.id) != null;
    final canShare =
        cloud &&
        mine &&
        !synced &&
        record.releaseAt == null &&
        validDateIdea(record.data);
    final textTheme = Theme.of(context).textTheme;

    return Frame(
      title: item.title,
      localizeTitle: false,
      actions: [
        IconButton(
          tooltip: context.miyoriLabel(
            starred ? 'Remove favorite' : 'Add to favorites',
          ),
          icon: Icon(starred ? Icons.bookmark : Icons.bookmark_add_outlined),
          onPressed: _busy
              ? null
              : () => _run(
                  () => _toggle(world, 'favoriteDateIdeas', on: !starred),
                ),
        ),
      ],
      children: [
        if (item.notes.isNotEmpty) Text(item.notes, style: textTheme.bodyLarge),
        const SizedBox(height: 10),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final category in item.categories)
              Chip(label: LocalizedText(category.label)),
            Chip(label: LocalizedText(item.cost.label)),
            Chip(label: LocalizedText(item.length.label)),
            if (item.price.isNotEmpty) Chip(label: Text(item.price)),
          ],
        ),
        if (record != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: LocalizedText(
              synced
                  ? 'Shared with your partner'
                  : record.isPrivate
                  ? 'Private: only you can see this idea.'
                  : 'Shared in your space. Not synced to the cloud.',
              style: textTheme.bodySmall,
            ),
          ),
        const Section('Date Jar', localize: true),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.tonalIcon(
              icon: Icon(
                inJar ? Icons.remove_circle_outline : Icons.add_circle_outline,
              ),
              label: LocalizedText(
                inJar ? 'Remove from Date Jar' : 'Save to Date Jar',
              ),
              onPressed: _busy
                  ? null
                  : () => _run(() => _toggle(world, 'dateJar', on: !inJar)),
            ),
            if (pick != null)
              OutlinedButton.icon(
                icon: const Icon(Icons.heart_broken_outlined),
                label: const LocalizedText('Remove from our shared jar'),
                onPressed: _busy
                    ? null
                    : () => _run(() async {
                        await world.save(
                          dateJarKind,
                          pick.data,
                          id: pick.id,
                          deleted: true,
                          expectedOperation: pick.operation,
                        );
                      }),
              )
            else if (cloud && (record == null || !record.isPrivate))
              OutlinedButton.icon(
                icon: const Icon(Icons.favorite_border),
                label: const LocalizedText('Add to our shared jar'),
                onPressed: _busy
                    ? null
                    : () => _run(() async {
                        if (!await confirm(
                          context,
                          'Add to your shared Date Jar?',
                          'Your partner will see this idea’s title in your shared jar.',
                          'Add',
                        )) {
                          return;
                        }
                        if (!identical(account!.plans, ledger)) {
                          throw const FormatException(
                            'Cloud space is unavailable.',
                          );
                        }
                        final saved = await world.save(dateJarKind, {
                          'title': item.title,
                          'idea': item.id,
                        }, personal: false);
                        await account.publish(saved.id, saved.operation);
                      }),
              ),
          ],
        ),
        const Section('Plan it', localize: true),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (item.id == 'playlist')
              FilledButton.tonalIcon(
                label: const LocalizedText('Open Couple Playlist'),
                icon: const Icon(Icons.library_music_outlined),
                onPressed: () => page(context, const CouplePlaylists()),
              ),
            OutlinedButton.icon(
              icon: const Icon(Icons.event_outlined),
              label: LocalizedText(
                event == null ? 'Add to Calendar' : 'Open related event',
              ),
              onPressed: () => page(
                context,
                event == null
                    ? eventEditor(
                        id: world.singleton('date-idea-event', item.id),
                        initial: {
                          'title': item.title,
                          'body': item.notes,
                          'category': 'Date',
                          'dateIdeaSource': source,
                        },
                      )
                    : EventDetail(event.id, event.date),
              ),
            ),
            OutlinedButton.icon(
              icon: const Icon(Icons.flag_outlined),
              label: LocalizedText(
                goal == null ? 'Add to Bucket list' : 'Open adventure',
              ),
              onPressed: () => page(
                context,
                goal == null
                    ? goalEditor(
                        id: world.singleton('date-idea-goal', item.id),
                        initial: {
                          'title': item.title,
                          'body': item.notes,
                          'budget': item.price,
                          'dateIdeaSource': source,
                        },
                      )
                    : GoalDetail(goal.id),
              ),
            ),
            TextButton.icon(
              icon: const Icon(Icons.receipt_long_outlined),
              label: const LocalizedText('Log an expense'),
              onPressed: () =>
                  page(context, expenseEditor(context, title: item.title)),
            ),
          ],
        ),
        if (record != null) ...[
          const Section('Your idea', localize: true),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (canShare)
                FilledButton.tonalIcon(
                  icon: const Icon(Icons.cloud_upload_outlined),
                  label: const LocalizedText('Share idea with partner'),
                  onPressed: _busy
                      ? null
                      : () => _run(() async {
                          if (!await confirm(
                            context,
                            'Share this date idea?',
                            'Your partner can see and edit it in the Date Planner.',
                            'Share',
                          )) {
                            return;
                          }
                          if (!identical(account!.plans, ledger)) {
                            throw const FormatException(
                              'Cloud space is unavailable.',
                            );
                          }
                          var current = record;
                          if (current.isPrivate) {
                            current = await world.save(
                              dateIdeaKind,
                              current.data,
                              id: current.id,
                              personal: false,
                              expectedOperation: current.operation,
                            );
                          }
                          await account.publish(current.id, current.operation);
                        }),
                ),
              TextButton.icon(
                icon: const Icon(Icons.edit_outlined),
                label: const LocalizedText('Edit date idea'),
                onPressed: () => page(context, dateIdeaEditor(record)),
              ),
              TextButton.icon(
                icon: const Icon(Icons.delete_outline),
                label: const LocalizedText('Delete date idea'),
                onPressed: _busy
                    ? null
                    : () => _run(() async {
                        if (!await confirm(
                          context,
                          'Delete this date idea?',
                          synced
                              ? 'It is also removed for your partner. Saved Calendar events and adventures stay in your space.'
                              : 'Saved Calendar events and adventures stay in your space.',
                          'Delete',
                        )) {
                          return;
                        }
                        await world.save(
                          record.kind,
                          record.data,
                          id: record.id,
                          deleted: true,
                          expectedOperation: record.operation,
                        );
                        if (context.mounted) Navigator.pop(context);
                      }),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

/// Creates or edits a custom date idea. New ideas are private by default.
Widget dateIdeaEditor([Entry? entry]) => EntryEditor(
  kind: dateIdeaKind,
  title: entry == null ? 'New date idea' : 'Edit date idea',
  existing: entry,
  personal: entry == null ? true : null,
  visibility: true,
  initial: const {
    'category': 'At home',
    'budget': 'Free',
    'duration': 'Under an hour',
  },
  normalize: (data) {
    final values = {
      for (final field in data.entries)
        if (field.value is String &&
            (field.value as String).isNotEmpty &&
            field.key != 'media')
          field.key: field.value,
    };
    if (!validDateIdea(values)) {
      throw const FormatException(
        'Shorten the title, notes or amount and try again.',
      );
    }
    return values;
  },
  fields: [
    const Field('title', 'Title', required: true),
    const Field('body', 'Notes', lines: 4),
    Field(
      'category',
      'Category',
      choices: [for (final option in DateCategory.values) option.label],
    ),
    Field(
      'budget',
      'Cost',
      choices: [for (final option in DateCost.values) option.label],
    ),
    const Field('cost', 'Amount and currency'),
    Field(
      'duration',
      'Duration',
      choices: [for (final option in DateLength.values) option.label],
    ),
  ],
);
