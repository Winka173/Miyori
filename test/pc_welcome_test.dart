import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miyori/core/model.dart';
import 'package:miyori/main.dart';
import 'package:miyori/ui/design.dart';
import 'package:miyori/ui/onboarding.dart';
import 'package:miyori/ui/pc_window.dart';
import 'package:miyori/ui/welcome_film.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../tool/pc_welcome_test.dart' show openPcWorld;

/// The first run in a PC window: the film and the four steps fit it, grow
/// with it, and go on and back from the keyboard.
void main() {
  sqfliteFfiInit();

  Future<void> on(WidgetTester t) async {
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 200));
    }
  }

  Future<void> windows(
    WidgetTester t,
    Size size,
    String language,
    Future<void> Function(World world) body, {
    TargetPlatform platform = TargetPlatform.windows,
  }) async {
    debugDefaultTargetPlatformOverride = platform;
    t.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
    t.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    try {
      final world = await openPcWorld(t, language);
      await body(world);
      expect(t.takeException(), isNull);
      await t.runAsync(() => t.pumpWidget(const SizedBox()));
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  }

  Future<void> start(WidgetTester t, World world, [int step = 0]) async {
    await t.runAsync(() async {
      await world.writeDraft('draft/onboarding', world.me, {
        'step': step,
        'name': step > 0 ? 'Lan' : '',
        'partner': step > 2 ? 'Minh' : '',
        'look': <String, dynamic>{},
      });
      await t.pumpWidget(Miyori(world: world, platform: false));
      await world.vault.setting('draft/onboarding', <String, dynamic>{});
    });
    await on(t);
  }

  final button = find.byKey(const ValueKey('film-button'));
  for (final size in const [
    Size(800, 600),
    Size(1280, 720),
    Size(1920, 1080),
    Size(520, 720),
  ]) {
    for (final language in const ['en', 'vi']) {
      testWidgets('fits ${size.width} $language', (t) async {
        await windows(t, size, language, (world) async {
          await start(t, world);
          for (var i = 0; i < 8; i++) {
            expect(t.takeException(), isNull, reason: 'page $i');
            expect(button.hitTestable(), findsOneWidget, reason: 'page $i');
            if (i < 7) await t.sendKeyEvent(LogicalKeyboardKey.enter);
            await on(t);
          }
          await t.runAsync(() => t.pumpWidget(const SizedBox()));
          for (var step = 1; step < 5; step++) {
            await start(t, world, step);
            expect(t.takeException(), isNull, reason: 'step $step');
            expect(find.byType(Welcome), findsOneWidget);
            final go = find.byType(CandyButton).last;
            expect(go.hitTestable(), findsOneWidget, reason: 'step $step');
            // Drawn larger in a large window.
            final grown = t.getRect(go).height / t.getSize(go).height;
            expect(grown, closeTo(pcGrow(size), .01));
            await t.runAsync(() => t.pumpWidget(const SizedBox()));
          }
        });
      });
    }
  }

  for (final platform in const [
    TargetPlatform.windows,
    TargetPlatform.android,
  ]) {
    testWidgets('a screen reader finds Continue on its own, $platform', (
      t,
    ) async {
      final semantics = t.ensureSemantics();
      await windows(t, const Size(800, 900), 'en', (world) async {
        await start(t, world, 1);
        final node = t.getSemantics(find.text('Continue'));
        expect(node.label, 'Continue');
        expect(node.rect.height, lessThan(200));
      }, platform: platform);
      semantics.dispose();
    });
  }

  testWidgets('goes on and back from the keyboard', (t) async {
    await windows(t, const Size(1920, 1080), 'en', (world) async {
      await start(t, world);
      // Esc goes to the last page, whose button opens the first step.
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await on(t);
      await t.pump(const Duration(seconds: 1));
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 500)),
      );
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await on(t);
      expect(find.text('What should we call you?'), findsOneWidget);
      // The name is typed where the grown field is drawn.
      await t.tap(find.byType(EditableText));
      await t.enterText(find.byType(EditableText), 'Lan');
      await t.testTextInput.receiveAction(TextInputAction.done);
      await on(t);
      expect(find.text('Make your chibi'), findsOneWidget);
      expect(find.byType(WelcomeFilm), findsNothing);
    });
  });
}
