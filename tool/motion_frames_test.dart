// Writes frames of the app's moments for looking at:
//   SHOTS_DIR=<dir> flutter test --no-pub tool/motion_frames_test.dart
// ONLY=looks,treasure narrows it down.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:cryptography/cryptography.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miyori/core/model.dart';
import 'package:miyori/core/storage.dart';
import 'package:miyori/ui/brush.dart';
import 'package:miyori/ui/design.dart';
import 'package:miyori/ui/kept.dart';
import 'package:miyori/ui/look_studio.dart';
import 'package:miyori/ui/painted.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

final _env = Platform.environment;
final _out = _env['SHOTS_DIR'];
final _whole = GlobalKey();

bool _wants(String name) => _env['ONLY']?.split(',').contains(name) ?? true;

Future<void> _fonts() async {
  for (final (family, files) in [
    ('Baloo2', ['Baloo2-700', 'Baloo2-800']),
    ('Nunito', ['Nunito-400', 'Nunito-600', 'Nunito-800']),
    ('Mali', ['Mali-600']),
  ]) {
    final loader = FontLoader(family);
    for (final f in files) {
      loader.addFont(rootBundle.load('assets/fonts/$f.ttf'));
    }
    await loader.load();
  }
  final icons = File(
    '${File(Platform.resolvedExecutable).parent.parent.parent.path}'
    '/material_fonts/MaterialIcons-Regular.otf',
  );
  if (icons.existsSync()) {
    await (FontLoader('MaterialIcons')
          ..addFont(icons.readAsBytes().then((b) => ByteData.view(b.buffer))))
        .load();
  }
}

Future<World> _world() async {
  sqfliteFfiInit();
  final root = await Directory.systemTemp.createTemp('miyori-frames-');
  final vault = await Vault.open(
    databaseFactoryFfi,
    '${root.path}/a',
    SecretKey(newKey()),
  );
  final world = World(vault);
  await world.initialize(tick: false);
  await world.localSpace('Mai', 'Nam', DateTime(2024));
  return world;
}

Widget _app(World world, Widget view, {Brightness mode = Brightness.light}) =>
    RepaintBoundary(
      key: _whole,
      child: WorldScope(
        world: world,
        child: Builder(
          builder: (context) {
            final palette = MiyoriPalette.parse(
              WorldScope.of(context).preferences['palette'],
            );
            return MaterialApp(
              debugShowCheckedModeBanner: false,
              themeAnimationDuration: Duration.zero,
              theme: miyoriTheme(mode, palette: palette),
              builder: (context, child) =>
                  PaintOver(look: (palette, mode), child: child!),
              home: view is LookStudio
                  ? KeoBongBackdrop(
                      child: Builder(
                        builder: (context) => Frame(
                          title: 'Home',
                          children: [
                            FilledButton(
                              onPressed: () => page(context, view),
                              child: const Text('Looks'),
                            ),
                            const Empty(
                              'A page for your plans',
                              'Write something down together.',
                              Icons.sticky_note_2_outlined,
                            ),
                          ],
                        ),
                      ),
                    )
                  : KeoBongBackdrop(child: view),
            );
          },
        ),
      ),
    );

Future<void> _shot(WidgetTester tester, String name) async {
  final box =
      _whole.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final image = await box.toImage(pixelRatio: 1);
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    File('$_out/$name.png')
      ..createSync(recursive: true)
      ..writeAsBytesSync(png!.buffer.asUint8List());
    image.dispose();
  });
}

/// Lets real files load while the fake clock stands.
Future<void> _load(WidgetTester tester, [int rounds = 14]) async {
  for (var i = 0; i < rounds; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 40)),
    );
    await tester.pump(const Duration(milliseconds: 20));
  }
}

Future<World> _open(
  WidgetTester tester,
  Widget view, {
  Size size = const Size(390, 844),
  Brightness mode = Brightness.light,
}) async {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = size;
  addTearDown(tester.view.reset);
  final world = (await tester.runAsync(_world))!;
  await tester.runAsync(() async {
    await _fonts();
    await Painted.warm();
  });
  await tester.pumpWidget(_app(world, view, mode: mode));
  await _load(tester);
  await tester.pump(const Duration(seconds: 1));
  if (view is LookStudio) {
    await tester.tap(find.text('Looks'));
    await tester.pumpAndSettle();
  }
  await _load(tester);
  return world;
}

