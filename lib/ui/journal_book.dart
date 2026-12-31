import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import '../core/couple_journal.dart';
import '../core/desk.dart';
import '../core/domain.dart';
import '../core/journal_export.dart';
import '../core/model.dart';
import '../core/storage.dart';
import 'design.dart';
import 'field_dialog.dart';
import 'forms.dart';
import 'strings.dart';

/// Localized text for turning records into printable pages.
BookText bookTextOf(BuildContext context, World world) => BookText(
  label: context.miyoriLabel,
  date: (day) => displayDate(context, day),
  author: (owner) => owner == world.me ? world.myName : world.partnerName,
);

/// Saves a PDF through the Android document picker when the platform
/// supports it, otherwise hands it to the share sheet.
Future<void> savePdf(
  BuildContext context,
  Uint8List bytes, {
  required String prefix,
}) async {
  final temp = await getTemporaryDirectory();
  final file = File('${temp.path}/miyori-$prefix-${uuid.v4()}.pdf');
  try {
    await file.writeAsBytes(bytes, flush: true);
    if (!context.mounted) return;
    if (onPc) {
      final saved = await saveCopyAs(file.path);
      if (context.mounted && saved) note(context, 'PDF saved.');
      return;
    }
    if (Platform.isAndroid) {
      try {
        final saved = await const MethodChannel('miyori/documents')
            .invokeMethod<bool>('savePdf', {'path': file.path});
        if (context.mounted && saved == true) note(context, 'PDF saved.');
        return;
      } on MissingPluginException {
        // Older builds have no PDF picker yet: fall back to sharing.
      }
    }
    if (context.mounted) await shareFile(context, file.path);
  } finally {
    if (await file.exists()) await file.delete();
  }
}

/// A period of civil days. Null bounds are open.
typedef BookPeriod = ({String? from, String? to});

String _periodLabel(BuildContext context, BookPeriod period) {
  if (period.from == null && period.to == null) {
    return context.miyoriLabel('All time');
  }
  final from = period.from == null ? '…' : displayDate(context, period.from!);
  final to = period.to == null ? '…' : displayDate(context, period.to!);
  return '$from – $to';
}

/// Chips for choosing the book or export period.
class PeriodPicker extends StatelessWidget {
  const PeriodPicker({
    super.key,
    required this.period,
    required this.onChanged,
  });
  final BookPeriod period;
  final ValueChanged<BookPeriod> onChanged;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final month = (
      from: dayKey(DateTime(now.year, now.month)),
      to: dayKey(DateTime(now.year, now.month + 1, 0)),
    );
    final year = (
      from: dayKey(DateTime(now.year)),
      to: dayKey(DateTime(now.year, 12, 31)),
    );
    const all = (from: null, to: null);
    final custom = period != month && period != year && period != all;
    return Wrap(
      spacing: 8,
      runSpacing: 4,
      children: [
        for (final (label, value) in [
          ('This month', month),
          ('This year', year),
          ('All time', all),
        ])
          ChoiceChip(
            label: LocalizedText(label),
            selected: period == value,
            onSelected: (_) => onChanged(value),
          ),
        ChoiceChip(
          showCheckmark: false,
          avatar: ChipMark(selected: custom, icon: Icons.date_range_outlined),
          label: Text(
            custom
                ? _periodLabel(context, period)
                : context.miyoriLabel('Choose dates'),
          ),
          selected: custom,
          onSelected: (_) async {
            final range = await showDateRangePicker(
              context: context,
              builder: pickerRoom,
              firstDate: DateTime(1900),
              lastDate: DateTime(2200),
              initialDateRange: period.from != null && period.to != null
                  ? DateTimeRange(
                      start: DateTime.parse(period.from!),
                      end: DateTime.parse(period.to!),
                    )
                  : null,
            );
            if (range != null) {
              onChanged((from: dayKey(range.start), to: dayKey(range.end)));
            }
          },
        ),
      ],
    );
  }
}

String _pageOf(BuildContext context, int page, int total) =>
    MiyoriStrings.of(context).vi
    ? 'Trang $page / $total'
    : 'Page $page of $total';

/// A read-only, page-turning view of Journal entries for a period.
class JournalBook extends StatefulWidget {
  const JournalBook({super.key, this.from, this.to});
  final String? from, to;
  @override
  State<JournalBook> createState() => _JournalBookState();
}

