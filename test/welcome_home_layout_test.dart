import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miyori/core/model.dart';
import 'package:miyori/core/storage.dart';
import 'package:miyori/main.dart';
import 'package:miyori/ui/connect.dart';
import 'package:miyori/ui/design.dart';
import 'package:miyori/ui/home.dart';
import 'package:miyori/ui/love_gestures.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();

  Future<World> openWorld(WidgetTester tester) async {
    return (await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('miyori-r11-layout');
      final vault = await Vault.open(
        databaseFactoryFfi,
        dir.path,
        SecretKey(newKey()),
      );
      final world = World(vault);
      addTearDown(() async {
        world.dispose();
        await vault.db.close();
        await dir.delete(recursive: true);
      });
      await world.initialize(tick: false);
      return world;
    }))!;
  }

  testWidgets('Welcome shows a usable language picker at 2x text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final world = await openWorld(tester);

    await tester.runAsync(() async {
      await tester.pumpWidget(Miyori(world: world, platform: false));
      // Wait for the vault read queued by Welcome's draft restoration.
      await world.vault.setting('draft/onboarding', <String, dynamic>{});
    });
    await tester.pumpAndSettle();
    final picker = find.byType(LanguagePicker);
    final scroll = find
        .ancestor(of: picker, matching: find.byType(Scrollable))
        .first;
    final viewport = tester.getRect(scroll);
    expect(picker.hitTestable(), findsOneWidget);
    expect(tester.getRect(picker).top, lessThan(viewport.top + 150));
    expect(tester.getRect(picker).bottom, lessThan(viewport.bottom));
    await tester.tap(picker);
    await tester.pumpAndSettle();
    expect(find.text('Ti\u1ebfng Vi\u1ec7t').hitTestable(), findsWidgets);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(tester.takeException(), isNull);
  });

  testWidgets('Landscape Home keeps chibis and their puffs below the date', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(2560, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final world = await openWorld(tester);
    await tester.runAsync(() async {
      await world.localSpace('Minh', 'Lan', DateTime(2024, 2, 14));
      await world.setting('language', 'en');
    });

    await tester.pumpWidget(Miyori(world: world, platform: false));
    await tester.pumpAndSettle();
    final home = tester.element(find.byType(Home));
    final date = find.text(
      MaterialLocalizations.of(home).formatFullDate(DateTime.now()),
    );
    final avatars = find.descendant(
      of: find.byType(LoveTap),
      matching: find.byType(LivelyChibi),
    );
    expect(avatars, findsNWidgets(2));
    final dateBottom = tester.getBottomLeft(date).dy;
    for (final avatar in avatars.evaluate()) {
      final finder = find.byWidget(avatar.widget);
      final bounds = tester.getRect(finder);
      // The sleep puff can rise 40% of the bust width above the sprite.
      expect(bounds.top - bounds.width * .4, greaterThan(dateBottom));
      expect(
        find.descendant(of: finder, matching: find.byType(RepaintBoundary)),
        findsWidgets,
      );
    }
    await tester.pumpWidget(const SizedBox.shrink());
    expect(tester.takeException(), isNull);
  });
}
