import 'package:flutter/services.dart';

import 'chibi_anchors.dart';

/// Frames use the wardrobe's 600 × 850 canvas. Standing and traveling art
/// register to row 830 (An) or 831 (Minh). Sit aligns at the seat, and peek
/// aligns at the fingers with the clothes outside the crop.
enum ChibiMotion {
  walk(ChibiPoses.walk),
  sit(['sit-1', 'sit-2']),
  wave(['wave-1', 'wave-2']),
  peek(['peek-1', 'peek-2']),
  nap(['nap']),
  carry(['carry-1', 'carry-2']),
  run(['run-1', 'run-2', 'run-3', 'run-4', 'run-5', 'run-6']),
  jogHeart(['jog-heart-1', 'jog-heart-2', 'jog-heart-3', 'jog-heart-4']),
  skipHop(['skip-hop-1', 'skip-hop-2', 'skip-hop-3', 'skip-hop-4']),
  tiptoe(['tiptoe-1', 'tiptoe-2', 'tiptoe-3', 'tiptoe-4']),
  trip(['trip-1', 'trip-2', 'trip-3', 'trip-4']),
  climb(['climb-1', 'climb-2', 'climb-3', 'climb-4']),
  hang(['hang-1', 'hang-2']),
  slide(['slide-1', 'slide-2', 'slide-3']),
  jumpLand(['jump-land-1', 'jump-land-2', 'jump-land-3', 'jump-land-4']),
  brake(['brake-1', 'brake-2']),
  backWalk(['back-walk-1', 'back-walk-2', 'back-walk-3', 'back-walk-4']),
  frontWalk(['front-walk-1', 'front-walk-2', 'front-walk-3', 'front-walk-4']),
  turn(['turn-1', 'turn-2', 'turn-3', 'turn-4']),
  stretchYawn([
    'stretch-yawn-1',
    'stretch-yawn-2',
    'stretch-yawn-3',
    'stretch-yawn-4',
  ]),
  sitUpward(['sit-upward-1', 'sit-upward-2']),
  sitKnees(['sit-knees-1', 'sit-knees-2']),
  heartHands(['heart-hands-1', 'heart-hands-2']),
  blowKiss(['blow-kiss-1', 'blow-kiss-2', 'blow-kiss-3']),
  catchHeart(['catch-heart-1', 'catch-heart-2', 'catch-heart-3']),
  tabPeekLeft(['tab-peek-left-1', 'tab-peek-left-2', 'tab-peek-left-3']),
  tabPeekRight(['tab-peek-right-1', 'tab-peek-right-2', 'tab-peek-right-3']),
  walkSide.painted('walk-side', 12),
  paintedTurn.painted('turn', 7),
  jump.painted('jump', 14),
  leanLeft.painted('lean-left', 9),
  leanRight.painted('lean-right', 9),
  headTilt.painted('head-tilt', 9),
  settle.painted('settle', 6);

  const ChibiMotion(this._frames) : _stem = null, _count = 0;
  const ChibiMotion.painted(this._stem, this._count) : _frames = const [];
  final List<String> _frames;
  final String? _stem;
  final int _count;

  bool get isPaintedBase => _stem != null;
  int get frameCount => isPaintedBase ? _count : _frames.length;
  String frameName(int index) =>
      isPaintedBase ? '$_stem-${index + 1}' : _frames[index];
  List<String> get frames =>
      isPaintedBase ? List.generate(frameCount, frameName) : _frames;

  /// The first five turn drawings cover front to right profile.
  static const profile = 4;

  String sprite(String character, String outfit, int frame) {
    final pose = frameName(frame);
    return isPaintedBase
        ? 'assets/illustrations/keobong/chibi-$character-$pose'
        : ChibiPoses.sprite(character, outfit, pose);
  }

  bool get tabPeek => this == tabPeekLeft || this == tabPeekRight;
  bool get dangling => this == sit || this == sitUpward;

  int step(int profileFrame) => frames.length == 2
      ? profileFrame % 3 ~/ 2
      : profileFrame * frames.length ~/ ChibiPoses.walk.length;
}

