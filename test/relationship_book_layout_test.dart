import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as im;
import 'package:material_ui/material_ui.dart';
import 'package:miyori/core/domain.dart';
import 'package:miyori/core/journal_export.dart';
import 'package:miyori/core/model.dart';
import 'package:miyori/core/relationship_book.dart';
import 'package:miyori/core/storage.dart';
import 'package:miyori/ui/design.dart';
import 'package:miyori/ui/relationship_book.dart';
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
const photo = '11111111-2222-4333-8444-555555555555.jpg';
var _counter = 0;

Entry journal(String date, String title, {List<String> media = const []}) =>
    Entry(
      id: '00000000-0000-4000-8000-${(++_counter).toString().padLeft(12, '0')}',
      kind: 'journal',
      owner: me,
      scope: 'shared',
      data: {
        'title': title,
        'body': 'Một ngày đẹp',
        'date': date,
        'entryType': 'diary',
        'createdAt': '2026-12-01T00:00:00Z',
        'media': media,
      },
      updated: DateTime.utc(2026, 12, 1),
      operation: 'op-$_counter',
    );

double _luminance(int argb) {
  double channel(int value) {
    final c = value / 255;
    return c <= .03928 ? c / 12.92 : pow((c + .055) / 1.055, 2.4).toDouble();
  }

  return .2126 * channel(argb >> 16 & 0xff) +
      .7152 * channel(argb >> 8 & 0xff) +
      .0722 * channel(argb & 0xff);
}

double _contrast(int a, int b) {
  final (x, y) = (_luminance(a), _luminance(b));
  return (max(x, y) + .05) / (min(x, y) + .05);
}

Future<(World, Directory)> _world({bool photos = false}) async {
  final root = await Directory.systemTemp.createTemp('miyori-book-layout-');
  final vault = await Vault.open(
    databaseFactoryFfi,
    '${root.path}/w',
    SecretKey(newKey()),
  );
  final world = World(vault);
  await world.initialize(tick: false);
  await world.localSpace('An', 'Bình', DateTime(2024, 2, 14));
  var media = const <String>[];
  if (photos) {
    final source = File('${root.path}/photo.jpg')
      ..writeAsBytesSync(im.encodeJpg(im.Image(width: 120, height: 90)));
    media = [await vault.importFile(source.path)];
  }
  for (final (day, title) in [
    ('2026-12-01', 'Sunny walk'),
    ('2026-12-02', 'Rainy night'),
    ('2026-12-03', 'Picnic'),
  ]) {
    await world.save('journal', {
      'title': title,
      'body': 'Ghi chú $title',
      'date': day,
      'entryType': 'diary',
      'createdAt': '2026-12-01T00:00:00Z',
      'media': title == 'Picnic' ? media : const <String>[],
    });
  }
  return (world, root);
}

