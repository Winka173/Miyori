// The first run as a Windows window shows it, every page and step at rest:
// SHOTS_DIR=<dir> [LOCALE=vi] flutter test --no-pub tool/pc_welcome_test.dart
import 'dart:io';
import 'dart:ui' as ui;

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miyori/core/model.dart';
import 'package:miyori/core/storage.dart';
import 'package:miyori/main.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// An empty world in [language], with the app's own faces.
Future<World> openPcWorld(WidgetTester tester, String language) async =>
    (await tester.runAsync(() async {
      for (final (family, files) in const [
        ('MaterialIcons', ['MaterialIcons-Regular.otf']),
        ('Baloo2', ['Baloo2-700.ttf', 'Baloo2-800.ttf']),
        ('Nunito', ['Nunito-600.ttf', 'Nunito-800.ttf', 'Nunito-900.ttf']),
      ]) {
        final loader = FontLoader(family);
        for (final f in files) {
          loader.addFont(
            rootBundle.load(f.endsWith('otf') ? 'fonts/$f' : 'assets/fonts/$f'),
          );
        }
        await loader.load();
      }
      final temp = await Directory.systemTemp.createTemp('miyori-pc');
      final vault = await Vault.open(
        databaseFactoryFfi,
        temp.path,
        SecretKey(newKey()),
      );
      final world = World(vault);
      addTearDown(() async {
        world.dispose();
        await vault.db.close();
        await temp.delete(recursive: true);
      });
      await world.initialize(tick: false);
      await world.setting('language', language);
      return world;
    }))!;

void main() {
  sqfliteFfiInit();
  final env = Platform.environment;
  final dir = env['SHOTS_DIR'] ?? 'build/pc-welcome';

  Future<void> shoot(WidgetTester t, String name) async {
    for (var i = 0; i < 6; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 60)),
      );
      await t.pump(const Duration(milliseconds: 100));
    }
    final error = t.takeException();
    if (error != null) stdout.writeln('PC-ERROR $name $error');
    await t.runAsync(() async {
      final layer = t.binding.renderViews.first.debugLayer! as OffsetLayer;
      final image = await layer.toImage(Offset.zero & t.view.physicalSize);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      Directory(dir).createSync(recursive: true);
      File('$dir/$name.png').writeAsBytesSync(data!.buffer.asUint8List());
      image.dispose();
    });
  }

  testWidgets('pc welcome', timeout: const Timeout(Duration(minutes: 8)), (
    t,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    t.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    try {
      for (final size in const [
        Size(800, 600),
        Size(1280, 720),
        Size(1920, 1080),
        Size(520, 720),
      ]) {
        t.view.physicalSize = size;
        final world = await openPcWorld(t, env['LOCALE'] ?? 'en');
        final wide = size.width.toInt();
        await t.runAsync(
          () => t.pumpWidget(Miyori(world: world, platform: false)),
        );
        for (var i = 0; i < 8; i++) {
          await shoot(t, '$wide-$i-rest');
          await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
          await t.pump();
        }
        await t.runAsync(() => t.pumpWidget(const SizedBox()));
        for (var step = 1; step < 5; step++) {
          await t.runAsync(() async {
            await world.writeDraft('draft/onboarding', world.me, {
              'step': step,
              'name': 'Lan',
              'partner': step > 2 ? 'Minh' : '',
              'look': <String, dynamic>{},
            });
            await t.pumpWidget(Miyori(world: world, platform: false));
            await world.vault.setting('draft/onboarding', <String, dynamic>{});
          });
          await shoot(t, '$wide-setup$step-mid');
          await t.runAsync(() => t.pumpWidget(const SizedBox()));
        }
      }
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}
