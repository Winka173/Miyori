import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as im;
import 'package:material_ui/material_ui.dart';
import 'package:miyori/core/couple_journal.dart';
import 'package:miyori/core/domain.dart';
import 'package:miyori/core/firsts.dart';
import 'package:miyori/core/journal_export.dart';
import 'package:miyori/core/model.dart';
import 'package:miyori/core/passport.dart';
import 'package:miyori/core/relationship_book.dart';
import 'package:miyori/core/storage.dart';
import 'package:miyori/ui/couple_journal.dart';
import 'package:miyori/ui/design.dart';
import 'package:miyori/ui/journal_book.dart';
import 'package:miyori/ui/relationship_book.dart';
import 'package:pdf/pdf.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

ByteData _font(String name) =>
    ByteData.sublistView(File('assets/fonts/$name').readAsBytesSync());

final fonts = BookFonts(
  body: _font('Nunito-400.ttf'),
  bold: _font('Nunito-700.ttf'),
  display: _font('Baloo2-700.ttf'),
);

int pageCount(Uint8List bytes) =>
    RegExp(r'/Type\s*/Page(?![a-zA-Z])')
        .allMatches(latin1.decode(bytes))
        .length;

const me = 'me-device';
const partner = 'partner-device';
var _counter = 0;

Entry entry(
  String kind,
  Json data, {
  String owner = me,
  String scope = 'shared',
  bool deleted = false,
  DateTime? releaseAt,
}) => Entry(
  id: '00000000-0000-4000-8000-${(++_counter).toString().padLeft(12, '0')}',
  kind: kind,
  owner: owner,
  scope: scope,
  data: data,
  updated: DateTime.utc(2026, 12, 1),
  operation: 'op-$_counter',
  deleted: deleted,
  releaseAt: releaseAt,
);

Entry journal(
  String date, {
  String title = 'Một ngày đẹp',
  String type = 'diary',
  String? mood,
  String? tags,
  List<String> media = const [],
  String owner = me,
  String scope = 'shared',
  bool archived = false,
}) => entry(
  'journal',
  {
    'title': title,
    'body': 'Hôm nay chúng mình đi dạo bờ hồ, trời se lạnh và rất vui.',
    'date': date,
    'entryType': type,
    'createdAt': '2026-12-01T00:00:00Z',
    'mood': ?mood,
    'tags': ?tags,
    'media': media,
    if (archived) 'archived': true,
  },
  owner: owner,
  scope: scope,
);

final text = BookText(
  label: (english) => english,
  date: (day) => day,
  author: (owner) => owner == me ? 'An' : 'Bình',
);

Future<(World, Directory)> _world() async {
  final root = await Directory.systemTemp.createTemp('miyori-journal-export-');
  final vault = await Vault.open(
    databaseFactoryFfi,
    '${root.path}/w',
    SecretKey(newKey()),
  );
  final world = World(vault);
  await world.initialize(tick: false);
  await world.localSpace('An', 'Bình', DateTime(2024, 2, 14));
  Json data(String title, String date, String mood, String tags) => {
    'title': title,
    'body': 'Ghi chú $title',
    'date': date,
    'entryType': 'diary',
    'createdAt': '2026-12-01T00:00:00Z',
    'mood': mood,
    'tags': tags,
  };
  await world.save(
    'journal',
    data('Sunny walk', '2026-12-01', 'Happy', 'park'),
  );
  await world.save('journal', data('Rainy night', '2026-12-02', 'Sad', 'home'));
  await world.save(
    'journal',
    data('Secret note', '2026-12-03', 'Calm', ''),
    personal: true,
  );
  return (world, root);
}

