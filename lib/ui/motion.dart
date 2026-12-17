import 'dart:async';
import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../core/cloud_avatar.dart' show myAvatar;

import '../core/domain.dart';
import 'design.dart' show WorldScope;
import 'haptics.dart';
import 'keobong.dart';
import 'strings.dart';

/// Kẹo bông motion kit (V2 §10.7). Every piece:
/// - is written by hand with Flutter animations (no extra packages);
/// - keeps a plain, findable [Text] in the tree for semantics and tests;
/// - collapses to its final state under Reduce Motion;
/// - plays ambient loops as timer-started one-shots, so offscreen tabs
///   (TickerMode) stay idle and widget tests can settle.

bool _quiet(BuildContext context) =>
    KeoBong.still(context) || !TickerMode.valuesOf(context).enabled;

double _span(double t, double start, double end) =>
    ((t - start) / (end - start)).clamp(0.0, 1.0);

/// Timer-driven ambient loop: every [every] (+ up to [jitter] ms) it plays a
/// single [length] cycle and hands `t` (0→1) to [builder]. Between cycles it
/// is idle, so `pumpAndSettle` can finish and nothing ticks offscreen.
class AmbientPulse extends StatefulWidget {
  const AmbientPulse({
    super.key,
    required this.builder,
    this.child,
    this.every = const Duration(seconds: 4),
    this.length = const Duration(milliseconds: 1400),
    this.jitter = 1500,
    this.delay = const Duration(milliseconds: 1200),
  });
  final Widget Function(BuildContext context, double t, Widget? child) builder;
  final Widget? child;
  final Duration every, length, delay;
  final int jitter;
  @override
  State<AmbientPulse> createState() => _AmbientPulseState();
}