List<String> _journalOrder(World world) => relationshipBookEntries(
  world.list('journal'),
  me: world.me,
  chapters: {BookChapter.journal},
  now: DateTime.now(),
  order: bookLayoutOf(world).order,
)[BookChapter.journal]!.map((entry) => entry.title).toList();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  test('a layout reads leniently and validates strictly', () {
    // No record, an empty record and a partial one all mean the old book.
    for (final old in [
      null,
      <String, dynamic>{},
      {'version': 1},
    ]) {
      final layout = BookLayout.read(old);
      expect(layout.order, isEmpty);
      expect(layout.cover, BookCoverStyle.classic);
      expect(layout.photo, isNull);
    }
    final a = journal('2026-01-01', 'A').id, b = journal('2026-01-02', 'B').id;
    final layout = const BookLayout()
        .withOrder(BookChapter.journal, [b, a])
        .withCover(BookCoverStyle.matcha)
        .withPhoto((entry: a, media: photo));
    final json = layout.toJson();
    expect(validBookLayout(json), isTrue);
    final read = BookLayout.read(jsonDecode(jsonEncode(json)) as Json);
    expect(read.order[BookChapter.journal], [b, a]);
    expect(read.cover, BookCoverStyle.matcha);
    expect(read.photo, (entry: a, media: photo));
    expect(read.withOrder(BookChapter.journal, null).order, isEmpty);

    final odd = BookLayout.read({
      'order': {
        'journal': [a, 'nope', a, 3],
        'diary': [b],
      },
      'cover': 'neon',
      'photo': {'entry': a, 'media': 'clip.mp4'},
    });
    expect(odd.order, {
      BookChapter.journal: [a],
    });
    expect(odd.cover, BookCoverStyle.classic);
    expect(odd.photo, isNull);

    expect(validBookLayout({...json, 'cover': 'neon'}), isFalse);
    expect(validBookLayout({...json, 'extra': true}), isFalse);
    expect(
      validBookLayout({
        'order': {
          'journal': [a, a],
        },
      }),
      isFalse,
    );
    expect(
      validBookLayout({
        'photo': {'entry': a, 'media': '../x.jpg'},
      }),
      isFalse,
    );
  });

  test('pages follow the chosen order; new ones follow by date', () {
    final first = journal('2026-01-01', 'First');
    final second = journal('2026-01-02', 'Second');
    final third = journal('2026-01-03', 'Third');
    final later = journal('2026-02-01', 'Written later');
    final dated = [first, second, third, later];
    final ids = moveBookPage([first.id, second.id, third.id], 2, 0);
    expect(ids, [third.id, first.id, second.id]);
    expect(orderBookPages(dated, ids).map((e) => e.title), [
      'Third',
      'First',
      'Second',
      'Written later',
    ]);
    expect(orderBookPages(dated, null), dated);
    expect(
      orderBookPages(dated, ['00000000-0000-4000-8000-999999999999']),
      dated,
    );
    final picked = relationshipBookEntries(
      dated.reversed,
      me: me,
      chapters: {BookChapter.journal},
      now: DateTime.utc(2026, 12, 13),
      order: {BookChapter.journal: ids},
    );
    expect(picked[BookChapter.journal]!.first.title, 'Third');
  });

  test('cover photos come from the book and fall back when gone', () {
    final withPhoto = journal('2026-01-01', 'Photo', media: [photo]);
    final video = journal(
      '2026-01-02',
      'Video',
      media: ['22222222-2222-4333-8444-555555555555.mp4'],
    );
    final picked = {
      BookChapter.journal: [withPhoto, video],
    };
    final choices = bookCoverPhotos(picked);
    expect(choices, [(entry: withPhoto.id, media: photo)]);
    final layout = const BookLayout().withPhoto(choices.single);
    expect(bookCoverPhoto(layout, picked), choices.single);
    expect(
      bookCoverPhoto(layout, {
        BookChapter.journal: [video],
      }),
      isNull,
    );
  });

  test('every cover style passes WCAG AA', () {
    for (final style in BookCoverStyle.values) {
      expect(
        _contrast(style.title, style.ground),
        greaterThanOrEqualTo(3),
        reason: style.name,
      );
      expect(
        _contrast(style.text, style.ground),
        greaterThanOrEqualTo(4.5),
        reason: style.name,
      );
    }
  });

  test('the PDF prints the chosen cover with its photo', () async {
    final pages = [
      BookChapterPages(
        title: 'Journal',
        pages: [
          for (final title in ['B', 'A'])
            BookPage(title: title, date: '2026-01-01', body: 'x'),
        ],
      ),
    ];
    final jpeg = Uint8List.fromList(
      im.encodeJpg(im.Image(width: 60, height: 40)),
    );
    for (final (style, picture) in [
      (BookCoverStyle.classic, null),
      (BookCoverStyle.midnight, jpeg),
      (BookCoverStyle.sky, Uint8List.fromList([1, 2, 3])),
    ]) {
      final bytes = await buildRelationshipBookPdf(
        fonts: fonts,
        title: 'Relationship Book',
        names: 'An & Bình',
        since: 'Bên nhau từ 14/02/2024',
        chapters: pages,
        cover: style,
        coverPhoto: picture,
      );
      expect(latin1.decode(bytes.sublist(0, 5)), '%PDF-');
      // Cover + chapter opener + two pages.
      expect(pageCount(bytes), 4, reason: style.name);
    }
  });

  test('the layout is a private record; an old payload still loads', () async {
    final (world, root) = await _world();
    addTearDown(() async {
      world.dispose();
      await world.vault.db.close();
      await root.delete(recursive: true);
    });
    expect(_journalOrder(world), ['Sunny walk', 'Rainy night', 'Picnic']);
    expect(bookLayoutOf(world).cover, BookCoverStyle.classic);

    final ids = world.list('journal').map((e) => e.id).toList();
    final picnic = world.list('journal').firstWhere((e) => e.title == 'Picnic');
    // An early payload: only an order, no version and no cover.
    await world.save(
      relationshipBookKind,
      {
        'order': {
          'journal': [picnic.id],
        },
      },
      id: world.singleton(relationshipBookKind),
      personal: true,
    );
    expect(bookLayoutOf(world).cover, BookCoverStyle.classic);
    expect(_journalOrder(world).first, 'Picnic');

    final saved = await saveBookLayout(
      world,
      bookLayoutOf(world).withCover(BookCoverStyle.grape),
    );
    expect(saved.isPrivate, isTrue);
    expect(saved.kind, relationshipBookKind);
    expect(bookLayoutOf(world).cover, BookCoverStyle.grape);
    expect(bookLayoutOf(world).order[BookChapter.journal], [picnic.id]);
    expect(ids, hasLength(3));
    await expectLater(
      world.save(
        relationshipBookKind,
        {'cover': 'neon'},
        id: world.singleton(relationshipBookKind),
        personal: true,
      ),
      throwsFormatException,
    );
  });

  Widget app(World world, Widget home, {bool still = false}) => WorldScope(
    world: world,
    child: MaterialApp(
      theme: miyoriTheme(Brightness.light),
      builder: (context, page) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: const TextScaler.linear(1.3),
          disableAnimations: still,
        ),
        child: page!,
      ),
      home: home,
    ),
  );

  void phone(WidgetTester tester) {
    tester.view.physicalSize = const Size(360, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  Future<void> settle(WidgetTester tester, bool Function() done) async {
    for (var i = 0; i < 200 && !done(); i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 20));
    }
  }

  for (final still in [false, true]) {
    testWidgets('the book picks a cover and arranges pages at 360 dp '
        '(reduced motion: $still)', (tester) async {
      final (world, root) = (await tester.runAsync(
        () => _world(photos: true),
      ))!;
      addTearDown(() async {
        world.dispose();
        await world.vault.db.close();
        await root.delete(recursive: true);
      });
      phone(tester);
      await tester.pumpWidget(
        app(world, const RelationshipBookPage(), still: still),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('An & Bình'), findsOneWidget);
      expect(find.text('Pages follow their dates, oldest first.'), findsOne);

      await tester.tap(find.widgetWithText(ChoiceChip, 'Matcha'));
      await settle(
        tester,
        () => bookLayoutOf(world).cover == BookCoverStyle.matcha,
      );
      expect(bookLayoutOf(world).cover, BookCoverStyle.matcha);

      await tester.tap(find.bySemanticsLabel('Cover photo 1'));
      await settle(tester, () => bookLayoutOf(world).photo != null);
      await tester.pumpAndSettle();
      expect(bookLayoutOf(world).photo, isNotNull);
      expect(tester.takeException(), isNull);

      final arrange = find.text('Arrange pages');
      await tester.ensureVisible(arrange);
      await tester.pumpAndSettle();
      await tester.tap(arrange);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(find.byTooltip('Move up').last);
      await settle(tester, () => bookLayoutOf(world).order.isNotEmpty);
      await tester.pumpAndSettle();
      expect(_journalOrder(world), ['Sunny walk', 'Picnic', 'Rainy night']);

      // Dragging by the handle moves a page too.
      final handle = find.byTooltip('Drag to reorder').first;
      await tester.timedDrag(
        handle,
        const Offset(0, 160),
        const Duration(milliseconds: 600),
      );
      await settle(tester, () => _journalOrder(world).first != 'Sunny walk');
      await tester.pumpAndSettle();
      expect(_journalOrder(world).first, isNot('Sunny walk'));

      await tester.tap(find.text('Date order'));
      await settle(tester, () => bookLayoutOf(world).order.isEmpty);
      await tester.pumpAndSettle();
      expect(_journalOrder(world), ['Sunny walk', 'Rainy night', 'Picnic']);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('empty states: no photos and nothing to arrange', (tester) async {
    phone(tester);
    final (world, root) = (await tester.runAsync(_world))!;
    addTearDown(() async {
      world.dispose();
      await world.vault.db.close();
      await root.delete(recursive: true);
    });
    await tester.pumpWidget(app(world, const RelationshipBookPage()));
    await tester.pumpAndSettle();
    expect(find.textContaining('None have photos yet.'), findsOneWidget);
    await tester.pumpWidget(app(world, const BookPageOrderPage(pages: {})));
    await tester.pumpAndSettle();
    expect(find.text('Nothing to arrange yet'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
