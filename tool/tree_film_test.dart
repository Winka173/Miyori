// Writes the love tree at every stage and being watered:
//   SHOTS_DIR=<dir> flutter test --no-pub tool/tree_film_test.dart
import 'dart:io';
import 'dart:ui' as ui;

import 'package:cryptography/cryptography.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miyori/core/domain.dart' show Json;
import 'package:miyori/core/model.dart';
import 'package:miyori/core/storage.dart';
import 'package:miyori/ui/design.dart';
import 'package:miyori/ui/love_tree.dart';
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
  testWidgets('stages', (tester) async {
    tester.view
      ..devicePixelRatio = 2
      ..physicalSize = const Size(720, 640);
    addTearDown(tester.view.reset);
    await tester.runAsync(Painted.warm);
    final world = (await tester.runAsync(_world))!;
    final images = <ui.Image>[];
    for (final (count, data, dark) in <(int, Json, bool)>[
      (0, {}, false),
      (1, {'season': 'Summer'}, false),
      (3, {'decor': 'Ribbon'}, false),
      (6, {'season': 'Autumn', 'yard': 'Hills'}, false),
      (10, {'species': 'Willow', 'yard': 'Lakeside'}, false),
      (16, {'season': 'Winter', 'decor': 'Ribbon'}, false),
      (24, {'decor': 'Lanterns', 'yard': 'Lakeside'}, false),
      (24, {'species': 'Cherry blossom', 'decor': 'Birdhouse'}, false),
      (24, {'species': 'Golden maple', 'decor': 'Lanterns'}, true),
    ]) {
      await tester.pumpWidget(
        _app(
          world,
          LoveTree(key: UniqueKey(), count: count, data: data),
          dark: dark,
        ),
      );
      await _load(tester);
      await tester.pump(const Duration(seconds: 2));
      await _load(tester, 3);
      images.add(await _shot(tester));
    }
    await _sheet(tester, 'tree-stages', images, 3);
    await tester.pumpWidget(const SizedBox());
  }, skip: _out == null);

  testWidgets('watering', (tester) async {
    tester.view
      ..devicePixelRatio = 2
      ..physicalSize = const Size(720, 640);
    addTearDown(tester.view.reset);
    await tester.runAsync(Painted.warm);
    final world = (await tester.runAsync(_world))!;
    Widget at(int count) => _app(
      world,
      SingleChildScrollView(
        child: LoveTree(count: count, data: const {}),
      ),
    );
    await tester.pumpWidget(at(5));
    await _load(tester);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpWidget(at(6));
    final images = <ui.Image>[];
    for (var i = 0; i < 16; i++) {
      for (var ms = 0; ms < 240; ms += 20) {
        await tester.pump(const Duration(milliseconds: 20));
      }
      await _load(tester, 2);
      images.add(await _shot(tester));
    }
    await _sheet(tester, 'tree-water', images, 4);
    await tester.pumpWidget(const SizedBox());
  }, skip: _out == null);
}
