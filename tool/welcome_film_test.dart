// Writes the welcome film's frames for looking at:
//   SHOTS_DIR=<dir> flutter test --no-pub tool/welcome_film_test.dart
// FPS (default 3), WIDTH, HEIGHT and PAGES (e.g. 0,3) narrow it down.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miyori/ui/welcome_scenes.dart';

void main() {
  final env = Platform.environment;
  final out = env['SHOTS_DIR'];
  testWidgets(
    'film frames',
    (tester) async {
      final size = Size(
        double.parse(env['WIDTH'] ?? '390'),
        double.parse(env['HEIGHT'] ?? '590'),
      );
      final glyphs = FontLoader('MaterialIcons')
        ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
      await tester.runAsync(glyphs.load);
      final fps = double.parse(env['FPS'] ?? '3');
      final pages =
          (env['PAGES'] ??
                  [for (var i = 0; i < filmSeconds.length; i++) i].join(','))
              .split(',')
              .map(int.parse);
      await tester.runAsync(() async {
        final font = FontLoader('Baloo2')
          ..addFont(rootBundle.load('assets/fonts/Baloo2-700.ttf'));
        await font.load();
        final cast = FilmCast();
        await cast.load(() {});
        // ignore: avoid_print
        print(
          'cast ${cast.images.length}, ${cast.images.values.fold<int>(0, (a, i) => a + i.width * i.height * 4) ~/ (1 << 20)} MB',
        );
        final vi = env['LOCALE'] == 'vi';
        for (final page in pages) {
          final frames = (filmSeconds[page] * fps).floor();
          for (var f = 0; f <= frames; f++) {
            final t = f == frames ? filmSeconds[page] : f / fps;
            final recorder = ui.PictureRecorder();
            FilmPainter(
              cast: cast,
              page: page,
              time: t,
              life: page * 7 + t,
              top: 44,
              words: vi
                  ? (
                      question: 'Khi phân vân không biết gọi gì, bạn thường chọn món uống nào?',
                      answer: 'Trà sữa',
                    )
                  : (
                      question:
                          'Which drink do you order when you cannot decide?',
                      answer: 'Bubble tea',
                    ),
            ).paint(Canvas(recorder), size);
            final image = await recorder.endRecording().toImage(
              size.width.round(),
              size.height.round(),
            );
            final png = await image.toByteData(format: ui.ImageByteFormat.png);
            File('$out/p$page-${f.toString().padLeft(4, '0')}.png')
              ..createSync(recursive: true)
              ..writeAsBytesSync(png!.buffer.asUint8List());
            image.dispose();
          }
        }
        cast.dispose();
      });
    },
    skip: out == null,
    timeout: const Timeout(Duration(minutes: 20)),
  );
}