class _AmbientPulseState extends State<AmbientPulse>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: widget.length,
  );
  final _random = Random();
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    // Recurring, so treat it like the other loops: off under `flutter test`,
    // where long pumpAndSettle steps would otherwise keep restarting it.
    if (KeoBong.loops) {
      _schedule(widget.delay + Duration(milliseconds: _random.nextInt(900)));
    }
  }

  void _schedule(Duration after) {
    _timer?.cancel();
    _timer = Timer(after, () {
      if (!mounted) return;
      if (!_quiet(context)) _controller.forward(from: 0);
      _schedule(
        widget.every +
            Duration(milliseconds: _random.nextInt(max(1, widget.jitter))),
      );
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _controller,
    child: widget.child,
    builder: (context, child) => widget.builder(
      context,
      _controller.isAnimating ? _controller.value : 0,
      child,
    ),
  );
}

/// Plays once shortly after it first appears.
mixin _Entrance<T extends StatefulWidget> on State<T>, TickerProvider {
  late final AnimationController entrance = AnimationController(
    vsync: this,
    duration: entranceLength,
  );
  Timer? _entranceTimer;
  Duration get entranceLength;
  Duration get entranceDelay => Duration.zero;

  @override
  void initState() {
    super.initState();
    _entranceTimer = Timer(entranceDelay, () {
      if (!mounted) return;
      if (KeoBong.still(context)) {
        entrance.value = 1;
      } else {
        entrance.forward();
      }
    });
  }

  @override
  void dispose() {
    _entranceTimer?.cancel();
    entrance.dispose();
    super.dispose();
  }
}

enum Kinetic { drop, wave, pop }

/// Kinetic headline: letters drop, wave or pop in one after another (30 ms
/// stagger) the first time it shows. The real [Text] stays in the tree.
class KineticText extends StatefulWidget {
  const KineticText(
    this.text, {
    super.key,
    this.style,
    this.effect = Kinetic.drop,
    this.delay = Duration.zero,
    this.textAlign,
    this.maxLines,
    this.overflow,
  });
  final String text;
  final TextStyle? style;
  final Kinetic effect;
  final Duration delay;
  final TextAlign? textAlign;
  final int? maxLines;
  final TextOverflow? overflow;
  @override
  State<KineticText> createState() => _KineticTextState();
}

class _KineticTextState extends State<KineticText>
    with SingleTickerProviderStateMixin, _Entrance {
  static const _stagger = 30.0, _each = 480.0;
  late List<String> _glyphs = widget.text.characters.toList();

  @override
  Duration get entranceLength => Duration(
    milliseconds: (_each + _stagger * min(_glyphs.length, 36)).round(),
  );
  @override
  Duration get entranceDelay => widget.delay;

  @override
  void didUpdateWidget(KineticText old) {
    super.didUpdateWidget(old);
    if (old.text != widget.text) _glyphs = widget.text.characters.toList();
  }

  @override
  Widget build(BuildContext context) {
    final plain = Text(
      widget.text,
      style: widget.style,
      textAlign: widget.textAlign,
      maxLines: widget.maxLines,
      overflow: widget.overflow,
    );
    if (KeoBong.still(context) || _glyphs.length > 60) return plain;
    return AnimatedBuilder(
      animation: entrance,
      builder: (context, _) {
        if (entrance.isCompleted) return plain;
        final total = entranceLength.inMilliseconds.toDouble();
        final t = entrance.value;
        var index = 0;
        Widget glyph(String g) {
          final i = min(index++, 36);
          final local = _span(
            t,
            i * _stagger / total,
            (i * _stagger + _each) / total,
          );
          final text = Text(g, style: widget.style);
          return switch (widget.effect) {
            Kinetic.drop => Opacity(
              opacity: _span(local, 0, .35),
              child: Transform.translate(
                offset: Offset(
                  0,
                  -16 * (1 - Curves.easeOutBack.transform(local)),
                ),
                child: text,
              ),
            ),
            Kinetic.wave => Transform.translate(
              offset: Offset(0, -9 * sin(pi * local)),
              child: text,
            ),
            Kinetic.pop => Opacity(
              opacity: _span(local, 0, .3),
              child: Transform.scale(
                scale: Curves.easeOutBack.transform(local),
                child: text,
              ),
            ),
          };
        }

        final words = widget.text.split(' ');
        final space = Text(' ', style: widget.style);
        final align = switch (widget.textAlign) {
          TextAlign.center => WrapAlignment.center,
          TextAlign.right || TextAlign.end => WrapAlignment.end,
          _ => WrapAlignment.start,
        };
        Widget word(int w) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final g in words[w].characters) glyph(g),
            if (w < words.length - 1) space,
          ],
        );
        return Stack(
          clipBehavior: Clip.none,
          children: [
            Opacity(opacity: 0, alwaysIncludeSemantics: true, child: plain),
            Positioned.fill(
              child: ExcludeSemantics(
                child: LayoutBuilder(
                  builder: (context, box) {
                    final line = TextPainter(
                      text: TextSpan(
                        text: 'Ag',
                        style: DefaultTextStyle.of(context).style
                            .merge(widget.style),
                      ),
                      textScaler: MediaQuery.textScalerOf(context),
                      textDirection: TextDirection.ltr,
                    )..layout();
                    final oneLine = box.maxHeight < line.height * 1.6;
                    line.dispose();
                    // Separate glyphs can measure a hair wider than the
                    // shaped text; keep one-line text on one line and let
                    // it shrink a fraction instead of wrapping.
                    if (oneLine) {
                      return FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: switch (align) {
                          WrapAlignment.center => Alignment.center,
                          WrapAlignment.end => Alignment.centerRight,
                          _ => Alignment.centerLeft,
                        },
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            for (var w = 0; w < words.length; w++) word(w),
                          ],
                        ),
                      );
                    }
                    return Wrap(
                      alignment: align,
                      clipBehavior: Clip.none,
                      children: [
                        for (var w = 0; w < words.length; w++)
                          FittedBox(fit: BoxFit.scaleDown, child: word(w)),
                      ],
                    );
                  },
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Handwritten reveal: characters appear one by one and the newest glows
/// pink. The full string is always in the span, so semantics never change.
class TypeText extends StatefulWidget {
  const TypeText(
    this.text, {
    super.key,
    this.style,
    this.textAlign,
    this.delay = const Duration(milliseconds: 150),
  });
  final String text;
  final TextStyle? style;
  final TextAlign? textAlign;
  final Duration delay;
  @override
  State<TypeText> createState() => _TypeTextState();
}

class _TypeTextState extends State<TypeText>
    with SingleTickerProviderStateMixin, _Entrance {
  late List<String> _glyphs = widget.text.characters.toList();
  @override
  Duration get entranceLength =>
      Duration(milliseconds: min(1800, 28 * _glyphs.length + 60));
  @override
  Duration get entranceDelay => widget.delay;

  @override
  void didUpdateWidget(TypeText old) {
    super.didUpdateWidget(old);
    if (old.text != widget.text) {
      _glyphs = widget.text.characters.toList();
      entrance.duration = entranceLength;
      if (!KeoBong.still(context)) entrance.forward(from: 0);
    }
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: entrance,
    builder: (context, _) {
      if (entrance.isCompleted || KeoBong.still(context)) {
        return Text(
          widget.text,
          style: widget.style,
          textAlign: widget.textAlign,
        );
      }
      final shown = (_glyphs.length * entrance.value).floor();
      final base = DefaultTextStyle.of(context).style.merge(widget.style);
      return Text.rich(
        TextSpan(
          children: [
            TextSpan(text: _glyphs.take(max(0, shown - 1)).join()),
            if (shown > 0)
              TextSpan(
                text: _glyphs[shown - 1],
                style: const TextStyle(color: KeoBong.heart),
              ),
            TextSpan(
              text: _glyphs.skip(shown).join(),
              style: TextStyle(color: base.color?.withValues(alpha: 0)),
            ),
          ],
        ),
        style: widget.style,
        textAlign: widget.textAlign,
      );
    },
  );
}

/// [PopNumber] whose changed digits roll up (40 ms stagger, 500 ms
/// easeOutBack) with a sparkle burst, like an odometer ticking over.
class RollingNumber extends StatefulWidget {
  const RollingNumber(this.text, {super.key, this.size = 76, this.color});
  final String text;
  final double size;
  final Color? color;
  @override
  State<RollingNumber> createState() => _RollingNumberState();
}

class _RollingNumberState extends State<RollingNumber>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(vsync: this);
  String _old = '';
  int _burst = 0;

  @override
  void didUpdateWidget(RollingNumber old) {
    super.didUpdateWidget(old);
    if (old.text != widget.text && !KeoBong.still(context)) {
      _old = old.text;
      _controller.duration = Duration(
        milliseconds: 500 + 40 * widget.text.length,
      );
      _controller.forward(from: 0);
      _burst++;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Burst(
    trigger: _burst == 0 ? null : _burst,
    radius: widget.size * .9,
    child: AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        if (!_controller.isAnimating) {
          return PopNumber(widget.text, size: widget.size, color: widget.color);
        }
        final now = widget.text.characters.toList();
        final before = _old.characters.toList();
        final pad = now.length - before.length;
        final total = _controller.duration!.inMilliseconds.toDouble();
        final h = widget.size * .7;
        return Semantics(
          label: widget.text,
          child: ExcludeSemantics(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < now.length; i++)
                  Builder(
                    builder: (context) {
                      final j = i - pad;
                      final previous = j >= 0 && j < before.length
                          ? before[j]
                          : '';
                      final digit = PopNumber(
                        now[i],
                        size: widget.size,
                        color: widget.color,
                      );
                      if (previous == now[i]) return digit;
                      final local = _span(
                        _controller.value,
                        i * 40 / total,
                        (i * 40 + 500) / total,
                      );
                      final rise = Curves.easeOutBack.transform(local);
                      return Stack(
                        clipBehavior: Clip.none,
                        children: [
                          if (previous.isNotEmpty)
                            Positioned.fill(
                              child: Opacity(
                                opacity: 1 - _span(local, 0, .6),
                                child: Transform.translate(
                                  offset: Offset(0, -h * local),
                                  child: PopNumber(
                                    previous,
                                    size: widget.size,
                                    color: widget.color,
                                  ),
                                ),
                              ),
                            ),
                          Opacity(
                            opacity: _span(local, .1, .5),
                            child: Transform.translate(
                              offset: Offset(0, h * (1 - rise)),
                              child: digit,
                            ),
                          ),
                        ],
                      );
                    },
                  ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

enum BurstKind { sparkles, hearts, coins, confetti }

/// Radial one-shot particles around [child] each time [trigger] changes to a
/// new non-null value. Particles draw outside the child and ignore touches.
class Burst extends StatefulWidget {
  const Burst({
    super.key,
    required this.child,
    this.trigger,
    this.kind = BurstKind.sparkles,
    this.count = 10,
    this.radius = 60,
    this.playOnMount = false,
    this.sound = true,
  });
  final Widget child;
  final Object? trigger;
  final bool playOnMount;

  /// Sparkle bursts twinkle softly (behind the Sounds switch).
  final bool sound;
  final BurstKind kind;
  final int count;
  final double radius;
  @override
  State<Burst> createState() => _BurstState();
}

class _BurstState extends State<Burst> with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );
  int _seed = 1;

  @override
  void initState() {
    super.initState();
    if (widget.playOnMount) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !KeoBong.still(context)) _controller.forward(from: 0);
      });
    }
  }

  @override
  void didUpdateWidget(Burst old) {
    super.didUpdateWidget(old);
    if (widget.trigger != null &&
        widget.trigger != old.trigger &&
        !KeoBong.still(context)) {
      _seed++;
      _controller.forward(from: 0);
      if (widget.sound && widget.kind == BurstKind.sparkles) {
        MiyoriFeedback.sound(MiyoriSound.twinkle, context);
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    clipBehavior: Clip.none,
    children: [
      widget.child,
      Positioned.fill(
        child: IgnorePointer(
          child: AnimatedBuilder(
            animation: _controller,
            builder: (context, _) => _controller.isAnimating
                ? CustomPaint(
                    painter: BurstPainter(
                      _controller.value,
                      kind: widget.kind,
                      count: widget.count,
                      radius: widget.radius,
                      seed: _seed,
                    ),
                  )
                : const SizedBox.shrink(),
          ),
        ),
      ),
    ],
  );
}

class BurstPainter extends CustomPainter {
  BurstPainter(
    this.t, {
    this.kind = BurstKind.sparkles,
    this.count = 10,
    this.radius = 60,
    this.seed = 1,
    this.origin,
  });
  final double t;
  final BurstKind kind;
  final int count;
  final double radius;
  final int seed;
  final Offset? origin;

  static const _confetti = [
    KeoBong.heart,
    KeoBong.sparkle,
    Color(0xffb9a4f0),
    Color(0xff8fd3b6),
    Color(0xff9ccdf5),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final random = Random(seed);
    final center = origin ?? size.center(Offset.zero);
    final out = Curves.easeOutCubic.transform(t);
    final fade = 1 - _span(t, .55, 1);
    final paint = Paint();
    for (var i = 0; i < count; i++) {
      final angle = 2 * pi * i / count + random.nextDouble() * .5 - .25;
      final reach = radius * (.65 + random.nextDouble() * .5);
      var at =
          center + Offset(cos(angle), sin(angle)) * reach * (.4 + .6 * out);
      if (kind == BurstKind.coins || kind == BurstKind.confetti) {
        at += Offset(0, 70 * t * t);
      }
      final r = (kind == BurstKind.coins ? 6.5 : 5.5) * (1 - t * .45);
      switch (kind) {
        case BurstKind.sparkles:
          paint.color = (i.isEven ? KeoBong.sparkle : Colors.white).withValues(
            alpha: fade,
          );
          canvas.drawPath(sparklePath(at, r * 1.4), paint);
        case BurstKind.hearts:
          paintHeart(
            canvas,
            at,
            r * 1.3,
            (i.isEven ? KeoBong.heart : const Color(0xffff9db2)).withValues(
              alpha: fade,
            ),
          );
        case BurstKind.coins:
          paint.color = const Color(0xffffcf4d).withValues(alpha: fade);
          canvas.drawCircle(at, r, paint);
          paint
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.8
            ..color = KeoBong.line.withValues(alpha: fade);
          canvas.drawCircle(at, r, paint);
          paint.style = PaintingStyle.fill;
        case BurstKind.confetti:
          paint.color = _confetti[i % _confetti.length].withValues(alpha: fade);
          canvas.save();
          canvas.translate(at.dx, at.dy);
          canvas.rotate(angle + t * 6);
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromCenter(center: Offset.zero, width: 9, height: 5),
              const Radius.circular(2),
            ),
            paint,
          );
          canvas.restore();
      }
    }
  }

  @override
  bool shouldRepaint(covariant BurstPainter old) =>
      old.t != t || old.seed != seed;
}

/// A rubber-stamp entrance: drops from 2× scale, thuds slightly past and
/// settles at [angle], then puffs sparkle dust. Turn [haptic] off when many
/// stamps land together (list rows) so the phone doesn't buzz in a burst.
class Stamp extends StatefulWidget {
  const Stamp({
    super.key,
    required this.child,
    this.angle = -.12,
    this.delay = const Duration(milliseconds: 120),
    this.haptic = true,
  });
  final Widget child;
  final double angle;
  final Duration delay;
  final bool haptic;
  @override
  State<Stamp> createState() => _StampState();
}

class _StampState extends State<Stamp>
    with SingleTickerProviderStateMixin, _Entrance {
  bool _landed = false;
  @override
  Duration get entranceLength => const Duration(milliseconds: 420);
  @override
  Duration get entranceDelay => widget.delay;

  @override
  void initState() {
    super.initState();
    entrance.addStatusListener((status) {
      if (status == AnimationStatus.completed && mounted && !_landed) {
        if (KeoBong.still(context)) return; // no thud, no dust
        if (widget.haptic) {
          MiyoriFeedback.light(context);
          MiyoriFeedback.sound(MiyoriSound.thud, context);
        }
        setState(() => _landed = true);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    // Reduce Motion: the stamp is simply there, not hidden until a delay.
    if (KeoBong.still(context)) {
      return Transform.rotate(angle: widget.angle, child: widget.child);
    }
    return _stamped();
  }

  Widget _stamped() => Burst(
    trigger: _landed ? 1 : null,
    sound: false,
    radius: 46,
    count: 8,
    child: AnimatedBuilder(
      animation: entrance,
      child: widget.child,
      builder: (context, child) {
        final t = entrance.value;
        final scale = t < .7
            ? 2.1 - 1.2 * Curves.easeInCubic.transform(_span(t, 0, .7))
            : .9 + .1 * Curves.easeOut.transform(_span(t, .7, 1));
        return Opacity(
          opacity: _span(t, 0, .25),
          child: Transform.rotate(
            angle: widget.angle * (.4 + .6 * t),
            child: Transform.scale(scale: scale, child: child),
          ),
        );
      },
    ),
  );
}

/// A soft white gloss that sweeps across [child] every few seconds.
class Shine extends StatelessWidget {
  const Shine({
    super.key,
    required this.child,
    this.every = const Duration(seconds: 6),
  });
  final Widget child;
  final Duration every;
  @override
  Widget build(BuildContext context) => AmbientPulse(
    every: every,
    length: const Duration(milliseconds: 900),
    delay: const Duration(milliseconds: 1600),
    child: child,
    builder: (context, t, child) {
      if (t == 0) return child!;
      final p = -.3 + 1.6 * Curves.easeInOut.transform(t);
      return ShaderMask(
        blendMode: BlendMode.srcATop,
        shaderCallback: (bounds) => LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white.withValues(alpha: 0),
            Colors.white.withValues(alpha: .7),
            Colors.white.withValues(alpha: 0),
          ],
          stops: [
            (p - .14).clamp(0.0, 1.0),
            p.clamp(0.0, 1.0),
            (p + .14).clamp(0.0, 1.0),
          ],
        ).createShader(bounds),
        child: child,
      );
    },
  );
}

/// List entrance: slides up 18 px with a soft overshoot, [index]×40 ms after
/// the page appears. With [flip] it unfolds like an album page.
class StaggerIn extends StatefulWidget {
  const StaggerIn({
    super.key,
    required this.child,
    this.index = 0,
    this.flip = false,
  });
  final Widget child;
  final int index;
  final bool flip;
  @override
  State<StaggerIn> createState() => _StaggerInState();
}

class _StaggerInState extends State<StaggerIn>
    with SingleTickerProviderStateMixin, _Entrance {
  @override
  Duration get entranceLength =>
      Duration(milliseconds: widget.flip ? 560 : 420);
  @override
  Duration get entranceDelay =>
      Duration(milliseconds: 40 * (widget.index > 8 ? 8 : widget.index) + 30);

  @override
  Widget build(BuildContext context) {
    if (KeoBong.still(context)) return widget.child;
    return AnimatedBuilder(
      animation: entrance,
      child: widget.child,
      builder: (context, child) {
        // Same tree at every t (no early `return child` at t == 1): changing
        // the shape when the entrance ends would remount the child and drop
        // its state (a half-typed field, a playing video).
        final t = entrance.value;
        final eased = Curves.easeOutBack.transform(t);
        Widget moved = Transform.translate(
          offset: Offset(0, 18 * (1 - eased)),
          child: child,
        );
        if (widget.flip) {
          moved = Transform(
            alignment: Alignment.topCenter,
            transform: Matrix4.identity()
              ..setEntry(3, 2, .0015)
              ..rotateX(-(1 - Curves.easeOutCubic.transform(t)) * pi / 2.6),
            child: moved,
          );
        }
        return Opacity(opacity: _span(t, 0, .5), child: moved);
      },
    );
  }
}

/// Shakes [child] (±8°, 3 wobbles) each time [trigger] changes; used for
/// locked padlocks, waiting cards and wrapped gifts.
class Wiggle extends StatefulWidget {
  const Wiggle({super.key, required this.child, this.trigger});
  final Widget child;
  final Object? trigger;
  @override
  State<Wiggle> createState() => _WiggleState();
}

class _WiggleState extends State<Wiggle> with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 520),
  );

  @override
  void didUpdateWidget(Wiggle old) {
    super.didUpdateWidget(old);
    if (widget.trigger != old.trigger && !KeoBong.still(context)) {
      _controller.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _controller,
    child: widget.child,
    builder: (context, child) => Transform.rotate(
      angle:
          .14 *
          sin(_controller.value * pi * 6) *
          (1 - _controller.value) *
          (_controller.isAnimating ? 1 : 0),
      child: child,
    ),
  );
}

/// Turns [front] over to [back] around the vertical axis when [flipped].
class FlipCard extends StatefulWidget {
  const FlipCard({
    super.key,
    required this.front,
    required this.back,
    required this.flipped,
  });
  final Widget front, back;
  final bool flipped;
  @override
  State<FlipCard> createState() => _FlipCardState();
}

class _FlipCardState extends State<FlipCard> {
  @override
  void didUpdateWidget(FlipCard old) {
    super.didUpdateWidget(old);
    // A reveal twinkles (behind the Sounds switch).
    if (widget.flipped && !old.flipped) {
      MiyoriFeedback.sound(MiyoriSound.twinkle, context);
    }
  }

  Widget get front => widget.front;
  Widget get back => widget.back;
  bool get flipped => widget.flipped;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(end: flipped ? 1 : 0),
    duration: KeoBong.still(context)
        ? Duration.zero
        : const Duration(milliseconds: 620),
    curve: Curves.easeInOutBack,
    builder: (context, t, _) {
      final angle = t * pi;
      final showBack = angle > pi / 2;
      return Transform(
        alignment: Alignment.center,
        transform: Matrix4.identity()
          ..setEntry(3, 2, .0012)
          ..rotateY(angle),
        child: showBack
            ? Transform(
                alignment: Alignment.center,
                transform: Matrix4.rotationY(pi),
                child: back,
              )
            : front,
      );
    },
  );
}

/// A Polaroid that slides out of the camera slot and develops from white.
class Develop extends StatefulWidget {
  const Develop({super.key, required this.child});
  final Widget child;
  @override
  State<Develop> createState() => _DevelopState();
}

class _DevelopState extends State<Develop>
    with SingleTickerProviderStateMixin, _Entrance {
  @override
  Duration get entranceLength => const Duration(milliseconds: 1700);

  @override
  void initState() {
    super.initState();
    // The print slides out with a paper rustle (not under Reduce Motion,
    // where the entrance jumps straight to the end).
    entrance.addStatusListener((status) {
      if (status == AnimationStatus.forward && mounted) {
        MiyoriFeedback.sound(MiyoriSound.rustle, context);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    if (KeoBong.still(context)) return widget.child;
    return AnimatedBuilder(
      animation: entrance,
      child: widget.child,
      builder: (context, child) {
        // Same tree at every t, so a video in [child] keeps playing when the
        // reveal ends (see StaggerIn).
        final t = entrance.value;
        final slide = Curves.easeOutBack.transform(_span(t, 0, .35));
        final develop = Curves.easeInOut.transform(_span(t, .25, 1));
        return Transform.translate(
          offset: Offset(0, -36 * (1 - slide)),
          child: Transform.rotate(
            angle: -.05 * (1 - slide),
            child: Stack(
              children: [
                child!,
                Positioned.fill(
                  child: IgnorePointer(
                    child: ColoredBox(
                      color: const Color(0xfffff8f2)
                          .withValues(alpha: 1 - develop),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

OverlayEntry? _overlay(
  BuildContext context,
  Widget Function(VoidCallback done) build, {
  OverlayState? into,
}) {
  final overlay = into ?? Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return null;
  late OverlayEntry entry;
  var removed = false;
  entry = OverlayEntry(
    builder: (_) => IgnorePointer(
      child: build(() {
        if (removed) return;
        removed = true;
        entry.remove();
      }),
    ),
  );
  overlay.insert(entry);
  return entry;
}

Offset _centerOf(BuildContext context) {
  final box = context.findRenderObject();
  if (box is RenderBox && box.hasSize && box.attached) {
    return box.localToGlobal(box.size.center(Offset.zero));
  }
  final size = MediaQuery.sizeOf(context);
  return Offset(size.width / 2, size.height * .7);
}

/// Love Ping: 3–6 hearts float up along curved paths (±15° sway, 900 ms
/// fade) from [from] or from the widget that owns [context].
void flyHearts(BuildContext context, {Offset? from, int count = 5}) {
  MiyoriFeedback.light(context);
  if (KeoBong.still(context)) return;
  final start = from ?? _centerOf(context);
  _overlay(
    context,
    (done) => _OverlayPlayer(
      length: Duration(milliseconds: 900 + 90 * count),
      onDone: done,
      painter: (t) => _HeartsPainter(t, start, count.clamp(3, 6)),
    ),
  );
}

/// Screen effect for sending something to your partner: a soft rain of
/// hearts rises over the whole screen (like a message effect).
void heartRain(BuildContext context) {
  MiyoriFeedback.medium(context);
  MiyoriFeedback.sound(MiyoriSound.send, context);
  if (KeoBong.still(context)) return;
  if (MiyoriFeedback.effectsLight(context)) {
    // Effects: Light keeps a few local hearts instead of the full rain.
    final size = MediaQuery.sizeOf(context);
    flyHearts(context, from: Offset(size.width / 2, size.height * .7));
    return;
  }
  _overlay(
    context,
    (done) => _OverlayPlayer(
      length: const Duration(milliseconds: 1900),
      onDone: done,
      painter: HeartRainPainter.new,
    ),
  );
}

/// The [heartRain] painter (also used by the pairing moment).
class HeartRainPainter extends CustomPainter {
  HeartRainPainter(this.t);
  final double t;
  static const _colors = [
    Color(0xffde4a74),
    Color(0xffff8fab),
    Color(0xffffc2d1),
    Color(0xffc8a2ff),
  ];
  @override
  void paint(Canvas canvas, Size size) {
    final random = Random(7);
    for (var i = 0; i < 26; i++) {
      final delay = random.nextDouble() * .45;
      final local = ((t - delay) / .55).clamp(0.0, 1.0);
      if (local == 0 || local == 1) continue;
      final x = random.nextDouble() * size.width + sin(local * pi * 2 + i) * 18;
      final y = size.height * (1.05 - local * 1.15);
      final scale = .6 + random.nextDouble() * .9;
      final fade = local < .15
          ? local / .15
          : (local > .8 ? (1 - local) / .2 : 1.0);
      final paint = Paint()
        ..color = _colors[i % _colors.length].withValues(alpha: .9 * fade);
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(sin(local * pi + i) * .3);
      canvas.scale(scale);
      final heart = Path()
        ..moveTo(0, 6)
        ..cubicTo(-14, -4, -8, -16, 0, -8)
        ..cubicTo(8, -16, 14, -4, 0, 6)
        ..close();
      canvas.scale(1.4);
      canvas.drawPath(heart, paint);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(HeartRainPainter old) => old.t != t;
}

/// Full-screen celebration: candy confetti rains down while the user's
/// chibi pops up cheering with a [text] sticker. Pass [overlay] when
/// [context] sits above the overlay (e.g. a Navigator's own context).
void celebrate(BuildContext context, {String? text, OverlayState? overlay}) {
  MiyoriFeedback.medium(context);
  MiyoriFeedback.sound(MiyoriSound.chime, context);
  if (KeoBong.still(context)) return;
  if (MiyoriFeedback.effectsLight(context)) {
    final size = MediaQuery.sizeOf(context);
    flyHearts(context, from: Offset(size.width / 2, size.height * .7));
    return;
  }
  final world = context.getInheritedWidgetOfExactType<WorldScope>()?.notifier;
  final avatar = (world == null ? null : myAvatar(world));
  final label = text == null ? null : context.miyoriLabel(text);
  _overlay(
    context,
    (done) => _Celebration(avatar: avatar, text: label, onDone: done),
    into: overlay,
  );
}

/// Camera shutter: the iris closes and opens while the screen flashes.
void cameraFlash(BuildContext context) {
  MiyoriFeedback.medium(context);
  MiyoriFeedback.click(context);
  if (KeoBong.still(context)) return;
  _overlay(
    context,
    (done) => _OverlayPlayer(
      length: const Duration(milliseconds: 520),
      onDone: done,
      painter: _ShutterPainter.new,
    ),
  );
}

class _OverlayPlayer extends StatefulWidget {
  const _OverlayPlayer({
    required this.length,
    required this.onDone,
    required this.painter,
  });
  final Duration length;
  final VoidCallback onDone;
  final CustomPainter Function(double t) painter;
  @override
  State<_OverlayPlayer> createState() => _OverlayPlayerState();
}

class _OverlayPlayerState extends State<_OverlayPlayer>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: widget.length,
  );
  @override
  void initState() {
    super.initState();
    _controller.forward().whenCompleteOrCancel(widget.onDone);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _controller,
    builder: (context, _) => CustomPaint(
      painter: widget.painter(_controller.value),
      size: Size.infinite,
    ),
  );
}

class _HeartsPainter extends CustomPainter {
  _HeartsPainter(this.t, this.start, this.count);
  final double t;
  final Offset start;
  final int count;
  @override
  void paint(Canvas canvas, Size size) {
    final random = Random(count * 31);
    final total = 900 + 90 * count;
    for (var i = 0; i < count; i++) {
      final local = _span(t, i * 90 / total, (i * 90 + 900) / total);
      if (local == 0 || local == 1) continue;
      final side = random.nextBool() ? 1 : -1;
      final end =
          start +
          Offset(
            side * (30 + random.nextDouble() * 110),
            -(220 + random.nextDouble() * 160),
          );
      final control =
          start + Offset(-side * (60 + random.nextDouble() * 90), -110);
      final e = Curves.easeOutCubic.transform(local);
      final at = Offset.lerp(
        Offset.lerp(start, control, e)!,
        Offset.lerp(control, end, e)!,
        e,
      )!;
      final scale = .5 + .7 * Curves.easeOutBack.transform(_span(local, 0, .3));
      final alpha = 1 - _span(local, .65, 1);
      canvas.save();
      canvas.translate(at.dx, at.dy);
      canvas.rotate(sin(local * pi * 2 + i) * .26);
      final r = (11 + random.nextDouble() * 7) * scale;
      paintHeart(
        canvas,
        Offset.zero,
        r,
        (i.isEven ? KeoBong.heart : const Color(0xffff8fab)).withValues(
          alpha: alpha,
        ),
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _HeartsPainter old) => old.t != t;
}

class _ShutterPainter extends CustomPainter {
  _ShutterPainter(this.t);
  final double t;
  @override
  void paint(Canvas canvas, Size size) {
    final area = Offset.zero & size;
    final close = t < .4
        ? Curves.easeIn.transform(_span(t, 0, .4))
        : 1 - Curves.easeOut.transform(_span(t, .4, 1));
    final radius = size.longestSide * .75 * (1 - close);
    canvas.drawPath(
      Path()
        ..fillType = PathFillType.evenOdd
        ..addRect(area)
        ..addOval(Rect.fromCircle(center: area.center, radius: radius)),
      Paint()..color = const Color(0xff2a1620).withValues(alpha: .92),
    );
    final flash = t < .35 ? 0.0 : 1 - _span(t, .35, 1);
    canvas.drawRect(
      area,
      Paint()..color = Colors.white.withValues(alpha: .85 * flash),
    );
  }

  @override
  bool shouldRepaint(covariant _ShutterPainter old) => old.t != t;
}

class _Celebration extends StatefulWidget {
  const _Celebration({this.avatar, this.text, required this.onDone});
  final Json? avatar;
  final String? text;
  final VoidCallback onDone;
  @override
  State<_Celebration> createState() => _CelebrationState();
}

class _CelebrationState extends State<_Celebration>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2300),
  );
  @override
  void initState() {
    super.initState();
    _controller.forward().whenCompleteOrCancel(widget.onDone);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final chibi = Chibi.of(
      widget.avatar,
      mood: ChibiMood.happy,
      pose: ChibiPose.cheer,
      full: true,
      size: 104,
    );
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final t = _controller.value;
        final up = Curves.easeOutBack.transform(_span(t, 0, .22));
        final down = Curves.easeInCubic.transform(_span(t, .82, 1));
        final rise = up - down;
        final hop = sin(_span(t, .25, .6) * pi * 2).abs() * 10;
        return Stack(
          children: [
            Positioned.fill(child: CustomPaint(painter: _ConfettiPainter(t))),
            Positioned(
              left: 0,
              right: 0,
              bottom: -170 + 200 * rise + hop,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (widget.text != null)
                    Transform.scale(
                      scale: Curves.easeOutBack.transform(_span(t, .12, .3)),
                      child: Sticker(widget.text!, angle: -.06),
                    ),
                  const SizedBox(height: 6),
                  chibi,
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _ConfettiPainter extends CustomPainter {
  _ConfettiPainter(this.t);
  final double t;
  @override
  void paint(Canvas canvas, Size size) {
    final random = Random(17);
    final paint = Paint();
    final alpha = 1 - _span(t, .78, 1);
    for (var i = 0; i < 34; i++) {
      final x = random.nextDouble() * size.width;
      final delay = random.nextDouble() * .35;
      final fall = _span(t, delay, delay + .65);
      if (fall == 0) continue;
      final y = -20 + (size.height * .85) * Curves.easeIn.transform(fall);
      final sway = sin(fall * pi * 3 + i) * 18;
      final at = Offset(x + sway, y);
      final color = BurstPainter._confetti[i % BurstPainter._confetti.length]
          .withValues(alpha: alpha);
      canvas.save();
      canvas.translate(at.dx, at.dy);
      canvas.rotate(fall * 8 + i);
      switch (i % 3) {
        case 0:
          paintHeart(canvas, Offset.zero, 7, color);
        case 1:
          canvas.drawPath(sparklePath(Offset.zero, 7), paint..color = color);
        default:
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromCenter(center: Offset.zero, width: 11, height: 6),
              const Radius.circular(2),
            ),
            paint..color = color,
          );
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _ConfettiPainter old) => old.t != t;
}

/// Page transition layered over the platform one: the new page lands with a
/// soft jelly overshoot (0.94 → 1).
Widget jellyTransition(
  BuildContext context,
  Animation<double> animation,
  Widget child,
) {
  if (KeoBong.still(context)) return child;
  return AnimatedBuilder(
    animation: animation,
    child: child,
    builder: (context, child) {
      final t = animation.value;
      if (t == 1 || t == 0) return child!;
      final forward = animation.status != AnimationStatus.reverse;
      final scale = forward
          ? .94 + .06 * Curves.easeOutBack.transform(t)
          : .96 + .04 * t;
      return Transform.scale(scale: scale, child: child);
    },
  );
}

enum TreasureKind { gift, capsule, cookie }

/// Hand-drawn keepsake that opens: a gift box loses its lid, a time capsule
/// rises from the soil and pops, a fortune cookie cracks and slips out its
/// note. Tapping while closed wiggles it.
class Treasure extends StatefulWidget {
  const Treasure({
    super.key,
    required this.kind,
    this.opening = false,
    this.onOpened,
    this.size = 150,
    this.locked = false,
  });
  final TreasureKind kind;
  final bool opening, locked;
  final VoidCallback? onOpened;
  final double size;
  @override
  State<Treasure> createState() => _TreasureState();
}

class _TreasureState extends State<Treasure> with TickerProviderStateMixin {
  late final _open = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1500),
  );
  late final _shake = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 560),
  );
  int _burst = 0;

  @override
  void initState() {
    super.initState();
    _open.addStatusListener((status) {
      if (status == AnimationStatus.completed) widget.onOpened?.call();
    });
    if (widget.opening) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _play());
    }
  }

  void _play() {
    if (!mounted) return;
    if (KeoBong.still(context)) {
      _open.value = 1;
      widget.onOpened?.call();
      return;
    }
    MiyoriFeedback.medium(context);
    _shake.forward(from: 0).whenComplete(() {
      if (!mounted) return;
      MiyoriFeedback.sound(
        widget.kind == TreasureKind.capsule
            ? MiyoriSound.pop
            : MiyoriSound.rustle,
        context,
      );
      setState(() => _burst++);
      _open.forward(from: 0);
    });
  }

  @override
  void didUpdateWidget(Treasure old) {
    super.didUpdateWidget(old);
    if (widget.opening && !old.opening) _play();
  }

  @override
  void dispose() {
    _open.dispose();
    _shake.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return GestureDetector(
      onTap: widget.opening || KeoBong.still(context)
          ? null
          : () {
              MiyoriFeedback.selection(context);
              _shake.forward(from: 0);
            },
      child: ExcludeSemantics(
        child: Burst(
          trigger: _burst == 0 ? null : _burst,
          kind: widget.kind == TreasureKind.gift
              ? BurstKind.confetti
              : BurstKind.sparkles,
          count: 14,
          radius: widget.size * .62,
          child: AnimatedBuilder(
            animation: Listenable.merge([_open, _shake]),
            builder: (context, _) => CustomPaint(
              size: Size.square(widget.size),
              painter: _TreasurePainter(
                widget.kind,
                open: _open.value,
                shake: _shake.isAnimating
                    ? sin(_shake.value * pi * 6) * (1 - _shake.value)
                    : 0,
                locked: widget.locked,
                dark: dark,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TreasurePainter extends CustomPainter {
  _TreasurePainter(
    this.kind, {
    required this.open,
    required this.shake,
    required this.locked,
    required this.dark,
  });
  final TreasureKind kind;
  final double open, shake;
  final bool locked, dark;

  static final _line = Paint()
    ..color = KeoBong.line
    ..style = PaintingStyle.stroke
    ..strokeWidth = 2.6
    ..strokeJoin = StrokeJoin.round
    ..strokeCap = StrokeCap.round;

  void _shape(Canvas c, Path path, Color fill) {
    c.drawPath(path, Paint()..color = fill);
    c.drawPath(path, _line);
  }

  void _glow(Canvas c, Offset at, double r, double t) {
    if (t <= 0) return;
    c.drawCircle(
      at,
      r,
      Paint()
        ..shader = RadialGradient(
          colors: [
            const Color(0xfffff1b8).withValues(alpha: .85 * t),
            const Color(0xfffff1b8).withValues(alpha: 0),
          ],
        ).createShader(Rect.fromCircle(center: at, radius: r)),
    );
    final ray = Paint()
      ..color = KeoBong.sparkle.withValues(alpha: .7 * t)
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 8; i++) {
      final a = -pi / 2 + (i - 3.5) * .32;
      final d = Offset(cos(a), sin(a));
      c.drawLine(at + d * r * .45, at + d * r * (.45 + .4 * t), ray);
    }
  }

  @override
  void paint(Canvas c, Size s) {
    final w = s.width, h = s.height;
    c.save();
    c.translate(w / 2, h * .92);
    c.rotate(shake * .16);
    c.translate(-w / 2, -h * .92);
    c.drawOval(
      Rect.fromCenter(
        center: Offset(w / 2, h * .93),
        width: w * .62,
        height: h * .07,
      ),
      Paint()..color = KeoBong.line.withValues(alpha: .13),
    );
    switch (kind) {
      case TreasureKind.gift:
        _gift(c, w, h);
      case TreasureKind.capsule:
        _capsule(c, w, h);
      case TreasureKind.cookie:
        _cookie(c, w, h);
    }
    if (locked) _padlock(c, Offset(w * .78, h * .3), w * .1);
    c.restore();
  }

  void _gift(Canvas c, double w, double h) {
    final lidT = Curves.easeOutBack.transform(_span(open, 0, .5));
    _glow(c, Offset(w / 2, h * .48), w * .55, _span(open, .1, .6));
    final body = RRect.fromLTRBR(
      w * .2,
      h * .48,
      w * .8,
      h * .9,
      const Radius.circular(8),
    );
    _shape(c, Path()..addRRect(body), const Color(0xffffb3c4));
    c.drawRect(
      Rect.fromLTRB(w * .45, h * .48, w * .55, h * .9),
      Paint()..color = KeoBong.strawberry,
    );
    for (var i = 0; i < 3; i++) {
      final rise = _span(open, .3 + i * .1, .9 + i * .03);
      if (rise == 0 || rise == 1) continue;
      paintHeart(
        c,
        Offset(w * (.4 + i * .1), h * (.5 - .4 * rise)),
        7 + i * 2.0,
        KeoBong.heart.withValues(alpha: 1 - rise),
      );
    }
    c.save();
    c.translate(w * .5 - w * .32 * lidT, h * .46 - h * .34 * lidT);
    c.rotate(-.7 * lidT);
    final lid = RRect.fromLTRBR(
      -w * .34,
      -h * .07,
      w * .34,
      h * .05,
      const Radius.circular(7),
    );
    _shape(c, Path()..addRRect(lid), const Color(0xffffc6d3));
    c.drawRect(
      Rect.fromLTRB(-w * .05, -h * .07 + 1.3, w * .05, h * .05 - 1.3),
      Paint()..color = KeoBong.strawberry,
    );
    for (final side in [-1.0, 1.0]) {
      _shape(
        c,
        Path()
          ..moveTo(0, -h * .07)
          ..cubicTo(
            side * w * .2,
            -h * .22,
            side * w * .2,
            -h * .02,
            0,
            -h * .07,
          )
          ..close(),
        KeoBong.heart,
      );
    }
    c.drawCircle(
      Offset(0, -h * .07),
      w * .035,
      Paint()..color = KeoBong.strawberry,
    );
    c.restore();
  }

  void _capsule(Canvas c, double w, double h) {
    final rise = Curves.easeOutCubic.transform(_span(open, 0, .45));
    final pop = Curves.easeOutBack.transform(_span(open, .45, .75));
    final soil = Paint()..color = const Color(0xffa8795c);
    final random = Random(5);
    for (var i = 0; i < 7; i++) {
      final fly = _span(open, .05, .55);
      if (fly == 0 || fly == 1) continue;
      final a = -pi / 2 + (random.nextDouble() - .5) * 2.2;
      c.drawCircle(
        Offset(w / 2, h * .86) +
            Offset(cos(a), sin(a)) * w * .4 * fly +
            Offset(0, h * .3 * fly * fly),
        3.5,
        soil..color = const Color(0xffa8795c).withValues(alpha: 1 - fly),
      );
    }
    _glow(c, Offset(w / 2, h * .3), w * .5, _span(open, .55, .9));
    final top = h * (.62 - .3 * rise);
    final pill = RRect.fromLTRBR(
      w * .32,
      top,
      w * .68,
      top + h * .34,
      Radius.circular(w * .18),
    );
    c.save();
    c.clipRect(Rect.fromLTRB(0, 0, w, h * .86));
    _shape(c, Path()..addRRect(pill), const Color(0xffffe08a));
    c.drawRect(
      Rect.fromLTRB(w * .32 + 1.3, top + h * .14, w * .68 - 1.3, top + h * .19),
      Paint()..color = const Color(0xff9ccdf5),
    );
    c.drawCircle(
      Offset(w / 2, top + h * .25),
      w * .035,
      Paint()..color = KeoBong.heart,
    );
    c.restore();
    c.save();
    c.translate(w / 2 + w * .2 * pop, top - h * .22 * pop);
    c.rotate(.6 * pop);
    if (rise > .02 || open == 0) {
      final cap = Path()
        ..addArc(Rect.fromLTRB(-w * .18, 0, w * .18, w * .36), pi, pi)
        ..close();
      c.save();
      if (open == 0) c.clipRect(Rect.fromLTRB(-w, -h, w, h * .86 - top));
      _shape(c, cap, const Color(0xffffc6d3));
      c.restore();
    }
    c.restore();
    _shape(
      c,
      Path()
        ..moveTo(w * .1, h * .9)
        ..quadraticBezierTo(w * .5, h * .74, w * .9, h * .9)
        ..close(),
      dark ? const Color(0xff6d4a3a) : const Color(0xffc99a76),
    );
    for (final x in [.24, .5, .74]) {
      c.drawCircle(Offset(w * x, h * .885), 3, Paint()..color = KeoBong.grass);
    }
  }

  void _cookie(Canvas c, double w, double h) {
    final crack = Curves.easeOutBack.transform(_span(open, 0, .45));
    final slip = Curves.easeOutCubic.transform(_span(open, .35, .9));
    if (slip > 0) {
      c.save();
      c.translate(w * .5 + w * .28 * slip, h * .58 - h * .12 * slip);
      c.rotate(-.12 * slip);
      final note = RRect.fromLTRBR(
        -w * .3,
        -h * .06,
        w * .3,
        h * .06,
        const Radius.circular(3),
      );
      _shape(c, Path()..addRRect(note), Colors.white);
      final ink = Paint()
        ..color = KeoBong.muted
        ..strokeWidth = 1.6
        ..strokeCap = StrokeCap.round;
      c.drawLine(Offset(-w * .22, -h * .015), Offset(w * .18, -h * .015), ink);
      c.drawLine(Offset(-w * .22, h * .02), Offset(w * .06, h * .02), ink);
      paintHeart(c, Offset(w * .2, h * .02), 4, KeoBong.heart);
      c.restore();
    }
    const dough = Color(0xfff3c46f), shade = Color(0xffdf9f45);
    for (final side in [-1.0, 1.0]) {
      c.save();
      c.translate(w * .5, h * .75);
      c.translate(side * w * .1 * crack, 0);
      c.rotate(side * .45 * crack);
      final half = Path()
        ..moveTo(0, -h * .32)
        ..cubicTo(
          side * w * .5,
          -h * .38,
          side * w * .5,
          h * .02,
          side * w * .06,
          h * .02,
        )
        ..quadraticBezierTo(side * w * .14, -h * .14, 0, -h * .14)
        ..close();
      _shape(c, half, dough);
      c.drawPath(
        Path()
          ..moveTo(side * w * .08, -h * .27)
          ..quadraticBezierTo(side * w * .3, -h * .25, side * w * .3, -h * .1),
        Paint()
          ..color = shade
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..strokeCap = StrokeCap.round,
      );
      c.restore();
    }
  }

  void _padlock(Canvas c, Offset at, double r) {
    _shape(
      c,
      Path()..addArc(
        Rect.fromCircle(center: at - Offset(0, r * .3), radius: r * .62),
        pi,
        pi,
      ),
      Colors.transparent,
    );
    _shape(
      c,
      Path()..addRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: at + Offset(0, r * .4),
            width: r * 1.8,
            height: r * 1.4,
          ),
          Radius.circular(r * .35),
        ),
      ),
      KeoBong.sparkle,
    );
    c.drawCircle(
      at + Offset(0, r * .35),
      r * .2,
      Paint()..color = KeoBong.line,
    );
  }

  @override
  bool shouldRepaint(covariant _TreasurePainter old) =>
      old.open != open ||
      old.shake != shake ||
      old.locked != locked ||
      old.dark != dark;
}

/// An envelope whose heart seal pops, flap lifts and letter slides up.
class Envelope extends StatefulWidget {
  const Envelope({
    super.key,
    this.color = const Color(0xffffd3dc),
    this.opening = false,
    this.locked = false,
    this.onOpened,
    this.width = 190,
  });
  final Color color;
  final bool opening, locked;
  final VoidCallback? onOpened;
  final double width;
  @override
  State<Envelope> createState() => _EnvelopeState();
}

class _EnvelopeState extends State<Envelope> with TickerProviderStateMixin {
  late final _open = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  );
  int _wiggle = 0;

  @override
  void initState() {
    super.initState();
    _open.addStatusListener((status) {
      if (status == AnimationStatus.completed) widget.onOpened?.call();
    });
  }

  @override
  void didUpdateWidget(Envelope old) {
    super.didUpdateWidget(old);
    if (widget.opening && !old.opening) {
      if (KeoBong.still(context)) {
        _open.value = 1;
        widget.onOpened?.call();
      } else {
        MiyoriFeedback.light(context);
        MiyoriFeedback.sound(MiyoriSound.rustle, context);
        _open.forward(from: 0);
      }
    }
  }

  @override
  void dispose() {
    _open.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: widget.locked ? () => setState(() => _wiggle++) : null,
    child: ExcludeSemantics(
      child: Wiggle(
        trigger: _wiggle,
        child: AnimatedBuilder(
          animation: _open,
          builder: (context, _) => CustomPaint(
            size: Size(widget.width, widget.width * .82),
            painter: _EnvelopePainter(_open.value, widget.color, widget.locked),
          ),
        ),
      ),
    ),
  );
}

class _EnvelopePainter extends CustomPainter {
  _EnvelopePainter(this.t, this.color, this.locked);
  final double t;
  final Color color;
  final bool locked;
  @override
  void paint(Canvas c, Size s) {
    final w = s.width, h = s.height;
    final line = Paint()
      ..color = KeoBong.line
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.6
      ..strokeJoin = StrokeJoin.round;
    void shape(Path p, Color fill) {
      c.drawPath(p, Paint()..color = fill);
      c.drawPath(p, line);
    }

    final seal = _span(t, 0, .2);
    final flap = Curves.easeInOutCubic.transform(_span(t, .12, .5));
    final letter = Curves.easeOutBack.transform(_span(t, .45, 1));
    final top = h * .36, bottom = h * .96, left = w * .06, right = w * .94;
    final back = Color.lerp(color, KeoBong.line, .12)!;
    shape(
      Path()..addRRect(
        RRect.fromLTRBR(left, top, right, bottom, const Radius.circular(10)),
      ),
      back,
    );
    final tipY = top + (h * .34) * (1 - 2 * flap);
    final flapPath = Path()
      ..moveTo(left, top)
      ..lineTo(w / 2, tipY)
      ..lineTo(right, top)
      ..close();
    if (flap > .5) shape(flapPath, Color.lerp(color, Colors.white, .2)!);
    final lift = h * .42 * letter;
    final paper = RRect.fromLTRBR(
      w * .14,
      top + h * .06 - lift,
      w * .86,
      bottom - h * .08 - lift,
      const Radius.circular(6),
    );
    shape(Path()..addRRect(paper), const Color(0xfffffaf5));
    final ink = Paint()
      ..color = KeoBong.muted.withValues(alpha: .7)
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 3; i++) {
      final y = paper.top + 16 + i * 11;
      if (y > paper.bottom - 6) break;
      c.drawLine(
        Offset(paper.left + 14, y),
        Offset(paper.right - (i == 2 ? 44 : 14), y),
        ink,
      );
    }
    if (letter > 0) {
      paintHeart(c, Offset(paper.right - 22, paper.top + 38), 6, KeoBong.heart);
    }
    shape(
      Path()
        ..moveTo(left, top + 4)
        ..lineTo(w / 2, h * .72)
        ..lineTo(right, top + 4)
        ..lineTo(right, bottom - 8)
        ..quadraticBezierTo(right, bottom, right - 8, bottom)
        ..lineTo(left + 8, bottom)
        ..quadraticBezierTo(left, bottom, left, bottom - 8)
        ..close(),
      color,
    );
    if (flap <= .5) shape(flapPath, Color.lerp(color, Colors.white, .12)!);
    if (seal < 1) {
      final r = w * .075;
      final at = Offset(w / 2, tipY - 2);
      final split = seal * r * 1.4;
      for (final side in [-1.0, 1.0]) {
        c.save();
        c.clipRect(
          side < 0
              ? Rect.fromLTRB(0, 0, at.dx, h)
              : Rect.fromLTRB(at.dx, 0, w, h),
        );
        c.translate(side * split, split * .4);
        c.rotate(side * seal * .5);
        paintHeart(c, at, r, KeoBong.strawberry.withValues(alpha: 1 - seal));
        c.restore();
      }
    }
    if (locked) {
      final at = Offset(w / 2, bottom - h * .18);
      final r = w * .075;
      c.drawArc(
        Rect.fromCircle(center: at - Offset(0, r * .5), radius: r * .7),
        pi,
        pi,
        false,
        line,
      );
      final body = RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: at + Offset(0, r * .4),
          width: r * 2,
          height: r * 1.5,
        ),
        Radius.circular(r * .4),
      );
      c.drawRRect(body, Paint()..color = KeoBong.sparkle);
      c.drawRRect(body, line);
      c.drawCircle(
        at + Offset(0, r * .35),
        r * .22,
        Paint()..color = KeoBong.line,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _EnvelopePainter old) =>
      old.t != t || old.color != color || old.locked != locked;
}

/// Big 3‑2‑1 countdown for the photobooth timer; completes when it ends.
Future<void> shutterCountdown(BuildContext context, {int from = 3}) async {
  if (KeoBong.still(context)) return;
  final done = Completer<void>();
  _overlay(
    context,
    (close) => _Countdown(
      from: from,
      onDone: () {
        close();
        if (!done.isCompleted) done.complete();
      },
    ),
  );
  return done.future;
}

class _Countdown extends StatefulWidget {
  const _Countdown({required this.from, required this.onDone});
  final int from;
  final VoidCallback onDone;
  @override
  State<_Countdown> createState() => _CountdownState();
}

class _CountdownState extends State<_Countdown>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: 650 * widget.from),
  );
  @override
  void initState() {
    super.initState();
    _controller.forward().whenCompleteOrCancel(widget.onDone);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _controller,
    builder: (context, _) {
      final step = _controller.value * widget.from;
      final number = widget.from - step.floor().clamp(0, widget.from - 1);
      final local = step - step.floor();
      return Center(
        child: Opacity(
          opacity: 1 - _span(local, .7, 1),
          child: Transform.scale(
            scale: .4 + .8 * Curves.easeOutBack.transform(_span(local, 0, .4)),
            child: PopNumber('$number', size: 120),
          ),
        ),
      );
    },
  );
}

/// One-shot "I'm selected!" motion for a tab icon. Every style starts with a
/// 0.6 → 1 pop; then the home hops, the book flips, the heart beats, the
/// grid spins and the people wiggle.
class IconHop extends StatefulWidget {
  const IconHop({super.key, required this.child, this.style = 0});
  final Widget child;
  final int style;
  @override
  State<IconHop> createState() => _IconHopState();
}

class _IconHopState extends State<IconHop>
    with SingleTickerProviderStateMixin, _Entrance {
  @override
  Duration get entranceLength => const Duration(milliseconds: 620);

  @override
  Widget build(BuildContext context) {
    if (KeoBong.still(context)) return widget.child;
    return AnimatedBuilder(
      animation: entrance,
      child: widget.child,
      builder: (context, child) {
        final t = entrance.value;
        if (t == 1) return child!;
        final pop = .6 + .4 * Curves.easeOutBack.transform(_span(t, 0, .45));
        final m = _span(t, .2, 1);
        final fade = 1 - m;
        final matrix = Matrix4.identity()..setEntry(3, 2, .002);
        switch (widget.style % 5) {
          case 0:
            matrix.translateByDouble(0, -7 * sin(pi * m), 0, 1);
          case 1:
            matrix.rotateY(2 * pi * Curves.easeInOut.transform(m));
          case 2:
            final beat = sin(m * pi * 4).abs() * .28 * fade;
            matrix.scaleByDouble(1 + beat, 1 + beat, 1, 1);
          case 3:
            matrix.rotateZ(pi / 2 * Curves.easeOutBack.transform(m));
          default:
            matrix.rotateZ(.32 * sin(m * pi * 4) * fade);
        }
        matrix.scaleByDouble(pop, pop, 1, 1);
        return Transform(
          alignment: Alignment.center,
          transform: matrix,
          child: child,
        );
      },
    );
  }
}

/// A little camera flash that pops every few seconds (the chibi in a booth
/// scene "taking a photo").
class FlashPop extends StatelessWidget {
  const FlashPop({super.key, this.size = 64});
  final double size;
  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: AmbientPulse(
      every: const Duration(milliseconds: 4200),
      length: const Duration(milliseconds: 650),
      jitter: 1800,
      delay: const Duration(milliseconds: 1800),
      builder: (context, t, _) => CustomPaint(
        size: Size.square(size),
        painter: t == 0 ? null : _FlashPopPainter(t),
      ),
    ),
  );
}

class _FlashPopPainter extends CustomPainter {
  _FlashPopPainter(this.t);
  final double t;
  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final burst = Curves.easeOutCubic.transform(t);
    final alpha = 1 - _span(t, .35, 1);
    final r = size.width / 2;
    canvas.drawCircle(
      c,
      r * burst,
      Paint()
        ..shader = RadialGradient(
          colors: [
            Colors.white.withValues(alpha: .95 * alpha),
            Colors.white.withValues(alpha: 0),
          ],
        ).createShader(Rect.fromCircle(center: c, radius: r)),
    );
    final ray = Paint()
      ..color = Colors.white.withValues(alpha: alpha)
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 8; i++) {
      final a = i * pi / 4;
      final d = Offset(cos(a), sin(a));
      canvas.drawLine(c + d * r * .3 * burst, c + d * r * .85 * burst, ray);
    }
    canvas.drawPath(
      sparklePath(c, r * .28 * (1 + .4 * sin(pi * t))),
      Paint()..color = KeoBong.sparkle.withValues(alpha: alpha),
    );
  }

  @override
  bool shouldRepaint(covariant _FlashPopPainter old) => old.t != t;
}

/// Placeholder in the shape of content that is still loading, with a soft
/// highlight sweeping across it. The sweep is an [AmbientPulse], so it stays
/// still under `flutter test` and with Reduce Motion.
class Skeleton extends StatelessWidget {
  const Skeleton({
    super.key,
    this.width = double.infinity,
    this.height = 14,
    this.radius = 10,
  });

  /// A round placeholder, for avatars.
  const Skeleton.circle(double size, {super.key})
    : width = size,
      height = size,
      radius = 999;

  final double width, height, radius;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final base = Color.alphaBlend(
      scheme.primary.withValues(alpha: .07),
      scheme.surfaceContainerHighest,
    );
    final light = Color.alphaBlend(Colors.white.withValues(alpha: .55), base);
    return ExcludeSemantics(
      child: AmbientPulse(
        every: const Duration(milliseconds: 300),
        length: const Duration(milliseconds: 1100),
        jitter: 1,
        delay: Duration.zero,
        builder: (context, t, _) => Container(
          width: width,
          height: height,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(radius),
            gradient: LinearGradient(
              begin: Alignment(-1 + 3 * t - 1, 0),
              end: Alignment(3 * t - 1, 0),
              colors: [base, light, base],
            ),
          ),
        ),
      ),
    );
  }
}

/// Rows of [Skeleton]s standing in for a list (comments, photos, plans).
class SkeletonList extends StatelessWidget {
  const SkeletonList({super.key, this.rows = 3, this.avatar = true});
  final int rows;
  final bool avatar;

  @override
  Widget build(BuildContext context) => Semantics(
    label: context.miyoriLabel('Loading…'),
    liveRegion: true,
    child: Column(
      children: [
        for (var i = 0; i < rows; i++)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              children: [
                if (avatar) ...[
                  const Skeleton.circle(40),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      FractionallySizedBox(
                        widthFactor: i.isEven ? .55 : .4,
                        child: const Skeleton(height: 14),
                      ),
                      const SizedBox(height: 8),
                      FractionallySizedBox(
                        widthFactor: i.isEven ? .9 : .75,
                        child: const Skeleton(height: 12),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
    ),
  );
}
