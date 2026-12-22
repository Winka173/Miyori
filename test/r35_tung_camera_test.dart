import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miyori/ui/booth.dart';

import 'support/screen.dart';

double _contrast(Color a, Color b) {
  final x = a.computeLuminance() + .05, y = b.computeLuminance() + .05;
  return x > y ? x / y : y / x;
}

void main() {
  setUpAll(loadAppFonts);

  // TUNG35-miyori-03
  for (final dark in [false, true]) {
    testWidgets('the camera page reads on its dark ground, dark: $dark', (
      tester,
    ) async {
      const channel = MethodChannel('plugins.flutter.io/camera');
      final messenger = tester.binding.defaultBinaryMessenger
        ..setMockMethodCallHandler(
          channel,
          (call) async => call.method == 'availableCameras' ? [] : null,
        );
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(390, 780);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        themed(
          Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => const CameraFrame(instruction: 'Smile'),
                ),
              ),
              child: const Text('mở'),
            ),
          ),
          dark: dark,
        ),
      );
      await tester.tap(find.text('mở'));
      await tester.pumpAndSettle();
      final ground = tester
          .widget<Scaffold>(find.byType(Scaffold).last)
          .backgroundColor!;
      Color ink(Finder of) => tester
          .renderObject<RenderParagraph>(
            find.descendant(of: of, matching: find.byType(RichText)).first,
          )
          .text
          .style!
          .color!;
      for (final words in ['Khung ngắm', 'Bật đường căn', 'Hẹn giờ 3 giây']) {
        expect(
          _contrast(ink(find.text(words)), ground),
          greaterThan(4.5),
          reason: words,
        );
      }
      for (final icon in [
        find.byType(BackButtonIcon),
        find.byIcon(Icons.emoji_people_outlined),
      ]) {
        expect(_contrast(ink(icon), ground), greaterThan(4.5));
      }
      final bars = tester
          .widgetList<AnnotatedRegion<SystemUiOverlayStyle>>(
            find.descendant(
              of: find.byType(CameraFrame),
              matching: find.byWidgetPredicate(
                (w) => w is AnnotatedRegion<SystemUiOverlayStyle>,
              ),
            ),
          )
          .map((region) => region.value.statusBarIconBrightness);
      expect(bars, everyElement(Brightness.light));
      expect(bars, isNotEmpty);
      await shot(tester, 'camera-${dark ? 'dark' : 'light'}');
    });
  }
}
