// Writes the scene that follows each action:
//   SHOTS_DIR=<dir> flutter test --no-pub tool/moments_film_test.dart
// ONLY=hug,kiss,letters narrows it down.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:cryptography/cryptography.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miyori/core/model.dart';
import 'package:miyori/core/storage.dart';
import 'package:miyori/ui/design.dart';
import 'package:miyori/core/cloud_love.dart' show LoveSignal;
import 'package:miyori/ui/moments.dart';
import 'package:miyori/ui/painted.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

final _out = Platform.environment['SHOTS_DIR'];
final _whole = GlobalKey();

Future<World> _world() async {
  sqfliteFfiInit();
  final root = await Directory.systemTemp.createTemp('miyori-tree-');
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

Widget _app(World world, Widget child, {bool dark = false}) => RepaintBoundary(
  key: _whole,
  child: WorldScope(
    world: world,
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: miyoriTheme(dark ? Brightness.dark : Brightness.light),
      home: Material(child: child),
    ),
  ),
);

Future<void> _load(WidgetTester tester, [int rounds = 10]) async {
  for (var i = 0; i < rounds; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 40)),
    );
    await tester.pump(const Duration(milliseconds: 1));
  }
}

Future<ui.Image> _shot(WidgetTester tester) async {
  final box =
      _whole.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  return (await tester.runAsync(() => box.toImage(pixelRatio: 1)))!;
}

Future<void> _sheet(
  WidgetTester tester,
  String name,
  List<ui.Image> images,
  int across,
) async {
  final w = images.first.width, h = images.first.height;
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  for (var i = 0; i < images.length; i++) {
    canvas.drawImage(
      images[i],
      Offset(w * (i % across) * 1.0, h * (i ~/ across) * 1.0),
      Paint(),
    );
  }
  await tester.runAsync(() async {
    final sheet = await recorder.endRecording().toImage(
      w * across,
      h * ((images.length + across - 1) ~/ across),
    );
    final png = await sheet.toByteData(format: ui.ImageByteFormat.png);
    File('$_out/$name.png')
      ..createSync(recursive: true)
      ..writeAsBytesSync(png!.buffer.asUint8List());
  });
}

void main() {
  final scenes = <String, void Function(BuildContext)>{
    for (final signal in LoveSignal.values)
      signal.name: (c) => signalMoment(c, signal),
    'letter': letterMoment,
    'letters': (c) => letterMoment(c, letters: 2),
    'gift': (c) => giftMoment(c, 'assets/illustrations/gift-bouquet.webp'),
    'coupon': (c) => couponMoment(c, used: false),
    'torn': (c) => couponMoment(c, used: true, text: 'Coupon used!'),
    'photo': (c) =>
        photoMoment(c, File('assets/illustrations/sweetheart.webp')),
    'goal': (c) => celebrate(c, text: 'Adventure complete!'),
  };
  final only = Platform.environment['ONLY']?.split(',');
  for (final MapEntry(key: name, value: play) in scenes.entries) {
    testWidgets(name, (tester) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(360, 640);
      addTearDown(tester.view.reset);
      await tester.runAsync(Painted.warm);
      final world = (await tester.runAsync(_world))!;
      late BuildContext at;
      await tester.pumpWidget(
        _app(
          world,
          Builder(
            builder: (context) {
              at = context;
              return const ColoredBox(
                color: Color(0xfffff1ee),
                child: SizedBox.expand(),
              );
            },
          ),
        ),
      );
      if (!at.mounted) return;
      play(at);
      await tester.pump();
      await _load(tester, 6);
      final images = <ui.Image>[];
      for (var i = 0; i < 10; i++) {
        for (var ms = 0; ms < 240; ms += 20) {
          await tester.pump(const Duration(milliseconds: 20));
        }
        await _load(tester, 1);
        images.add(await _shot(tester));
      }
      await _sheet(tester, 'moment-$name', images, 10);
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
    }, skip: _out == null || (only != null && !only.contains(name)));
  }
}
