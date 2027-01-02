import 'dart:io';
import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../core/cloud_love.dart' show LoveSignal;
import '../core/coupons.dart' show couponKind;
import '../core/domain.dart' show Json;
import '../core/virtual_gifts.dart' show GiftArtwork, virtualGiftKind;
import 'haptics.dart';
import 'keobong.dart';
import 'love_signal_art.dart';
import 'motion.dart';
import 'painted.dart';
import 'strings.dart';

/// What happens on screen after the two of you did something. Each action has
/// its own little scene made of painted things: a letter is folded and sealed,
/// a gift is boxed, a ticket is torn, a photo slides out. They play over the
/// page for about two seconds, never take a touch and never move the layout.
/// Reduce Motion skips them, Effects: Light leaves a few hearts.

double _span(double t, double a, double b) =>
    ((t - a) / (b - a)).clamp(0.0, 1.0);

double _pop(double t) => Curves.easeOutBack.transform(t);

/// Plays [builder] over everything for [length]. False when it did not.
bool _play(
  BuildContext context,
  Duration length,
  Widget Function(BuildContext context, double t, Size size) builder, {
  MiyoriSound? sound,
  VoidCallback? onEnd,
}) {
  MiyoriFeedback.medium(context);
  if (sound != null) MiyoriFeedback.sound(sound, context);
  if (KeoBong.still(context)) return false;
  if (MiyoriFeedback.effectsLight(context)) {
    final size = MediaQuery.sizeOf(context);
    flyHearts(context, from: Offset(size.width / 2, size.height * .6));
    return false;
  }
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return false;
  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (_) => IgnorePointer(
      child: ExcludeSemantics(
        child: _Scene(
          length: length,
          builder: builder,
          onDone: () {
            entry.remove();
            entry.dispose();
            onEnd?.call();
          },
        ),
      ),
    ),
  );
  overlay.insert(entry);
  return true;
}

class _Scene extends StatefulWidget {
  const _Scene({
    required this.length,
    required this.builder,
    required this.onDone,
  });
  final Duration length;
  final Widget Function(BuildContext context, double t, Size size) builder;
  final VoidCallback onDone;
  @override
  State<_Scene> createState() => _SceneState();
}

class _SceneState extends State<_Scene> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: widget.length);

  @override
  void initState() {
    super.initState();
    _c.forward().whenComplete(widget.onDone);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => AnimatedBuilder(
      animation: _c,
      builder: (context, _) => widget.builder(context, _c.value, box.biggest),
    ),
  );
}

class _Paint extends CustomPainter {
  const _Paint(this.t, this.draw);
  final double t;
  final void Function(Canvas canvas, Size size) draw;
  @override
  void paint(Canvas canvas, Size size) => draw(canvas, size);
  @override
  bool shouldRepaint(_Paint old) => old.t != t;
}

Widget _canvas(double t, void Function(Canvas canvas, Size size) draw) =>
    Positioned.fill(child: CustomPaint(painter: _Paint(t, draw)));

/// A soft light behind a scene, so it reads over any page.
void _glow(Canvas canvas, Offset at, double radius, double alpha, Color color) {
  if (alpha <= 0) return;
  canvas.drawCircle(
    at,
    radius,
    Paint()
      ..shader = RadialGradient(
        colors: [
          color.withValues(alpha: alpha),
          color.withValues(alpha: alpha * .8),
          color.withValues(alpha: 0),
        ],
        stops: const [0, .55, 1],
      ).createShader(Rect.fromCircle(center: at, radius: radius)),
  );
}

