import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'domain.dart';
import 'firsts.dart';
import 'journal_export.dart';
import 'letters_capsules.dart';
import 'model.dart';
import 'passport.dart';
import 'scrapbook.dart' show scrapbookMediaName;
import 'storage.dart';

/// The one private record per person that keeps how their Relationship
/// Book is arranged: page order per chapter and the cover. It never leaves
/// the device in a transfer. With no record, pages keep date order and the
/// book keeps the classic cover, so books made before arranging existed
/// print exactly as they did.
const relationshipBookKind = 'relationship_book';

/// Cover colours from the app's palette. Each pair passes WCAG AA: the
/// title colour on the ground is at least 3:1 (large text) and the small
/// text colour at least 4.5:1.
enum BookCoverStyle {
  classic('Classic cream', 0xfffff7f0, 0xffc2416e, 0xff6e5a66),
  strawberry('Strawberry', 0xffffe1ed, 0xffa3244f, 0xff5e3b4a),
  matcha('Matcha', 0xffe1f7eb, 0xff1f6b4a, 0xff3e5a4c),
  sky('Bubble sky', 0xffe3efff, 0xff1f5a99, 0xff3e5068),
  grape('Grape dream', 0xffefe3ff, 0xff6a3fb0, 0xff54476b),
  midnight('Midnight', 0xff2b2340, 0xffffb8d0, 0xffe6ddf2);

  const BookCoverStyle(this.label, this.ground, this.title, this.text);
  final String label;
  final int ground, title, text;

  static BookCoverStyle parse(Object? value) =>
      values.where((style) => style.name == value).firstOrNull ?? classic;
}

/// A cover photo: one attachment of a record that is in the book.
typedef BookCoverPhoto = ({String entry, String media});

final _recordId = RegExp(r'^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$');

/// How one person arranged their Relationship Book.
class BookLayout {
  const BookLayout({
    this.order = const {},
    this.cover = BookCoverStyle.classic,
    this.photo,
  });

  /// Record ids per chapter in the chosen order. Chapters missing here
  /// keep date order.
  final Map<BookChapter, List<String>> order;
  final BookCoverStyle cover;
  final BookCoverPhoto? photo;

  BookLayout withOrder(BookChapter chapter, List<String>? ids) => BookLayout(
    order: {
      for (final MapEntry(:key, :value) in order.entries)
        if (key != chapter) key: value,
      if (ids != null) chapter: ids.take(maxBookEntries).toList(),
    },
    cover: cover,
    photo: photo,
  );

  BookLayout withCover(BookCoverStyle style) =>
      BookLayout(order: order, cover: style, photo: photo);

  BookLayout withPhoto(BookCoverPhoto? value) =>
      BookLayout(order: order, cover: cover, photo: value);

  Json toJson() => {
    'version': 1,
    'order': {
      for (final MapEntry(:key, :value) in order.entries) key.name: value,
    },
    'cover': cover.name,
    if (photo case final photo?)
      'photo': {'entry': photo.entry, 'media': photo.media},
  };

  /// Leniently reads a stored layout. Missing or unknown parts fall back
  /// to date order and the classic cover; unknown chapters and malformed
  /// ids are skipped.
  static BookLayout read(Json? data) {
    if (data == null) return const BookLayout();
    final order = <BookChapter, List<String>>{};
    if (data['order'] case final Map stored) {
      for (final MapEntry(:key, :value) in stored.entries) {
        final chapter = BookChapter.parse(key);
        if (chapter == null || value is! List) continue;
        order[chapter] = value
            .whereType<String>()
            .where(_recordId.hasMatch)
            .toSet()
            .take(maxBookEntries)
            .toList();
      }
    }
    BookCoverPhoto? photo;
    if (data['photo']
        case {'entry': final String entry, 'media': final String media}
        when _recordId.hasMatch(entry) && scrapbookMediaName(media)) {
      photo = (entry: entry, media: media);
    }
    return BookLayout(
      order: order,
      cover: BookCoverStyle.parse(data['cover']),
      photo: photo,
    );
  }
}

