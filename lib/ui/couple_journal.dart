import 'package:material_ui/material_ui.dart';

import '../core/couple_journal.dart';
import '../core/domain.dart';
import '../core/memories.dart';
import '../core/storage.dart';
import 'design.dart';
import 'doodle.dart';
import 'firsts.dart';
import 'forms.dart';
import 'journal.dart';
import 'passport.dart';
import 'strings.dart';
import 'transfer.dart';

const journalWritableTypes = [
  JournalType.diary,
  JournalType.moment,
  JournalType.mood,
  JournalType.doodle,
];

IconData journalIcon(JournalType type) => switch (type) {
  JournalType.diary => Icons.edit_note,
  JournalType.moment => Icons.camera_alt_outlined,
  JournalType.scrapbook => Icons.collections_outlined,
  JournalType.voice => Icons.mic_none,
  JournalType.mood => Icons.spa_outlined,
  JournalType.doodle => Icons.draw_outlined,
};

Widget journalEditor(
  JournalType type, {
  Entry? existing,
  Json initial = const {},
  String? id,
}) {
  if (type == JournalType.doodle) return DoodleEditor(existing: existing);
  final now = DateTime.now();
  final moment = type == JournalType.moment;
  final mood = type == JournalType.mood;
  return EntryEditor(
    title: type.label,
    kind: 'journal',
    existing: existing,
    id: id,
    media: true,
    video: !moment,
    visibility: true,
    personal: existing?.isPrivate ?? true,
    initial: {
      'date': dayKey(now),
      'timeZone': now.timeZoneName,
      'createdAt': now.toUtc().toIso8601String(),
      ...initial,
      'entryType': type.name,
    },
    fields: [
      Field('title', moment ? 'Caption' : 'Title', required: true),
      Field(
        'body',
        moment ? 'A little more' : 'Reflection',
        lines: moment ? 2 : 6,
      ),
      const Field('date', 'Journal date', date: true, required: true),
      if (mood || type == JournalType.diary)
        const Field(
          'mood',
          'Mood',
          choices: [
            'None',
            'Happy',
            'Loved',
            'Calm',
            'Grateful',
            'Tired',
            'Sad',
            'Anxious',
            'Not sure',
          ],
        ),
      if (mood)
        const Field(
          'energy',
          'Intensity',
          choices: ['None', 'Low', 'Medium', 'High'],
        ),
      if (moment)
        const Field(
          'sticker',
          'Sticker',
          choices: ['None', 'Blossom', 'Sunshine', 'Stars'],
        ),
      const Field('tags', 'Tags, separated by commas'),
      if (!moment) ...[
        const Field('place', 'Place (optional)'),
        const Field('weather', 'Weather (optional)'),
      ],
    ],
    normalize: (data) {
      if (moment &&
          (data['media'] as List? ?? []).whereType<String>().every(isVideo)) {
        throw const FormatException(
          'Add at least one photo to save a Quick Moment.',
        );
      }
      if (mood &&
          {'None', '', null}.contains(data['mood']) &&
          (data['body'] as String? ?? '').trim().isEmpty &&
          data['checkinSource'] == null) {
        throw const FormatException('Choose a mood or write a reflection.');
      }
      return data;
    },
    description: moment
        ? 'Save a photo and a short caption. You can revisit it whenever you like.'
        : 'Personal entries stay on this device unless you include them in a full backup.',
  );
}

Future<void> createJournalEntry(BuildContext context) async {
  final type = await showModalBottomSheet<JournalType>(
    context: context,
    useSafeArea: true,
    builder: (context) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final type in journalWritableTypes)
            ListTile(
              leading: Icon(journalIcon(type)),
              title: LocalizedText(type.label),
              onTap: () => Navigator.pop(context, type),
            ),
        ],
      ),
    ),
  );
  if (type != null && context.mounted) await page(context, journalEditor(type));
}

