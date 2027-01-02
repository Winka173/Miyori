import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/domain.dart' show Json;
import 'keobong.dart';
import 'motion.dart' show flyHearts;
import 'puppet.dart';

/// Scenes drawn with both chibis in one picture (assets/illustrations/
/// keobong/duo, 900x850, up to four drawings each). The first is the make-up hug.
const duoScenes = [
  'hug',
  'piggyback',
  'hands',
  'umbrella',
  'cheekkiss',
  'backtoback',
  'headpat',
  'highfive',
  'boba',
  'blanket',
  'selfie',
  'dance',
  'plane',
  'fort',
];

/// Today's scene, the same on both phones: one of the everyday scenes (the
/// hug is kept for making up).
String duoOfDay(DateTime day) {
  final days = DateTime.utc(
    day.year,
    day.month,
    day.day,
  ).difference(DateTime.utc(2026)).inDays;
  return duoScenes[1 + days % (duoScenes.length - 1)];
}

/// The duo art shows one short-haired and one long-haired chibi, short hair
/// on the left. Null when [left] and [right] are not such a pair (the art
/// would show someone else); true when the picture must be mirrored so each
/// stands on their own side.
bool? duoFlip(Json? left, Json? right) {
  final a = Chibi.of(left).longHair;
  final b = Chibi.of(right, partner: true).longHair;
  if (a == b) return null;
  return a;
}

/// The painted pair, rocking together in place. Now and then, and when they
/// are touched, the second drawing of the scene plays.
class DuoScene extends StatefulWidget {
  const DuoScene(this.scene, {super.key, this.height = 130, this.flip = false});
  final String scene;
  final double height;
  final bool flip;

  /// Scenes whose second drawing keeps both of them on the ground.
  static const second = {
    'dance',
    'headpat',
    'piggyback',
    'selfie',
    'umbrella',
    'cheekkiss',
    'boba',
  };

  static String frame(String scene, int i) =>
      'assets/illustrations/keobong/duo/duo-$scene${i == 0 ? '' : '-$i'}.webp';

  @override
  State<DuoScene> createState() => _DuoSceneState();
}

class _DuoSceneState extends State<DuoScene> {
  int _pokes = 0;
  ValueNotifier<int>? _joy;
  Timer? _beat;
  int _step = 0;

  bool get _acts =>
      KeoBong.loops &&
      DuoScene.second.contains(widget.scene) &&
      !KeoBong.still(context) &&
      TickerMode.valuesOf(context).enabled;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _beat?.cancel();
    _step = 0;
    if (_acts) {
      precacheImage(_art(1), context, onError: (_, _) {});
      _wait();
    }
    final joy = ChibiCouple.joyOf(context);
    if (joy == _joy) return;
    _joy?.removeListener(_cheer);
    _joy = joy?..addListener(_cheer);
  }

  ImageProvider _art(int step) => ResizeImage.resizeIfNeeded(
    Chibi.decodeWidth(context, widget.height * 900 / 850),
    null,
    AssetImage(DuoScene.frame(widget.scene, step)),
  );

  void _wait() => _beat = Timer(const Duration(milliseconds: 2400), () {
    if (!mounted) return;
    ChibiDoze.dozing.value ? _wait() : _play(4);
  });

  /// Swaps the two drawings [beats] times and ends on the first.
  void _play(int beats) {
    _beat?.cancel();
    _beat = Timer.periodic(const Duration(milliseconds: 420), (timer) {
      if (!mounted) return;
      beats--;
      setState(() => _step = beats.isOdd ? 1 : 0);
      if (beats > 0) return;
      timer.cancel();
      _wait();
    });
  }

  @override
  void dispose() {
    _beat?.cancel();
    _joy?.removeListener(_cheer);
    super.dispose();
  }

  /// Mochi is being petted beside them.
  void _cheer() {
    setState(() => _pokes++);
    if (_acts) _play(6);
  }

  void _touch() {
    _cheer();
    final box = context.findRenderObject();
    if (box is RenderBox && box.hasSize) {
      flyHearts(
        context,
        from: box.localToGlobal(box.size.topCenter(const Offset(0, 24))),
        count: 4,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final DuoScene(:height, :flip) = widget;
    return SizedBox(
      width: height * 900 / 850,
      height: height,
      child: GestureDetector(
        onTap: _touch,
        child: Transform.flip(
          flipX: flip,
          child: LivingArt(
            size: Size(height * 900 / 850, height),
            face: const Offset(.5, .38),
            faceWidth: 1,
            chin: .62,
            depth: 1.6,
            rock: 1,
            poke: _pokes,
            child: Image(
              image: _art(_step),
              gaplessPlayback: true,
              fit: BoxFit.contain,
              errorBuilder: (_, _, _) => const SizedBox.shrink(),
            ),
          ),
        ),
      ),
    );
  }
}
