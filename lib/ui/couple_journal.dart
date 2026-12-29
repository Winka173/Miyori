import 'package:material_ui/material_ui.dart';

import '../core/cloud_sealed.dart';
import '../core/couple_journal.dart';
import '../core/domain.dart';
import '../core/memories.dart';
import '../core/storage.dart';
import '../core/voice.dart';
import 'chibi_moments.dart' show ListEnd;
import 'design.dart';
import 'doodle.dart';
import 'e2ee_settings.dart' show SealedSyncButton;
import 'field_dialog.dart';
import 'firsts.dart';
import 'forms.dart';
import 'journal.dart';
import 'journal_book.dart';
import 'kept.dart';
import 'love_gestures.dart';
import 'passport.dart';
import 'post.dart' show withSealedSpace;
import 'relationship_book.dart';
import 'strings.dart';
import 'scrapbook.dart';
import 'transfer.dart';
import 'trash.dart';
import 'voice.dart';

const journalWritableTypes = [
  JournalType.diary,
  JournalType.moment,
  JournalType.mood,
  JournalType.doodle,
  JournalType.voice,
  JournalType.scrapbook,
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
  if (type == JournalType.voice) return VoiceDiaryPage(existing: existing);
  if (type == JournalType.scrapbook) {
    final source = existing?.data['scrapbook'];
    return Builder(
      builder: (context) {
        final page = source is String
            ? WorldScope.of(context).entry(source)
            : null;
        return page == null || page.deleted
            ? const ScrapbookLibrary()
            : ScrapbookEditor(existing: page);
      },
    );
  }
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
    isScrollControlled: true,
    // Landscape: the list scrolls, so every type stays reachable.
    builder: (context) => SafeArea(
      child: SingleChildScrollView(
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
  JournalFilter filter = const JournalFilter();
  bool _filterLoaded = false;
  final _kept = KeptDiff<Entry>();
  final _searchField = TextEditingController();
  DateTime month = DateTime.now();
  String? selectedDay;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_filterLoaded) return;
    _filterLoaded = true;
    filter = JournalFilter.fromJson(
      WorldScope.of(context).preferences[journalFilterSetting],
    );
  }

  @override
  void dispose() {
    _searchField.dispose();
    super.dispose();
  }

  /// Applies [next] and remembers it in device preferences.
  void _apply(JournalFilter next) {
    setState(() => filter = next);
    final world = WorldScope.of(context);
    protect(context, () => world.setting(journalFilterSetting, next.toJson()));
  }

  void _clearAll() {
    _searchField.clear();
    search = '';
    _apply(const JournalFilter());
  }

  String _range(BuildContext context, JournalFilter f) =>
      '${f.from == null ? '…' : displayDate(context, f.from!)} – '
      '${f.to == null ? '…' : displayDate(context, f.to!)}';

  Future<void> _openFilters(List<Entry> source) => showModalBottomSheet<void>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    builder: (sheet) => StatefulBuilder(
      builder: (sheet, refresh) {
        void change(JournalFilter next) {
          _apply(next);
          refresh(() {});
        }

        Set<T> toggle<T>(Set<T> set, T value) =>
            set.contains(value) ? ({...set}..remove(value)) : {...set, value};
        final tags = {...journalTagsIn(source), ...filter.tags}.toList()
          ..sort();
        final moods = {...journalMoodsIn(source), ...filter.moods}.toList();
        final dated = filter.from != null || filter.to != null;
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: .7,
          maxChildSize: .95,
          builder: (sheet, scroll) => ListView(
            controller: scroll,
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
            children: [
              Row(
                children: [
                  Expanded(
                    child: LocalizedText(
                      'Filter Journal',
                      style: Theme.of(sheet).textTheme.headlineSmall,
                    ),
                  ),
                  TextButton(
                    onPressed: filter.isEmpty
                        ? null
                        : () => change(const JournalFilter()),
                    child: const LocalizedText('Clear all'),
                  ),
                ],
              ),
              const Section('Entry type', localize: true),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final type in JournalType.values)
                    FilterChip(
                      showCheckmark: false,
                      avatar: ChipMark(
                        selected: filter.types.contains(type),
                        icon: journalIcon(type),
                      ),
                      label: LocalizedText(type.label),
                      selected: filter.types.contains(type),
                      onSelected: (_) => change(
                        filter.copyWith(types: toggle(filter.types, type)),
                      ),
                    ),
                ],
              ),
              const Section('Mood', localize: true),
              if (moods.isEmpty)
                const LocalizedText('No moods in your Journal yet.')
              else
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    for (final mood in moods)
                      FilterChip(
                        label: LocalizedText(mood),
                        selected: filter.moods.contains(mood),
                        onSelected: (_) => change(
                          filter.copyWith(moods: toggle(filter.moods, mood)),
                        ),
                      ),
                  ],
                ),
              const Section('Tags', localize: true),
              if (tags.isEmpty)
                const LocalizedText('No tags in your Journal yet.')
              else
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    for (final tag in tags)
                      FilterChip(
                        label: Text('#$tag'),
                        selected: filter.tags.contains(tag),
                        onSelected: (_) => change(
                          filter.copyWith(tags: toggle(filter.tags, tag)),
                        ),
                      ),
                  ],
                ),
              const Section('Show only', localize: true),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  FilterChip(
                    showCheckmark: false,
                    avatar: ChipMark(
                      selected: filter.favorites,
                      icon: Icons.bookmark_outline,
                    ),
                    label: const LocalizedText('Favorites'),
                    selected: filter.favorites,
                    onSelected: (value) =>
                        change(filter.copyWith(favorites: value)),
                  ),
                  FilterChip(
                    showCheckmark: false,
                    avatar: ChipMark(
                      selected: filter.photos,
                      icon: Icons.photo_outlined,
                    ),
                    label: const LocalizedText('With photos'),
                    selected: filter.photos,
                    onSelected: (value) =>
                        change(filter.copyWith(photos: value)),
                  ),
                  FilterChip(
                    showCheckmark: false,
                    avatar: ChipMark(
                      selected: filter.private,
                      icon: Icons.lock_outline,
                    ),
                    label: const LocalizedText('Only for me'),
                    selected: filter.private,
                    onSelected: (value) =>
                        change(filter.copyWith(private: value)),
                  ),
                ],
              ),
              const Section('Written by', localize: true),
              Wrap(
                spacing: 8,
                children: [
                  for (final option in JournalFilter.authors)
                    ChoiceChip(
                      label: LocalizedText(option),
                      selected: filter.author == option,
                      onSelected: (_) =>
                          change(filter.copyWith(author: option)),
                    ),
                ],
              ),
              const Section('Date range', localize: true),
              Wrap(
                spacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  OutlinedButton.icon(
                    icon: const Icon(Icons.date_range_outlined),
                    label: Text(
                      dated
                          ? _range(sheet, filter)
                          : sheet.miyoriLabel('Any date'),
                    ),
                    onPressed: () async {
                      final range = await showDateRangePicker(
                        context: sheet,
                        builder: pickerRoom,
                        firstDate: DateTime(1900),
                        lastDate: DateTime(2200),
                        initialDateRange:
                            filter.from != null && filter.to != null
                            ? DateTimeRange(
                                start: DateTime.parse(filter.from!),
                                end: DateTime.parse(filter.to!),
                              )
                            : null,
                      );
                      if (range != null && mounted) {
                        change(
                          filter.copyWith(
                            from: dayKey(range.start),
                            to: dayKey(range.end),
                          ),
                        );
                      }
                    },
                  ),
                  if (dated)
                    TextButton(
                      onPressed: () =>
                          change(filter.copyWith(clearDates: true)),
                      child: const LocalizedText('Any date'),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () => Navigator.pop(sheet),
                child: const LocalizedText('Show entries'),
              ),
            ],
          ),
        );
      },
    ),
  );

  /// Removable chips for every active filter, then a clear-all chip.
  List<Widget> _activeChips(BuildContext context) {
    final f = filter;
    Widget chip(String label, JournalFilter without) => InputChip(
      label: Text(label),
      onDeleted: () => _apply(without),
      deleteButtonTooltipMessage: context.miyoriLabel('Remove filter'),
    );
    return [
      for (final type in f.types)
        chip(
          context.miyoriLabel(type.label),
          f.copyWith(types: {...f.types}..remove(type)),
        ),
      for (final mood in f.moods)
        chip(
          context.miyoriLabel(mood),
          f.copyWith(moods: {...f.moods}..remove(mood)),
        ),
      for (final tag in f.tags)
        chip('#$tag', f.copyWith(tags: {...f.tags}..remove(tag))),
      if (f.favorites)
        chip(context.miyoriLabel('Favorites'), f.copyWith(favorites: false)),
      if (f.photos)
        chip(context.miyoriLabel('With photos'), f.copyWith(photos: false)),
      if (f.private)
        chip(context.miyoriLabel('Only for me'), f.copyWith(private: false)),
      if (f.author != 'Everyone')
        chip(context.miyoriLabel(f.author), f.copyWith(author: 'Everyone')),
      if (f.from != null || f.to != null)
        chip(_range(context, f), f.copyWith(clearDates: true)),
      if (!f.isEmpty || search.isNotEmpty)
        ActionChip(
          avatar: const Icon(Icons.clear_all, size: 18),
          label: const LocalizedText('Clear all'),
          onPressed: _clearAll,
        ),
    ];
  }

  /// The search field with the view, filter and active-filter chips: stacked
  /// on a tall screen, in one row on a phone on its side so entries show.
  List<Widget> _searchAndControls(BuildContext context, List<Entry> source) {
    final field = TextField(
      controller: _searchField,
      textInputAction: TextInputAction.search,
      decoration: InputDecoration(
        prefixIcon: const Icon(Icons.search),
        labelText: context.miyoriLabel('Search Journal'),
      ),
      onChanged: (text) => setState(() => search = text),
    );
    final controls = Wrap(
      spacing: 8,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        IntrinsicWidth(
          child: DropdownButton<String>(
            isExpanded: true,
            value: view,
            items: [
              for (final option in const [
                'Timeline',
                'Calendar',
                'Media grid',
                'Archive',
                'Trash',
              ])
                DropdownMenuItem(
                  value: option,
                  child: Text(
                    context.miyoriLabel(option),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: (option) {
              if (option == null) return;
              setState(() {
                view = option;
                selectedDay = null;
              });
            },
          ),
        ),
        ActionChip(
          avatar: const Icon(Icons.tune, size: 18),
          label: Text(
            filter.isEmpty
                ? context.miyoriLabel('Filters')
                : '${context.miyoriLabel('Filters')} · ${filter.activeCount}',
          ),
          onPressed: () => _openFilters(source),
        ),
        ..._activeChips(context),
      ],
    );
    if (MediaQuery.sizeOf(context).height < 500) {
      return [
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(flex: 3, child: field),
            const SizedBox(width: 12),
            Expanded(
              flex: 4,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  spacing: 8,
                  children: [for (final c in (controls.children)) c],
                ),
              ),
            ),
          ],
        ),
      ];
    }
    return [field, const SizedBox(height: 4), controls];
  }

  @override
  Widget build(BuildContext context) =>
      withSealedSpace(context, (context, sealed) => _build(context, sealed));

  Widget _build(BuildContext context, CloudSealed? sealed) {
    final world = WorldScope.of(context);
    final colors = Theme.of(context).colorScheme;
    final trash = view == 'Trash';
    final query = foldMemorySearch(search.trim());
    // Entries from the encrypted space are decrypted on this device, so
    // search and filters below stay local.
    final source = trash
        ? world.list('journal', trash: true)
        : withSealed(
            world,
            sealed,
            'journal',
          ).where((entry) => entry.data[sealedPlaceholderKey] == null).toList();
    final all = source
        .where(
          (entry) =>
              filter.matches(
                entry,
                me: world.me,
                favorite: world.preferences['favorite/${entry.id}'] == true,
              ) &&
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
    // With an entry that was just deleted still in its place, on its way out.
    final rows = [
      for (final (_, entry) in _kept.merge(
        [for (final entry in entries) (entry.id, entry)],
        view: (view, query, filter, selectedDay, month),
        still: KeoBong.still(context),
      ))
        entry,
    ];
    final counts = <String, int>{};
    if (showCalendar) {
      for (final item in all) {
        counts.update(item.date, (count) => count + 1, ifAbsent: () => 1);
      }
    }

    final short = MediaQuery.sizeOf(context).height < 440;
    final writeButton = FloatingActionButton.extended(
      icon: const Icon(Icons.edit_outlined),
      label: const LocalizedText('Write'),
      onPressed: () async {
        FocusManager.instance.primaryFocus?.unfocus();
        await createJournalEntry(context);
        // The search field must not take the keyboard back.
        if (mounted) FocusManager.instance.primaryFocus?.unfocus();
      },
    );
    return Scaffold(
      appBar: AppBar(
        title: const LocalizedText('Our Journal'),
        actions: [
          IconButton(
            tooltip: context.miyoriLabel('Read as a book'),
            icon: const Icon(Icons.auto_stories_outlined),
            onPressed: () =>
                page(context, JournalBook(from: filter.from, to: filter.to)),
          ),
          IconButton(
            tooltip: context.miyoriLabel('Open Memories'),
            icon: const Icon(Icons.photo_album_outlined),
            onPressed: () => page(context, const Memories()),
          ),
          PopupMenuButton<String>(
            tooltip: context.miyoriLabel('More Journal options'),
            onSelected: (choice) => page(
              context,
              choice == 'pdf'
                  ? JournalPdfExport(from: filter.from, to: filter.to)
                  : const RelationshipBookPage(),
            ),
            itemBuilder: (_) => const [
              PopupMenuItem(
                value: 'pdf',
                child: ListTile(
                  leading: Icon(Icons.picture_as_pdf_outlined),
                  title: LocalizedText('Export as PDF'),
                ),
              ),
              PopupMenuItem(
                value: 'book',
                child: ListTile(
                  leading: Icon(Icons.auto_stories_outlined),
                  title: LocalizedText('Relationship Book'),
                ),
              ),
            ],
          ),
        ],
      ),
      // A phone on its side floats the button over the list instead of
      // reserving a dock row, so three or more entries fit.
      floatingActionButton: short ? writeButton : null,
      bottomNavigationBar: short ? null : FabDock(writeButton),
      body: (short ? (Widget w) => w : FabDock.fade)(
        Content.slivers(
          bottomInset: short ? 72 : FabDock.contentInset,
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.only(bottom: Content.blockSpacing),
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ..._searchAndControls(context, source),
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
            if (rows.isEmpty)
              SliverToBoxAdapter(
                child: Empty(
                  all.isEmpty && search.isEmpty && filter.isEmpty
                      ? 'A page waiting for a story'
                      : 'No matching Journal entries',
                  view == 'Timeline' && search.isEmpty && filter.isEmpty
                      ? 'Start with a thought or a small moment.'
                      : 'Try another view or search.',
                  Icons.book_outlined,
                  localize: true,
                  art: 'journal',
                  artHeight: 84,
                ),
              )
            else if (view == 'Media grid')
              SliverGrid.builder(
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 225,
                  crossAxisSpacing: 10,
                  mainAxisSpacing: 10,
                ),
                itemCount: entries.length,
                itemBuilder: (context, index) {
                  final item = entries[index];
                  return StaggerIn(
                    index: index % 12,
                    child: Panel(
                      padding: EdgeInsets.zero,
                      onTap: () => page(context, JournalEntryView(item.id)),
                      child: Semantics(
                        label: context.miyoriTitle(item.title),
                        child: MediaTile(item, item.media.first),
                      ),
                    ),
                  );
                },
              )
            else
              SliverList.builder(
                itemCount: rows.length,
                itemBuilder: (context, index) {
                  final item = rows[index];
                  final kind =
                      JournalType.parse(item.data['entryType']) ??
                      JournalType.diary;
                  return StaggerIn(
                    key: ValueKey('kept-${item.id}'),
                    index: index % 12,
                    child: KeptMotion(
                      move: item.id == _kept.leaving
                          ? KeptMove.leave
                          : item.id == _kept.arriving
                          ? KeptMove.arrive
                          : KeptMove.rest,
                      onDone: () => setState(() => _kept.done(item.id)),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (!short &&
                              (index == 0 || rows[index - 1].date != item.date))
                            Padding(
                              padding: short
                                  ? const EdgeInsets.only(top: 2, bottom: 2)
                                  : const EdgeInsets.only(top: 10, bottom: 6),
                              child: Text(
                                displayDate(context, item.date),
                                style: short
                                    ? Theme.of(context).textTheme.labelLarge
                                    : Theme.of(context).textTheme.titleMedium,
                              ),
                            ),
                          Padding(
                            padding: EdgeInsets.only(bottom: short ? 4 : 9),
                            child: _SwipeLove(
                              item: item,
                              trash: trash,
                              child: Panel(
                                padding: EdgeInsets.zero,
                                child: ListTile(
                                  dense: short,
                                  visualDensity: short
                                      ? VisualDensity.compact
                                      : null,
                                  leading: item.media.isEmpty
                                      ? Icon(
                                          journalIcon(kind),
                                          color: colors.primary,
                                        )
                                      : ClipRRect(
                                          borderRadius: BorderRadius.circular(
                                            10,
                                          ),
                                          child: SizedBox.square(
                                            dimension: 48,
                                            child: MediaTile(
                                              item,
                                              item.media.first,
                                            ),
                                          ),
                                        ),
                                  title: Text(context.miyoriTitle(item.title)),
                                  subtitle: Text(
                                    '${short ? '${displayDate(context, item.date)} · ' : ''}${_kindOrLength(context, item, kind.label)} · ${item.owner == world.me ? world.myName : world.partnerName}',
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
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            if (entries.length >= 4 && !trash)
              const SliverToBoxAdapter(child: ListEnd()),
          ],
        ),
      ),
    );
  }
}

class JournalEntryView extends StatelessWidget {
  const JournalEntryView(this.id, {super.key, this.trash = false});
  final String id;
  final bool trash;

  @override
  Widget build(BuildContext context) =>
      withSealedSpace(context, (context, sealed) => _build(context, sealed));

  Widget _build(BuildContext context, CloudSealed? sealed) {
    final world = WorldScope.of(context);
    final item = trash ? world.entry(id) : entryWithSealed(world, sealed, id);
    if (item == null ||
        item.kind != 'journal' ||
        item.deleted != trash ||
        item.data[sealedPlaceholderKey] != null) {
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

    Future<void> change(Json patch, {bool close = false}) =>
        protect(context, () async {
          await world.save(
            'journal',
            patch,
            id: id,
            merge: true,
            expectedOperation: item.operation,
          );
          if (close && context.mounted) Navigator.pop(context);
        });

    return Frame(
      title: context.miyoriTitle(item.title),
      localizeTitle: false,
      actions: [
        if (!trash)
          Builder(
            builder: (button) => IconButton(
              tooltip: context.miyoriLabel(
                favorite ? 'Remove favorite' : 'Add to favorites',
              ),
              icon: Icon(favorite ? Icons.bookmark : Icons.bookmark_outline),
              onPressed: () => protect(context, () async {
                await world.setting(favoriteKey, !favorite);
                // Celebrate only once the favourite is actually saved.
                if (!favorite && button.mounted) flyHearts(button, count: 4);
              }),
            ),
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
                Chip(label: Text(context.miyoriTitle(tag))),
          ],
        ),
        if (type == JournalType.voice && validVoiceAudio(item.data))
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: VoiceEntryPlayer(item),
          ),
        for (final name in item.media.where((name) => !isAudio(name)))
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
        if (!trash && !item.isPrivate && own && world.entry(id) != null)
          SealedSyncButton(sealed, item),
        if (!trash)
          OutlinedButton.icon(
            icon: const Icon(Icons.image_outlined),
            label: const LocalizedText('Share as image'),
            onPressed: () => page(context, JournalCardPage(item.id)),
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
            type != JournalType.voice &&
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
                await removeAndLeave(
                  context,
                  item,
                  () => world.save(
                    'journal',
                    {},
                    id: id,
                    merge: true,
                    deleted: true,
                    expectedOperation: item.operation,
                  ),
                );
              }
            },
          ),
        ],
      ],
    );
  }
}

/// The kind label under a journal row, or for a voice entry whose title is
/// already that label, its length ("0:33") so the row does not say the same
/// word twice.
String _kindOrLength(BuildContext context, Entry item, String kindLabel) {
  final label = context.miyoriLabel(kindLabel);
  final ms = item.data[voiceDurationKey];
  final untitled = item.title == label || item.title == kindLabel;
  if (ms is! int || ms <= 0 || !untitled) return label;
  final seconds = (ms / 1000).round();
  return '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
}

/// A journal row you can love: double-tap or swipe right to favourite it
/// (a heart pops), swipe left to archive it, with Undo.
class _SwipeLove extends StatelessWidget {
  const _SwipeLove({
    required this.item,
    required this.trash,
    required this.child,
  });
  final Entry item;
  final bool trash;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final key = 'favorite/${item.id}';
    Future<bool> love() async {
      if (world.preferences[key] != true) await world.setting(key, true);
      return true;
    }

    final body = LoveTap(onLove: love, child: child);
    if (trash) return body;
    final own = item.owner == world.me;
    final archived = item.data['archived'] == true;
    final scheme = Theme.of(context).colorScheme;
    Widget side(IconData icon, String label, Color color, bool start) =>
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 22),
          alignment: start ? Alignment.centerLeft : Alignment.centerRight,
          decoration: BoxDecoration(
            color: color.withValues(alpha: .18),
            borderRadius: BorderRadius.circular(KeoBong.cardRadius),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: color),
              const SizedBox(width: 8),
              LocalizedText(
                label,
                style: TextStyle(color: color, fontWeight: FontWeight.w800),
              ),
            ],
          ),
        );
    return Dismissible(
      key: ValueKey('swipe-${item.id}'),
      direction: own
          ? DismissDirection.horizontal
          : DismissDirection.startToEnd,
      dismissThresholds: const {
        DismissDirection.startToEnd: .28,
        DismissDirection.endToStart: .35,
      },
      background: side(
        Icons.favorite_rounded,
        'Add to favorites',
        KeoBong.strawberry,
        true,
      ),
      secondaryBackground: side(
        archived ? Icons.unarchive_outlined : Icons.archive_outlined,
        archived ? 'Move back to Journal' : 'Archive Journal entry',
        scheme.tertiary,
        false,
      ),
      confirmDismiss: (direction) async {
        if (direction == DismissDirection.startToEnd) {
          await love();
          if (context.mounted) heartPop(context);
          return false;
        }
        final messenger = ScaffoldMessenger.of(context);
        final undo = context.miyoriLabel('Undo');
        final done = context.miyoriLabel(
          archived ? 'Moved back to Journal' : 'Archived',
        );
        await protect(
          context,
          () => world.save(
            'journal',
            {'archived': !archived},
            id: item.id,
            merge: true,
            expectedOperation: item.operation,
          ),
        );
        messenger.showSnackBar(
          SnackBar(
            persist: false,
            content: Text(done),
            action: SnackBarAction(
              label: undo,
              onPressed: () => world.save(
                'journal',
                {'archived': archived},
                id: item.id,
                merge: true,
              ),
            ),
          ),
        );
        return false;
      },
      child: body,
    );
  }
}
