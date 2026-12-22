import 'dart:isolate';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../core/domain.dart';
import '../core/journal_export.dart';
import '../core/model.dart';
import '../core/relationship_book.dart';
import 'design.dart';
import 'forms.dart';
import 'journal_book.dart';
import 'strings.dart';

IconData _chapterIcon(BookChapter chapter) => switch (chapter) {
  BookChapter.memories => Icons.photo_album_outlined,
  BookChapter.journal => Icons.menu_book_outlined,
  BookChapter.firsts => Icons.collections_bookmark_outlined,
  BookChapter.passport => Icons.local_post_office_outlined,
  BookChapter.letters => Icons.mail_outline,
};

String _togetherSince(BuildContext context, String day) =>
    MiyoriStrings.of(context).vi
    ? 'Bên nhau từ ${displayDate(context, day)}'
    : 'Together since ${displayDate(context, day)}';

// Top level so the isolate closure captures only its arguments.
Future<Uint8List> _bookPdfOffThread(
  BookFonts fonts,
  String title,
  String names,
  String since,
  String contents,
  List<BookChapterPages> chapters,
  BookCoverStyle cover,
  Uint8List? coverPhoto,
) => Isolate.run(
  () => buildRelationshipBookPdf(
    fonts: fonts,
    title: title,
    names: names,
    since: since,
    chapters: chapters,
    contentsTitle: contents,
    cover: cover,
    coverPhoto: coverPhoto,
  ),
);

/// Saves book layouts one after another, so quick changes never race.
class _LayoutSaver {
  Future<void> _queue = Future.value();

  void save(
    BuildContext context,
    World world,
    BookLayout Function(BookLayout current) change,
  ) => _queue = _queue.then((_) async {
    try {
      await saveBookLayout(world, change(bookLayoutOf(world)));
    } on Object {
      if (context.mounted) {
        note(context, 'This could not be completed. Try again when ready.');
      }
    }
  });
}

/// Builds a PDF book across Memories, Journal, Firsts, Passport visits and
/// opened letters, with a chapter picker and an explicit privacy choice.
class RelationshipBookPage extends StatefulWidget {
  const RelationshipBookPage({super.key});
  @override
  State<RelationshipBookPage> createState() => _RelationshipBookPageState();
}

class _RelationshipBookPageState extends State<RelationshipBookPage> {
  Set<BookChapter> chapters = BookChapter.values.toSet();
  bool includePrivate = false, busy = false;
  final _saver = _LayoutSaver();

  Map<BookChapter, List<Entry>> _pick(
    World world,
    Set<BookChapter> picked,
    BookLayout layout,
  ) => relationshipBookEntries(
    [
      for (final chapter in BookChapter.values) ...world.list(chapter.kind),
      ...world.list('opened'),
    ],
    me: world.me,
    chapters: picked,
    now: DateTime.now(),
    includePrivate: includePrivate,
    order: layout.order,
  );