/// Mochi's two finite animations, registered at the pet canvas floor (392).
enum MochiMotion {
  walk(6, 105),
  eat(4, 180);

  const MochiMotion(this.frames, this.milliseconds);
  final int frames;
  final int milliseconds;

  String path(int frame) =>
      'assets/illustrations/keobong/pet/pet-$name-$frame.webp';

  bool availableIn(Set<String> assets) =>
      List.generate(frames, path).every(assets.contains);
}

/// An and Minh share a 900 × 850 canvas and floor at row 842, with each
/// character's skin and outfit masks on that same canvas.
enum ChibiPairMotion {
  holdHands('hold-hands', 2),
  hugFront('hug-front', 3);

  const ChibiPairMotion(this.pose, this.frames);
  final String pose;
  final int frames;

  static const layers = [
    '',
    '-an-skin',
    '-minh-skin',
    '-an-outfit',
    '-minh-outfit',
  ];

  String path(String outfit, int frame, [String suffix = '']) =>
      'assets/illustrations/keobong/duo/duo-$outfit-$pose-${frame + 1}$suffix.webp';

  bool availableIn(Set<String> assets, String outfit) {
    for (var i = 0; i < frames; i++) {
      if (!layers.every((suffix) => assets.contains(path(outfit, i, suffix)))) {
        return false;
      }
    }
    return true;
  }
}

/// Outfit-independent painted heads on a transparent 512 × 512 canvas.
/// Callers keep their current pose if the expression or its skin mask is absent.
enum ChibiExpression {
  sad,
  angry,
  surprised,
  shy,
  wink,
  laugh,
  cry,
  sleepy,
  thinking,
  blinkOpen('blink-1'),
  blinkHalf('blink-2'),
  blinkClosed('blink-3');

  const ChibiExpression([this.fileName]);
  final String? fileName;

  String path(String character, {bool skin = false}) =>
      'assets/illustrations/keobong/expression-$character-${fileName ?? name}${skin ? '-skin' : ''}.webp';

  bool availableIn(Set<String> assets, String character) =>
      assets.contains(path(character)) &&
      assets.contains(path(character, skin: true));
}

/// Painted effects and props on transparent 256 × 256 canvases.
enum ChibiProp {
  heartSmall('heart-small'),
  heartMedium('heart-medium'),
  heartLarge('heart-large'),
  sparkle('sparkle'),
  star('star'),
  sweatDrop('sweat-drop'),
  angerVein('anger-vein'),
  musicNote('music-note'),
  dustPuff('dust-puff'),
  footprints('footprints'),
  speechBubble('speech-bubble'),
  thoughtBubble('thought-bubble'),
  balloon('balloon'),
  blanket('blanket'),
  pillow('pillow'),
  letter('letter');

  const ChibiProp(this.fileName);
  final String fileName;

  String get path => 'assets/illustrations/keobong/prop-$fileName.webp';
}

/// Drawn motion sprites, with the same three WebP layers as standing art.
abstract final class ChibiPoses {
  static const coreOutfits = {'default', 'tee', 'couple', 'hoodie'};
  static const outfits = {
    ...coreOutfits,
    'denim',
    'stripes',
    'flannel',
    'polo',
    'sweats',
    'summer',
    'street',
    'bomber',
  };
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
      hasMotion(assets, character, outfit, ChibiMotion.walk);

  static bool hasMotion(
    Set<String> assets,
    String character,
    String outfit,
    ChibiMotion motion,
  ) {
    if (motion.isPaintedBase && outfit != 'default') return false;
    for (var i = 0; i < motion.frameCount; i++) {
      final path = motion.sprite(character, outfit, i);
      final key = path.split('/').last.substring('chibi-'.length);
      if (!chibiAnchors.containsKey(key) ||
          !assets.contains('$path.webp') ||
          !assets.contains('$path-skin.webp') ||
          !assets.contains('$path-outfit.webp')) {
        return false;
      }
    }
    return true;
  }
}
