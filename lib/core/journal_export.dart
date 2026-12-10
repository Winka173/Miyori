import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'couple_journal.dart';
import 'domain.dart';
import 'storage.dart';

/// Most entries one PDF export may hold. Larger ranges must be split.
const maxBookEntries = 400;

/// Most photo thumbnails printed for one entry.
const maxBookPhotos = 4;

/// The bundled fonts embedded in exported PDFs. Nunito and Baloo 2 both
/// cover Vietnamese, so diacritics render without a system font.
class BookFonts {
  const BookFonts({
    required this.body,
    required this.bold,
    required this.display,
  });
  final ByteData body, bold, display;

  static Future<BookFonts> load() async => BookFonts(
    body: await rootBundle.load('assets/fonts/Nunito-400.ttf'),
    bold: await rootBundle.load('assets/fonts/Nunito-700.ttf'),
    display: await rootBundle.load('assets/fonts/Baloo2-700.ttf'),
  );
}

/// One printed entry. Every string is already localized by the caller.
class BookPage {
  const BookPage({
    required this.title,
    required this.date,
    this.body = '',
    this.byline = '',
    this.details = const [],
    this.photos = const [],
  });
  final String title, date, body, byline;
  final List<String> details;
  final List<Uint8List> photos;
}

/// Localized text needed to turn records into [BookPage]s.
class BookText {
  const BookText({
    required this.label,
    required this.date,
    required this.author,
  });

  /// Translates a fixed English label.
  final String Function(String english) label;

  /// Formats a civil-day key such as `2026-12-10`.
  final String Function(String day) date;

  /// Names the owner of a record.
  final String Function(String owner) author;
}

/// Whether [entry] may go into an export. Private records are included
/// only when they belong to [me] and the person ticked the private option.
bool bookEligible(Entry entry, String me, {bool includePrivate = false}) =>
    !entry.deleted && (!entry.isPrivate || includePrivate && entry.owner == me);

/// Journal entries between [from] and [to] (inclusive civil days), oldest
/// first, without archived or ineligible entries.
List<Entry> journalRange(
  Iterable<Entry> entries, {
  required String me,
  String? from,
  String? to,
  bool includePrivate = false,
}) =>
    entries
        .where(
          (entry) =>
              entry.kind == 'journal' &&
              entry.data['archived'] != true &&
              bookEligible(entry, me, includePrivate: includePrivate) &&
              (from == null || entry.date.compareTo(from) >= 0) &&
              (to == null || entry.date.compareTo(to) <= 0),
        )
        .toList()
      ..sort((a, b) {
        final byDate = a.date.compareTo(b.date);
        return byDate == 0 ? a.updated.compareTo(b.updated) : byDate;
      });

/// Turns a journal entry into a printable page.
BookPage journalBookPage(
  Entry entry,
  BookText text, {
  List<Uint8List> photos = const [],
}) {
  final type = JournalType.parse(entry.data['entryType']) ?? JournalType.diary;
  return BookPage(
    title: entry.title,
    date: text.date(entry.date),
    body: entry.body,
    byline: '${text.label(type.label)} · ${text.author(entry.owner)}',
    details: [
      for (final key in ['mood', 'energy', 'sticker'])
        if (entry.data[key] case final String value
            when value.trim().isNotEmpty && value != 'None')
          text.label(value),
      for (final key in ['place', 'weather'])
        if (entry.data[key] case final String value
            when value.trim().isNotEmpty)
          value.trim(),
      ...journalTags(entry).map((tag) => '#$tag'),
    ],
    photos: photos,
  );
}

/// Reads up to [max] photo thumbnails for [entry] from app-private files.
/// Videos and unreadable files are skipped; originals never leave the vault
/// except as a small JPEG fallback when no thumbnail exists.
Future<List<Uint8List>> bookPhotos(
  Vault vault,
  Entry entry, {
  int max = maxBookPhotos,
}) async {
  final photos = <Uint8List>[];
  for (final name in entry.media) {
    if (photos.length >= max) break;
    if (isVideo(name)) continue;
    try {
      final thumb = vault.thumbnail(name);
      File? source = await thumb.exists() ? thumb : null;
      if (source == null) {
        final original = vault.file(name);
        final lower = name.toLowerCase();
        if ((lower.endsWith('.jpg') || lower.endsWith('.jpeg')) &&
            await original.exists() &&
            await original.length() < 4 * 1024 * 1024) {
          source = original;
        }
      }
      if (source != null) photos.add(await source.readAsBytes());
    } on Object {
      // A missing or invalid attachment leaves the page text-only.
    }
  }
  return photos;
}

/// Ink and accent colours shared by every exported PDF.
const _ink = PdfColor.fromInt(0xff3b2a35);
const _muted = PdfColor.fromInt(0xff6e5a66);
const _accent = PdfColor.fromInt(0xffc2416e);
const _blush = PdfColor.fromInt(0xfffbd8e2);
const _cream = PdfColor.fromInt(0xfffff7f0);

/// Fonts and page theme ready for one document.
class BookStyle {
  BookStyle(BookFonts fonts)
    : body = pw.Font.ttf(fonts.body),
      bold = pw.Font.ttf(fonts.bold),
      display = pw.Font.ttf(fonts.display);
  final pw.Font body, bold, display;

  pw.PageTheme get theme => pw.PageTheme(
    pageFormat: PdfPageFormat.a5,
    margin: const pw.EdgeInsets.fromLTRB(36, 40, 36, 36),
    theme: pw.ThemeData.withFont(
      base: body,
      bold: bold,
      fontFallback: [display],
    ).copyWith(defaultTextStyle: pw.TextStyle(font: body, fontSize: 11)),
    buildBackground: (context) =>
        pw.FullPage(ignoreMargins: true, child: pw.Container(color: _cream)),
  );

