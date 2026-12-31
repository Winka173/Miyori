import 'dart:async';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sensors_plus/sensors_plus.dart';

import '../core/desk.dart';
import 'haptics.dart';
import 'keobong.dart';
import 'motion.dart';
import 'strings.dart';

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
  MiyoriFeedback.sound(MiyoriSound.pop, context);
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

/// Moves [child] a few pixels against the phone's tilt, so a sky or scene
/// feels deep. Still when reduced motion is on or there is no sensor.
class TiltParallax extends StatefulWidget {
  const TiltParallax({super.key, required this.child, this.depth = 14});
  final Widget child;
  final double depth;
  @override
  State<TiltParallax> createState() => _TiltParallaxState();
}

class _TiltParallaxState extends State<TiltParallax> {
  StreamSubscription<AccelerometerEvent>? _sub;
  Offset _tilt = Offset.zero;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (KeoBong.still(context) || onPc) {
      _sub?.cancel();
      _sub = null;
      _tilt = Offset.zero;
      return;
    }
    _sub ??= accelerometerEventStream(samplingPeriod: SensorInterval.uiInterval)
        .listen(
          (e) {
            // Gravity along x/y, clamped and smoothed.
            final target = Offset(
              (-e.x / 9.8).clamp(-1.0, 1.0),
              ((e.y - 6) / 9.8).clamp(-1.0, 1.0),
            );
            final next = Offset.lerp(_tilt, target, .12)!;
            if (mounted && (next - _tilt).distance > .004) {
              setState(() => _tilt = next);
            }
          },
          onError: (Object _) {},
          cancelOnError: true,
        );
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Transform.translate(
    offset: _tilt * widget.depth,
    child: Transform.scale(scale: 1 + widget.depth / 400, child: widget.child),
  );
}

/// Calls [onShake] when the phone is shaken firmly (at most once a second).
class ShakeListener extends StatefulWidget {
  const ShakeListener({super.key, required this.child, required this.onShake});
  final Widget child;
  final VoidCallback onShake;
  @override
  State<ShakeListener> createState() => _ShakeListenerState();
}

class _ShakeListenerState extends State<ShakeListener> {
  StreamSubscription<UserAccelerometerEvent>? _sub;
  DateTime _last = DateTime.fromMillisecondsSinceEpoch(0);
  int _hits = 0;