/// Strict check of a stored layout (saves, backups).
bool validBookLayout(Json data) {
  const keys = {'version', 'order', 'cover', 'photo'};
  if (data.keys.any((key) => !keys.contains(key))) return false;
  final version = data['version'], order = data['order'];
  final cover = data['cover'], photo = data['photo'];
  if (version != null && version != 1) return false;
  if (cover != null &&
      !BookCoverStyle.values.any((style) => style.name == cover)) {
    return false;
  }
  if (order != null) {
    if (order is! Map) return false;
    for (final MapEntry(:key, :value) in order.entries) {
      if (BookChapter.parse(key) == null ||
          value is! List ||
          value.length > maxBookEntries ||
          value.any((id) => id is! String || !_recordId.hasMatch(id)) ||
          value.toSet().length != value.length) {
        return false;
      }
    }
  }
  if (photo != null &&
      (photo is! Map ||
          photo.length != 2 ||
          photo['entry'] is! String ||
          !_recordId.hasMatch(photo['entry'] as String) ||
          !scrapbookMediaName(photo['media']))) {
    return false;
  }
  return true;
}

/// Puts [pages] (already in date order) into the order of [ids]. Pages that
/// are not listed, such as ones written after the book was arranged, follow
/// in date order; listed ids that are gone are ignored.
List<Entry> orderBookPages(List<Entry> pages, List<String>? ids) {
  if (ids == null || ids.isEmpty) return pages;
  final rank = {for (var i = 0; i < ids.length; i++) ids[i]: i};
  final placed = pages.where((page) => rank.containsKey(page.id)).toList()
    ..sort((a, b) => rank[a.id]!.compareTo(rank[b.id]!));
  return [...placed, ...pages.where((page) => !rank.containsKey(page.id))];
}

/// Moves the page at [from] to [to] (both indexes into [ids]).
List<String> moveBookPage(List<String> ids, int from, int to) {
  if (from < 0 || from >= ids.length) return ids;
  final next = [...ids];
  final id = next.removeAt(from);
  next.insert(to.clamp(0, next.length), id);
  return next;
}

/// Photos that can be the cover: attachments of the records in the book
/// (letters have none), in book order, without videos.
List<BookCoverPhoto> bookCoverPhotos(
  Map<BookChapter, List<Entry>> picked, {
  int max = 12,
}) => [
  for (final MapEntry(key: chapter, value: items) in picked.entries)
    if (chapter != BookChapter.letters)
      for (final item in items)
        for (final name in item.media)
          if (scrapbookMediaName(name)) (entry: item.id, media: name),
].take(max).toList();

/// The chosen cover photo when it is still in the book, else null.
BookCoverPhoto? bookCoverPhoto(
  BookLayout layout,
  Map<BookChapter, List<Entry>> picked,
) {
  final photo = layout.photo;
  if (photo == null) return null;
  for (final MapEntry(key: chapter, value: items) in picked.entries) {
    if (chapter == BookChapter.letters) continue;
    for (final item in items) {
      if (item.id == photo.entry && item.media.contains(photo.media)) {
        return photo;
      }
    }
  }
  return null;
}

/// Reads the cover photo: the original when it is a reasonably small JPEG
/// or PNG, otherwise the thumbnail. Null when neither can be read.
Future<Uint8List?> bookCoverBytes(Vault vault, String media) async {
  final lower = media.toLowerCase();
  try {
    final original = vault.file(media);
    if ((lower.endsWith('.jpg') ||
            lower.endsWith('.jpeg') ||
            lower.endsWith('.png')) &&
        await original.exists() &&
        await original.length() < 4 * 1024 * 1024) {
      return await original.readAsBytes();
    }
    final thumb = vault.thumbnail(media);
    if (await thumb.exists()) return await thumb.readAsBytes();
  } on Object {
    // A missing photo leaves the cover without one.
  }
  return null;
}

/// This person's saved layout, or the default one.
BookLayout bookLayoutOf(World world) {
  final own = world.entry(world.singleton(relationshipBookKind));
  return own == null || own.deleted
      ? const BookLayout()
      : BookLayout.read(own.data);
}

