import 'dart:io';
import 'dart:ui' show Color;

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as im;
import 'package:miyori/core/composition.dart';
import 'package:miyori/core/domain.dart';
import 'package:miyori/core/model.dart';
import 'package:miyori/core/premium.dart';
import 'package:miyori/core/print_layers.dart';
import 'package:miyori/core/storage.dart';
import 'package:miyori/ui/daily_question.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  test('print rendering applies framing only to the selected shot', () async {
    final folder = await Directory.systemTemp.createTemp('miyori-framing');
    addTearDown(() => folder.delete(recursive: true));
    final image = im.Image(width: 40, height: 40);
    for (var y = 0; y < 40; y++) {
      for (var x = 0; x < 40; x++) {
        image.setPixelRgb(x, y, x < 20 ? 255 : 0, x < 20 ? 0 : 255, 0);
      }
    }
    final file = await File('${folder.path}/shot.png')
        .writeAsBytes(im.encodePng(image));
    final first = const PrintFrameEdit(zoom: 3, x: 1, flip: true);
    final restored = PrintFrameEdit.fromJson(first.toJson());
    expect(restored.toJson(), first.toJson());
    final bitmap = im.decodePng(
      await composePrint(
        [file, file],
        PrintStyle(
          templates.firstWhere((e) => e.layout == PrintLayout.grid),
          frames: {0: restored},
        ),
        width: 600,
      ),
    )!;
    expect(bitmap.getPixel(58, 150).g, greaterThan(240));
    expect(bitmap.getPixel(338, 150).r, greaterThan(240));
  });

  test('layer order and color survive serialization and PNG export', () async {
    final folder = await Directory.systemTemp.createTemp('miyori-layers');
    addTearDown(() => folder.delete(recursive: true));
    final file = await File('${folder.path}/frame.png')
        .writeAsBytes(im.encodePng(im.Image(width: 24, height: 24)));
    final layers = PrintLayer.read([
      const PrintLayer(
        'Miyori',
        color: Color(0xff0000ff),
        shadow: false,
      ).toJson(),
      const PrintLayer(
        'Miyori',
        color: Color(0xffff0000),
        locked: true,
        shadow: false,
      ).toJson(),
    ]);
    expect(layers.last.locked, isTrue);
    // Painted stickers keep their glyph for older readers; unknown art ids
    // are dropped so only the glyph prints.
    final stickers = PrintLayer.read([
      const PrintLayer('♡', art: 'heart').toJson(),
      {...const PrintLayer('✿').toJson(), 'art': 'not-a-sticker'},
    ]);
    expect(stickers.first.art, 'heart');
    expect(stickers.first.text, '♡');
    expect(stickers.first.copyWith(x: .2).art, 'heart');
    expect(stickers.last.art, isNull);
    final template = templates.firstWhere((e) => e.layout == PrintLayout.split);
    final image = im.decodePng(
      await composePrint(
        [file, file],
        PrintStyle(template, layers: layers),
        width: 600,
      ),
    )!;
    final opaqueRed = image.where((p) => p.r > 240 && p.g < 12 && p.b < 12);
    final opaqueBlue = image.where((p) => p.r < 12 && p.g < 12 && p.b > 240);
    expect(opaqueRed.length, greaterThan(50));
    expect(opaqueBlue.length, isZero);
  });
  test('calendar arithmetic honors leap days, end-of-month dates and anniversaries', () {
    final leap = Together(DateTime(2020, 2, 29), DateTime(2025, 2, 28));
    expect(leap.countdown, 0);
    expect(
      Together(DateTime(2026, 12, 7), DateTime(2026, 12, 7)).countdown,
      365,
    );
    expect(leap.calendarAge, (years: 5, months: 0, days: 0));
    expect(Together(DateTime(2025, 1, 31), DateTime(2025, 2, 28)).calendarAge, (
      years: 0,
      months: 1,
      days: 0,
    ));
    expect(
      occurrences(
        DateTime(2025, 1, 31),
        'Monthly',
        DateTime(2025, 2),
        DateTime(2025, 4, 30),
      ),
      [
        DateTime.utc(2025, 2, 28),
        DateTime.utc(2025, 3, 31),
        DateTime.utc(2025, 4, 30),
      ],
    );
    expect(distanceKm(0, 0, 0, 1), closeTo(111.2, .1));
  });

  test(
    'the daily question uses the same civil UTC date across device offsets',
    () {
      final west = DateTime.parse('2026-12-06T19:30:00-05:00');
      final east = DateTime.parse('2026-12-07T07:30:00+07:00');
      expect(questionDay(west), '2026-12-07');
      expect(questionFor(questionDay(west)), questionFor(questionDay(east)));
      expect(questionFor('2026-12-07'), isNot(questionFor('2026-12-08')));
    },
  );

  test('remote booth gates phase advancement by role and prevents terminal transitions', () {
    expect(
      SessionPhase.waiting.allows(SessionPhase.joined, isHost: true),
      false,
    );
    expect(
      SessionPhase.waiting.allows(SessionPhase.joined, isHost: false),
      true,
    );
    expect(
      SessionPhase.firstCapturing.allows(
        SessionPhase.firstSubmitted,
        isHost: true,
      ),
      true,
    );
    expect(
      SessionPhase.firstSubmitted.allows(
        SessionPhase.secondCapturing,
        isHost: true,
      ),
      false,
    );
    expect(
      SessionPhase.firstSubmitted.allows(
        SessionPhase.secondCapturing,
        isHost: false,
      ),
      true,
    );
    expect(
      SessionPhase.completed.allows(SessionPhase.expired, isHost: true),
      false,
    );
  });

  test('a build without billing configuration has no premium access', () async {
    final premium = Premium();
    await premium.initialize();
    expect(premium.ready, false);
    expect(premium.active, false);
    await premium.restore();
    expect(premium.active, false);
    premium.dispose();
  });

  test(
    'encrypted persistence, original media, thumbnail, archive and restore',
    () async {
      final root = await Directory.systemTemp.createTemp('miyori-test');
      addTearDown(() => root.delete(recursive: true));
      final key = SecretKey(newKey());
      var vault = await Vault.open(databaseFactoryFfi, root.path, key);
      var world = World(vault);
      await world.initialize(tick: false);
      await world.localSpace('Ari', 'June', DateTime(2020, 2, 29));
      final original = File('${root.path}/original.png');
      final pixels = im.Image(width: 32, height: 24);
      im.fill(pixels, color: im.ColorRgb8(230, 70, 60));
      await original.writeAsBytes(im.encodePng(pixels));
      final attachment = await vault.importFile(original.path);
      expect(await vault.thumbnail(attachment).exists(), true);
      expect(
        await vault.file(attachment).readAsBytes(),
        await original.readAsBytes(),
      );
      final record = await world.save('memory', {
        'title': 'A secret caption',
        'media': [attachment],
      }, personal: true);
      final metadata = await vault.db.query('entries');
      expect(metadata.toString(), isNot(contains('A secret caption')));
      await vault.exportSnapshot(
        await vault.readAll(),
        '${root.path}/export.zip',
      );
      world.dispose();
      await vault.db.close();
      vault = await Vault.open(databaseFactoryFfi, root.path, key);
      world = World(vault);
      await world.initialize(tick: false);
      expect(world.entry(record.id)?.title, 'A secret caption');
      expect(world.entry(record.id)?.isPrivate, true);
      final imported = await vault.readSnapshot('${root.path}/export.zip');
      expect(
        imported.singleWhere((e) => e.id == record.id).media.single,
        attachment,
      );
      final decoded = im.decodePng(
        await composePrint(
          [original, original],
          const PrintStyle(
            PrintTemplate(
              'Film',
              PrintLayout.grid,
              Color(0xfffff8ec),
              Color(0xff211b36),
            ),
            brightness: 12,
            caption: 'A keepsake',
          ),
          width: 400,
        ),
      );
      expect(decoded?.width, 400);
      expect(decoded?.height, 240);
      await world.save('memory', record.data, id: record.id, deleted: true);
      expect(world.list('memory'), isEmpty);
      expect(world.list('memory', trash: true).single.id, record.id);
      await world.save('memory', record.data, id: record.id);
      expect(world.list('memory').single.id, record.id);
      world.dispose();
      await vault.db.close();
    },
  );
}
