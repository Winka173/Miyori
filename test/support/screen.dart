import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miyori/ui/design.dart';

/// The app's own faces, so widths and line breaks are the real ones.
Future<void> loadAppFonts() async {
  final manifest =
      jsonDecode(await rootBundle.loadString('FontManifest.json')) as List;
  for (final family in manifest.cast<Map<String, dynamic>>()) {
    final loader = FontLoader(family['family'] as String);
    for (final font in (family['fonts'] as List).cast<Map>()) {
      loader.addFont(rootBundle.load(font['asset'] as String));
    }
    await loader.load();
  }
}

final screenKey = GlobalKey();

Widget themed(
  Widget home, {
  String language = 'vi',
  bool dark = false,
  double text = 1,
}) => RepaintBoundary(
  key: screenKey,
  child: MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: miyoriTheme(dark ? Brightness.dark : Brightness.light),
    locale: Locale(language),
    supportedLocales: const [Locale('en'), Locale('vi')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(
        context,
      ).copyWith(textScaler: TextScaler.linear(text), disableAnimations: true),
      child: child!,
    ),
    home: home,
  ),
);

/// Saves the screen as a picture when SHOTS_DIR is set; [keyboard] is
/// painted as a grey band.
Future<void> shot(
  WidgetTester tester,
  String name, {
  double keyboard = 0,
}) async {
  final folder = Platform.environment['SHOTS_DIR'];
  if (folder == null) return;
  await tester.runAsync(() async {
    final box =
        screenKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await box.toImage();
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)..drawImage(image, Offset.zero, Paint());
    canvas.drawRect(
      Rect.fromLTRB(
        0,
        image.height - keyboard,
        image.width.toDouble(),
        image.height.toDouble(),
      ),
      Paint()..color = const Color(0xffb8bcc4),
    );
    final whole = await recorder.endRecording().toImage(
      image.width,
      image.height,
    );
    final bytes = await whole.toByteData(format: ui.ImageByteFormat.png);
    await File('$folder/$name.png').writeAsBytes(bytes!.buffer.asUint8List());
  });
}