Color _light(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
    ? const Color(0xff4a2f52)
    : const Color(0xfffff3f0);

// ------------------------------------------------------------- love pings

/// Sending [signal]: the chibi of that ping acts it out in its own weather,
/// then folds into a paper plane and is gone to the other one.
void signalMoment(BuildContext context, LoveSignal signal) {
  final night = signal == LoveSignal.night;
  final glow = night ? const Color(0xff2b2350) : _light(context);
  final label = context.miyoriLabel(signal.title);
  precacheImage(
    AssetImage(loveSignalPainting(signal)),
    context,
    onError: (_, _) {},
  );
  _play(context, const Duration(milliseconds: 2700), sound: MiyoriSound.send, (
    context,
    t,
    size,
  ) {
    final w = size.width;
    final art = min(230.0, w * .56);
    final at = Offset(w / 2, size.height * .42);
    final come = _pop(_span(t, .02, .2));
    final fold = Curves.easeInCubic.transform(_span(t, .7, .8));
    final fly = _span(t, .78, 1);
    final there = 1 - _span(t, .74, .9);
    // Each ping moves its own way.
    final beat = _span(t, .2, .7);
    final (double grow, double turn) = switch (signal) {
      LoveSignal.hug => (1 + .1 * sin(beat * pi * 4).abs(), 0.0),
      LoveSignal.love => (1 + .07 * sin(beat * pi * 4).abs(), 0.0),
      LoveSignal.proud => (1.0, .06 * sin(beat * pi * 6)),
      LoveSignal.night => (1.0, .07 * sin(beat * pi * 2)),
      LoveSignal.morning => (1 + .06 * sin(beat * pi), 0.0),
      LoveSignal.kiss => (1.0, -.09 * sin(beat * pi)),
      _ => (1.0, .05 * sin(beat * pi * 4)),
    };
    // The plane loops once and leaves through the upper right corner.
    final way = Curves.easeInOutCubic.transform(fly);
    final planeAt =
        at +
        Offset(
          (w * .75) * way + 46 * sin(way * 2 * pi),
          -size.height * .5 * way * way + 40 * sin(way * pi),
        );
    return Stack(
      children: [
        _canvas(t, (canvas, size) {
          _glow(canvas, at, art * 1.25, .94 * come * there, glow);
          _signalBehind(canvas, signal, t, at, art, there);
        }),
        if (fold < 1)
          Positioned(
            left: at.dx - art / 2,
            top: at.dy - art / 2,
            child: Opacity(
              opacity: (come * 3).clamp(0.0, 1.0) * (1 - fold * fold),
              child: Transform.rotate(
                angle: turn + fold * .7,
                child: Transform.scale(
                  scale: max(0, (.3 + .7 * come) * grow * (1 - .8 * fold)),
                  child: LoveSignalArt(signal, size: art),
                ),
              ),
            ),
          ),
        _canvas(t, (canvas, size) {
          _signalBefore(canvas, signal, t, at, art, there);
          if (t > .74 && fly < 1) {
            for (var i = 1; i < 7; i++) {
              final back = Curves.easeInOutCubic.transform(
                max(0, fly - i * .07),
              );
              if (fly - i * .07 <= 0) continue;
              Painted.draw(
                canvas,
                'heart',
                at +
                    Offset(
                      (w * .75) * back + 46 * sin(back * 2 * pi),
                      -size.height * .5 * back * back + 40 * sin(back * pi),
                    ),
                15 - i * 1.3,
                alpha: 1 - i / 7,
              );
            }
            Painted.draw(
              canvas,
              'plane',
              planeAt,
              74 * _pop(_span(t, .74, .82)),
              angle: -.25 - .5 * sin(way * pi),
            );
          }
        }),
        Positioned(
          left: 16,
          right: 16,
          top: at.dy + art * .58,
          child: Center(
            child: Opacity(
              opacity: _span(t, .1, .2) * there,
              child: Transform.scale(
                scale: .6 + .4 * _pop(_span(t, .1, .28)),
                child: Sticker(label, angle: -.05),
              ),
            ),
          ),
        ),
      ],
    );
  });
}

void _signalBehind(
  Canvas canvas,
  LoveSignal signal,
  double t,
  Offset at,
  double art,
  double there,
) {
  switch (signal) {
    case LoveSignal.love:
      // One big heart beating behind.
      final beat = 1 + .09 * sin(_span(t, .2, .7) * pi * 4).abs();
      Painted.draw(
        canvas,
        'heart',
        at,
        art * 1.5 * _pop(_span(t, .04, .24)) * beat,
        alpha: .9 * there,
        pale: .25,
      );
    case LoveSignal.morning:
      final up = _pop(_span(t, .1, .42));
      Painted.draw(
        canvas,
        'sun',
        at + Offset(0, art * (.35 - .72 * up)),
        art * .95,
        alpha: _span(t, .1, .2) * there,
        angle: t * 1.4,
      );
    case LoveSignal.night:
      final down = Curves.easeOutCubic.transform(_span(t, .05, .4));
      Painted.draw(
        canvas,
        'moon',
        at + Offset(art * .46, art * (-.95 + .5 * down)),
        art * .46,
        alpha: down * there,
        angle: .1 * sin(t * 9),
      );
      for (var i = 0; i < 11; i++) {
        final a = i * 2.4, far = art * (.55 + .07 * (i % 5));
        Painted.draw(
          canvas,
          'star',
          at + Offset(cos(a) * far, sin(a) * far * .85),
          (11 + 4.0 * (i % 3)) * _pop(_span(t, .1 + i * .02, .24 + i * .02)),
          alpha: (.6 + .4 * sin(t * 22 + i * 2)) * there,
        );
      }
    case LoveSignal.thinking || LoveSignal.miss:
      // Thoughts rise as small clouds with a heart in each.
      for (var i = 0; i < 5; i++) {
        final p = _span(t, .16 + i * .07, .66 + i * .06);
        if (p <= 0 || p >= 1) continue;
        final side = i.isEven ? 1 : -1;
        final spot =
            at +
            Offset(
              side * art * (.34 + .13 * (i % 3)) + 8 * sin(p * 8 + i),
              art * (.05 - .75 * Curves.easeOut.transform(p)),
            );
        final size = art * (.2 + .12 * p);
        final alpha = min(1.0, p * 5) * (1 - _span(p, .75, 1)) * there;
        Painted.draw(canvas, 'puff-2', spot, size * 1.5, alpha: alpha);
        Painted.draw(canvas, 'heart', spot, size * .5, alpha: alpha);
      }
    case LoveSignal.proud:
      for (var i = 0; i < 12; i++) {
        final a = i * pi / 6 + t * .8;
        Painted.draw(
          canvas,
          'star',
          at + Offset(cos(a), sin(a)) * art * .68 * _pop(_span(t, .1, .36)),
          i.isEven ? 22 : 14,
          alpha: _span(t, .1, .2) * there,
          angle: a,
        );
      }
    default:
  }
}

void _signalBefore(
  Canvas canvas,
  LoveSignal signal,
  double t,
  Offset at,
  double art,
  double there,
) {
  switch (signal) {
    case LoveSignal.hug:
      // A ring of hearts draws in with every squeeze.
      final squeeze = sin(_span(t, .2, .7) * pi * 4).abs();
      for (var i = 0; i < 10; i++) {
        final a = i * pi / 5 + t * 2.2;
        final far = art * (.74 - .13 * squeeze) * _pop(_span(t, .1, .3));
        Painted.draw(
          canvas,
          i % 3 == 2 ? 'blossom' : 'heart',
          at + Offset(cos(a) * far, sin(a) * far * .88),
          i.isEven ? 30 : 21,
          alpha: _span(t, .1, .2) * there,
          angle: .3 * sin(a),
        );
      }
    case LoveSignal.kiss:
      // Kisses land one after the other.
      const marks = [
        (-.62, -.42, 78.0, -.35),
        (.6, -.28, 92.0, .3),
        (-.5, .34, 66.0, .2),
        (.52, .42, 74.0, -.2),
        (.06, -.68, 60.0, .1),
      ];
      for (var i = 0; i < marks.length; i++) {
        final (x, y, size, angle) = marks[i];
        final p = _span(t, .22 + i * .075, .3 + i * .075);
        if (p == 0) continue;
        Painted.draw(
          canvas,
          'kiss',
          at + Offset(x, y) * art,
          size * (2 - _pop(p)),
          alpha: p * there,
          angle: angle,
        );
      }
    case LoveSignal.morning:
      for (var i = 0; i < 7; i++) {
        final p = _pop(_span(t, .26 + i * .03, .42 + i * .03));
        Painted.draw(
          canvas,
          i.isEven ? 'daisy' : 'blossom',
          at + Offset(art * (-.6 + .2 * i), art * (.46 + .05 * sin(i * 2.0))),
          34 * p,
          alpha: there,
          angle: .2 * sin(t * 12 + i),
        );
      }
    case LoveSignal.proud:
      final drop = Curves.bounceOut.transform(_span(t, .16, .46));
      Painted.draw(
        canvas,
        'rosette',
        at + Offset(art * .42, art * (-1.1 + 1.42 * drop)),
        art * .36,
        alpha: _span(t, .16, .2) * there,
        angle: .14 * sin(t * 16) * (1 - _span(t, .4, .7)),
      );
      _streamers(canvas, t, at.translate(0, -art * .8), art * 1.7, there);
    case LoveSignal.call || LoveSignal.coming:
      // Little hearts run in from both sides.
      for (var i = 0; i < 10; i++) {
        final p = _span(t, .14 + (i ~/ 2) * .07, .5 + (i ~/ 2) * .07);
        if (p <= 0 || p >= 1) continue;
        final side = i.isEven ? 1 : -1;
        Painted.draw(
          canvas,
          'heart',
          at +
              Offset(
                side * art * (1.1 - .75 * Curves.easeOut.transform(p)),
                art * .2 - 22 * sin(p * pi * 3).abs(),
              ),
          24,
          alpha: min(1, p * 6) * (1 - _span(p, .8, 1)),
        );
      }
    default:
  }
}

void _streamers(
  Canvas canvas,
  double t,
  Offset top,
  double width,
  double alpha, {
  int count = 14,
  double fall = 380,
}) {
  const names = ['streamer', 'streamer-2', 'streamer-3', 'star', 'heart'];
  for (var i = 0; i < count; i++) {
    final start = .1 + (i * 7 % count) / count * .3;
    final p = _span(t, start, start + .5);
    if (p <= 0 || p >= 1) continue;
    final x = (i + .5) / count - .5;
    Painted.draw(
      canvas,
      names[i % names.length],
      top +
          Offset(
            x * width + 16 * sin(p * 7 + i * 2),
            fall * Curves.easeInOutSine.transform(p),
          ),
      24 + 5.0 * (i % 4),
      alpha: min(1, p * 6) * (1 - _span(p, .78, 1)) * alpha,
      angle: p * (i.isEven ? 4 : -4) + i,
    );
  }
}

// ------------------------------------------------------------- answers

/// Answers kept: one letter for each, slipped into an envelope that folds
/// shut and takes a wax seal.
void letterMoment(BuildContext context, {int letters = 1}) {
  final glow = _light(context);
  _play(
    context,
    const Duration(milliseconds: 2400),
    sound: MiyoriSound.rustle,
    (context, t, size) => Stack(
      children: [
        _canvas(t, (canvas, size) {
          final w = min(260.0, size.width * .62), h = w * .7;
          final leave = Curves.easeInBack.transform(_span(t, .8, 1));
          final there = 1 - _span(t, .96, 1);
          final come = _pop(_span(t, 0, .16));
          _glow(
            canvas,
            size.center(Offset(0, -size.height * .08)),
            w * 1.15,
            .94 * min(1, come) * (1 - _span(t, .78, .94)),
            glow,
          );
          // The stamp presses the whole envelope down for a moment.
          final press = sin(_span(t, .6, .7) * pi);
          final shut = Curves.easeInOutCubic.transform(_span(t, .4, .56));
          canvas
            ..save()
            ..translate(
              size.width / 2,
              size.height * .42 + (1 - come) * 70 - size.height * .62 * leave,
            )
            ..rotate(.05 * sin(t * 7) * (1 - press) + .25 * leave)
            ..scale(
              (.7 + .3 * come) * (1 + .05 * press) * (1 - .45 * leave),
              (.7 + .3 * come) * (1 - .07 * press) * (1 - .45 * leave),
            );
          const paper = Color(0xffffd3dc);
          void part(String name) => Painted.draw(
            canvas,
            name,
            Offset.zero,
            w,
            alpha: min(1, come * 2) * there,
            tint: paper,
          );
          void flap(double turn) {
            // Hinged on the envelope's top edge.
            canvas
              ..save()
              ..translate(0, -h / 2 + h * .03)
              ..scale(1, turn)
              ..translate(0, h / 2 - h * .03);
            part('env-flap');
            canvas.restore();
          }

          part('env-back');
          if (shut < .5) flap(-(1 - shut * 2).clamp(.02, 1.0).toDouble());
          // Once it is shut nobody sees the letters any more.
          for (var i = 0; i < letters && shut < 1; i++) {
            final down = Curves.easeInOutCubic.transform(
              _span(t, .12 + i * .07, .34 + i * .07),
            );
            final side = letters == 1 ? 0.0 : (i == 0 ? -1.0 : 1.0);
            Painted.draw(
              canvas,
              'letter',
              Offset(
                side * w * (.34 * (1 - down) + .03),
                h * .06 - h * 1.15 * (1 - down),
              ),
              w * .6,
              alpha: _span(t, .08 + i * .07, .16 + i * .07) * there,
              angle: side * .22 * (1 - down),
              tint: i == 0 ? null : const Color(0xffeee4ff),
            );
          }
          part('env-pocket');
          if (shut >= .5) flap((shut * 2 - 1).clamp(.02, 1.0).toDouble());
          final stamp = _span(t, .56, .64);
          if (stamp > 0) {
            Painted.draw(
              canvas,
              'seal',
              Offset(0, h * .08),
              w * .24 * (2.4 - 1.4 * Curves.easeInCubic.transform(stamp)),
              alpha: stamp * there,
            );
          }
          final shine = _span(t, .64, .86);
          if (shine > 0 && shine < 1) {
            for (var i = 0; i < 8; i++) {
              final a = i * pi / 4 + .2;
              Painted.draw(
                canvas,
                i.isEven ? 'sparkle' : 'heart',
                Offset(cos(a), sin(a) * .7) *
                    w *
                    (.2 + .5 * Curves.easeOut.transform(shine)),
                24 * sin(pi * shine),
                angle: shine * 2,
              );
            }
          }
          canvas.restore();
        }),
      ],
    ),
  );
}

// ------------------------------------------------------------- gifts

/// A gift kept: [picture] drops into its box, the lid lands and the bow
/// settles.
void giftMoment(BuildContext context, String picture) {
  final glow = _light(context);
  precacheImage(AssetImage(picture), context, onError: (_, _) {});
  _play(context, const Duration(milliseconds: 2300), sound: MiyoriSound.pop, (
    context,
    t,
    size,
  ) {
    final w = min(230.0, size.width * .56);
    final at = Offset(size.width / 2, size.height * .46);
    final come = _pop(_span(t, 0, .16));
    final there = 1 - _span(t, .88, 1);
    final fall = Curves.easeInCubic.transform(_span(t, .2, .42));
    final lid = Curves.bounceOut.transform(_span(t, .42, .64));
    final land = sin(_span(t, .41, .52) * pi) * .8;
    final shut = sin(_span(t, .5, .62) * pi);
    final squash = max(land, shut) * .08;
    final leave = Curves.easeInBack.transform(_span(t, .84, 1));
    Widget box(String name, {double dy = 0, double angle = 0}) =>
        Positioned.fill(
          child: CustomPaint(
            painter: _Paint(t, (canvas, _) {
              canvas
                ..save()
                ..translate(at.dx, at.dy + w * .42)
                ..scale(
                  come * (1 + squash) * (1 - .7 * leave),
                  come * (1 - squash) * (1 - .7 * leave),
                );
              Painted.draw(
                canvas,
                name,
                Offset(0, dy - w * .42),
                w,
                angle: angle,
                alpha: there,
              );
              canvas.restore();
            }),
          ),
        );
    final look = w * .62 * (1 - .3 * fall);
    return Stack(
      children: [
        _canvas(
          t,
          (canvas, _) => _glow(
            canvas,
            at,
            w * 1.2,
            .94 * min(1, come) * (1 - _span(t, .8, .95)),
            glow,
          ),
        ),
        box('gift-base'),
        if (fall < 1)
          Positioned(
            left: at.dx - look / 2,
            top: at.dy - w * 1.15 + w * .82 * fall - look / 2 + w * .2,
            child: Opacity(
              // Gone into the box before its rim would cross it.
              opacity: _span(t, .08, .16) * (1 - _span(fall, .72, 1)),
              child: Transform.rotate(
                angle: .14 * sin(t * 16),
                child: Transform.scale(
                  scale: _pop(_span(t, .08, .22)),
                  child: Container(
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(look * .16),
                    ),
                    foregroundDecoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(look * .16),
                      border: Border.all(color: KeoBong.line, width: 3),
                    ),
                    child: Image.asset(
                      picture,
                      width: look,
                      height: look,
                      cacheWidth: 400,
                      fit: BoxFit.cover,
                    ),
                  ),
                ),
              ),
            ),
          ),
        if (t > .42)
          box(
            'gift-lid',
            dy: w * .115 - w * .95 * (1 - lid),
            angle: -.4 * (1 - lid),
          ),
        _canvas(t, (canvas, _) {
          final shine = _span(t, .56, .84);
          if (shine <= 0 || shine >= 1) return;
          for (var i = 0; i < 12; i++) {
            final a = pi + pi * i / 11;
            final far = w * (.3 + .42 * Curves.easeOut.transform(shine));
            Painted.draw(
              canvas,
              const ['blossom', 'sparkle', 'daisy', 'star'][i % 4],
              at +
                  Offset(
                    cos(a) * far * 1.15,
                    sin(a) * far + 50 * shine * shine,
                  ),
              28 * sin(pi * min(1, shine * 1.1)),
              angle: shine * 3,
            );
          }
        }),
      ],
    );
  });
}

