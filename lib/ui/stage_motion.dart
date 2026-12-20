import 'dart:async';
import 'dart:math';

import 'package:material_ui/material_ui.dart';

import 'chibi_frame_player.dart';
import 'chibi_poses.dart';
import 'haptics.dart';
import 'keobong.dart';
import 'motion.dart' show AmbientPulse;

/// Motion for chibis on a stage (today's mood, the Home couple): a pose
/// change that squashes into a puff of dust and pops back, an entrance in
/// hops, a cloud that drizzles, and a chibi you can pick up and drop.
/// Every piece is still under Reduce Motion.

const _ink = Color(0xff5e3340);

/// Squashes, puffs and pops back each time [token] changes (a new pose or
/// mood), so a chibi never just swaps drawings.
class PoseSwap extends StatefulWidget {
  const PoseSwap({super.key, required this.token, required this.child});
  final Object? token;
  final Widget child;
  @override
  State<PoseSwap> createState() => _PoseSwapState();
}

class _PoseSwapState extends State<PoseSwap>
    with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 520),
  );

  @override
  void didUpdateWidget(PoseSwap old) {
    super.didUpdateWidget(old);
    if (old.token != widget.token && !KeoBong.still(context)) {
      _c.forward(from: 0);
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
    child: widget.child,
    builder: (context, child) {
      if (!_c.isAnimating) return child!;
      final t = _c.value;
      // Down into a squash, then a stretched pop that settles.
      final y = t < .3
          ? 1 - .32 * Curves.easeIn.transform(t / .3)
          : 1 + .16 * sin(pi * (t - .3) / .7) * (1 - (t - .3) / .7);
      return Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.bottomCenter,
        children: [
          Transform(
            alignment: Alignment.bottomCenter,
            transform: Matrix4.diagonal3Values(2 - y, y, 1),
            child: child,
          ),
          Positioned.fill(
            child: IgnorePointer(child: CustomPaint(painter: _DustPainter(t))),
          ),
        ],
      );
    },
  );
}

/// A ring of soft dust balls at the feet, growing and fading.
class _DustPainter extends CustomPainter {
  const _DustPainter(this.t, {this.count = 7, this.spread = .55});
  final double t, spread;
  final int count;
  @override
  void paint(Canvas canvas, Size size) {
    if (t <= .15 || t >= 1) return;
    final p = (t - .15) / .85;
    final fill = Paint()..color = Colors.white.withValues(alpha: .9 * (1 - p));
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..color = _ink.withValues(alpha: .35 * (1 - p));
    final base = Offset(size.width / 2, size.height - size.width * .05);
    for (var i = 0; i < count; i++) {
      final a = pi + pi * i / (count - 1);
      final d = size.width * spread * Curves.easeOut.transform(p);
      final c = base + Offset(cos(a) * d, sin(a) * d * .35);
      final r = size.width * (.05 + .05 * p) * (i.isEven ? 1 : .75);
      canvas
        ..drawCircle(c, r, fill)
        ..drawCircle(c, r, line);
    }
  }

  @override
  bool shouldRepaint(_DustPainter old) => old.t != t;
}

/// Comes in from [from] (pixels, sideways) with a painted jump each time
/// [token] changes. A paired pose or costume keeps a short bob.
class HopIn extends StatefulWidget {
  const HopIn({
    super.key,
    required this.token,
    required this.child,
    this.from = 70,
    this.chibi,
  });
  final Object? token;
  final double from;
  final Chibi? chibi;
  final Widget child;
  @override
  State<HopIn> createState() => _HopInState();
}

class _HopInState extends State<HopIn> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: _duration);

  bool get _painted => widget.chibi != null && widget.chibi!.costume == null;
  Duration get _duration => _painted
      ? ChibiFrameClock.duration(ChibiMotion.jump.frameCount)
      : const Duration(milliseconds: 1050);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !KeoBong.still(context)) _c.forward(from: 0);
    });
  }

  @override
  void didUpdateWidget(HopIn old) {
    super.didUpdateWidget(old);
    _c.duration = _duration;
    if (old.token != widget.token && !KeoBong.still(context)) {
      _c.forward(from: 0);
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
    child: widget.child,
    builder: (context, child) {
      if (!_c.isAnimating || KeoBong.still(context)) return child!;
      final t = _c.value;
      final phase = _painted ? t : (t * 3) % 1;
      final x =
          widget.from *
          (1 -
              Curves.easeOut.transform(
                _painted ? ((t - .25) / .48).clamp(0.0, 1.0) : t,
              ));
      final height = 16 * (1 - t * .4);
      final y = _painted ? 0.0 : -sin(pi * phase) * height;
      final jump = ChibiMotion.jump;
      return Stack(
        clipBehavior: Clip.none,
        children: [
          Transform.translate(
            offset: Offset(x, y),
            child: _painted
                ? ChibiMotionFrame(
                    widget.chibi!,
                    jump,
                    ChibiFrameClock.frameAt(
                      _c.lastElapsedDuration ?? Duration.zero,
                      jump.frameCount,
                    ),
                  )
                : child,
          ),
          if (phase < .45)
            Positioned.fill(
              left: x,
              child: IgnorePointer(
                child: CustomPaint(
                  painter: _DustPainter(
                    .15 + phase / .45 * .85,
                    count: 4,
                    spread: .3,
                  ),
                ),
              ),
            ),
        ],
      );
    },
  );
}