Future<void> _pumpUntil(WidgetTester tester, bool Function() done) async {
  for (var i = 0; i < 400 && !done(); i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  test('bundled fonts cover Vietnamese diacritics', () {
    for (final name in ['Nunito-400.ttf', 'Nunito-700.ttf', 'Baloo2-700.ttf']) {
      final parser = TtfParser(_font(name));
      for (final letter
          in 'ăâđêôơưạảấầẩẫậắằẳẵặẹẻẽếềểễệỉịọỏốồổỗộớờởỡợụủứừửữựỳỵỷỹ'.runes) {
        expect(
          parser.charToGlyphIndexMap.containsKey(letter),
          isTrue,
          reason: '$name lacks ${String.fromCharCode(letter)}',
        );
      }
    }
  });

  test('journal PDF has a title page and one page per short entry', () async {
    final photo = Uint8List.fromList(
      im.encodeJpg(im.Image(width: 40, height: 30), quality: 70),
    );
    final pages = [
      journalBookPage(journal('2026-12-01', mood: 'Happy'), text),
      journalBookPage(
        journal('2026-12-02', tags: 'Hà Nội, phở'),
        text,
        photos: [photo, photo],
      ),
      journalBookPage(journal('2026-12-03'), text, photos: [photo]),
    ];
    final bytes = await buildJournalPdf(
      fonts: fonts,
      title: 'Nhật ký của chúng mình',
      subtitle: 'Tháng 12, 2026',
      pages: pages,
    );
    expect(latin1.decode(bytes.sublist(0, 5)), '%PDF-');
    expect(pageCount(bytes), 4);

    final empty = await buildJournalPdf(
      fonts: fonts,
      title: 'Journal',
      pages: const [],
    );
    expect(pageCount(empty), 1);
  });

  test('long entries flow onto extra pages', () async {
    final long = BookPage(
      title: 'Thư dài',
      date: '2026-12-01',
      body: List.filled(
        60,
        'Những điều nhỏ bé làm nên một ngày tuyệt vời. ' * 6,
      ).join('\n\n'),
    );
    final bytes = await buildJournalPdf(
      fonts: fonts,
      title: 'Journal',
      pages: [long],
    );
    expect(pageCount(bytes), greaterThan(2));
  });

  test('journal range keeps order, period and private rules', () {
    final items = [
      journal('2026-12-05', title: 'late'),
      journal('2026-11-30', title: 'before'),
      journal('2026-12-01', title: 'early'),
      journal('2026-12-02', title: 'mine private', scope: 'private'),
      journal(
        '2026-12-02',
        title: 'their private',
        scope: 'private',
        owner: partner,
      ),
      journal('2026-12-03', title: 'archived', archived: true),
    ];
    List<String> titles({bool private = false}) => journalRange(
      items,
      me: me,
      from: '2026-12-01',
      to: '2026-12-31',
      includePrivate: private,
    ).map((item) => item.title).toList();
    expect(titles(), ['early', 'late']);
    expect(titles(private: true), ['early', 'mine private', 'late']);
  });

  test('journal filter combines mood, tags, flags, type and dates', () {
    final happy = journal(
      '2026-12-02',
      mood: 'Happy',
      tags: 'Trip, Food',
      media: ['00000000-0000-4000-8000-000000000999.jpg'],
    );
    final sad = journal('2026-12-04', mood: 'Sad', type: 'mood');
    final video = journal(
      '2026-12-03',
      media: ['00000000-0000-4000-8000-000000000998.mp4'],
      scope: 'private',
    );
    const none = JournalFilter();
    expect(none.isEmpty, isTrue);
    expect([happy, sad, video].every((e) => none.matches(e, me: me)), isTrue);

    final filter = none.copyWith(
      moods: {'Happy'},
      tags: {'trip'},
      photos: true,
      from: '2026-12-01',
      to: '2026-12-02',
    );
    expect(filter.activeCount, 4);
    expect(filter.matches(happy, me: me), isTrue);
    expect(filter.matches(sad, me: me), isFalse);
    expect(none.copyWith(photos: true).matches(video, me: me), isFalse);
    expect(none.copyWith(private: true).matches(video, me: me), isTrue);
    expect(none.copyWith(types: {JournalType.mood}).matches(sad, me: me), true);
    expect(none.copyWith(favorites: true).matches(happy, me: me), isFalse);
    expect(
      none.copyWith(favorites: true).matches(happy, me: me, favorite: true),
      isTrue,
    );
    expect(none.copyWith(author: 'Partner').matches(happy, me: me), isFalse);

    final restored = JournalFilter.fromJson(
      jsonDecode(jsonEncode(filter.toJson())),
    );
    expect(restored.toJson(), filter.toJson());
    expect(
      JournalFilter.fromJson({
        'types': ['nope', 'diary'],
        'author': 'Stranger',
        'from': '2026-12-09',
        'to': '2026-12-01',
        'tags': ['x' * 80, 'Ok'],
      }).toJson(),
      {
        'types': ['diary'],
        'tags': ['ok'],
        'from': '2026-12-01',
        'to': '2026-12-09',
      },
    );
    expect(JournalFilter.fromJson('garbage').isEmpty, isTrue);
    expect(journalTagsIn([happy, sad]), ['food', 'trip']);
    expect(journalMoodsIn([sad, happy]), ['Happy', 'Sad']);
  });

  test('relationship book picks chapters and only opened letters', () async {
    final now = DateTime.utc(2026, 12, 10);
    final letterOpened = entry('letter', {
      'title': 'Gửi anh',
      'body': 'Cảm ơn vì tất cả.',
      'date': '2026-12-01',
    }, owner: partner);
    final letterUnopened = entry('letter', {
      'title': 'Chưa mở',
      'body': '...',
      'date': '2026-12-02',
    }, owner: partner);
    final letterSealed = entry(
      'letter',
      {'title': 'Sealed', 'body': '...', 'date': '2026-12-03'},
      owner: partner,
      releaseAt: DateTime.utc(2027),
    );
    final markers = [
      for (final letter in [letterOpened, letterSealed])
        entry('opened', {'parent': letter.id}, scope: 'private'),
    ];
    final items = [
      letterOpened,
      letterUnopened,
      letterSealed,
      ...markers,
      entry('memory', {'title': 'Đà Lạt', 'body': '', 'date': '2025-03-01'}),
      entry('memory', {
        'title': 'Secret',
        'date': '2025-03-02',
      }, scope: 'private'),
      entry(firstMomentKind, {
        'title': 'First date',
        'body': '',
        'date': '2024-02-14',
        'firstType': 'date',
      }),
      entry(passportKind, {
        'title': 'Hội An',
        'country': 'Việt Nam',
        'city': 'Hội An',
        'date': '2025-06-01',
        'body': '',
        'stamp': 'Sunrise stamp',
      }),
      journal('2026-12-01'),
    ];
    final picked = relationshipBookEntries(
      items,
      me: me,
      chapters: BookChapter.values.toSet(),
      now: now,
    );
    expect(picked[BookChapter.letters]!.map((e) => e.title), ['Gửi anh']);
    expect(picked[BookChapter.memories]!.map((e) => e.title), ['Đà Lạt']);
    expect(picked[BookChapter.firsts], hasLength(1));
    expect(picked[BookChapter.passport], hasLength(1));
    expect(picked[BookChapter.journal], hasLength(1));
    expect(
      relationshipBookEntries(
        items,
        me: me,
        chapters: BookChapter.values.toSet(),
        now: now,
        includePrivate: true,
      )[BookChapter.memories],
      hasLength(2),
    );
    final some = relationshipBookEntries(
      items,
      me: me,
      chapters: {BookChapter.firsts},
      now: now,
    );
    expect(some.keys, [BookChapter.firsts]);

    final chapters = [
      for (final chapter in BookChapter.values)
        BookChapterPages(
          title: chapter.label,
          pages: [
            for (final item in picked[chapter]!)
              relationshipBookPage(item, text),
          ],
        ),
      const BookChapterPages(title: 'Empty', pages: []),
    ];
    expect(chapters[3].pages.single.byline, 'Hội An, Việt Nam');
    final bytes = await buildRelationshipBookPdf(
      fonts: fonts,
      title: 'Relationship Book',
      names: 'An & Bình',
      since: 'Bên nhau từ 14/02/2024',
      chapters: chapters,
      contentsTitle: 'Mục lục',
    );
    expect(latin1.decode(bytes.sublist(0, 5)), '%PDF-');
    // Cover + contents + 5 chapter openers + 5 entries; the empty one is skipped.
    expect(pageCount(bytes), 12);
  });

  testWidgets('journal filters combine, persist and clear', (tester) async {
    final (world, root) = (await tester.runAsync(_world))!;
    addTearDown(() async {
      world.dispose();
      await world.vault.db.close();
      await root.delete(recursive: true);
    });
    tester.view.physicalSize = const Size(600, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    Widget app(Widget home) => WorldScope(
      world: world,
      child: MaterialApp(theme: miyoriTheme(Brightness.light), home: home),
    );
    await tester.pumpWidget(app(const CoupleJournal()));
    await tester.pumpAndSettle();
    expect(find.text('Sunny walk'), findsOneWidget);
    expect(find.text('Rainy night'), findsOneWidget);

    await tester.tap(find.text('Filters'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilterChip, 'Happy'));
    await tester.pumpAndSettle();
    await _pumpUntil(tester, () => world.preferences['journalFilter'] != null);
    expect(world.preferences[journalFilterSetting], {
      'moods': ['Happy'],
    });
    await tester.tap(find.text('Show entries'));
    await tester.pumpAndSettle();
    expect(find.text('Sunny walk'), findsOneWidget);
    expect(find.text('Rainy night'), findsNothing);
    expect(find.widgetWithText(InputChip, 'Happy'), findsOneWidget);

    // A new Journal screen restores the remembered filter.
    await tester.pumpWidget(app(const SizedBox()));
    await tester.pumpWidget(app(const CoupleJournal()));
    await tester.pumpAndSettle();
    expect(find.text('Rainy night'), findsNothing);
    await tester.enterText(find.byType(TextField), 'nothing like this');
    await tester.pumpAndSettle();
    expect(find.text('Sunny walk'), findsNothing);

    await tester.tap(find.widgetWithText(ActionChip, 'Clear all'));
    await tester.pumpAndSettle();
    await _pumpUntil(
      tester,
      () => (world.preferences[journalFilterSetting] as Map).isEmpty,
    );
    expect(find.text('Sunny walk'), findsOneWidget);
    expect(find.text('Rainy night'), findsOneWidget);
  });

  testWidgets('book view pages through a period without motion', (
    tester,
  ) async {
    final (world, root) = (await tester.runAsync(_world))!;
    addTearDown(() async {
      world.dispose();
      await world.vault.db.close();
      await root.delete(recursive: true);
    });
    await tester.pumpWidget(
      WorldScope(
        world: world,
        child: MaterialApp(
          theme: miyoriTheme(Brightness.light),
          home: const MediaQuery(
            data: MediaQueryData(disableAnimations: true),
            child: JournalBook(from: '2026-12-01', to: '2026-12-31'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // Own private entries are readable in the on-device book.
    expect(find.text('Page 1 of 3'), findsOneWidget);
    expect(find.text('Sunny walk'), findsOneWidget);
    await tester.tap(find.byTooltip('Next page'));
    await tester.pumpAndSettle();
    expect(find.text('Page 2 of 3'), findsOneWidget);
    expect(find.text('Rainy night'), findsOneWidget);
  });

  testWidgets('export pages preview privacy before building a PDF', (
    tester,
  ) async {
    final (world, root) = (await tester.runAsync(_world))!;
    addTearDown(() async {
      world.dispose();
      await world.vault.db.close();
      await root.delete(recursive: true);
    });
    tester.view.physicalSize = const Size(600, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    Widget app(Widget home) => WorldScope(
      world: world,
      child: MaterialApp(theme: miyoriTheme(Brightness.light), home: home),
    );
    await tester.pumpWidget(app(const JournalPdfExport()));
    await tester.pumpAndSettle();
    expect(find.textContaining('2 entries'), findsOneWidget);
    expect(find.textContaining('Secret note'), findsNothing);
    await tester.tap(find.text('Include my private entries'));
    await tester.pumpAndSettle();
    expect(find.textContaining('3 entries'), findsOneWidget);
    expect(find.textContaining('Secret note'), findsOneWidget);

    await tester.pumpWidget(app(const RelationshipBookPage()));
    await tester.pumpAndSettle();
    expect(find.text('An & Bình'), findsOneWidget);
    expect(find.textContaining('Together since'), findsOneWidget);
    expect(find.textContaining('2 entries go into the book'), findsOneWidget);
    await tester.tap(find.text('Journal'));
    await tester.pumpAndSettle();
    expect(find.textContaining('0 entries go into the book'), findsOneWidget);
  });

  test('photo thumbnails come from app-private files', () async {
    final (world, root) = await _world();
    addTearDown(() async {
      world.dispose();
      await world.vault.db.close();
      await root.delete(recursive: true);
    });
    final source = File('${root.path}/photo.jpg')
      ..writeAsBytesSync(im.encodeJpg(im.Image(width: 900, height: 600)));
    final name = await world.vault.importFile(source.path);
    final item = await world.save('journal', {
      'title': 'With photo',
      'date': '2026-12-04',
      'entryType': 'moment',
      'createdAt': '2026-12-01T00:00:00Z',
      'media': [name, '00000000-0000-4000-8000-000000000777.jpg'],
    });
    final photos = await bookPhotos(world.vault, item);
    expect(photos, hasLength(1));
    expect(im.decodeJpg(photos.single)!.width, lessThanOrEqualTo(480));
    final bytes = await buildJournalPdf(
      fonts: fonts,
      title: 'Journal',
      pages: [journalBookPage(item, text, photos: photos)],
    );
    expect(pageCount(bytes), 2);
  });
}