// ------------------------------------------------------------- coupons

/// A coupon made ([used] false) spins in like a tossed coin and is sealed;
/// a coupon used is torn in two.
void couponMoment(BuildContext context, {required bool used, String? text}) {
  final glow = _light(context);
  final label = text == null ? null : context.miyoriLabel(text);
  _play(
    context,
    const Duration(milliseconds: 2200),
    sound: used ? MiyoriSound.rustle : MiyoriSound.pop,
    (context, t, size) {
      final w = min(270.0, size.width * .66);
      final at = Offset(size.width / 2, size.height * .42);
      final there = 1 - _span(t, .86, 1);
      return Stack(
        children: [
          _canvas(t, (canvas, _) {
            _glow(
              canvas,
              at,
              w * .95,
              .94 * _span(t, 0, .14) * (1 - _span(t, .78, .96)),
              glow,
            );
            if (used) {
              final pull = Curves.easeInOut.transform(_span(t, .18, .36));
              final rip = Curves.easeOutCubic.transform(_span(t, .36, .9));
              final shake = .03 * sin(t * 90) * pull * (1 - _span(t, .34, .4));
              for (final (name, side) in const [
                ('coupon', -1.0),
                ('coupon-2', 1.0),
              ]) {
                // Turn about the torn edge.
                canvas
                  ..save()
                  ..translate(
                    at.dx + side * (w * .012 * pull + w * .22 * rip),
                    at.dy + size.height * .1 * rip * rip - 26 * sin(rip * pi),
                  )
                  ..rotate(shake + side * .5 * rip)
                  ..scale(_pop(_span(t, 0, .16)));
                Painted.draw(canvas, name, Offset.zero, w, alpha: there);
                canvas.restore();
              }
              _streamers(
                canvas,
                _span(t, .3, 1),
                at.translate(0, -w * .5),
                w * 1.5,
                1,
                count: 16,
                fall: 340,
              );
              return;
            }
            final spin = Curves.easeOutCubic.transform(_span(t, 0, .46));
            final stamp = _span(t, .5, .58);
            final press = sin(_span(t, .55, .66) * pi);
            final leave = Curves.easeInBack.transform(_span(t, .84, 1));
            canvas
              ..save()
              ..translate(
                at.dx,
                at.dy -
                    size.height * .3 * sin(_span(t, 0, .42) * pi) +
                    size.height * .3 * (1 - _span(t, 0, .2)) +
                    size.height * .5 * leave,
              )
              ..rotate(.08 * sin(t * 6))
              ..scale(
                cos((1 - spin) * pi * 5).abs().clamp(.05, 1) *
                    (1 + .05 * press),
                1 - .07 * press,
              );
            for (final name in const ['coupon', 'coupon-2']) {
              Painted.draw(
                canvas,
                name,
                Offset.zero,
                w,
                alpha: min(1, t * 9) * there,
              );
            }
            if (stamp > 0) {
              Painted.draw(
                canvas,
                'seal',
                Offset(w * .27, w * .13),
                w * .24 * (2.2 - 1.2 * Curves.easeInCubic.transform(stamp)),
                alpha: stamp * there,
                angle: -.2,
              );
            }
            canvas.restore();
            final shine = _span(t, .58, .84);
            if (shine > 0 && shine < 1) {
              for (var i = 0; i < 9; i++) {
                final a = i * 2 * pi / 9;
                Painted.draw(
                  canvas,
                  i % 3 == 0 ? 'heart' : 'star',
                  at +
                      Offset(cos(a) * 1.1, sin(a) * .7) *
                          w *
                          (.3 + .3 * Curves.easeOut.transform(shine)),
                  24 * sin(pi * shine),
                  angle: shine * 3,
                );
              }
            }
          }),
          if (label != null)
            Positioned(
              left: 16,
              right: 16,
              top: at.dy + w * .5,
              child: Center(
                child: Opacity(
                  opacity: _span(t, .36, .46) * there,
                  child: Transform.scale(
                    scale: .6 + .4 * _pop(_span(t, .36, .54)),
                    child: Sticker(label, angle: -.05),
                  ),
                ),
              ),
            ),
        ],
      );
    },
  );
}

