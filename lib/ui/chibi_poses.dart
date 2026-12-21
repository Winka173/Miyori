import 'package:flutter/services.dart';

/// Mochi eats when fed.
enum MochiMotion {
  eat(4, 180);

  const MochiMotion(this.frames, this.milliseconds);
  final int frames;
  final int milliseconds;

  String path(int frame) =>
      'assets/illustrations/keobong/pet/pet-$name-$frame.webp';

  bool availableIn(Set<String> assets) =>
      List.generate(frames, path).every(assets.contains);
}

abstract final class ChibiPoses {
  static final _manifests = Expando<Future<Set<String>>>();
  static Future<Set<String>> assets(AssetBundle bundle) =>
      _manifests[bundle] ??= AssetManifest.loadFromAssetBundle(bundle)
          .then((manifest) => manifest.listAssets().toSet());
}