  Future<void> _export(
    World world,
    Map<BookChapter, List<Entry>> picked,
    BookLayout layout,
  ) async {
    if (busy) return;
    setState(() => busy = true);
    await protect(context, () async {
      final text = bookTextOf(context, world);
      final title = context.miyoriLabel('Our Relationship Book');
      final names = '${world.myName} & ${world.partnerName}';
      final start = world.relationshipStart;
      final since = start.isEmpty ? '' : _togetherSince(context, start);
      final contents = context.miyoriLabel('Contents');
      final labels = {
        for (final chapter in BookChapter.values)
          chapter: context.miyoriLabel(chapter.label),
      };
      final fonts = await BookFonts.load();
      final photo = bookCoverPhoto(layout, picked);
      final coverPhoto = photo == null
          ? null
          : await bookCoverBytes(world.vault, photo.media);
      final built = <BookChapterPages>[];
      for (final MapEntry(key: chapter, value: items) in picked.entries) {
        built.add(
          BookChapterPages(
            title: labels[chapter]!,
            pages: [
              for (final item in items)
                relationshipBookPage(
                  item,
                  text,
                  photos: chapter == BookChapter.letters
                      ? const []
                      : await bookPhotos(world.vault, item),
                ),
            ],
          ),
        );
      }
      final bytes = await _bookPdfOffThread(
        fonts,
        title,
        names,
        since,
        contents,
        built,
        layout.cover,
        coverPhoto,
      );
      if (mounted) await savePdf(context, bytes, prefix: 'book');
    });
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final layout = bookLayoutOf(world);
    final everything = _pick(world, BookChapter.values.toSet(), layout);
    final picked = {
      for (final chapter in chapters) chapter: everything[chapter]!,
    };
    final total = picked.values.fold<int>(0, (sum, list) => sum + list.length);
    final privateCount = picked.values
        .expand((list) => list)
        .where((item) => item.isPrivate)
        .length;
    final vi = MiyoriStrings.of(context).vi;
    final start = world.relationshipStart;
    final photos = bookCoverPhotos(picked);
    final photo = bookCoverPhoto(layout, picked);
    final arranged = picked.keys.any(layout.order.containsKey);
    return Frame(
      title: 'Relationship Book',
      localizeTitle: true,
      children: [
        BookCoverPreview(
          style: layout.cover,
          photo: photo?.media,
          names: '${world.myName} & ${world.partnerName}',
          since: start.isEmpty ? '' : _togetherSince(context, start),
        ),
        const SizedBox(height: 8),
        Text(
          context.miyoriLabel(
            'A PDF keepsake made on this device. Nothing is uploaded.',
          ),
          textAlign: TextAlign.center,
        ),
        const Section('Cover', localize: true),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final style in BookCoverStyle.values)
              ChoiceChip(
                showCheckmark: false,
                avatar: ChipMark(
                  selected: layout.cover == style,
                  icon: Icons.favorite,
                  color: Color(style.ground),
                  ink: Color(style.title),
                ),
                label: LocalizedText(style.label),
                selected: layout.cover == style,
                onSelected: busy
                    ? null
                    : (_) => _saver.save(
                        context,
                        world,
                        (current) => current.withCover(style),
                      ),
              ),
          ],
        ),
        const SizedBox(height: 12),
        LocalizedText(
          'Cover photo',
          style: Theme.of(context).textTheme.titleSmall,
        ),
        const SizedBox(height: 8),
        if (photos.isEmpty)
          const LocalizedText(
            'Photos from the memories and entries in this book can be the cover. None have photos yet.',
          )
        else
          SizedBox(
            height: 76,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                _CoverPhotoChoice(
                  selected: photo == null,
                  label: context.miyoriLabel('No cover photo'),
                  onTap: busy
                      ? null
                      : () => _saver.save(
                          context,
                          world,
                          (current) => current.withPhoto(null),
                        ),
                  child: const Icon(Icons.hide_image_outlined),
                ),
                for (final (index, choice) in photos.indexed)
                  _CoverPhotoChoice(
                    selected: photo == choice,
                    label: vi
                        ? 'Ảnh bìa ${index + 1}'
                        : 'Cover photo ${index + 1}',
                    onTap: busy
                        ? null
                        : () => _saver.save(
                            context,
                            world,
                            (current) => current.withPhoto(choice),
                          ),
                    child: BookPhotoThumb(choice.media),
                  ),
              ],
            ),
          ),
        if (layout.photo != null && photo == null) ...[
          const SizedBox(height: 8),
          const LocalizedText(
            'The chosen cover photo is no longer in this book, so the cover has no photo.',
          ),
        ],
        const Section('Page order', localize: true),
        LocalizedText(
          arranged
              ? 'Pages follow the order you arranged. New entries go at the end of their chapter.'
              : 'Pages follow their dates, oldest first.',
        ),
        const SizedBox(height: 8),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: OutlinedButton.icon(
            onPressed: busy || total == 0
                ? null
                : () => page<void>(context, BookPageOrderPage(pages: picked)),
            icon: const Icon(Icons.reorder),
            label: const LocalizedText('Arrange pages'),
          ),
        ),
        const Section('Chapters', localize: true),
        for (final chapter in BookChapter.values)
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            secondary: Icon(_chapterIcon(chapter)),
            value: chapters.contains(chapter),
            onChanged: busy
                ? null
                : (value) => setState(() {
                    chapters = {...chapters};
                    value == true
                        ? chapters.add(chapter)
                        : chapters.remove(chapter);
                  }),
            title: LocalizedText(chapter.label),
            subtitle: Text(
              vi
                  ? '${everything[chapter]!.length} mục'
                  : '${everything[chapter]!.length} entries',
            ),
          ),
        const Section('Privacy', localize: true),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          value: includePrivate,
          onChanged: busy
              ? null
              : (value) => setState(() => includePrivate = value ?? false),
          title: const LocalizedText('Include my private entries'),
          subtitle: const LocalizedText(
            'Only your own private entries can be added. Your partner’s private entries never are.',
          ),
        ),
        Panel(
          tone: CandyTone.butter,
          child: Row(
            children: [
              Expanded(
                child: Text(
                  vi
                      ? '$total mục sẽ vào sách, $privateCount mục riêng tư.'
                      : '$total entries go into the book, $privateCount of them private.',
                ),
              ),
              const HelpButton(
                'Letters include only the ones you have opened. The PDF is not encrypted, so share it with care.',
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        CandyButton(
          icon: busy
              ? const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.picture_as_pdf_outlined),
          label: LocalizedText(busy ? 'Preparing PDF…' : 'Export PDF'),
          onPressed: busy || total == 0
              ? null
              : () => _export(world, picked, layout),
        ),
      ],
    );
  }
}