// ------------------------------------------------------------- photos

/// A photo just taken: the print slides out of a slot, its picture comes up
/// from white, and it drops to where the frames are kept.
void photoMoment(BuildContext context, File photo) {
  final image = ResizeImage(FileImage(photo), width: 640);
  precacheImage(image, context, onError: (_, _) {});
  _play(context, const Duration(milliseconds: 2300), (context, t, size) {
    final w = min(220.0, size.width * .54), h = w * 1.2;
    final out = Curves.easeOutCubic.transform(_span(t, .02, .34));
    final develop = Curves.easeIn.transform(_span(t, .26, .62));
    final shake =
        sin(_span(t, .34, .66) * pi * 5) * (1 - _span(t, .34, .66)) * .09;
    final leave = Curves.easeInCubic.transform(_span(t, .78, 1));
    return Stack(
      children: [
        Positioned.fill(
          child: ColoredBox(
            color: const Color(0xff2a1620).withValues(
              alpha: .34 * _span(t, 0, .1) * (1 - _span(t, .76, .96)),
            ),
          ),
        ),
        Positioned(
          left: (size.width - w) / 2,
          top: -h + (h + size.height * .24) * out + size.height * .3 * leave,
          child: Transform.rotate(
            angle: -.07 * out + shake - .3 * leave,
            child: Transform.scale(
              scale: 1 - .72 * leave,
              child: Opacity(
                opacity: 1 - _span(t, .92, 1),
                child: Container(
                  width: w,
                  height: h,
                  padding: EdgeInsets.fromLTRB(
                    w * .06,
                    w * .06,
                    w * .06,
                    w * .2,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xfffffdfa),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: KeoBong.line, width: 2.4),
                  ),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Image(
                        image: image,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => const SizedBox.shrink(),
                      ),
                      ColoredBox(
                        color: const Color(0xfffdf1ea)
                            .withValues(alpha: 1 - develop),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        _canvas(t, (canvas, _) {
          final shine = _span(t, .56, .8);
          if (shine <= 0 || shine >= 1) return;
          final middle = Offset(size.width / 2, size.height * .24 + h / 2);
          for (var i = 0; i < 8; i++) {
            final a = i * pi / 4 + .4;
            Painted.draw(
              canvas,
              i.isEven ? 'sparkle' : 'star',
              middle + Offset(cos(a) * w * .68, sin(a) * h * .6),
              28 * sin(pi * _span(shine, i * .05, .65 + i * .05)),
              angle: shine * 2,
            );
          }
        }),
      ],
    );
  });
}

// ------------------------------------------------------------- moods

/// [picture] lifts out of [from] and lands in [to] (both on the screen) on an
/// arc, leaving a few small ones behind. [onLand] runs when it arrives, at
/// once when nothing can move.
void carry(
  BuildContext context, {
  required String picture,
  required Rect from,
  required Rect to,
  VoidCallback? onLand,
}) {
  final started = _play(context, const Duration(milliseconds: 760), (
    context,
    t,
    size,
  ) {
    Offset way(double t) {
      final e = Curves.easeInOutCubic.transform(t.clamp(0.0, 1.0));
      return Offset.lerp(from.center, to.center, e)! +
          Offset(0, -70 * sin(pi * e));
    }

    Widget face(double at, double scale, double alpha) {
      final e = Curves.easeInOutCubic.transform(at.clamp(0.0, 1.0));
      final side =
          (from.width + (to.width - from.width) * e) *
          scale *
          (1 + .35 * sin(pi * e));
      final centre = way(at);
      return Positioned(
        left: centre.dx - side / 2,
        top: centre.dy - side / 2,
        child: Opacity(
          opacity: alpha,
          child: Transform.rotate(
            angle: .5 * sin(pi * 2 * e),
            child: Image.asset(
              picture,
              width: side,
              height: side,
              cacheWidth: 200,
            ),
          ),
        ),
      );
    }

    return Stack(
      children: [
        for (var i = 3; i > 0; i--)
          if (t - i * .09 > 0) face(t - i * .09, .5 - i * .08, .5 - i * .1),
        face(t, 1, 1),
      ],
    );
  }, onEnd: onLand);
  if (!started) onLand?.call();
}

// ------------------------------------------------------------- saving

/// The scene for a new record of [kind], or a few hearts where it has none
/// of its own. Kinds that already have their moment stay quiet.
void savedMoment(BuildContext context, String kind, Json data) {
  switch (kind) {
    case virtualGiftKind:
      giftMoment(
        context,
        (GiftArtwork.fromLabel(data['artwork']) ?? GiftArtwork.bouquet).asset,
      );
    case couponKind:
      couponMoment(context, used: false);
    // Celebrated by the page that completes it, or sealed by its own.
    case 'goal_completion' || 'letter' || 'capsule':
      break;
    default:
      flyHearts(context, count: 5);
  }
}