  pw.TextStyle heading(double size, {PdfColor color = _ink}) =>
      pw.TextStyle(font: display, fontSize: size, color: color);
}

pw.Widget _photo(Uint8List bytes, double height) {
  try {
    return pw.ClipRRect(
      horizontalRadius: 8,
      verticalRadius: 8,
      child: pw.Image(
        pw.MemoryImage(bytes),
        height: height,
        fit: pw.BoxFit.cover,
      ),
    );
  } on Object {
    return pw.SizedBox();
  }
}

/// A full-page title page used for covers and chapter openers.
pw.Page bookTitlePage(
  BookStyle style, {
  required String title,
  String subtitle = '',
  String footer = '',
}) => pw.Page(
  pageTheme: style.theme,
  build: (context) => pw.Center(
    child: pw.Column(
      mainAxisSize: pw.MainAxisSize.min,
      children: [
        pw.Container(
          width: 64,
          height: 6,
          decoration: const pw.BoxDecoration(
            color: _blush,
            borderRadius: pw.BorderRadius.all(pw.Radius.circular(3)),
          ),
        ),
        pw.SizedBox(height: 18),
        pw.Text(
          title,
          textAlign: pw.TextAlign.center,
          style: style.heading(30, color: _accent),
        ),
        if (subtitle.isNotEmpty) ...[
          pw.SizedBox(height: 10),
          pw.Text(
            subtitle,
            textAlign: pw.TextAlign.center,
            style: pw.TextStyle(font: style.body, fontSize: 13, color: _muted),
          ),
        ],
        if (footer.isNotEmpty) ...[
          pw.SizedBox(height: 28),
          pw.Text(
            footer,
            textAlign: pw.TextAlign.center,
            style: pw.TextStyle(font: style.bold, fontSize: 11, color: _ink),
          ),
        ],
      ],
    ),
  ),
);

/// One entry as a flowing page. Long text continues on following pages.
pw.MultiPage bookEntryPage(
  BookStyle style,
  BookPage page, {
  String? header,
}) => pw.MultiPage(
  pageTheme: style.theme,
  maxPages: 40,
  header: header == null
      ? null
      : (context) => pw.Padding(
          padding: const pw.EdgeInsets.only(bottom: 10),
          child: pw.Text(
            header,
            style: pw.TextStyle(font: style.bold, fontSize: 8, color: _muted),
          ),
        ),
  footer: (context) => pw.Align(
    alignment: pw.Alignment.centerRight,
    child: pw.Text(
      '${context.pageNumber}',
      style: pw.TextStyle(font: style.body, fontSize: 8, color: _muted),
    ),
  ),
  build: (context) => [
    pw.Text(
      page.date,
      style: pw.TextStyle(font: style.bold, fontSize: 10, color: _accent),
    ),
    pw.SizedBox(height: 4),
    pw.Text(page.title, style: style.heading(20)),
    if (page.byline.isNotEmpty)
      pw.Padding(
        padding: const pw.EdgeInsets.only(top: 2),
        child: pw.Text(
          page.byline,
          style: pw.TextStyle(font: style.body, fontSize: 10, color: _muted),
        ),
      ),
    if (page.details.isNotEmpty)
      pw.Padding(
        padding: const pw.EdgeInsets.only(top: 8),
        child: pw.Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final detail in page.details.take(16))
              pw.Container(
                padding: const pw.EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 3,
                ),
                decoration: const pw.BoxDecoration(
                  color: _blush,
                  borderRadius: pw.BorderRadius.all(pw.Radius.circular(9)),
                ),
                child: pw.Text(
                  detail,
                  style: pw.TextStyle(
                    font: style.bold,
                    fontSize: 9,
                    color: _ink,
                  ),
                ),
              ),
          ],
        ),
      ),
    if (page.photos.isNotEmpty) ...[
      pw.SizedBox(height: 12),
      if (page.photos.length == 1)
        _photo(page.photos.first, 200)
      else
        pw.Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final photo in page.photos.take(maxBookPhotos))
              pw.SizedBox(width: 175, child: _photo(photo, 120)),
          ],
        ),
    ],
    if (page.body.isNotEmpty) ...[
      pw.SizedBox(height: 14),
      for (final paragraph in page.body.split(RegExp(r'\n\s*\n')))
        if (paragraph.trim().isNotEmpty)
          pw.Paragraph(
            text: paragraph.trim(),
            style: pw.TextStyle(
              font: style.body,
              fontSize: 11,
              lineSpacing: 3,
              color: _ink,
            ),
          ),
    ],
  ],
);

/// Builds a Journal PDF: a title page, then one entry per page.
Future<Uint8List> buildJournalPdf({
  required BookFonts fonts,
  required String title,
  required List<BookPage> pages,
  String subtitle = '',
  String footer = '',
  String emptyText = '',
}) async {
  final style = BookStyle(fonts);
  final document = pw.Document(title: title, creator: 'Miyori');
  document.addPage(
    bookTitlePage(style, title: title, subtitle: subtitle, footer: footer),
  );
  if (pages.isEmpty && emptyText.isNotEmpty) {
    document.addPage(bookTitlePage(style, title: emptyText));
  }
  for (final page in pages.take(maxBookEntries)) {
    document.addPage(bookEntryPage(style, page, header: title));
  }
  return document.save();
}
