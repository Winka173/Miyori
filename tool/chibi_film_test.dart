// Writes strips of the living chibis for looking at:
//   SHOTS_DIR=<dir> flutter test --no-pub tool/chibi_film_test.dart
// ONLY=idle,tap,dress,skin,bust narrows it down.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miyori/ui/keobong.dart';
import 'package:miyori/ui/painted.dart';

final _env = Platform.environment;
final _out = _env['SHOTS_DIR'];
final _whole = GlobalKey();
bool _wants(String name) => _env['ONLY']?.split(',').contains(name) ?? true;

Future<void> _load(WidgetTester tester, [int rounds = 10]) async {
  for (var i = 0; i < rounds; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 40)),
    );
    await tester.pump(const Duration(milliseconds: 1));
  }
}

/// [count] frames, [step] ms apart, side by side.
Future<void> _strip(
  WidgetTester tester,
  String name,
  int count,
  int step,
) async {
  final images = <ui.Image>[];
  for (var i = 0; i < count; i++) {
    for (var ms = 0; ms < step; ms += 20) {
      await tester.pump(const Duration(milliseconds: 20));
    }
    await _load(tester, 2);
    final box =
        _whole.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    images.add((await tester.runAsync(() => box.toImage(pixelRatio: 1)))!);
  }
  const across = 6;
  final w = images.first.width, h = images.first.height;
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  for (var i = 0; i < count; i++) {
    canvas.drawImage(
      images[i],
      Offset(w * (i % across) * 1.0, h * (i ~/ across) * 1.0),
      Paint(),
    );
  }
  await tester.runAsync(() async {
    final sheet = await recorder.endRecording().toImage(
      w * across,
      h * ((count + across - 1) ~/ across),
    );
    final png = await sheet.toByteData(format: ui.ImageByteFormat.png);
    File('$_out/$name.png')
      ..createSync(recursive: true)
      ..writeAsBytesSync(png!.buffer.asUint8List());
  });
}

Widget _stage(Json me, Json other, {bool full = true, double size = 110}) =>
    RepaintBoundary(
      key: _whole,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        home: ColoredBox(
          color: const Color(0xffffeef2),
          child: Center(
            child: ChibiCouple(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  LivelyChibi(
                    Chibi.of(me, full: full, size: size),
                    key: const Key('me'),
                  ),
                  const SizedBox(width: 6),
                  LivelyChibi(
                    Chibi.of(other, partner: true, full: full, size: size),
                    delay: const Duration(milliseconds: 1300),
                    key: const Key('other'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

typedef Json = Map<String, Object?>;

void main() {
  void film(String name, Future<void> Function(WidgetTester tester) run) =>
      testWidgets(name, (tester) async {
        tester.view
          ..devicePixelRatio = 2
          ..physicalSize = const Size(600, 440);
        addTearDown(tester.view.reset);
        await tester.runAsync(Painted.warm);
        LivelyChibi.debugPlayIdle = true;
        await run(tester);
        await tester.pumpWidget(const SizedBox());
        LivelyChibi.debugPlayIdle = false;
      }, skip: _out == null || !_wants(name));

  film('idle', (tester) async {
    await tester.pumpWidget(_stage({}, {'costume': 'aodai'}));
    await _load(tester);
    await _strip(tester, 'idle', 24, 420);
  });
  film('bust', (tester) async {
    await tester.pumpWidget(_stage({}, {}, full: false, size: 96));
    await _load(tester);
    tester.state<State<ChibiCouple>>(find.byType(ChibiCouple));
    await _strip(tester, 'bust', 24, 420);
  });
  film('tap', (tester) async {
    await tester.pumpWidget(_stage({}, {'costume': 'hoodie'}));
    await _load(tester);
    for (var i = 0; i < 3; i++) {
      await tester.tap(find.byKey(Key(i == 1 ? 'other' : 'me')));
      await _strip(tester, 'tap-$i', 12, 140);
    }
  });
  film('dress', (tester) async {
    await tester.pumpWidget(_stage({}, {}));
    await _load(tester);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpWidget(_stage({'costume': 'hoodie'}, {}));
    await _load(tester);
    await _strip(tester, 'dress', 18, 100);
  });
  film('skin', (tester) async {
    await tester.pumpWidget(_stage({}, {}));
    await _load(tester);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpWidget(_stage({'skin': 5, 'clothes': 1}, {}));
    await _strip(tester, 'skin', 12, 80);
  });
}
