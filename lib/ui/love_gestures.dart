import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'haptics.dart';
import 'keobong.dart';
import 'motion.dart';

/// Love gestures shared across Miyori: double-tap to send a heart, hold to
/// let hearts stream out. Both stay quiet (haptics only) when the system
/// asks for reduced motion.

/// Double-tap anywhere on [child]: [onLove] runs (for example, favourite the
/// thing), then a big heart pops under the finger and little hearts fly.
/// When [onLove] returns false nothing pops.
class LoveTap extends StatefulWidget {
  const LoveTap({super.key, required this.child, this.onLove});
  final Widget child;
  final Future<bool> Function()? onLove;

  @override
  State<LoveTap> createState() => _LoveTapState();
}

class _LoveTapState extends State<LoveTap> {
  Offset? _at;

  Future<void> _love() async {
    final at = _at;
    final ok = await (widget.onLove?.call() ?? Future.value(true));
    if (!ok || !mounted) return;
    heartPop(context, at: at);
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.translucent,
    onDoubleTapDown: (details) => _at = details.globalPosition,
    onDoubleTap: _love,
    child: widget.child,
  );
}

/// Hold on [child] and hearts keep floating up from the finger, with a
/// soft tick each time, until the finger lifts.
class HoldHearts extends StatefulWidget {
  const HoldHearts({super.key, required this.child, this.onRelease});
  final Widget child;

  /// Called with how many bursts were sent while holding.
  final ValueChanged<int>? onRelease;

  @override
  State<HoldHearts> createState() => _HoldHeartsState();
}

class _HoldHeartsState extends State<HoldHearts> {
  Timer? _timer;
  Offset _at = Offset.zero;
  int _bursts = 0;

  void _start(LongPressStartDetails details) {
    _at = details.globalPosition;
    _bursts = 0;
    _burst();
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(milliseconds: 260), (_) => _burst());
  }

  void _burst() {
    if (!mounted) return;
    _bursts++;
    flyHearts(context, from: _at, count: 3 + _bursts % 3);
  }

  void _end() {
    _timer?.cancel();
    _timer = null;
    if (_bursts > 0) widget.onRelease?.call(_bursts);
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.translucent,
    onLongPressStart: _start,
    onLongPressMoveUpdate: (details) => _at = details.globalPosition,
    onLongPressEnd: (_) => _end(),
    onLongPressCancel: _end,
    child: widget.child,
  );
}

/// A big glossy heart that springs up at [at] (global position) and fades,
/// with a ring of little hearts around it.
void heartPop(BuildContext context, {Offset? at}) {
  MiyoriFeedback.medium(context);
  if (KeoBong.still(context)) return;
  final box = context.findRenderObject();
  final center =
      at ??
      (box is RenderBox && box.hasSize
          ? box.localToGlobal(box.size.center(Offset.zero))
          : MediaQuery.sizeOf(context).center(Offset.zero));
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return;
  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (_) => _HeartPop(center: center, onDone: () => entry.remove()),
  );
  overlay.insert(entry);
  flyHearts(context, from: center, count: 6);
}

class _HeartPop extends StatefulWidget {
  const _HeartPop({required this.center, required this.onDone});
  final Offset center;
  final VoidCallback onDone;

  @override
  State<_HeartPop> createState() => _HeartPopState();
}

class _HeartPopState extends State<_HeartPop>
    with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 820),
  )..forward().whenComplete(widget.onDone);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: AnimatedBuilder(
      animation: _c,
      builder: (context, _) {
        final t = _c.value;
        // Spring up past full size, settle, then lift and fade.
        final scale = t < .45
            ? Curves.elasticOut.transform(t / .45) * 1.1
            : 1.1 - .1 * ((t - .45) / .55);
        final fade = t < .6 ? 1.0 : 1 - (t - .6) / .4;
        const size = 104.0;
        return Stack(
          children: [
            Positioned(
              left: widget.center.dx - size / 2,
              top:
                  widget.center.dy - size / 2 - 26 * Curves.easeIn.transform(t),
              child: Opacity(
                opacity: fade.clamp(0, 1),
                child: Transform.scale(
                  scale: scale.clamp(0, 1.4),
                  child: const Icon(
                    Icons.favorite_rounded,
                    size: size,
                    color: KeoBong.strawberry,
                    shadows: [
                      Shadow(color: Colors.white, blurRadius: 18),
                      Shadow(color: Color(0x66e0457b), blurRadius: 30),
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
      },
    ),
  );
}
