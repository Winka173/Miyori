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

/// The painted pair, breathing together in place.
class DuoScene extends StatefulWidget {
  const DuoScene(this.scene, {super.key, this.height = 130, this.flip = false});
  final String scene;
  final double height;
  final bool flip;

  static String frame(String scene, int i) =>
      'assets/illustrations/keobong/duo/duo-$scene${i == 0 ? '' : '-$i'}.webp';

  @override
  State<DuoScene> createState() => _DuoSceneState();
}

class _DuoSceneState extends State<DuoScene> {
  int _pokes = 0;

  void _touch() {
    setState(() => _pokes++);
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
    final DuoScene(:scene, :height, :flip) = widget;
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
            depth: 1.5,
            poke: _pokes,
            child: Image.asset(
              DuoScene.frame(scene, 0),
              cacheWidth: Chibi.decodeWidth(context, height * 900 / 850),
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
