import 'dart:io';

import 'package:cryptography/cryptography.dart' hide Hash;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miyori/core/domain.dart';
import 'package:miyori/core/model.dart';
import 'package:miyori/core/storage.dart';
import 'package:miyori/core/wallpaper.dart';
import 'package:miyori/ui/design.dart';
import 'package:miyori/ui/journal.dart';
import 'package:miyori/ui/playlist.dart';
import 'package:miyori/ui/trash.dart';
import 'package:miyori/ui/wallpaper.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/screen.dart';

Future<World> _open(
  WidgetTester tester,
  Future<void> Function(World) fill,
) async {
  final (folder, world) = (await tester.runAsync(() async {
    final folder = await Directory.systemTemp.createTemp('miyori-r36-');
    final world = World(
      await Vault.open(databaseFactoryFfi, folder.path, SecretKey(newKey())),
    );
    await world.initialize(tick: false);
    await world.localSpace('Tung', 'Linh', DateTime(2024));
    await fill(world);
    return (folder, world);
  }))!;
  addTearDown(
    () => tester.runAsync(() async {
      world.dispose();
      await world.vault.db.close();
      await folder.delete(recursive: true);
    }),
  );
  return world;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  setUpAll(loadAppFonts);

  // TUNG36-miyori-03
  for (final still in [true, false]) {
    testWidgets('the wallpaper page and its choices survive a rebuilt screen, '
        'reduced motion $still', (tester) async {
      final world = await _open(tester, (_) async {});
      const channel = MethodChannel('miyori/wallpaper');
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        (_) async => true,
      );
      await tester.pumpWidget(
        WorldScope(
          world: world,
          child: MaterialApp(
            restorationScopeId: 'miyori',
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: still),
              child: child!,
            ),
            home: Builder(
              builder: (context) => TextButton(
                onPressed: () => pageFrom<void>(
                  context,
                  const CoupleWallpapers(),
                  mark: (Icons.wallpaper_rounded, 'tag'),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.text(WallpaperTemplate.pair.label));
      await tester.pump(const Duration(milliseconds: 300));
      final colour = find.text(MiyoriPalette.values.last.label);
      await tester.ensureVisible(colour);
      await tester.tap(colour);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.ensureVisible(find.text('Right half'));
      await tester.pump();
      await tester.tap(find.text('Right half'));
      await tester.pump(const Duration(milliseconds: 300));

      await tester.restartAndRestore();
      await tester.pump(const Duration(seconds: 1));
      final art = tester.widget<WallpaperArt>(find.byType(WallpaperArt));
      expect(art.template, WallpaperTemplate.pair);
      expect(art.palette, MiyoriPalette.values.last);
      expect(
        tester
            .widget<SegmentedButton<WallpaperSide>>(
              find.byType(SegmentedButton<WallpaperSide>),
            )
            .selected,
        {WallpaperSide.right},
      );
      // Nothing was set, so nothing is said; Back leads home.
      expect(find.byType(SnackBar), findsNothing);
      await tester.tap(find.byType(BackButton));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(CoupleWallpapers), findsNothing);
      expect(find.text('open'), findsOneWidget);
    });
  }

  // TUNG36-miyori-05
  testWidgets('the month names its days in the app language', (tester) async {
    for (final (language, heads) in const [
      ('vi', ['T2', 'T3', 'T4', 'T5', 'T6', 'T7', 'CN']),
      ('en', ['M', 'T', 'W', 'T', 'F', 'S', 'S']),
    ]) {
      await tester.pumpWidget(
        themed(
          Scaffold(
            body: MonthGrid(month: DateTime(2026, 12), counts: const {}),
          ),
          language: language,
        ),
      );
      await tester.pumpAndSettle();
      final row = find.ancestor(
        of: find.text(heads[2]),
        matching: find.byType(Row),
      );
      expect(
        tester
            .widgetList<Text>(
              find.descendant(of: row.first, matching: find.byType(Text)),
            )
            .map((text) => text.data),
        heads,
      );
    }
  });

  // TUNG36-miyori-06
  testWidgets('the bin with something in it keeps its name', (tester) async {
    final handle = tester.ensureSemantics();
    final world = await _open(tester, (world) async {
      final goal = await world.save('goal', {'title': 'Đà Lạt'});
      await world.save('goal', {'title': 'Đà Lạt'}, id: goal.id, deleted: true);
    });
    await tester.pumpWidget(
      WorldScope(
        world: world,
        child: themed(
          const Scaffold(
            body: TrashButton(kind: 'goal', title: 'Goals'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('1'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('1')), findsNothing);
    expect(
      tester.getSemantics(find.byType(IconButton)),
      isSemantics(tooltip: 'Thùng rác', isButton: true),
    );
    handle.dispose();
  });

  // TUNG36-miyori-07
  testWidgets('a song with a note reads its title and artist', (tester) async {
    final handle = tester.ensureSemantics();
    late Entry list;
    final world = await _open(tester, (world) async {
      list = await world.save('playlist', {
        'title': 'Nhạc mưa',
        'tracks': [
          {
            'id': uuid.v4(),
            'title': 'Mưa tháng sáu',
            'artist': 'Trung',
            'notes': 'Lần đầu đi chung',
            'link': '',
          },
        ],
      }, personal: true);
    });
    await tester.pumpWidget(
      WorldScope(world: world, child: themed(PlaylistDetail(list.id))),
    );
    await tester.pump(const Duration(seconds: 1));
    expect(
      find.semantics.byLabel(RegExp('Mưa tháng sáu\nTrung')),
      findsOneWidget,
    );
    handle.dispose();
  });
}