void main() {
  testWidgets('looks', skip: _out == null || !_wants('looks'), (tester) async {
    final world = await _open(tester, const LookStudio());
    await _shot(tester, 'looks/00-rose');
    final hand = await tester.startGesture(const Offset(300, 300));
    for (var i = 1; i <= 6; i++) {
      await hand.moveBy(const Offset(-32, 0));
      await tester.pump(const Duration(milliseconds: 16));
      if (i.isEven) await _shot(tester, 'looks/1$i-swipe');
    }
    await hand.up();
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 40));
    }
    await _load(tester, 6);
    await _shot(tester, 'looks/20-violet');
    await tester.tap(find.text('Paint our world'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 380));
    await tester.pump();
    for (var i = 0; i < 40 && world.preferences['palette'] != 'violet'; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
    }
    await tester.pump();
    for (var i = 0; i < 24; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      await _shot(tester, 'looks/3${i.toString().padLeft(2, '0')}-paint');
    }
    await tester.tap(find.text('Looks'));
    await tester.pumpAndSettle();
    for (final i in [2, 3, 4, 5, 6, 7]) {
      tester.widget<PageView>(find.byType(PageView)).controller!.jumpToPage(i);
      await tester.pump(const Duration(milliseconds: 40));
      await _load(tester, 8);
      await _shot(tester, 'looks/9$i-${MiyoriPalette.values[i].name}');
    }
    await tester.pumpWidget(const SizedBox());
  });

  for (final (name, size, mode) in [
    ('wide', const Size(1280, 800), Brightness.light),
    ('night', const Size(390, 844), Brightness.dark),
    ('small', const Size(320, 568), Brightness.light),
    ('short', const Size(844, 390), Brightness.light),
  ]) {
    testWidgets('looks $name', skip: _out == null || !_wants('looks'), (
      tester,
    ) async {
      await _open(tester, const LookStudio(), size: size, mode: mode);
      await _shot(tester, 'looks/size-$name');
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('treasure', skip: _out == null || !_wants('treasure'), (
    tester,
  ) async {
    final opening = ValueNotifier(false);
    await _open(
      tester,
      Scaffold(
        body: SafeArea(
          child: ValueListenableBuilder(
            valueListenable: opening,
            builder: (context, open, _) => Center(
              child: Wrap(
                spacing: 36,
                runSpacing: 70,
                children: [
                  Treasure(kind: TreasureKind.gift, opening: open),
                  Treasure(kind: TreasureKind.capsule, opening: open),
                  Treasure(kind: TreasureKind.cookie, opening: open),
                  const Treasure(kind: TreasureKind.capsule, locked: true),
                  Envelope(opening: open),
                  const Envelope(color: Color(0xffe4d4fb), locked: true),
                ],
              ),
            ),
          ),
        ),
      ),
      size: const Size(480, 844),
    );
    await _shot(tester, 'treasure/00');
    opening.value = true;
    await tester.pump();
    for (var i = 1; i <= 15; i++) {
      await tester.pump(const Duration(milliseconds: 140));
      await _shot(tester, 'treasure/${i.toString().padLeft(2, '0')}');
    }
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('kept', skip: _out == null || !_wants('kept'), (tester) async {
    final names = ValueNotifier(['Bánh mì', 'Đà Lạt', 'Xem phim', 'Cà phê']);
    await _open(
      tester,
      ValueListenableBuilder(
        valueListenable: names,
        builder: (context, all, _) => Frame(
          title: 'Love Wishlist',
          children: [
            for (final name in all)
              Kept(
                id: name,
                child: Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Panel(
                    onTap: () {},
                    child: Text(
                      name,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
    names.value = ['Bánh mì', 'Đà Lạt', 'Cà phê'];
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1));
    for (var i = 1; i <= 7; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      await _shot(tester, 'kept/1$i-leave');
    }
    names.value = ['Bánh mì', 'Đà Lạt', 'Cà phê', 'Biển'];
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1));
    for (var i = 1; i <= 7; i++) {
      await tester.pump(const Duration(milliseconds: 85));
      await _shot(tester, 'kept/2$i-arrive');
    }
    await tester.pumpWidget(const SizedBox());
  });
}
