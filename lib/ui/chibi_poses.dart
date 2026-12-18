import 'package:flutter/services.dart';

import 'chibi_anchors.dart';

/// Drawn motion sprites, with the same three WebP layers as standing art.
abstract final class ChibiPoses {
  static const outfits = {'default', 'tee', 'couple', 'hoodie'};
  static const walk = [
    'walk-1',
    'walk-2',
    'walk-3',
    'walk-4',
    'walk-5',
    'walk-6',
  ];
  static const poses = [
    ...walk,
    'sit-1',
    'sit-2',
    'wave-1',
    'wave-2',
    'peek-1',
    'peek-2',
    'nap',
    'carry-1',
    'carry-2',
  ];

  static final _manifests = Expando<Future<Set<String>>>();

  static Future<Set<String>> assets(AssetBundle bundle) =>
      _manifests[bundle] ??= AssetManifest.loadFromAssetBundle(bundle)
          .then((manifest) => manifest.listAssets().toSet());

  static String sprite(String character, String outfit, String pose) =>
      'assets/illustrations/keobong/chibi-$character-$outfit-$pose';

  /// Use a drawn cycle only when all frames have their layers and anchors.
  static bool hasWalk(Set<String> assets, String character, String outfit) =>
      walk.every((pose) {
        final path = sprite(character, outfit, pose);
        return chibiAnchors.containsKey('$character-$outfit-$pose') &&
            assets.contains('$path.webp') &&
            assets.contains('$path-skin.webp') &&
            assets.contains('$path-outfit.webp');
      });
}
