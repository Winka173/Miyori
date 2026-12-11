import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../core/domain.dart';
import '../core/memories.dart';
import '../core/model.dart' show World;
import '../core/storage.dart';
import 'booth.dart' show BoothSession;
import 'cloud_photo_gallery.dart';
import 'cloud_space.dart' show CloudScope;
import 'couple_journal.dart' show journalFromSource;
import 'design.dart';
import 'firsts.dart';
import 'forms.dart';
import 'passport.dart';
import 'journal.dart' show CheckinDetail;
import 'memory_comments.dart';
import 'plans.dart' show CalendarRecordAction, GoalDetail;
import 'strings.dart';

part 'memory_albums.dart';
part 'memory_detail.dart';

const memoryCategories = [
  'First meeting',
  'First date',
  'Travel',
  'Food',
  'Everyday life',
  'Celebrations',
  'Photobooth',
  'Special moments',
  'Other',
];

Widget memoryEditor({
  Entry? existing,
  Json initial = const {},
  bool? personal,
  String? id,
}) => EntryEditor(
  title: existing == null ? 'New memory' : 'Edit memory',
  kind: 'memory',
  media: true,
  video: true,
  visibility: true,
  personal: personal,
  id: id,
  existing: existing,
  initial: {'date': dayKey(DateTime.now()), ...initial},
  fields: const [
    Field('title', 'Caption', required: true),
    Field('body', 'The story', lines: 4),
    Field('date', 'Memory date', date: true, required: true),
    Field('location', 'Location'),
    Field('category', 'Category', choices: memoryCategories),
    Field('customCategory', 'Custom category'),
    Field('tags', 'Tags, separated by commas'),
  ],
);

class Memories extends StatefulWidget {
  const Memories({super.key, this.initialCategory, this.onThisDay = false});
  final String? initialCategory;
  final bool onThisDay;

  @override
  State<Memories> createState() => _MemoriesState();
}

enum _MemoryView {
  timeline('Timeline', Icons.view_agenda_outlined),
  gallery('Media grid', Icons.grid_view_outlined),
  albums('Albums', Icons.folder_outlined);

  const _MemoryView(this.label, this.icon);
  final String label;
  final IconData icon;
}

typedef _Filters = ({
  String category,
  String author,
  String? album,
  MemoryMedia? media,
  DateTimeRange? range,
});

class _MemoriesState extends State<Memories> {
  final _scroll = ScrollController();
  _MemoryView view = _MemoryView.timeline;
  String query = '';
  late String collection = widget.onThisDay ? 'On this day' : 'All';
  late _Filters filters = (
    category: widget.initialCategory ?? 'All',
    author: 'Everyone',
    album: null,
    media: null,
    range: null,
  );

  static const collections = [
    'All',
    'Favorites',
    'On this day',
    'Anniversary recap',
    'Trash',
  ];

