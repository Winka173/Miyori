import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miyori/core/device.dart';
import 'package:miyori/core/model.dart';
import 'package:miyori/core/storage.dart';
import 'package:miyori/ui/couple_journal.dart';
import 'package:miyori/ui/design.dart';
import 'package:miyori/ui/platform_settings.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/screen.dart';

Future<World> _world() async {
  final root = await Directory.systemTemp.createTemp('miyori-widgets-');
  final vault = await Vault.open(
    databaseFactoryFfi,
    '${root.path}/a',
    SecretKey(newKey()),
  );
  final world = World(vault);
  addTearDown(() async {
    world.dispose();
    await vault.db.close();
    await root.delete(recursive: true);
  });
  await world.initialize(tick: false);
  await world.localSpace('Tùng', 'Linh', DateTime(2024));
  return world;
}

Future<void> _work(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 25)),
    );
    await tester.pump(const Duration(milliseconds: 50));
  }
  await tester.pump(const Duration(seconds: 1));
}

Future<World> _open(
  WidgetTester tester,
  Widget view, {
  double width = 390,
  double text = 1,
}) async {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = Size(width, 844);
  addTearDown(tester.view.reset);
  final world = (await tester.runAsync(_world))!;
  await tester.pumpWidget(
    WorldScope(
      world: world,
      child: themed(view, text: text),
    ),
  );
  await _work(tester);
  return world;
}

void main() {
  sqfliteFfiInit();
  setUpAll(loadAppFonts);

  testWidgets('a widget without data leads to the button that turns it on', (
    tester,
  ) async {
    final world = await _open(tester, const WidgetSettings());
    await shot(tester, 'studio-off');
    // On the first screen, no scrolling.
    await tester.tap(find.text('Bật dữ liệu widget').hitTestable());
    await _work(tester);
    expect(world.preferences['widget'], isTrue);
    expect(find.text('Bật dữ liệu widget'), findsNothing);
    await shot(tester, 'studio-on');
  });

  testWidgets('adding the first widget offers to turn its data on', (
    tester,
  ) async {
    final pinned = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      DeviceServices.widgetChannel,
      (call) async {
        pinned.add((call.arguments as Map)['section']);
        return true;
      },
    );
    final world = await _open(tester, const WidgetSettings());
    final add = find.byIcon(Icons.add_to_home_screen).first;

    // Backing out adds nothing; "Not now" still adds the widget.
    await tester.tap(add);
    await _work(tester);
    await shot(tester, 'studio-ask');
    await tester.tapAt(const Offset(5, 5));
    await _work(tester);
    expect(pinned, isEmpty);
    await tester.tap(add);
    await _work(tester);
    await tester.tap(find.text('Để sau'));
    await _work(tester);
    expect(pinned, ['counter']);
    expect(world.preferences['widget'], isNot(true));

    await tester.tap(add);
    await _work(tester);
    await tester.tap(find.text('Bật'));
    await _work(tester);
    expect(pinned, ['counter', 'counter']);
    expect(world.preferences['widget'], isTrue);

    await tester.tap(add);
    await _work(tester);
    expect(pinned, hasLength(3));
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  for (final (width, text) in [(320.0, 1.0), (390.0, 1.6), (1280.0, 1.0)]) {
    testWidgets('the gallery fits at $width, text $text', (tester) async {
      await _open(tester, const WidgetSettings(), width: width, text: text);
      expect(tester.takeException(), isNull);
      await shot(tester, 'studio-$width-$text');
    });
  }

  testWidgets('a page opened from a search does not bring the keyboard back', (
    tester,
  ) async {
    await _open(tester, const CoupleJournal());
    await tester.tap(find.byType(TextField).first);
    await tester.pump();
    expect(tester.testTextInput.isVisible, isTrue);
    final context = tester.element(find.byType(CoupleJournal));
    page<void>(context, const Scaffold(body: Text('entry')));
    await _work(tester);
    Navigator.of(tester.element(find.text('entry'))).pop();
    await _work(tester);
    expect(find.text('entry'), findsNothing);
    expect(tester.testTextInput.isVisible, isFalse);
  });
}
