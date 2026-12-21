import 'dart:math';

import 'package:material_ui/material_ui.dart';

import 'keobong.dart';
import 'motion.dart' show AmbientPulse;

/// A small drizzle over a sulking chibi.
class RainCloud extends StatelessWidget {
  const RainCloud({super.key, this.size = 40});
  final double size;
  @override
  Widget build(BuildContext context) {
    final s = size;
    return ExcludeSemantics(
      child: AmbientPulse(
        length: const Duration(milliseconds: 2400),
        every: const Duration(milliseconds: 2400),
        jitter: 0,
        builder: (context, t, _) {
          return SizedBox(
            width: s,
            height: s * 1.7,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned.fill(
                  top: s * .55,
                  child: CustomPaint(painter: _RainPainter(t)),
                ),
                Transform.translate(
                  offset: Offset(0, -3 * sin(2 * pi * t)),
                  child: ColorFiltered(
                    colorFilter: ColorFilter.mode(
                      const Color(0xffa9adbf),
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
  const _RainPainter(this.t);
  final double t;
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
  }

  @override
  bool shouldRepaint(_RainPainter old) => old.t != t;
}

/// Small hearts opening above the two of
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
      builder: (context, _) => !KeoBong.still(context) && _c.isAnimating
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
    final center = Offset(size.width / 2, 22);
    final heart = Paint()..color = const Color(0xfff0607a);
    for (var i = 0; i < 5; i++) {
      final spread = min(58.0, size.width * .3) * Curves.easeOut.transform(t);
      final c =
          center +
          Offset((i - 2) * spread / 2, -14 * sin(pi * t) + 3 * (i - 2).abs());
      final r = 4.0 + (i % 3);
      heart.color = const Color(0xfff0607a).withValues(alpha: sin(pi * t));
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