  @override
  void dispose() {
    _scroll.dispose();
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final cloud = CloudScope.maybeOf(context);
    final albums = memoryAlbums(world);
    final album = albums
        .where((entry) => entry.id == filters.album)
        .firstOrNull;
    final members = album == null ? null : memoryAlbumMembers(album);
    final all = world.list('memory', trash: collection == 'Trash');
    final now = DateTime.now();
    final anniversary = DateTime.tryParse(world.relationshipStart);
    final words = foldMemorySearch(query).trim().split(RegExp(r'\s+'));
    final albumNames = <String, List<String>>{};
    if (words.first.isNotEmpty) {
      for (final album in albums) {
        for (final id in memoryAlbumMembers(album)) {
          final item = world.entry(id);
          if (item != null && (album.isPrivate || !item.isPrivate)) {
            albumNames.putIfAbsent(id, () => []).add(album.title);
          }
        }
      }
    }
    final matches = all.where((item) {
      final date = DateTime.tryParse(item.date);
      final active = switch (collection) {
        'Favorites' => world.preferences['favorite/${item.id}'] == true,
        'On this day' => canResurfaceMemory(world, item, now),
        'Anniversary recap' =>
          date != null &&
              anniversary != null &&
              !civil(date).isBefore(inYear(anniversary, now.year - 1)) &&
              !civil(date).isAfter(civil(now)),
        _ => true,
      };
      if (!active ||
          (filters.category != 'All' &&
              item.data['category'] != filters.category &&
              item.data['customCategory'] != filters.category) ||
          (filters.author == 'Mine' && item.owner != world.me) ||
          (filters.author == 'Partner' && item.owner == world.me) ||
          (members != null &&
              (!members.contains(item.id) ||
                  item.isPrivate && !album!.isPrivate)) ||
          (filters.media != null && !memoryHasMedia(item, filters.media!))) {
        return false;
      }
      final range = filters.range;
      if (range != null &&
          (date == null ||
              civil(date).isBefore(civil(range.start)) ||
              civil(date).isAfter(civil(range.end)))) {
        return false;
      }
      if (query.trim().isEmpty) return true;
      final haystack = foldMemorySearch(
        [
          item.title,
          item.body,
          item.date,
          displayDate(context, item.date),
          item.data['tags'],
          item.data['location'],
          item.data['category'],
          item.data['customCategory'],
          item.owner == world.me ? world.myName : world.partnerName,
          ...?albumNames[item.id],
        ].where((value) => value != null).join(' '),
      );
      return words.every(haystack.contains);
    }).toList();
    final shown = view == _MemoryView.gallery
        ? matches.where((item) => item.media.isNotEmpty).toList()
        : matches;
    final byMonth = <String, List<Entry>>{};
    if (view == _MemoryView.timeline) {
      for (final item in shown) {
        final date = DateTime.tryParse(item.date);
        final month = date == null
            ? ''
            : dayKey(DateTime(date.year, date.month)).substring(0, 7);
        byMonth.putIfAbsent(month, () => []).add(item);
      }
    }
    final visibleIds = shown.map((item) => item.id).toList(growable: false);
    final trash = collection == 'Trash';
    void openItem(Entry item) => page(
      context,
      MemoryDetail(item.id, trash: trash, neighbors: visibleIds),
    );
    final filterCount = [
      filters.category != 'All',
      filters.author != 'Everyone',
      filters.media != null,
      filters.range != null,
      album != null,
    ].where((value) => value).length;
    final colors = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: Text(MiyoriStrings.of(context).memories),
        actions: [
          if (cloud?.paired == true)
            IconButton(
              tooltip: context.miyoriLabel('Shared photos'),
              icon: const Icon(Icons.photo_album_outlined),
              onPressed: () => page(context, CloudPhotoGallery(cloud!)),
            ),
          if (view == _MemoryView.albums) ...[
            if (albums.length > 1)
              IconButton(
                tooltip: context.miyoriLabel('Reorder albums'),
                icon: const Icon(Icons.swap_vert),
                onPressed: () => page(context, const _AlbumOrder()),
              ),
            IconButton(
              tooltip: context.miyoriLabel('Create album'),
              icon: const Icon(Icons.create_new_folder_outlined),
              onPressed: () => page(context, _albumEditor()),
            ),
          ] else ...[
            if (shown.isNotEmpty && !trash)
              IconButton(
                tooltip: context.miyoriLabel('Discover a memory'),
                icon: const Icon(Icons.shuffle),
                onPressed: () =>
                    openItem(shown[Random().nextInt(shown.length)]),
              ),
            IconButton(
              tooltip: context.miyoriLabel('Filter memories'),
              icon: Badge(
                isLabelVisible: filterCount > 0,
                label: Text('$filterCount'),
                child: const Icon(Icons.tune_outlined),
              ),
              onPressed: () async {
                final result = await showModalBottomSheet<_Filters>(
                  context: context,
                  isScrollControlled: true,
                  useSafeArea: true,
                  builder: (_) => _MemoryFilters(filters, albums, all),
                );
                if (result != null && mounted) setState(() => filters = result);
              },
            ),
          ],
        ],
      ),
      bottomNavigationBar: FabDock(
        FloatingActionButton.extended(
          onPressed: () => page(
            context,
            view == _MemoryView.albums ? _albumEditor() : memoryEditor(),
          ),
          icon: const Icon(Icons.add),
          label: LocalizedText(
            view == _MemoryView.albums ? 'New album' : 'Memory',
          ),
        ),
      ),
      body: FabDock.fade(
        LayoutBuilder(
          builder: (context, limits) {
            final inset = max(16.0, (limits.maxWidth - 770) / 2);
            final horizontal = EdgeInsets.symmetric(horizontal: inset);
            return CustomScrollView(
              controller: _scroll,
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              slivers: [
                SliverPadding(
                  padding: horizontal,
                  sliver: SliverToBoxAdapter(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Section('The scrapbook', localize: true),
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          children: [
                            for (final option in _MemoryView.values)
                              ChoiceChip(
                                label: LocalizedText(option.label),
                                avatar: Icon(option.icon, size: 18),
                                selected: view == option,
                                onSelected: (_) =>
                                    setState(() => view = option),
                              ),
                          ],
                        ),
                        if (view != _MemoryView.albums) ...[
                          const SizedBox(height: 12),
                          TextField(
                            controller: _search,
                            decoration: InputDecoration(
                              prefixIcon: const Icon(Icons.search),
                              suffixIcon: query.isEmpty
                                  ? null
                                  : IconButton(
                                      tooltip: context.miyoriLabel(
                                        'Clear search',
                                      ),
                                      icon: const Icon(Icons.close),
                                      onPressed: () {
                                        _search.clear();
                                        setState(() => query = '');
                                      },
                                    ),
                              labelText: context.miyoriLabel('Search memories'),
                            ),
                            onChanged: (value) => setState(() => query = value),
                          ),
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 8,
                            runSpacing: 4,
                            children: [
                              for (final value in collections)
                                FilterChip(
                                  label: LocalizedText(value),
                                  selected: collection == value,
                                  onSelected: (_) =>
                                      setState(() => collection = value),
                                ),
                            ],
                          ),
                          if (collection == 'On this day')
                            Padding(
                              padding: const EdgeInsets.only(top: 12),
                              child: Panel(
                                color: colors.primaryContainer,
                                child: const LocalizedText(
                                  'Shared memories from this date in earlier years.',
                                ),
                              ),
                            ),
                          if (album != null)
                            InputChip(
                              avatar: const Icon(
                                Icons.folder_outlined,
                                size: 18,
                              ),
                              label: Text(album.title),
                              onDeleted: () => setState(
                                () => filters = (
                                  category: filters.category,
                                  author: filters.author,
                                  album: null,
                                  media: filters.media,
                                  range: filters.range,
                                ),
                              ),
                            ),
                          Section(
                            MiyoriStrings.of(context).memoryCount(shown.length),
                            action: byMonth.length < 2
                                ? null
                                : TextButton(
                                    onPressed: () =>
                                        _jump(context, byMonth.keys.toList()),
                                    child: const LocalizedText('Jump to month'),
                                  ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                if (view == _MemoryView.albums)
                  SliverPadding(
                    padding: horizontal.add(const EdgeInsets.only(top: 16)),
                    sliver: albums.isEmpty
                        ? const SliverToBoxAdapter(
                            child: Empty(
                              'No albums yet',
                              'Make an album to keep related memories together.',
                              Icons.folder_open_outlined,
                              localize: true,
                            ),
                          )
                        : SliverList.builder(
                            itemCount: albums.length,
                            itemBuilder: (context, index) => StaggerIn(
                              index: index % 12,
                              child: _AlbumTile(albums[index]),
                            ),
                          ),
                  )
                else if (shown.isEmpty)
                  SliverPadding(
                    padding: horizontal,
                    sliver: SliverToBoxAdapter(
                      child: Empty(
                        collection == 'On this day'
                            ? 'No memories on this date'
                            : 'A page waiting for a story',
                        query.isNotEmpty || filterCount > 0
                            ? 'Try another search or adjust the filters.'
                            : collection == 'All' && all.isEmpty
                            ? 'Add a photo, video, or story to your scrapbook.'
                            : 'No memories match this view.',
                        Icons.photo_album_outlined,
                        localize: true,
                      ),
                    ),
                  )
                else if (view == _MemoryView.gallery)
                  _MemoryGrid(shown, padding: horizontal, open: openItem)
                else
                  ..._timeline(context, byMonth, horizontal, openItem),
                SliverToBoxAdapter(child: SizedBox(height: 24)),
              ],
            );
          },
        ),
      ),
    );
  }

  final _search = TextEditingController();
  final _monthAnchors = <String, GlobalKey>{};
  String? _jumpMonth;

  List<Widget> _timeline(
    BuildContext context,
    Map<String, List<Entry>> months,
    EdgeInsets padding,
    void Function(Entry) open,
  ) {
    _monthAnchors.removeWhere((month, _) => !months.containsKey(month));
    final visible = _jumpMonth != null && months.containsKey(_jumpMonth)
        ? months.entries.skipWhile((group) => group.key != _jumpMonth)
        : months.entries;
    final ordered = visible.toList();
    // A bounded list per active month keeps attachment widgets lazy.
    return [
      if (ordered.length != months.length)
        SliverPadding(
          padding: padding,
          sliver: SliverToBoxAdapter(
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                icon: const Icon(Icons.arrow_upward),
                label: const LocalizedText('Show newer months'),
                onPressed: () => setState(() => _jumpMonth = null),
              ),
            ),
          ),
        ),
      for (final group in ordered)
        SliverPadding(
          padding: padding,
          sliver: SliverMainAxisGroup(
            slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  key: _monthAnchors.putIfAbsent(group.key, GlobalKey.new),
                  padding: const EdgeInsets.only(top: 8, bottom: 8),
                  child: Text(
                    _monthLabel(context, group.key),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
              ),
              _MemoryGrid(group.value, open: open),
            ],
          ),
        ),
    ];
  }

  String _monthLabel(BuildContext context, String key) {
    final date = DateTime.tryParse('$key-01');
    return date == null
        ? context.miyoriLabel('Undated')
        : MaterialLocalizations.of(context).formatMonthYear(date);
  }

  Future<void> _jump(BuildContext context, List<String> months) async {
    final selected = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      builder: (context) => SafeArea(
        child: ListView.builder(
          itemCount: months.length,
          itemBuilder: (context, index) => ListTile(
            title: Text(_monthLabel(context, months[index])),
            onTap: () => Navigator.pop(context, months[index]),
          ),
        ),
      ),
    );
    if (selected == null || !mounted) return;
    if (_scroll.hasClients) _scroll.jumpTo(0);
    setState(() => _jumpMonth = selected);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final anchor = _monthAnchors[selected]?.currentContext;
      if (mounted && anchor != null) {
        Scrollable.ensureVisible(anchor);
      }
    });
  }
}