/// A live preview of the book's cover in the chosen colours, with the cover
/// photo when there is one. This is the page's signature: it changes as the
/// cover is chosen.
class BookCoverPreview extends StatelessWidget {
  const BookCoverPreview({
    super.key,
    required this.style,
    required this.names,
    required this.since,
    this.photo,
  });
  final BookCoverStyle style;
  final String names, since;
  final String? photo;

  @override
  Widget build(BuildContext context) {
    final title = Color(style.title), text = Color(style.text);
    final still = MediaQuery.disableAnimationsOf(context);
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 300),
        child: AnimatedContainer(
          duration: still ? Duration.zero : const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
          decoration: BoxDecoration(
            color: Color(style.ground),
            borderRadius: const BorderRadiusDirectional.only(
              topStart: Radius.circular(6),
              bottomStart: Radius.circular(6),
              topEnd: Radius.circular(18),
              bottomEnd: Radius.circular(18),
            ),
            border: BorderDirectional(
              start: BorderSide(color: title, width: 8),
            ),
            boxShadow: const [
              BoxShadow(
                color: Color(0x22000000),
                blurRadius: 14,
                offset: Offset(0, 6),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (photo case final photo?) ...[
                AspectRatio(
                  aspectRatio: 6 / 5,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(5),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: BookPhotoThumb(photo, size: 600),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
              ] else ...[
                Icon(Icons.auto_stories_outlined, size: 36, color: title),
                const SizedBox(height: 8),
              ],
              Text(
                names,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.headlineSmall
                    ?.copyWith(color: title),
              ),
              if (since.isNotEmpty)
                Text(
                  since,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: text),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A book photo's thumbnail, with a soft placeholder while it loads and a
/// broken-image mark when it cannot be read.
class BookPhotoThumb extends StatelessWidget {
  const BookPhotoThumb(this.media, {super.key, this.size = 200});
  final String media;
  final int size;

  @override
  Widget build(BuildContext context) {
    final vault = WorldScope.of(context).vault;
    final thumb = vault.thumbnail(media);
    final scheme = Theme.of(context).colorScheme;
    return Image.file(
      thumb.existsSync() ? thumb : vault.file(media),
      fit: BoxFit.cover,
      cacheWidth: size,
      excludeFromSemantics: true,
      frameBuilder: (context, child, frame, synchronous) =>
          synchronous || frame != null
          ? child
          : ColoredBox(color: scheme.surfaceContainerHighest),
      errorBuilder: (context, error, stack) => ColoredBox(
        color: scheme.surfaceContainerHighest,
        child: Icon(Icons.broken_image_outlined, color: scheme.outline),
      ),
    );
  }
}

class _CoverPhotoChoice extends StatelessWidget {
  const _CoverPhotoChoice({
    required this.selected,
    required this.label,
    required this.onTap,
    required this.child,
  });
  final bool selected;
  final String label;
  final VoidCallback? onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 8),
      child: Semantics(
        button: true,
        selected: selected,
        label: label,
        excludeSemantics: true,
        child: Tooltip(
          message: label,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(14),
            child: Container(
              width: 72,
              height: 72,
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: selected ? scheme.primary : scheme.outlineVariant,
                  width: selected ? 3 : 1,
                ),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: SizedBox.expand(child: child),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Arranges the book's pages chapter by chapter: drag a page by its handle,
/// or move it with the up and down buttons. Each change is saved at once.
class BookPageOrderPage extends StatefulWidget {
  const BookPageOrderPage({super.key, required this.pages});

  /// The book's pages per chapter, in their current order.
  final Map<BookChapter, List<Entry>> pages;

  @override
  State<BookPageOrderPage> createState() => _BookPageOrderPageState();
}

class _BookPageOrderPageState extends State<BookPageOrderPage> {
  late final pages = {
    for (final MapEntry(:key, :value) in widget.pages.entries)
      if (value.length > 1) key: [...value],
  };
  late BookChapter? chapter = pages.keys.firstOrNull;
  final _saver = _LayoutSaver();
  late World world;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    world = WorldScope.of(context);
  }

  void _move(int from, int to) {
    final current = chapter!;
    final list = pages[current]!;
    if (to < 0 || to >= list.length || from == to) return;
    setState(() => list.insert(to, list.removeAt(from)));
    final ids = [for (final item in list) item.id];
    _saver.save(context, world, (layout) => layout.withOrder(current, ids));
  }

  void _dateOrder() {
    final current = chapter!;
    setState(() => pages[current]!.sort(compareBookPages));
    _saver.save(context, world, (layout) => layout.withOrder(current, null));
  }

  @override
  Widget build(BuildContext context) {
    final current = chapter;
    final list = current == null ? const <Entry>[] : pages[current]!;
    final still = MediaQuery.disableAnimationsOf(context);
    return Scaffold(
      appBar: AppBar(
        title: const LocalizedText('Arrange pages'),
        actions: [
          if (current != null)
            TextButton(
              onPressed: _dateOrder,
              child: const LocalizedText('Date order'),
            ),
        ],
      ),
      body: current == null
          ? const Content(
              children: [
                Empty(
                  'Nothing to arrange yet',
                  'A chapter needs at least two entries before its pages can be reordered.',
                  Icons.reorder,
                  localize: true,
                ),
              ],
            )
          : Content.slivers(
              slivers: [
                SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (pages.length > 1)
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          children: [
                            for (final item in pages.keys)
                              ChoiceChip(
                                label: LocalizedText(item.label),
                                selected: item == current,
                                onSelected: (_) =>
                                    setState(() => chapter = item),
                              ),
                          ],
                        ),
                      const SizedBox(height: 8),
                      const LocalizedText(
                        'Drag a page by its handle, or use the arrows.',
                      ),
                      const SizedBox(height: 8),
                    ],
                  ),
                ),
                SliverReorderableList(
                  itemCount: list.length,
                  onReorderItem: _move,
                  proxyDecorator: (child, index, animation) => Material(
                    elevation: still ? 0 : 6,
                    borderRadius: BorderRadius.circular(14),
                    child: child,
                  ),
                  itemBuilder: (context, index) {
                    final item = list[index];
                    final title = context.miyoriTitle(item.title).trim();
                    return Material(
                      key: ValueKey(item.id),
                      type: MaterialType.transparency,
                      child: ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: ReorderableDragStartListener(
                          index: index,
                          child: Tooltip(
                            message: context.miyoriLabel('Drag to reorder'),
                            child: const Padding(
                              padding: EdgeInsets.all(12),
                              child: Icon(Icons.drag_indicator),
                            ),
                          ),
                        ),
                        title: Text(
                          title.isEmpty
                              ? context.miyoriLabel('Untitled')
                              : title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          '${index + 1} · ${displayDate(context, item.date)}',
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: context.miyoriLabel('Move up'),
                              onPressed: index == 0
                                  ? null
                                  : () => _move(index, index - 1),
                              icon: const Icon(Icons.arrow_upward),
                            ),
                            IconButton(
                              tooltip: context.miyoriLabel('Move down'),
                              onPressed: index == list.length - 1
                                  ? null
                                  : () => _move(index, index + 1),
                              icon: const Icon(Icons.arrow_downward),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ],
            ),
    );
  }
}