void journalFromSource(BuildContext context, Entry source) {
  final world = WorldScope.of(context);
  final id = world.singleton('journal-source', source.id);
  final existing = world.entry(id);
  if (existing != null) {
    page(context, JournalEntryView(id, trash: existing.deleted));
    return;
  }
  final fromMood = source.kind == 'checkin';
  final type = fromMood ? JournalType.mood : JournalType.diary;
  final sourceField = fromMood ? 'checkinSource' : 'memorySource';
  page(
    context,
    journalEditor(
      type,
      id: id,
      initial: {
        'title': source.title.isEmpty
            ? context.miyoriLabel(type.label)
            : source.title,
        'date': source.date,
        'media': source.media,
        sourceField: source.id,
        if (fromMood) 'mood': source.title,
      },
    ),
  );
}

class CoupleJournal extends StatefulWidget {
  const CoupleJournal({super.key});
  @override
  State<CoupleJournal> createState() => _CoupleJournalState();
}

class _CoupleJournalState extends State<CoupleJournal> {
  String view = 'Timeline', search = '';
  JournalType? type;
  String author = 'Everyone';
  bool favorites = false;
  DateTime month = DateTime.now();
  String? selectedDay;

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final colors = Theme.of(context).colorScheme;
    final trash = view == 'Trash';
    final query = foldMemorySearch(search.trim());
    final all = world
        .list('journal', trash: trash)
        .where(
          (entry) =>
              (type == null || entry.data['entryType'] == type!.name) &&
              (author == 'Everyone' ||
                  (author == 'Mine') == (entry.owner == world.me)) &&
              (!favorites ||
                  world.preferences['favorite/${entry.id}'] == true) &&
              (trash ||
                  (view == 'Archive') == (entry.data['archived'] == true)) &&
              (query.isEmpty ||
                  foldMemorySearch(
                    [
                      entry.title,
                      entry.body,
                      entry.data['tags'],
                      entry.data['mood'],
                      entry.data['place'],
                      entry.date,
                    ].join(' '),
                  ).contains(query)),
        )
        .toList();
    final showCalendar = view == 'Calendar';
    final entries = all
        .where(
          (entry) => switch (view) {
            'Calendar' =>
              selectedDay == null
                  ? entry.date.startsWith(
                      dayKey(DateTime(month.year, month.month)).substring(0, 7),
                    )
                  : entry.date == selectedDay,
            'Media grid' => entry.media.isNotEmpty,
            _ => true,
          },
        )
        .toList();
    final counts = <String, int>{};
    if (showCalendar) {
      for (final item in all) {
        counts.update(item.date, (count) => count + 1, ifAbsent: () => 1);
      }
    }

