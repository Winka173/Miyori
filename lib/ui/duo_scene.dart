import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/domain.dart' show Json;
import 'keobong.dart';

/// Scenes drawn with both chibis in one picture (assets/illustrations/
/// keobong/duo, 900x850, four drawings each). The first is the make-up hug.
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

/// Plays a duo scene's four drawings in a gentle loop; still when the
/// system asks for less motion.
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
  Timer? _timer;
  int _frame = 0;

  int get _decodeWidth => Chibi.decodeWidth(context, widget.height * 900 / 850);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final run = KeoBong.loops && !KeoBong.still(context);
    if (run && _timer == null) {
      _warm();
      _timer = Timer.periodic(const Duration(milliseconds: 260), (_) {
        if (mounted) setState(() => _frame = (_frame + 1) % 4);
      });
    } else if (!run) {
      _timer?.cancel();
      _timer = null;
      _frame = 0;
    }
  }

  void _warm() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _timer == null) return;
      for (var i = 0; i < 4; i++) {
        if (i == _frame) continue;
        unawaited(
          precacheImage(
            ResizeImage.resizeIfNeeded(
              _decodeWidth,
              null,
              AssetImage(DuoScene.frame(widget.scene, i)),
            ),
            context,
            onError: (_, _) {},
          ),
        );
      }
    });
  }

  @override
  void didUpdateWidget(DuoScene old) {
    super.didUpdateWidget(old);
    if (old.scene != widget.scene) _frame = 0;
    if (old.scene != widget.scene || old.height != widget.height) _warm();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final height = widget.height;
    return SizedBox(
      width: height * 900 / 850,
      height: height,
      child: Transform.flip(
        flipX: widget.flip,
        child: Image.asset(
          DuoScene.frame(widget.scene, _frame),
          cacheWidth: _decodeWidth,
          gaplessPlayback: true,
          fit: BoxFit.contain,
          errorBuilder: (_, _, _) => const SizedBox.shrink(),
        ),
      ),
    );
  }
}
