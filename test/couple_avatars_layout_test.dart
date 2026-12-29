import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miyori/core/model.dart';
import 'package:miyori/core/storage.dart';
import 'package:miyori/main.dart';
import 'package:miyori/ui/design.dart';
import 'package:miyori/ui/home.dart';
import 'package:miyori/ui/world_views.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();

  for (final width in [320.0, 360.0, 412.0]) {
    testWidgets('Both chibis fit side by side at $width dp', (tester) async {
      tester.view.physicalSize = Size(width, 740);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final world = (await tester.runAsync(() async {
        final dir = await Directory.systemTemp.createTemp('miyori-avatars');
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
        await world.localSpace('An', 'Minh', DateTime(2024, 2, 14));
        return world;
      }))!;
      await tester.pumpWidget(Miyori(world: world, platform: false));
      await tester.pumpAndSettle();
      Navigator.of(tester.element(find.byType(Home)))
          .push(MaterialPageRoute<void>(builder: (_) => const Avatars()));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final panel = tester.getRect(find.byType(Panel).hitTestable().first);
      final chibis = find.descendant(
        of: find.byType(Avatars),
        matching: find.byType(LivelyChibi),
      );
      expect(chibis, findsNWidgets(2));
      final left = tester.getRect(chibis.first);
      final right = tester.getRect(chibis.last);
      expect(left.left, greaterThanOrEqualTo(panel.left));
      expect(right.right, lessThanOrEqualTo(panel.right));
      expect(left.right, lessThanOrEqualTo(right.left + .01));
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