    return Scaffold(
      appBar: AppBar(
        title: const LocalizedText('Our Journal'),
        actions: [
          IconButton(
            tooltip: context.miyoriLabel('Open Memories'),
            icon: const Icon(Icons.photo_album_outlined),
            onPressed: () => page(context, const Memories()),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        icon: const Icon(Icons.edit_outlined),
        label: const LocalizedText('Write'),
        onPressed: () => createJournalEntry(context),
      ),
      body: LayoutBuilder(
        builder: (context, size) {
          final gutter = size.maxWidth > 780 ? (size.maxWidth - 740) / 2 : 16.0;
          return CustomScrollView(
            slivers: [
              SliverPadding(
                padding: EdgeInsets.fromLTRB(gutter, 8, gutter, 12),
                sliver: SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Panel(
                        color: Color.alphaBlend(
                          SweetheartPop.tangerine.withValues(alpha: .16),
                          colors.surface,
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.menu_book_outlined,
                              color: colors.primary,
                              size: 33,
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  LocalizedText(
                                    'Write it down together',
                                    style: Theme.of(context)
                                        .textTheme
                                        .headlineMedium,
                                  ),
                                  Text(
                                    context.miyoriLabel(
                                      'Keep a thought, a photo or a feeling for later.',
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                      TextField(
                        textInputAction: TextInputAction.search,
                        decoration: InputDecoration(
                          prefixIcon: const Icon(Icons.search),
                          labelText: context.miyoriLabel('Search Journal'),
                        ),
                        onChanged: (text) => setState(() => search = text),
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        children: [
                          for (final option in [
                            'Timeline',
                            'Calendar',
                            'Media grid',
                            'Archive',
                            'Trash',
                          ])
                            ChoiceChip(
                              label: LocalizedText(option),
                              selected: view == option,
                              onSelected: (_) => setState(() {
                                view = option;
                                selectedDay = null;
                              }),
                            ),
                          FilterChip(
                            label: const LocalizedText('Favorites'),
                            selected: favorites,
                            onSelected: (value) =>
                                setState(() => favorites = value),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<JournalType?>(
                        isExpanded: true,
                        initialValue: type,
                        decoration: InputDecoration(
                          labelText: context.miyoriLabel('Journal type'),
                        ),
                        items: [
                          const DropdownMenuItem(
                            value: null,
                            child: LocalizedText('All'),
                          ),
                          for (final item in journalWritableTypes)
                            DropdownMenuItem(
                              value: item,
                              child: LocalizedText(item.label),
                            ),
                        ],
                        onChanged: (value) => setState(() => type = value),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        children: [
                          for (final option in ['Everyone', 'Mine', 'Partner'])
                            ChoiceChip(
                              label: LocalizedText(option),
                              selected: author == option,
                              onSelected: (_) =>
                                  setState(() => author = option),
                            ),
                        ],
                      ),
                      if (showCalendar) ...[
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            IconButton(
                              tooltip: context.miyoriLabel('Previous month'),
                              icon: const Icon(Icons.chevron_left),
                              onPressed: () => setState(() {
                                month = DateTime(month.year, month.month - 1);
                                selectedDay = null;
                              }),
                            ),
                            IconButton(
                              tooltip: context.miyoriLabel('Next month'),
                              icon: const Icon(Icons.chevron_right),
                              onPressed: () => setState(() {
                                month = DateTime(month.year, month.month + 1);
                                selectedDay = null;
                              }),
                            ),
                          ],
                        ),
                        MonthGrid(
                          month: month,
                          counts: counts,
                          selected: selectedDay,
                          onDay: (day) => setState(() {
                            final key = dayKey(day);
                            selectedDay = key == selectedDay ? null : key;
                          }),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              if (entries.isEmpty)
                SliverPadding(
                  padding: EdgeInsets.symmetric(horizontal: gutter),
                  sliver: SliverToBoxAdapter(
                    child: Empty(
                      all.isEmpty && search.isEmpty
                          ? 'A page waiting for a story'
                          : 'No matching Journal entries',
                      view == 'Timeline' && search.isEmpty
                          ? 'Start with a thought or a small moment.'
                          : 'Try another view or search.',
                      Icons.book_outlined,
                      localize: true,
                    ),
                  ),
                )
              else if (view == 'Media grid')
                SliverPadding(
                  padding: EdgeInsets.symmetric(horizontal: gutter),
                  sliver: SliverGrid.builder(
                    gridDelegate:
                        const SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 225,
                          crossAxisSpacing: 10,
                          mainAxisSpacing: 10,
                        ),
                    itemCount: entries.length,
                    itemBuilder: (context, index) {
                      final item = entries[index];
                      return Panel(
                        padding: EdgeInsets.zero,
                        onTap: () => page(context, JournalEntryView(item.id)),
                        child: Semantics(
                          label: item.title,
                          child: MediaTile(item, item.media.first),
                        ),
                      );
                    },
                  ),
                )
              else
                SliverPadding(
                  padding: EdgeInsets.symmetric(horizontal: gutter),
                  sliver: SliverList.builder(
                    itemCount: entries.length,
                    itemBuilder: (context, index) {
                      final item = entries[index];
                      final kind =
                          JournalType.parse(item.data['entryType']) ??
                          JournalType.diary;
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (index == 0 ||
                              entries[index - 1].date != item.date)
                            Padding(
                              padding: const EdgeInsets.only(
                                top: 10,
                                bottom: 6,
                              ),
                              child: Text(
                                displayDate(context, item.date),
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                            ),
                          Padding(
                            padding: const EdgeInsets.only(bottom: 9),
                            child: Panel(
                              padding: EdgeInsets.zero,
                              child: ListTile(
                                leading: item.media.isEmpty
                                    ? Icon(
                                        journalIcon(kind),
                                        color: colors.primary,
                                      )
                                    : ClipRRect(
                                        borderRadius: BorderRadius.circular(10),
                                        child: SizedBox.square(
                                          dimension: 48,
                                          child: MediaTile(
                                            item,
                                            item.media.first,
                                          ),
                                        ),
                                      ),
                                title: Text(item.title),
                                subtitle: Text(
                                  '${context.miyoriLabel(kind.label)} · ${item.owner == world.me ? world.myName : world.partnerName}',
                                ),
                                trailing: item.isPrivate
                                    ? Icon(
                                        Icons.lock_outline,
                                        semanticLabel: context.miyoriLabel(
                                          'Only for me',
                                        ),
                                      )
                                    : const Icon(Icons.chevron_right),
                                onTap: () => page(
                                  context,
                                  JournalEntryView(item.id, trash: trash),
                                ),
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              SliverToBoxAdapter(
                child: SizedBox(
                  height: MediaQuery.paddingOf(context).bottom + 96,
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class JournalEntryView extends StatelessWidget {
  const JournalEntryView(this.id, {super.key, this.trash = false});
  final String id;
  final bool trash;

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final item = world.entry(id);
    if (item == null || item.kind != 'journal' || item.deleted != trash) {
      return const Frame(
        title: 'Our Journal',
        localizeTitle: true,
        children: [LocalizedText('This Journal entry is unavailable.')],
      );
    }
    final type = JournalType.parse(item.data['entryType']) ?? JournalType.diary;
    final archived = item.data['archived'] == true;
    final own = item.owner == world.me;
    final favoriteKey = 'favorite/$id';
    final favorite = world.preferences[favoriteKey] == true;
    final checkin = item.data['checkinSource'] is String
        ? world.entry(item.data['checkinSource'] as String)
        : null;
    final memory = item.data['memorySource'] is String
        ? world.entry(item.data['memorySource'] as String)
        : null;

    Future<void> change(
      Json patch, {
      bool deleted = false,
      bool close = false,
    }) => protect(context, () async {
      await world.save(
        'journal',
        patch,
        id: id,
        merge: true,
        deleted: deleted,
        expectedOperation: item.operation,
      );
      if (close && context.mounted) Navigator.pop(context);
    });

    return Frame(
      title: item.title,
      actions: [
        if (!trash)
          IconButton(
            tooltip: context.miyoriLabel(
              favorite ? 'Remove favorite' : 'Add to favorites',
            ),
            icon: Icon(favorite ? Icons.bookmark : Icons.bookmark_outline),
            onPressed: () =>
                protect(context, () => world.setting(favoriteKey, !favorite)),
          ),
        if (!trash && own && journalWritableTypes.contains(type))
          IconButton(
            tooltip: context.miyoriLabel('Edit Journal entry'),
            icon: const Icon(Icons.edit_outlined),
            onPressed: () => page(context, journalEditor(type, existing: item)),
          ),
      ],
      children: [
        Panel(
          color: Theme.of(context).colorScheme.primaryContainer,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              LocalizedText(
                type.label,
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 8),
              Text(
                '${displayDate(context, item.date)} · ${item.owner == world.me ? world.myName : world.partnerName}',
              ),
              LocalizedText(
                item.isPrivate
                    ? 'Only for me'
                    : own
                    ? 'Available to share'
                    : 'Imported from partner',
              ),
              if (archived) const LocalizedText('Archived'),
            ],
          ),
        ),
        if (item.body.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 18),
            child: Text(
              item.body,
              style: Theme.of(context).textTheme.bodyLarge,
            ),
          ),
        Wrap(
          spacing: 8,
          children: [
            for (final key in ['mood', 'energy', 'sticker', 'place', 'weather'])
              if (item.data[key] case final String value
                  when value.isNotEmpty && value != 'None')
                Chip(
                  label: Text(
                    key == 'place' || key == 'weather'
                        ? value
                        : context.miyoriLabel(value),
                  ),
                ),
            if (item.data['tags'] case final String tags)
              for (final tag
                  in tags
                      .split(',')
                      .map((tag) => tag.trim())
                      .where((tag) => tag.isNotEmpty))
                Chip(label: Text(tag)),
          ],
        ),
        for (final name in item.media)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: AspectRatio(
                aspectRatio: 1.3,
                child: MediaTile(item, name, full: true, fit: BoxFit.contain),
              ),
            ),
          ),
        if (checkin != null && !checkin.deleted && checkin.kind == 'checkin')
          TextButton.icon(
            icon: const Icon(Icons.spa_outlined),
            label: const LocalizedText('Open check-in'),
            onPressed: () => page(context, CheckinDetail(checkin.id)),
          ),
        if (memory != null && !memory.deleted && memory.kind == 'memory')
          TextButton.icon(
            icon: const Icon(Icons.photo_album_outlined),
            label: const LocalizedText('Open memory'),
            onPressed: () => page(context, MemoryDetail(memory.id)),
          ),
        if (!trash && !item.isPrivate)
          OutlinedButton.icon(
            icon: const Icon(Icons.ios_share),
            label: const LocalizedText('Share encrypted entry'),
            onPressed: () => page(context, TransferView(selection: [item])),
          ),
        if (!trash)
          OutlinedButton.icon(
            icon: const Icon(Icons.collections_bookmark_outlined),
            label: const LocalizedText('Keep in Our Firsts'),
            onPressed: () => openFirstFromSource(context, item),
          ),
        if (!trash)
          OutlinedButton.icon(
            icon: const Icon(Icons.local_post_office_outlined),
            label: const LocalizedText('Stamp in Couple Passport'),
            onPressed: () => openPassportFromSource(context, item),
          ),
        if (!trash &&
            own &&
            type != JournalType.doodle &&
            journalWritableTypes.contains(type))
          TextButton.icon(
            icon: const Icon(Icons.copy_outlined),
            label: const LocalizedText('Duplicate as draft'),
            onPressed: () => page(
              context,
              journalEditor(
                type,
                id: uuid.v4(),
                initial: {
                  for (final key in [
                    'title',
                    'body',
                    'date',
                    'mood',
                    'energy',
                    'tags',
                    'media',
                    'place',
                    'weather',
                    'sticker',
                  ])
                    if (item.data.containsKey(key)) key: item.data[key],
                },
              ),
            ),
          ),
        if (own && trash)
          FilledButton.icon(
            icon: const Icon(Icons.restore),
            label: const LocalizedText('Restore Journal entry'),
            onPressed: () => change({}, close: true),
          ),
        if (own && !trash) ...[
          TextButton.icon(
            icon: Icon(
              archived ? Icons.unarchive_outlined : Icons.archive_outlined,
            ),
            label: LocalizedText(
              archived ? 'Move back to Journal' : 'Archive Journal entry',
            ),
            onPressed: () => change({'archived': !archived}, close: true),
          ),
          TextButton.icon(
            icon: const Icon(Icons.delete_outline),
            label: const LocalizedText('Move to trash'),
            onPressed: () async {
              final confirmed = await confirm(
                context,
                'Delete this Journal entry?',
                'You can restore this entry from the Journal trash.',
                'Move to trash',
              );
              if (confirmed && context.mounted) {
                await change({}, deleted: true, close: true);
              }
            },
          ),
        ],
      ],
    );
  }
}