class _MemoryGrid extends StatelessWidget {
  const _MemoryGrid(
    this.items, {
    required this.open,
    this.padding = EdgeInsets.zero,
  });
  final List<Entry> items;
  final EdgeInsets padding;
  final void Function(Entry) open;

  @override
  Widget build(BuildContext context) {
    final scaled = MediaQuery.textScalerOf(context).scale(16);
    return SliverPadding(
      padding: padding.add(const EdgeInsets.only(bottom: 12)),
      sliver: SliverGrid.builder(
        gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: scaled >= 23 ? 380 : 230,
          crossAxisSpacing: 12,
          mainAxisSpacing: 12,
          mainAxisExtent: scaled >= 23 ? 265 : 225,
        ),
        itemCount: items.length,
        itemBuilder: (context, index) {
          final item = items[index];
          return StaggerIn(
            index: index % 12,
            child: MemoryPrint(
              item,
              key: ValueKey(item.id),
              onOpen: () => open(item),
              grid: true,
            ),
          );
        },
      ),
    );
  }
}

String _mediaLabel(MemoryMedia value) => switch (value) {
  MemoryMedia.photo => 'Photos',
  MemoryMedia.video => 'Videos',
  MemoryMedia.text => 'Text only',
};

class _MemoryFilters extends StatefulWidget {
  const _MemoryFilters(this.current, this.albums, this.items);
  final _Filters current;
  final List<Entry> albums, items;

