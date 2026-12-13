import 'dart:io';
import 'dart:ui' show Offset;

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miyori/core/cloud_touch.dart';
import 'package:miyori/core/model.dart';
import 'package:miyori/core/storage.dart';
import 'package:miyori/ui/design.dart';
import 'package:miyori/ui/thumb_kiss.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  group('touchPoint', () {
    test('reads a thumb from a broadcast message', () {
      expect(
        touchPoint({
          'event': 'touch',
          'payload': {'down': true, 'x': .25, 'y': .75},
        }),
        const Offset(.25, .75),
      );
    });

    test('a lifted thumb, junk or out-of-range values are safe', () {
      expect(touchPoint({'down': false, 'x': .5, 'y': .5}), isNull);
      expect(touchPoint({'down': true, 'x': 'a', 'y': .5}), isNull);
      expect(touchPoint({'down': true, 'x': double.nan, 'y': .5}), isNull);
      expect(touchPoint({'down': true, 'x': 4, 'y': -2}), const Offset(1, 0));
    });
  });

  testWidgets('without a paired cloud Thumb kiss explains what it needs', (
    tester,
  ) async {
    final root = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('miyori-tk-'),
    ))!;
    final world = (await tester.runAsync(() async {
      final vault = await Vault.open(
        databaseFactoryFfi,
        '${root.path}/w',
        SecretKey(newKey()),
      );
      final world = World(vault);
      await world.initialize(tick: false);
      await world.localSpace('An', 'Minh', DateTime(2024));
      return world;
    }))!;
    addTearDown(() async {
      world.dispose();
      await tester.runAsync(() async {
        await world.vault.db.close();
        await root.delete(recursive: true);
      });
    });
    await tester.pumpWidget(
      WorldScope(
        world: world,
        child: MaterialApp(
          theme: miyoriTheme(Brightness.light),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: child!,
          ),
          home: const ThumbKissPage(),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Thumb kiss needs your partner'), findsOneWidget);
  });
}
