import 'dart:typed_data';

import 'package:pdf/widgets.dart' as pw;

import 'domain.dart';
import 'firsts.dart';
import 'journal_export.dart';
import 'letters_capsules.dart';
import 'passport.dart';

/// Chapters a Relationship Book can hold, in print order.
enum BookChapter {
  memories('Memories', 'memory'),
  journal('Journal', 'journal'),
  firsts('Our Firsts', firstMomentKind),
  passport('Passport visits', passportKind),
  letters('Opened letters', 'letter');

  const BookChapter(this.label, this.kind);
  final String label, kind;

  static BookChapter? parse(Object? value) =>
      values.where((chapter) => chapter.name == value).firstOrNull;
}

/// Records chosen for each chapter, oldest first.
///
/// [entries] holds every visible record of the chapter kinds plus `opened`
/// markers. A letter is included only when it came from the partner, is no
/// longer sealed and [me] has opened it. Archived journal entries stay out.
Map<BookChapter, List<Entry>> relationshipBookEntries(
  Iterable<Entry> entries, {
  required String me,
  required Set<BookChapter> chapters,
  required DateTime now,
  bool includePrivate = false,
}) {
  final opened = {
    for (final marker in entries)
      if (marker.kind == 'opened' &&
          !marker.deleted &&
          marker.owner == me &&
          marker.data['parent'] is String)
        marker.data['parent'] as String,
  };
  final result = <BookChapter, List<Entry>>{};
  for (final chapter in BookChapter.values) {
    if (!chapters.contains(chapter)) continue;
    final picked =
        entries
            .where(
              (entry) =>
                  entry.kind == chapter.kind &&
                  bookEligible(entry, me, includePrivate: includePrivate) &&
                  switch (chapter) {
                    BookChapter.journal => entry.data['archived'] != true,
                    BookChapter.letters =>
                      entry.owner != me &&
                          !entry.isPrivate &&
                          !isSealed(entry, now) &&
                          opened.contains(entry.id),
                    _ => true,
                  },
            )
            .toList()
          ..sort((a, b) {
            final byDate = a.date.compareTo(b.date);
            return byDate == 0 ? a.updated.compareTo(b.updated) : byDate;
          });
    result[chapter] = picked.take(maxBookEntries).toList();
  }
  return result;
}

/// Turns any book record into a printable page.
BookPage relationshipBookPage(
  Entry entry,
  BookText text, {
  List<Uint8List> photos = const [],
}) {
  switch (entry.kind) {
    case 'journal':
      return journalBookPage(entry, text, photos: photos);
    case firstMomentKind:
      final type = FirstMomentType.parse(entry.data['firstType']);
      return BookPage(
        title: entry.title,
        date: text.date(entry.date),
        body: entry.body,
        byline: text.author(entry.owner),
        details: [if (type != null) text.label(type.label)],
        photos: photos,
      );
    case passportKind:
      final place = [
        entry.data['city'],
        entry.data['country'],
      ].whereType<String>().where((part) => part.trim().isNotEmpty).join(', ');
      final stamp = PassportStamp.parse(entry.data['stamp']);
      return BookPage(
        title: entry.title,
        date: text.date(entry.date),
        body: entry.body,
        byline: place,
        details: [if (stamp != null) text.label(stamp.label)],
        photos: photos,
      );
    case 'letter':
      final reply = entry.data[replyTitleKey];
      return BookPage(
        title: entry.title,
        date: text.date(entry.date),
        body: entry.body,
        byline: text.author(entry.owner),
        details: [if (reply is String && reply.isNotEmpty) reply],
      );
    default:
      return BookPage(
        title: entry.title,
        date: text.date(entry.date),
        body: entry.body,
        byline: text.author(entry.owner),
        details: [
          if (entry.data['place'] case final String place
              when place.trim().isNotEmpty)
            place.trim(),
        ],
        photos: photos,
      );
  }
}

/// One chapter ready to print. Titles are already localized.
class BookChapterPages {
  const BookChapterPages({required this.title, required this.pages});
  final String title;
  final List<BookPage> pages;
}

/// Builds a Relationship Book: a cover with the couple's names and
/// relationship date, then each non-empty chapter with its own opener.
Future<Uint8List> buildRelationshipBookPdf({
  required BookFonts fonts,
  required String title,
  required String names,
  required String since,
  required List<BookChapterPages> chapters,
  String contentsTitle = '',
}) async {
  final style = BookStyle(fonts);
  final document = pw.Document(title: title, creator: 'Miyori');
  document.addPage(
    bookTitlePage(style, title: names, subtitle: since, footer: title),
  );
  final filled = chapters.where((chapter) => chapter.pages.isNotEmpty).toList();
  if (contentsTitle.isNotEmpty && filled.isNotEmpty) {
    document.addPage(
      bookTitlePage(
        style,
        title: contentsTitle,
        subtitle: [
          for (var i = 0; i < filled.length; i++)
            '${i + 1}. ${filled[i].title} (${filled[i].pages.length})',
        ].join('\n'),
      ),
    );
  }
  for (var i = 0; i < filled.length; i++) {
    final chapter = filled[i];
    document.addPage(
      bookTitlePage(style, title: chapter.title, subtitle: '${i + 1}'),
    );
    for (final page in chapter.pages) {
      document.addPage(bookEntryPage(style, page, header: chapter.title));
    }
  }
  return document.save();
}
