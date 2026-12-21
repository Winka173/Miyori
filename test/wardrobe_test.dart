import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miyori/ui/chibi_anchors.dart';
import 'package:miyori/ui/design.dart';
import 'package:miyori/ui/wardrobe.dart';
import 'package:miyori/ui/wardrobe_data.dart';
import 'package:miyori/ui/wardrobe_editor.dart';

const _dir = 'assets/illustrations/keobong';

Widget _host(Widget child) => MaterialApp(
  home: Scaffold(body: SingleChildScrollView(child: child)),
);

Iterable<String> _assets(WidgetTester tester) => tester
    .widgetList<Image>(find.byType(Image))
    .map((image) => image.image)
    .map(
      (provider) => switch (provider) {
        ResizeImage(:final AssetImage imageProvider) => imageProvider.assetName,
        AssetImage(:final assetName) => assetName,
        _ => '',
      },
    );

void main() {
  test('avatar maps resolve wardrobe choices and ignore unknown ids', () {
    const config = {
      'costume': 'hoodie',
      'pattern': 'hearts',
      'patternInk': 99,
      'wearHead': 'beanie',
      'wearFace': 'roundglasses',
      'wearNeck': 'not-a-scarf',
      // The vector portrait stores an int face shape under `face`.
      'face': 2,
    };
    expect(costumeOf(config)?.id, 'hoodie');
    expect(patternOf(config), 'hearts');
    expect(patternInkOf(config), patternInks.last.$2);
    expect(wearOf(config, WearSlot.head)?.id, 'beanie');
    expect(wearOf(config, WearSlot.face)?.id, 'roundglasses');
    expect(wearOf(config, WearSlot.neck), isNull);
    expect(patternOf(const {'pattern': 'tartan'}), 'none');
    expect(costumeOf(const {'costume': 'spacesuit'}), isNull);
    // The first five outfit colours keep the original avatar choices.
    expect(Chibi.outfits.take(5), [
      const Color(0xffc9b6f2),
      const Color(0xffffc9a8),
      const Color(0xffbfe3b6),
      const Color(0xffa9d3f5),
      const Color(0xfff7b7c3),
    ]);
  });

  test('every wardrobe item and animation frame has art and anchors', () {
    final ids = <String>{};
    for (final wear in wears) {
      expect(ids.add(wear.id), isTrue, reason: 'duplicate ${wear.id}');
      expect(File(wear.asset).existsSync(), isTrue, reason: wear.asset);
      expect(wearAspects[wear.id], isNotNull, reason: wear.id);
    }
    expect(wears.length, greaterThanOrEqualTo(45));
    for (final who in ['an', 'minh']) {
      final frames = ['', '-2'];
      for (final frame in Chibi.tiltFrames.toSet()) {
        final path = '$_dir/chibi-$who-head-tilt-$frame';
        expect(chibiAnchors['$who-head-tilt-$frame'], isNotNull);
        for (final suffix in ['', '-skin', '-outfit']) {
          expect(File('$path$suffix.webp').existsSync(), isTrue);
        }
      }
      final sprites = [
        for (final pose in ['stand', 'wave', 'cheer', 'camera', 'heart'])
          for (final f in frames) '$who-$pose$f',
        for (final mood in ['smile', 'happy', 'love'])
          for (final f in frames) '$who-bust-$mood$f',
        for (final mood in ['wink', 'sleep', 'cry']) '$who-bust-$mood',
        for (final costume in costumes) ...[
          for (final f in frames) '$who-${costume.id}-stand$f',
          for (final mood in ['smile', 'sleep', 'happy', 'love'])
            '$who-${costume.id}-bust-$mood',
        ],
      ];
      for (final sprite in sprites) {
        expect(
          File('$_dir/chibi-$sprite.webp').existsSync(),
          isTrue,
          reason: sprite,
        );
        expect(
          File('$_dir/chibi-$sprite-skin.webp').existsSync(),
          isTrue,
          reason: '$sprite skin mask',
        );
        expect(chibiAnchors[sprite], isNotNull, reason: '$sprite anchor');
      }
    }
  });

  testWidgets('a dressed chibi layers outfit pattern and accessories', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        Column(
          children: [
            Chibi(
              config: const {
                'skin': 4,
                'clothes': 7,
                'pattern': 'hearts',
                'wearHead': 'beanie',
                'wearFace': 'roundglasses',
                'wearNeck': 'scarf',
              },
              full: true,
              tiltFrame: 3,
            ),
            const Chibi(
              config: {'costume': 'hoodie', 'wearHead': 'crown'},
              longHair: true,
              mood: ChibiMood.love,
            ),
          ],
        ),
      ),
    );
    final assets = _assets(tester).toList();
    expect(assets, contains('$_dir/chibi-an-head-tilt-3.webp'));
    expect(assets, contains('$_dir/chibi-an-head-tilt-3-skin.webp'));
    // Colour layer and pattern layer both read the outfit mask.
    expect(
      assets.where((a) => a == '$_dir/chibi-an-head-tilt-3-outfit.webp'),
      hasLength(2),
    );
    expect(find.byType(OutfitPattern), findsOneWidget);
    for (final id in ['beanie', 'roundglasses', 'scarf', 'crown']) {
      expect(assets, contains('$_dir/wardrobe/acc-$id.webp'));
    }
    // Costumes replace the outfit (no outfit mask) and keep their face.
    expect(assets, contains('$_dir/chibi-minh-hoodie-bust-love.webp'));
    expect(
      assets.where((a) => a.contains('hoodie') && a.contains('outfit')),
      isEmpty,
    );
  });

  testWidgets('the wardrobe editor sets items and locks premium ones', (
    tester,
  ) async {
    final changes = <String, Object?>{};
    var locked = 0;
    await tester.pumpWidget(
      _host(
        WardrobeEditor(
          config: const {'pattern': 'stars'},
          premium: false,
          onLocked: () => locked++,
          onChange: (key, value) => changes[key] = value,
        ),
      ),
    );
    Future<void> tap(String label) async {
      final target = find.bySemanticsLabel(label).first;
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
    }

    await tap('Beanie');
    expect(changes['wearHead'], 'beanie');
    await tap('Plain');
    expect(changes.containsKey('pattern'), isTrue);
    expect(changes['pattern'], isNull);
    await tap('Navy');
    expect(changes['clothes'], 16);
    await tap('Santa hat, Premium');
    expect(locked, 1);
    expect(changes.containsValue('santa'), isFalse);
  });
}