  @override
  void initState() {
    super.initState();
    _sub = userAccelerometerEventStream().listen(
      (e) {
        final force = e.x * e.x + e.y * e.y + e.z * e.z;
        if (force < 260) return;
        final now = DateTime.now();
        _hits = now.difference(_last).inMilliseconds < 400 ? _hits + 1 : 1;
        _last = now;
        if (_hits >= 3) {
          _hits = -6;
          widget.onShake();
        }
      },
      onError: (Object _) {},
      cancelOnError: true,
    );
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Now and then a shooting star crosses the sky. Off with reduced motion.
class ShootingStars extends StatefulWidget {
  const ShootingStars({super.key, this.burst = 0});

  /// New moments since the last visit: this many extra stars shoot across
  /// the sky one after another when the page opens.
  final int burst;
  @override
  State<ShootingStars> createState() => _ShootingStarsState();
}

class _ShootingStarsState extends State<ShootingStars>
    with TickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 6),
  );
  final _random = Random();
  Offset _from = const Offset(.7, .1);
  AnimationController? _burst;
  List<Offset> _burstFrom = const [];

  @override
  void initState() {
    super.initState();
    _c.addStatusListener((status) {
      if (status == AnimationStatus.completed && mounted) {
        _from = Offset(
          .35 + _random.nextDouble() * .6,
          _random.nextDouble() * .35,
        );
        _c.forward(from: 0);
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (KeoBong.still(context)) {
      _c.stop();
    } else if (!_c.isAnimating) {
      _c.forward(from: .5);
    }
    final count = widget.burst.clamp(0, 6);
    if (count > 0 && _burst == null && !KeoBong.still(context)) {
      _burstFrom = [
        for (var i = 0; i < count; i++)
          Offset(.4 + _random.nextDouble() * .55, _random.nextDouble() * .4),
      ];
      _burst = AnimationController(
        vsync: this,
        duration: Duration(milliseconds: 700 + 450 * count),
      )..forward();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    _burst?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final burst = _burst;
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: Listenable.merge([_c, ?burst]),
        builder: (context, _) => CustomPaint(
          painter: _StreakPainter(_c.value, _from),
          foregroundPainter: burst == null
              ? null
              : _BurstPainter(
                  burst.value * burst.duration!.inMilliseconds,
                  _burstFrom,
                ),
        ),
      ),
    );
  }
}

/// One streak per new moment, each starting 450 ms after the last and
/// lasting 700 ms. [ms] is the time since the burst began.
class _BurstPainter extends CustomPainter {
  _BurstPainter(this.ms, this.from);
  final double ms;
  final List<Offset> from;
  @override
  void paint(Canvas canvas, Size size) {
    for (var i = 0; i < from.length; i++) {
      final local = (ms - i * 450) / 700;
      if (local <= 0 || local >= 1) continue;
      // Reuse the ambient streak, mapped into its visible window.
      _StreakPainter(local * .16, from[i]).paint(canvas, size);
    }
  }

  @override
  bool shouldRepaint(_BurstPainter old) => old.ms != ms;
}

class _StreakPainter extends CustomPainter {
  _StreakPainter(this.t, this.from);
  final double t;
  final Offset from;
  @override
  void paint(Canvas canvas, Size size) {
    // Visible only in the first sixth of each cycle.
    if (t > .16) return;
    final p = t / .16;
    final start = Offset(from.dx * size.width, from.dy * size.height);
    final travel = Offset(-size.width * .35, size.height * .22) * p;
    final head = start + travel;
    final tail = head - Offset(-size.width * .1, size.height * .065);
    final fade = p < .7 ? 1.0 : (1 - p) / .3;
    final paint = Paint()
      ..shader = LinearGradient(
        colors: [
          Colors.white.withValues(alpha: 0),
          Colors.white.withValues(alpha: .9 * fade),
        ],
      ).createShader(Rect.fromPoints(tail, head))
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(tail, head, paint);
    canvas.drawCircle(
      head,
      2.6,
      Paint()..color = Colors.white.withValues(alpha: fade),
    );
  }

  @override
  bool shouldRepaint(_StreakPainter old) => old.t != t || old.from != from;
}

/// The note a heartbeat ping carries; the app shows it as a beating heart.
const heartbeatNote = 'heartbeat';

/// The note a Thumb kiss invitation carries.
const thumbKissNote = 'thumbkiss';

/// Two thumps, like a heartbeat, felt in the hand.
Future<void> playHeartbeat({int beats = 3}) async {
  for (var i = 0; i < beats; i++) {
    await HapticFeedback.heavyImpact();
    await Future<void>.delayed(const Duration(milliseconds: 140));
    await HapticFeedback.mediumImpact();
    await Future<void>.delayed(const Duration(milliseconds: 620));
  }
}

/// A heart that beats on its own (still with reduced motion).
class PulsingHeart extends StatefulWidget {
  const PulsingHeart({super.key, this.size = 24});
  final double size;
  @override
  State<PulsingHeart> createState() => _PulsingHeartState();
}

class _PulsingHeartState extends State<PulsingHeart>
    with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (KeoBong.still(context)) {
      _c.stop();
    } else if (!_c.isAnimating) {
      _c.repeat();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _c,
    builder: (context, child) {
      final t = _c.value;
      final thump = t < .14
          ? sin(t / .14 * pi)
          : t < .3
          ? .6 * sin(((t - .16) / .14 * pi).clamp(0, pi))
          : 0.0;
      return Transform.scale(scale: 1 + .25 * thump, child: child);
    },
    child: Icon(
      Icons.favorite_rounded,
      color: KeoBong.strawberry,
      size: widget.size,
    ),
  );
}

/// Hold the big heart to send your heartbeat: it beats in your hand while
/// held, hearts float up, and letting go after a moment sends it.
class HeartbeatButton extends StatefulWidget {
  const HeartbeatButton({super.key, required this.onSend});
  final VoidCallback? onSend;
  @override
  State<HeartbeatButton> createState() => _HeartbeatButtonState();
}

class _HeartbeatButtonState extends State<HeartbeatButton> {
  DateTime? _since;
  Timer? _beat;

  void _start() {
    if (widget.onSend == null) return;
    setState(() => _since = DateTime.now());
    unawaited(playHeartbeat(beats: 1));
    _beat = Timer.periodic(
      const Duration(milliseconds: 900),
      (_) => unawaited(playHeartbeat(beats: 1)),
    );
  }

  void _end({bool send = true}) {
    _beat?.cancel();
    final since = _since;
    setState(() => _since = null);
    if (send &&
        since != null &&
        DateTime.now().difference(since) > const Duration(milliseconds: 900)) {
      widget.onSend?.call();
    }
  }

  @override
  void dispose() {
    _beat?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final holding = _since != null;
    return Semantics(
      button: true,
      label: context.miyoriLabel('Hold to send your heartbeat'),
      onTap: widget.onSend,
      excludeSemantics: true,
      child: HoldHearts(
        child: GestureDetector(
          onLongPressStart: (_) => _start(),
          onLongPressEnd: (_) => _end(),
          onLongPressCancel: () => _end(send: false),
          child: Row(
            children: [
              AnimatedScale(
                scale: holding ? 1.2 : 1,
                duration: const Duration(milliseconds: 200),
                child: const PulsingHeart(size: 56),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: LocalizedText(
                  holding ? 'Keep holding…' : 'Hold to send your heartbeat',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
