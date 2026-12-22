import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miyori/core/domain.dart';
import 'package:miyori/core/model.dart';
import 'package:miyori/core/storage.dart';
import 'package:miyori/core/today_mood.dart';
import 'package:miyori/ui/design.dart';
import 'package:miyori/ui/journal.dart';
import 'package:miyori/ui/strings.dart';
import 'package:miyori/ui/today_mood.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/screen.dart';

Future<World> _world(WidgetTester tester) async =>
    (await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('miyori-labels');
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
      await world.localSpace('Tùng', 'Linh', DateTime(2024));
      return world;
    }))!;

/// The size the words have on the glass, after every transform above them.
double _seen(WidgetTester tester, Finder text) {
  final paragraph = tester.renderObject<RenderParagraph>(
    find.descendant(of: text, matching: find.byType(RichText)),
  );
  final size = paragraph.textScaler.scale(paragraph.text.style!.fontSize!);
  final box =
      paragraph.localToGlobal(Offset(0, paragraph.size.height)) -
      paragraph.localToGlobal(Offset.zero);
  return size * box.dy / paragraph.size.height;
}

void main() {
  sqfliteFfiInit();
  setUpAll(loadAppFonts);

  // TUNG35-miyori-02
  for (final language in ['vi', 'en']) {
    for (final (size, text) in const [
      (Size(320, 1800), 1.0),
      (Size(360, 1800), 1.0),
      (Size(360, 2600), 2.0),
      (Size(780, 1800), 1.0),
      (Size(780, 2600), 2.0),
    ]) {
      for (final (name, moodsShown, child) in [
        ('today', todayMoods.map(moodLabel).toList(), const MoodPage()),
        ('checkin', moods, const Checkins()),
      ]) {
        testWidgets('$name moods read alike, $language, $size, text $text', (
          tester,
        ) async {
          tester.view
            ..devicePixelRatio = 1
            ..physicalSize = size;
          addTearDown(tester.view.reset);
          final world = await _world(tester);
          await tester.pumpWidget(
            WorldScope(
              world: world,
              child: themed(child, language: language, text: text),
            ),
          );
          await tester.pumpAndSettle();
          final sizes = <double>{};
          for (final mood in moodsShown) {
            final label = find.text(MiyoriStrings(language).label(mood)).first;
            sizes.add((_seen(tester, label) * 10).round() / 10);
            final paragraph = tester.renderObject<RenderParagraph>(
              find.descendant(of: label, matching: find.byType(RichText)),
            );
            expect(paragraph.didExceedMaxLines, isFalse, reason: mood);
            expect(
              paragraph.getMinIntrinsicWidth(double.infinity),
              lessThanOrEqualTo(paragraph.constraints.maxWidth),
              reason: '$mood breaks inside a word',
            );
          }
          expect(sizes, hasLength(1));
          expect(sizes.single, greaterThanOrEqualTo(11.5 * text));
          await shot(
            tester,
            'mood-$name-$language-${size.width.toInt()}-$text',
          );
        });
      }
    }
  }
}