/// Saves [layout] as this person's private book record.
Future<Entry> saveBookLayout(World world, BookLayout layout) {
  final id = world.singleton(relationshipBookKind);
  return world.save(
    relationshipBookKind,
    layout.toJson(),
    id: id,
    personal: true,
    expectedOperation: world.entry(id)?.operation,
  );
}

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

/// Records chosen for each chapter, oldest first unless [order] arranges
/// them (see [orderBookPages]).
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
  Map<BookChapter, List<String>> order = const {},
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
          ..sort(compareBookPages);
    result[chapter] = orderBookPages(
      picked,
      order[chapter],
    ).take(maxBookEntries).toList();
  }
  return result;
}

/// Date order of book pages: by day, then by last change.
int compareBookPages(Entry a, Entry b) {
  final byDate = a.date.compareTo(b.date);
  return byDate == 0 ? a.updated.compareTo(b.updated) : byDate;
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

/// The cover: the couple's names on the chosen ground, with the cover photo
/// above them when there is one.
pw.Page _coverPage(
  BookStyle style, {
  required BookCoverStyle cover,
  required String names,
  required String since,
  required String title,
  Uint8List? photo,
}) {
  final ground = PdfColor.fromInt(cover.ground);
  final heading = PdfColor.fromInt(cover.title);
  final text = PdfColor.fromInt(cover.text);
  pw.Widget? picture;
  if (photo != null) {
    try {
      picture = pw.Container(
        padding: const pw.EdgeInsets.all(6),
        decoration: const pw.BoxDecoration(
          color: PdfColors.white,
          borderRadius: pw.BorderRadius.all(pw.Radius.circular(10)),
        ),
        child: pw.ClipRRect(
          horizontalRadius: 6,
          verticalRadius: 6,
          child: pw.Image(
            pw.MemoryImage(photo),
            height: 250,
            width: 300,
            fit: pw.BoxFit.cover,
          ),
        ),
      );
    } on Object {
      picture = null; // An unreadable photo leaves a plain cover.
    }
  }
  return pw.Page(
    pageTheme: style.theme.copyWith(
      buildBackground: (context) =>
          pw.FullPage(ignoreMargins: true, child: pw.Container(color: ground)),
    ),
    build: (context) => pw.Center(
      child: pw.Column(
        mainAxisSize: pw.MainAxisSize.min,
        children: [
          if (picture != null) ...[picture, pw.SizedBox(height: 24)],
          pw.Container(
            width: 64,
            height: 6,
            decoration: pw.BoxDecoration(
              color: heading,
              borderRadius: const pw.BorderRadius.all(pw.Radius.circular(3)),
            ),
          ),
          pw.SizedBox(height: 18),
          pw.Text(
            names,
            textAlign: pw.TextAlign.center,
            style: style.heading(30, color: heading),
          ),
          if (since.isNotEmpty) ...[
            pw.SizedBox(height: 10),
            pw.Text(
              since,
              textAlign: pw.TextAlign.center,
              style: pw.TextStyle(font: style.body, fontSize: 13, color: text),
            ),
          ],
          if (title.isNotEmpty) ...[
            pw.SizedBox(height: 28),
            pw.Text(
              title,
              textAlign: pw.TextAlign.center,
              style: pw.TextStyle(font: style.bold, fontSize: 11, color: text),
            ),
          ],
        ],
      ),
    ),
  );
}

/// Builds a Relationship Book: a cover with the couple's names and
/// relationship date, then each non-empty chapter with its own opener.
/// Pages print in the order given; [cover] and [coverPhoto] style the cover.
Future<Uint8List> buildRelationshipBookPdf({
  required BookFonts fonts,
  required String title,
  required String names,
  required String since,
  required List<BookChapterPages> chapters,
  String contentsTitle = '',
  BookCoverStyle cover = BookCoverStyle.classic,
  Uint8List? coverPhoto,
}) async {
  final style = BookStyle(fonts);
  final document = pw.Document(title: title, creator: 'Miyori');
  document.addPage(
    cover == BookCoverStyle.classic && coverPhoto == null
        ? bookTitlePage(style, title: names, subtitle: since, footer: title)
        : _coverPage(
            style,
            cover: cover,
            names: names,
            since: since,
            title: title,
            photo: coverPhoto,
          ),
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