class _JournalBookState extends State<JournalBook> {
  late BookPeriod period = (from: widget.from, to: widget.to);
  final controller = PageController();
  int current = 0;

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  void _go(int index, int count) {
    if (index < 0 || index >= count) return;
    if (KeoBong.still(context)) {
      controller.jumpToPage(index);
    } else {
      controller.animateToPage(
        index,
        duration: const Duration(milliseconds: 420),
        curve: Curves.easeInOutCubic,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final entries = journalRange(
      world.list('journal'),
      me: world.me,
      from: period.from,
      to: period.to,
      includePrivate: true,
    );
    final still = KeoBong.still(context);
    final count = entries.length;
    final index = count == 0 ? 0 : current.clamp(0, count - 1);
    return Scaffold(
      appBar: AppBar(title: const LocalizedText('Journal book')),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: PeriodPicker(
                period: period,
                onChanged: (next) => setState(() {
                  period = next;
                  current = 0;
                  if (controller.hasClients) controller.jumpToPage(0);
                }),
              ),
            ),
            Expanded(
              child: count == 0
                  ? const SingleChildScrollView(
                      padding: EdgeInsets.all(16),
                      child: Empty(
                        'No pages for this period',
                        'Choose another period or write a new entry.',
                        Icons.auto_stories_outlined,
                        localize: true,
                        art: 'journal',
                      ),
                    )
                  : PageView.builder(
                      controller: controller,
                      itemCount: count,
                      onPageChanged: (page) => setState(() => current = page),
                      itemBuilder: (context, page) {
                        final child = _BookLeaf(entries[page]);
                        if (still) return child;
                        return AnimatedBuilder(
                          animation: controller,
                          child: child,
                          builder: (context, child) {
                            final position =
                                controller.hasClients &&
                                    controller.position.haveDimensions
                                ? controller.page ?? current.toDouble()
                                : current.toDouble();
                            final delta = (page - position).clamp(-1.0, 1.0);
                            return Transform(
                              alignment: delta < 0
                                  ? Alignment.centerRight
                                  : Alignment.centerLeft,
                              transform: Matrix4.identity()
                                ..setEntry(3, 2, .0012)
                                ..rotateY(delta * math.pi / 2.6),
                              child: Opacity(
                                opacity: (1 - delta.abs() * .5).clamp(0.0, 1.0),
                                child: child,
                              ),
                            );
                          },
                        );
                      },
                    ),
            ),
            if (count > 0)
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 4, 8, 12),
                child: Row(
                  children: [
                    IconButton(
                      tooltip: context.miyoriLabel('Previous page'),
                      icon: const Icon(Icons.chevron_left),
                      onPressed: index == 0
                          ? null
                          : () => _go(index - 1, count),
                    ),
                    Expanded(
                      child: Semantics(
                        liveRegion: true,
                        child: Text(
                          _pageOf(context, index + 1, count),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: context.miyoriLabel('Next page'),
                      icon: const Icon(Icons.chevron_right),
                      onPressed: index >= count - 1
                          ? null
                          : () => _go(index + 1, count),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _BookLeaf extends StatelessWidget {
  const _BookLeaf(this.item);
  final Entry item;

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final type = JournalType.parse(item.data['entryType']) ?? JournalType.diary;
    final photos = item.media.where((name) => !isVideo(name)).take(4).toList();
    final theme = Theme.of(context);
    final details = [
      for (final key in ['mood', 'energy', 'sticker'])
        if (item.data[key] case final String value
            when value.isNotEmpty && value != 'None')
          context.miyoriLabel(value),
      for (final key in ['place', 'weather'])
        if (item.data[key] case final String value when value.trim().isNotEmpty)
          value.trim(),
      ...journalTags(item).map((tag) => '#$tag'),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: CandyCard(
        stitched: true,
        padding: EdgeInsets.zero,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Ribbon(displayDate(context, item.date)),
              const SizedBox(height: 10),
              Semantics(
                header: true,
                child: Text(
                  context.miyoriTitle(item.title),
                  style: theme.textTheme.headlineSmall,
                ),
              ),
              Text(
                '${context.miyoriLabel(type.label)} · ${item.owner == world.me ? world.myName : world.partnerName}',
              ),
              if (item.isPrivate) const LocalizedText('Only for me'),
              if (details.isNotEmpty) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final text in details) Chip(label: Text(text)),
                  ],
                ),
              ],
              for (final name in photos)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(18),
                    child: AspectRatio(
                      aspectRatio: 1.3,
                      child: MediaTile(item, name, fit: BoxFit.cover),
                    ),
                  ),
                ),
              if (item.body.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 14),
                  child: Text(item.body, style: theme.textTheme.bodyLarge),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

// Top level so the isolate closure captures only its arguments.
Future<Uint8List> _journalPdfOffThread(
  BookFonts fonts,
  String title,
  String subtitle,
  String footer,
  List<BookPage> pages,
) => Isolate.run(
  () => buildJournalPdf(
    fonts: fonts,
    title: title,
    subtitle: subtitle,
    footer: footer,
    pages: pages,
  ),
);

/// Exports a Journal range as a PDF after an explicit privacy preview.
class JournalPdfExport extends StatefulWidget {
  const JournalPdfExport({super.key, this.from, this.to});
  final String? from, to;
  @override
  State<JournalPdfExport> createState() => _JournalPdfExportState();
}

class _JournalPdfExportState extends State<JournalPdfExport> {
  late BookPeriod period = (from: widget.from, to: widget.to);
  bool includePrivate = false, busy = false;

  Future<void> _export(World world, List<Entry> entries) async {
    if (busy) return;
    setState(() => busy = true);
    await protect(context, () async {
      final text = bookTextOf(context, world);
      final title = context.miyoriLabel('Our Journal');
      final subtitle = _periodLabel(context, period);
      final footer = '${world.myName} & ${world.partnerName}';
      final fonts = await BookFonts.load();
      final pages = <BookPage>[];
      for (final item in entries) {
        pages.add(
          journalBookPage(
            item,
            text,
            photos: await bookPhotos(world.vault, item),
          ),
        );
      }
      final bytes = await _journalPdfOffThread(
        fonts,
        title,
        subtitle,
        footer,
        pages,
      );
      if (mounted) await savePdf(context, bytes, prefix: 'journal');
    });
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final all = world.list('journal');
    final entries = journalRange(
      all,
      me: world.me,
      from: period.from,
      to: period.to,
      includePrivate: includePrivate,
    ).take(maxBookEntries).toList();
    final privateMine = journalRange(
      all,
      me: world.me,
      from: period.from,
      to: period.to,
      includePrivate: true,
    ).where((item) => item.isPrivate).length;
    final photos = entries.fold<int>(
      0,
      (sum, item) =>
          sum +
          math.min(
            maxBookPhotos,
            item.media.where((name) => !isVideo(name)).length,
          ),
    );
    final vi = MiyoriStrings.of(context).vi;
    return Frame(
      title: 'Export Journal as PDF',
      localizeTitle: true,
      children: [
        const Section('Period', localize: true),
        PeriodPicker(
          period: period,
          onChanged: (next) => setState(() => period = next),
        ),
        const SizedBox(height: 12),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          value: includePrivate,
          onChanged: busy
              ? null
              : (value) => setState(() => includePrivate = value ?? false),
          title: const LocalizedText('Include my private entries'),
          subtitle: Text(
            vi
                ? '$privateMine mục riêng tư của bạn trong khoảng này. Mục riêng tư của người kia không bao giờ được xuất.'
                : '$privateMine of your private entries in this period. Your partner’s private entries are never exported.',
          ),
        ),
        const Section('Privacy preview', localize: true),
        Panel(
          tone: CandyTone.butter,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                vi
                    ? '${entries.length} mục, $photos ảnh thu nhỏ. Tệp PDF không được mã hóa: ai có tệp cũng đọc được.'
                    : '${entries.length} entries, $photos photo thumbnails. The PDF is not encrypted: anyone with the file can read it.',
              ),
              const SizedBox(height: 8),
              for (final item in entries.take(30))
                Row(
                  children: [
                    Icon(
                      item.isPrivate ? Icons.lock_outline : Icons.menu_book,
                      size: 16,
                      semanticLabel: item.isPrivate
                          ? context.miyoriLabel('Only for me')
                          : null,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '${displayDate(context, item.date)} · ${context.miyoriTitle(item.title)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              if (entries.length > 30) const Text('…'),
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
          onPressed: busy || entries.isEmpty
              ? null
              : () => _export(world, entries),
        ),
      ],
    );
  }
}

/// Previews one Journal entry as an image card and shares it as a PNG.
class JournalCardPage extends StatefulWidget {
  const JournalCardPage(this.id, {super.key});
  final String id;
  @override
  State<JournalCardPage> createState() => _JournalCardPageState();
}

class _JournalCardPageState extends State<JournalCardPage> {
  final capture = GlobalKey();
  bool busy = false;

  Future<void> _share(Entry item) async {
    if (busy) return;
    if (item.isPrivate &&
        !await confirm(
          context,
          'Share a private entry?',
          'This entry is only for you. The image leaves Miyori once you share it.',
          'Share image',
        )) {
      return;
    }
    if (!mounted) return;
    setState(() => busy = true);
    await protect(context, () async {
      final boundary =
          capture.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 3);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      final root = await getTemporaryDirectory();
      final file = File('${root.path}/miyori-journal-${uuid.v4()}.png');
      await file.writeAsBytes(data!.buffer.asUint8List(), flush: true);
      try {
        if (mounted) await shareFile(context, file.path);
      } finally {
        if (await file.exists()) await file.delete();
      }
    });
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final item = world.entry(widget.id);
    if (item == null || item.kind != 'journal' || item.deleted) {
      return const Frame(
        title: 'Share as image',
        localizeTitle: true,
        children: [LocalizedText('This Journal entry is unavailable.')],
      );
    }
    final type = JournalType.parse(item.data['entryType']) ?? JournalType.diary;
    final photo = item.media.where((name) => !isVideo(name)).firstOrNull;
    final mood = item.data['mood'];
    final tags = journalTags(item).take(4);
    const ink = KeoBong.ink;
    return Frame(
      title: 'Share as image',
      localizeTitle: true,
      children: [
        Center(
          child: RepaintBoundary(
            key: capture,
            child: Container(
              width: 340,
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: KeoBong.cream,
                borderRadius: BorderRadius.circular(KeoBong.cardRadius),
                border: Border.all(color: KeoBong.powder, width: 3),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    displayDate(context, item.date),
                    style: const TextStyle(
                      fontFamily: KeoBong.body,
                      fontWeight: FontWeight.w800,
                      color: KeoBong.keyword,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    context.miyoriTitle(item.title),
                    style: const TextStyle(
                      fontFamily: KeoBong.display,
                      fontWeight: FontWeight.w700,
                      fontSize: 26,
                      height: 1.15,
                      color: ink,
                    ),
                  ),
                  Text(
                    context.miyoriLabel(type.label),
                    style: const TextStyle(
                      fontFamily: KeoBong.body,
                      color: KeoBong.muted,
                    ),
                  ),
                  if (photo != null) ...[
                    const SizedBox(height: 12),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(18),
                      child: AspectRatio(
                        aspectRatio: 1.25,
                        child: MediaTile(item, photo, full: true),
                      ),
                    ),
                  ],
                  if (item.body.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Text(
                      item.body,
                      maxLines: 9,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: KeoBong.body,
                        fontSize: 15,
                        height: 1.4,
                        color: ink,
                      ),
                    ),
                  ],
                  if (mood is String && mood.isNotEmpty && mood != 'None' ||
                      tags.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final label in [
                          if (mood is String &&
                              mood.isNotEmpty &&
                              mood != 'None')
                            context.miyoriLabel(mood),
                          ...tags.map((tag) => '#${context.miyoriTitle(tag)}'),
                        ])
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: KeoBong.blush,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              label,
                              style: const TextStyle(
                                fontFamily: KeoBong.body,
                                fontWeight: FontWeight.w700,
                                color: ink,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 14),
                  const Align(
                    alignment: Alignment.centerRight,
                    child: Text(
                      'Miyori ♡',
                      style: TextStyle(
                        fontFamily: KeoBong.display,
                        fontWeight: FontWeight.w700,
                        color: KeoBong.keyword,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        if (item.isPrivate)
          const Padding(
            padding: EdgeInsets.only(bottom: 8),
            child: LocalizedText(
              'This entry is only for you. The image leaves Miyori once you share it.',
            ),
          ),
        CandyButton(
          icon: const Icon(Icons.ios_share),
          label: const LocalizedText('Share image'),
          onPressed: busy ? null : () => _share(item),
        ),
      ],
    );
  }
}
