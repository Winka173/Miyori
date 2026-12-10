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
) => Isolate.run(
  () => buildRelationshipBookPdf(
    fonts: fonts,
    title: title,
    names: names,
    since: since,
    chapters: chapters,
    contentsTitle: contents,
  ),
);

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

  Map<BookChapter, List<Entry>> _pick(World world, Set<BookChapter> picked) =>
      relationshipBookEntries(
        [
          for (final chapter in BookChapter.values) ...world.list(chapter.kind),
          ...world.list('opened'),
        ],
        me: world.me,
        chapters: picked,
        now: DateTime.now(),
        includePrivate: includePrivate,
      );

  Future<void> _export(
    World world,
    Map<BookChapter, List<Entry>> picked,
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
      );
      if (mounted) await savePdf(context, bytes, prefix: 'book');
    });
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final everything = _pick(world, BookChapter.values.toSet());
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
    return Frame(
      title: 'Relationship Book',
      localizeTitle: true,
      children: [
        Panel(
          tone: CandyTone.rose,
          stitched: true,
          child: Column(
            children: [
              const Icon(Icons.auto_stories_outlined, size: 36),
              const SizedBox(height: 8),
              Text(
                '${world.myName} & ${world.partnerName}',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              if (start.isNotEmpty)
                Text(
                  _togetherSince(context, start),
                  textAlign: TextAlign.center,
                ),
              const SizedBox(height: 4),
              Text(
                context.miyoriLabel(
                  'A PDF keepsake made on this device. Nothing is uploaded.',
                ),
                textAlign: TextAlign.center,
              ),
            ],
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
          child: Text(
            vi
                ? '$total mục sẽ vào sách, trong đó $privateCount mục riêng tư. Thư chỉ gồm những lá thư bạn đã mở. Tệp PDF không được mã hóa.'
                : '$total entries go into the book, $privateCount of them private. Letters include only the ones you have opened. The PDF is not encrypted.',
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
          onPressed: busy || total == 0 ? null : () => _export(world, picked),
        ),
      ],
    );
  }
}