/// A grey cloud that drizzles over a sulking chibi; at [storm] it also
/// flashes now and then.
class RainCloud extends StatefulWidget {
  const RainCloud({super.key, this.size = 40, this.storm = false});
  final double size;
  final bool storm;
  @override
  State<RainCloud> createState() => _RainCloudState();
}

class _RainCloudState extends State<RainCloud>
    with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2400),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (KeoBong.loops && !KeoBong.still(context)) {
      if (!_c.isAnimating) _c.repeat();
    } else {
      _c.stop();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.size;
    return ExcludeSemantics(
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) {
          final t = _c.value;
          final flash = widget.storm && t > .62 && t < .7;
          return SizedBox(
            width: s,
            height: s * 1.7,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned.fill(
                  top: s * .55,
                  child: CustomPaint(painter: _RainPainter(t, flash: flash)),
                ),
                Transform.translate(
                  offset: Offset(0, -3 * sin(2 * pi * t)),
                  child: ColorFiltered(
                    colorFilter: ColorFilter.mode(
                      flash ? const Color(0xfffff3b0) : const Color(0xffa9adbf),
                      BlendMode.modulate,
                    ),
                    child: Image.asset(
                      'assets/illustrations/keobong/stickers/sticker-cloud.webp',
                      width: s,
                      height: s,
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _RainPainter extends CustomPainter {
  const _RainPainter(this.t, {this.flash = false});
  final double t;
  final bool flash;
  @override
  void paint(Canvas canvas, Size size) {
    final drop = Paint()
      ..color = const Color(0xff8fc8f0)
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 2.4;
    const lanes = [.28, .5, .72, .4, .62];
    for (var i = 0; i < lanes.length; i++) {
      final p = (t * 2 + i * .23) % 1;
      final x = size.width * lanes[i];
      final y = size.height * p;
      drop.color = const Color(0xff8fc8f0).withValues(alpha: 1 - p * .7);
      canvas.drawLine(Offset(x, y), Offset(x - 1.5, y + 6), drop);
    }
    if (flash) {
      final bolt = Path()
        ..moveTo(size.width * .55, 0)
        ..lineTo(size.width * .4, size.height * .35)
        ..lineTo(size.width * .52, size.height * .35)
        ..lineTo(size.width * .38, size.height * .75);
      canvas.drawPath(
        bolt,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..strokeJoin = StrokeJoin.round
          ..color = const Color(0xffffc93c),
      );
    }
  }

  @override
  bool shouldRepaint(_RainPainter old) => old.t != t || old.flash != flash;
}

/// Hearts bursting out of one point and a little rainbow over the two of
/// you; plays once per [token] change to a non-null value.
class MakeUpBurst extends StatefulWidget {
  const MakeUpBurst({super.key, required this.token});
  final Object? token;
  @override
  State<MakeUpBurst> createState() => _MakeUpBurstState();
}

class _MakeUpBurstState extends State<MakeUpBurst>
    with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1900),
  );

  @override
  void didUpdateWidget(MakeUpBurst old) {
    super.didUpdateWidget(old);
    if (widget.token != null &&
        old.token != widget.token &&
        !KeoBong.still(context)) {
      _c.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: AnimatedBuilder(
      animation: _c,
      builder: (context, _) => _c.isAnimating
          ? CustomPaint(painter: _BurstPainter(_c.value))
          : const SizedBox.shrink(),
    ),
  );
}

class _BurstPainter extends CustomPainter {
  const _BurstPainter(this.t);
  final double t;
  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height * .42);
    // Rainbow arc fading in then out.
    final arc = sin(pi * t);
    const bands = [
      Color(0xffff8fa3),
      Color(0xffffc46b),
      Color(0xfffff07a),
      Color(0xff9be3a5),
      Color(0xff8fc8f0),
    ];
    final radius = size.width * .3;
    for (var i = 0; i < bands.length; i++) {
      canvas.drawArc(
        Rect.fromCircle(
          center: center + Offset(0, size.height * .25),
          radius: radius - i * 5,
        ),
        pi,
        pi * Curves.easeOut.transform(t.clamp(0, .5) * 2),
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 5
          ..strokeCap = StrokeCap.round
          ..color = bands[i].withValues(alpha: .75 * arc),
      );
    }
    // Hearts flying outwards.
    final heart = Paint()..color = const Color(0xfff0607a);
    for (var i = 0; i < 10; i++) {
      final a = -pi / 2 + (i - 4.5) * .32;
      final d = size.width * .42 * Curves.easeOut.transform(t);
      final c =
          center +
          Offset(cos(a) * d, sin(a) * d * .8 + size.height * .25 * t * t);
      final r = 5.0 + (i % 3) * 1.6;
      heart.color = const Color(0xfff0607a).withValues(alpha: 1 - t);
      canvas.drawPath(_heart(c, r), heart);
    }
  }

  static Path _heart(Offset c, double r) => Path()
    ..moveTo(c.dx, c.dy + r)
    ..cubicTo(
      c.dx - r * 2,
      c.dy - r * .2,
      c.dx - r,
      c.dy - r * 1.6,
      c.dx,
      c.dy - r * .6,
    )
    ..cubicTo(
      c.dx + r,
      c.dy - r * 1.6,
      c.dx + r * 2,
      c.dy - r * .2,
      c.dx,
      c.dy + r,
    );

  @override
  bool shouldRepaint(_BurstPainter old) => old.t != t;
}

/// Hold a chibi to pick it up: it dangles from its head and swings with
/// your finger; let go and it drops back with a bounce and a squash.
class Grabbable extends StatefulWidget {
  const Grabbable({super.key, required this.child});
  final Widget child;
  @override
  State<Grabbable> createState() => _GrabbableState();
}

class _GrabbableState extends State<Grabbable> with TickerProviderStateMixin {
  Offset _offset = Offset.zero;
  double _swing = 0;
  bool _held = false;
  late final _drop = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 820),
  );
  late final _land = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
  );
  Offset _from = Offset.zero;
  double _swingFrom = 0;
  Timer? _settle;

  @override
  void dispose() {
    _settle?.cancel();
    _drop.dispose();
    _land.dispose();
    super.dispose();
  }

  void _pick(LongPressStartDetails details) {
    if (KeoBong.still(context)) return;
    MiyoriFeedback.medium(context);
    _drop.stop();
    setState(() {
      _held = true;
      _offset = const Offset(0, -14);
    });
  }

  void _move(LongPressMoveUpdateDetails details) {
    if (!_held) return;
    final next = details.offsetFromOrigin + const Offset(0, -14);
    final dx = next.dx - _offset.dx;
    setState(() {
      // Lagging swing, like a doll held by the head.
      _swing = (_swing * .7 - dx * .03).clamp(-.6, .6);
      _offset = Offset(next.dx.clamp(-140, 140), next.dy.clamp(-120, 30));
    });
    _settle?.cancel();
    _settle = Timer(const Duration(milliseconds: 120), () {
      if (mounted && _held) setState(() => _swing *= .4);
    });
  }

  void _let(LongPressEndDetails details) {
    if (!_held) return;
    _held = false;
    _from = _offset;
    _swingFrom = _swing;
    _drop.forward(from: 0).whenComplete(() {
      if (!mounted) return;
      _offset = Offset.zero;
      _swing = 0;
      MiyoriFeedback.light(context);
      _land.forward(from: 0);
    });
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    onLongPressStart: _pick,
    onLongPressMoveUpdate: _move,
    onLongPressEnd: _let,
    child: AnimatedBuilder(
      animation: Listenable.merge([_drop, _land]),
      child: widget.child,
      builder: (context, child) {
        var offset = _offset, swing = _swing;
        if (!_held && _drop.isAnimating) {
          final t = _drop.value;
          offset = Offset(
            _from.dx * (1 - Curves.easeOutCubic.transform(t)),
            _from.dy * (1 - Curves.bounceOut.transform(t)),
          );
          swing = _swingFrom * (1 - Curves.elasticOut.transform(t));
        } else if (!_held && !_drop.isAnimating) {
          offset = Offset.zero;
          swing = 0;
        }
        final squash = _land.isAnimating
            ? 1 - .14 * sin(pi * _land.value)
            : 1.0;
        return Transform.translate(
          offset: offset,
          child: Transform.rotate(
            angle: swing,
            alignment: Alignment.topCenter,
            child: Transform(
              alignment: Alignment.bottomCenter,
              transform: Matrix4.diagonal3Values(2 - squash, squash, 1),
              child: AnimatedScale(
                scale: _held ? 1.08 : 1,
                duration: const Duration(milliseconds: 160),
                child: child,
              ),
            ),
          ),
        );
      },
    ),
  );
}

/// Now and then the two lean in to each other and a spark (or a heart)
/// jumps between them. [builder] gets the painted lean frame and heart phase.
class Duet extends StatelessWidget {
  const Duet({super.key, required this.builder, this.active = true});
  final Widget Function(
    BuildContext context,
    int? frame,
    double lean,
    bool heart,
  )
  builder;
  final bool active;
  @override
  Widget build(BuildContext context) {
    if (!active) return builder(context, null, 0, false);
    return AmbientPulse(
      every: const Duration(seconds: 8),
      length: const Duration(milliseconds: 1500),
      jitter: 4000,
      delay: const Duration(seconds: 4),
      builder: (context, t, _) {
        final age = t * 1.5 - .375;
        final count = ChibiMotion.leanLeft.frameCount;
        return builder(
          context,
          age >= 0 && age < ChibiFrameClock.seconds(count)
              ? ChibiFrameClock.atSeconds(age, count)
              : null,
          sin(pi * t),
          t > .35 && t < .9,
        );
      },
    );
  }
}