  @override
  State<_MemoryFilters> createState() => _MemoryFiltersState();
}

class _MemoryFiltersState extends State<_MemoryFilters> {
  late var value = widget.current;
  @override
  Widget build(BuildContext context) {
    final range = value.range;
    final categories = {
      'All',
      ...memoryCategories,
      value.category,
      for (final item in widget.items)
        if (item.data['customCategory'] case final String name
            when name.isNotEmpty)
          name,
    };
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          20,
          20,
          20,
          24 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Section('Filter memories', localize: true),
            _choice(
              'Who saved it',
              value.author,
              {
                for (final option in ['Everyone', 'Mine', 'Partner'])
                  option: context.miyoriLabel(option),
              },
              (next) => (
                category: value.category,
                author: next,
                album: value.album,
                media: value.media,
                range: range,
              ),
            ),
            _choice(
              'Category',
              value.category,
              {
                for (final option in categories)
                  option: context.miyoriLabel(option),
              },
              (next) => (
                category: next,
                author: value.author,
                album: value.album,
                media: value.media,
                range: range,
              ),
            ),
            _choice(
              'Media type',
              value.media?.name ?? '',
              {
                '': context.miyoriLabel('All'),
                for (final media in MemoryMedia.values)
                  media.name: context.miyoriLabel(_mediaLabel(media)),
              },
              (next) => (
                category: value.category,
                author: value.author,
                album: value.album,
                media: MemoryMedia.values
                    .where((type) => type.name == next)
                    .firstOrNull,
                range: range,
              ),
            ),
            _choice(
              'Album',
              widget.albums.any((album) => album.id == value.album)
                  ? value.album!
                  : '',
              {
                '': context.miyoriLabel('All'),
                for (final album in widget.albums) album.id: album.title,
              },
              (next) => (
                category: value.category,
                author: value.author,
                album: next.isEmpty ? null : next,
                media: value.media,
                range: range,
              ),
            ),
            ListTile(
              title: const LocalizedText('Date range'),
              subtitle: range == null
                  ? null
                  : Text(
                      '${displayDate(context, dayKey(range.start))} ? ${displayDate(context, dayKey(range.end))}',
                    ),
              leading: const Icon(Icons.date_range_outlined),
              trailing: range == null
                  ? null
                  : IconButton(
                      tooltip: context.miyoriLabel('Clear date range'),
                      onPressed: () => setState(
                        () => value = (
                          category: value.category,
                          author: value.author,
                          album: value.album,
                          media: value.media,
                          range: null,
                        ),
                      ),
                      icon: const Icon(Icons.close),
                    ),
              onTap: () async {
                final next = await showDateRangePicker(
                  context: context,
                  firstDate: DateTime(1900),
                  lastDate: DateTime(2200),
                  initialDateRange: range,
                );
                if (next != null && mounted) {
                  setState(
                    () => value = (
                      category: value.category,
                      author: value.author,
                      album: value.album,
                      media: value.media,
                      range: next,
                    ),
                  );
                }
              },
            ),
            const SizedBox(height: 10),
            FilledButton(
              onPressed: () => Navigator.pop(context, value),
              child: const LocalizedText('Apply filters'),
            ),
            TextButton(
              onPressed: () => Navigator.pop<_Filters>(context, (
                category: 'All',
                author: 'Everyone',
                album: null,
                media: null,
                range: null,
              )),
              child: const LocalizedText('Reset filters'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _choice(
    String title,
    String current,
    Map<String, String> options,
    _Filters Function(String) change,
  ) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: DropdownButtonFormField<String>(
        isExpanded: true,
        initialValue: current,
        decoration: InputDecoration(labelText: context.miyoriLabel(title)),
        items: [
          for (final entry in options.entries)
            DropdownMenuItem(
              value: entry.key,
              child: Text(entry.value, overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: (next) {
          if (next != null) setState(() => value = change(next));
        },
      ),
    );
  }
}
