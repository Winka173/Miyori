import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart' show GestureBinding;
import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

import '../core/cloud_avatar.dart' show normalizeAvatar;
import '../core/domain.dart';
import 'chibi_walk.dart';
import 'haptics.dart';
import 'motion.dart';
import 'wardrobe.dart';

/// Kẹo bông (cotton candy) visual tokens. See V2 prompt §10.
abstract final class KeoBong {
  static const strawberry = Color(0xffde4a74);
  static const candyTop = Color(0xffe4507a);
  static const candyBottom = Color(0xffc73a61);
  static const candyEdge = Color(0xffa42c4d);
  static const keyword = Color(0xffb8345a);
  static const powder = Color(0xfff7b7c3);
  static const blush = Color(0xfffde3e9);
  static const ink = Color(0xff4a2c33);
  static const line = Color(0xff5e3340);
  static const muted = Color(0xff83616a);
  static const cream = Color(0xfffff6f3);
  static const heart = Color(0xfff0607a);
  static const sparkle = Color(0xffffc94d);
  static const grass = Color(0xffb4dfaa);

  static const display = 'Baloo2';
  static const body = 'Nunito';
  static const hand = 'Mali';

  static const cardRadius = 24.0;
  static const edge = 5.0;

  static bool still(BuildContext context) =>
      MediaQuery.maybeDisableAnimationsOf(context) ?? false;

  /// Endless frame loops (the chibi idle animation) never stop scheduling
  /// frames, so they are off under `flutter test`, where `pumpAndSettle`
  /// must be able to finish. One-shot motion still runs there.
  static final bool loops = !Platform.environment.containsKey('FLUTTER_TEST');
}

/// Colour family of a candy surface. Text on every tone uses [onTone].
enum CandyTone {
  primary(Color(0x00000000), Color(0x00000000), Color(0x00000000)),
  mint(Color(0xffe4f4dd), Color(0xffa7d29c), Color(0xff2f4a2a)),
  butter(Color(0xfffff0c4), Color(0xffe5c366), Color(0xff4d3a07)),
  sky(Color(0xffe1effc), Color(0xff9cc2e6), Color(0xff1f3e5c)),
  lavender(Color(0xffece3fd), Color(0xffbca6ec), Color(0xff3a2b66)),
  rose(Color(0xfffbd8e2), Color(0xffe79ab0), Color(0xff5c1f33));

  const CandyTone(this.fill, this.accent, this.onLight);
  final Color fill, accent, onLight;
}

/// Resolved colours for one candy surface in the current theme.
class CandyColors {
  const CandyColors({
    required this.top,
    required this.bottom,
    required this.border,
    required this.edge,
    required this.shadow,
    required this.onTone,
  });
  final Color top, bottom, border, edge, shadow, onTone;

  static CandyColors of(
    BuildContext context, {
    CandyTone tone = CandyTone.primary,
    Color? color,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    final fill =
        color ??
        (tone == CandyTone.primary
            ? Color.lerp(scheme.primaryContainer, Colors.white, dark ? 0 : .35)!
            : tone.fill);
    final accent = color != null || tone == CandyTone.primary
        ? Color.lerp(fill, scheme.primary, .32)!
        : tone.accent;
    if (dark) {
      final base = scheme.surface;
      return CandyColors(
        top: Color.alphaBlend(fill.withValues(alpha: .10), base),
        bottom: Color.alphaBlend(fill.withValues(alpha: .18), base),
        border: Color.alphaBlend(accent.withValues(alpha: .34), base),
        edge: Color.alphaBlend(accent.withValues(alpha: .55), base),
        shadow: Colors.black.withValues(alpha: .45),
        onTone: scheme.onSurface,
      );
    }
    final primaryTone = color == null && tone == CandyTone.primary;
    return CandyColors(
      top: Colors.white,
      bottom: primaryTone ? Color.lerp(Colors.white, fill, .5)! : fill,
      border: Color.lerp(fill, accent, .3)!,
      edge: accent,
      shadow: (primaryTone || color != null ? scheme.primary : tone.accent)
          .withValues(alpha: .16),
      onTone: color != null || primaryTone ? scheme.onSurface : tone.onLight,
    );
  }
}

/// The signature Kẹo bông card: vertical gradient, inner top highlight,
/// a thick bottom edge like a pressable sweet and a soft tinted shadow.
class CandyCard extends StatefulWidget {
  const CandyCard({
    super.key,
    required this.child,
    this.onTap,
    this.padding = const EdgeInsets.all(18),
    this.tone = CandyTone.primary,
    this.color,
    this.radius = KeoBong.cardRadius,
    this.stitched = false,
    this.selected = false,
  });
  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry padding;
  final CandyTone tone;
  final Color? color;
  final double radius;
  final bool stitched, selected;

  @override
  State<CandyCard> createState() => _CandyCardState();
}

class _CandyCardState extends State<CandyCard> {
  bool pressed = false;

  void press(bool value) {
    if (widget.onTap == null || pressed == value) return;
    setState(() => pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final c = CandyColors.of(context, tone: widget.tone, color: widget.color);
    final still = KeoBong.still(context);
    final sink = pressed && !still ? 3.0 : 0.0;
    final radius = BorderRadius.circular(widget.radius);
    final border = widget.selected
        ? Theme.of(context).colorScheme.primary
        : c.border;
    Widget body = Padding(padding: widget.padding, child: widget.child);
    if (widget.stitched) {
      body = CustomPaint(
        foregroundPainter: _StitchPainter(
          c.edge.withValues(alpha: .55),
          widget.radius - 6,
        ),
        child: body,
      );
    }
    return AnimatedContainer(
      duration: Duration(milliseconds: still ? 0 : (pressed ? 90 : 240)),
      curve: pressed ? Curves.easeOut : Curves.elasticOut,
      margin: EdgeInsets.only(top: sink),
      decoration: BoxDecoration(
        color: c.edge,
        borderRadius: radius,
        boxShadow: [
          BoxShadow(
            color: c.shadow.withValues(alpha: c.shadow.a * .6),
            blurRadius: 4,
            offset: const Offset(0, 2),
          ),
          if (!pressed)
            BoxShadow(
              color: c.shadow,
              blurRadius: 28,
              offset: const Offset(0, 12),
            ),
        ],
      ),
      padding: EdgeInsets.only(bottom: KeoBong.edge - 2 - sink),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: radius,
          border: Border.all(color: border, width: widget.selected ? 3 : 2),
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [pressed && still ? c.bottom : c.top, c.bottom],
          ),
        ),
        foregroundDecoration: BoxDecoration(
          borderRadius: radius,
          border: Border(
            top: BorderSide(
              color: Colors.white.withValues(
                alpha: Theme.of(context).brightness == Brightness.dark
                    ? .08
                    : .9,
              ),
              width: 2,
            ),
          ),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: widget.onTap,
            onHighlightChanged: press,
            borderRadius: radius,
            child: DefaultTextStyle.merge(
              style: TextStyle(color: c.onTone),
              child: IconTheme.merge(
                data: IconThemeData(color: c.onTone),
                child: body,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _StitchPainter extends CustomPainter {
  _StitchPainter(this.color, this.radius);
  final Color color;
  final double radius;
  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(5);
    final path = Path()
      ..addRRect(
        RRect.fromRectAndRadius(rect, Radius.circular(max(0, radius))),
      );
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;
    for (final metric in path.computeMetrics()) {
      for (var d = 0.0; d < metric.length; d += 9) {
        canvas.drawPath(
          metric.extractPath(d, min(d + 5, metric.length)),
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _StitchPainter old) =>
      old.color != color || old.radius != radius;
}

/// Glossy jelly button used for the main action on a screen.
class CandyButton extends StatefulWidget {
  const CandyButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.compact = false,
  });
  final Widget label;
  final Widget? icon;
  final VoidCallback? onPressed;
  final bool compact;
  @override
  State<CandyButton> createState() => _CandyButtonState();
}

class _CandyButtonState extends State<CandyButton> {
  bool pressed = false, focused = false;
  int taps = 0;

  void _activate() {
    setState(() {
      pressed = false;
      taps++;
    });
    MiyoriFeedback.selection(context);
    widget.onPressed!();
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onPressed != null;
    final still = KeoBong.still(context);
    final sink = pressed && !still ? 3.0 : 0.0;
    final height = widget.compact ? 44.0 : 54.0;
    return Burst(
      trigger: taps == 0 ? null : taps,
      count: 8,
      radius: 46,
      child: _button(context, enabled, still, sink, height),
    );
  }

  Widget _button(
    BuildContext context,
    bool enabled,
    bool still,
    double sink,
    double height,
  ) {
    return Semantics(
      button: true,
      enabled: enabled,
      onTap: enabled ? _activate : null,
      child: FocusableActionDetector(
        enabled: enabled,
        mouseCursor: enabled
            ? SystemMouseCursors.click
            : SystemMouseCursors.basic,
        onShowFocusHighlight: (value) => setState(() => focused = value),
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              _activate();
              return null;
            },
          ),
        },
        child: DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(height / 2 + 3),
            border: focused
                ? Border.all(
                    color: Theme.of(context).colorScheme.primary,
                    width: 3,
                    strokeAlign: BorderSide.strokeAlignOutside,
                  )
                : null,
          ),
          child: Opacity(
            opacity: enabled ? 1 : .5,
            child: GestureDetector(
              excludeFromSemantics: true,
              onTapDown: enabled ? (_) => setState(() => pressed = true) : null,
              onTapCancel: () => setState(() => pressed = false),
              onTapUp: enabled ? (_) => _activate() : null,
              child: AnimatedContainer(
                duration: Duration(milliseconds: still ? 0 : 120),
                constraints: BoxConstraints(minHeight: height, minWidth: 48),
                margin: EdgeInsets.only(top: sink),
                padding: EdgeInsets.only(bottom: 5 - sink),
                decoration: BoxDecoration(
                  color: KeoBong.candyEdge,
                  borderRadius: BorderRadius.circular(height / 2),
                  boxShadow: [
                    if (!pressed)
                      BoxShadow(
                        color: KeoBong.strawberry.withValues(alpha: .32),
                        blurRadius: 22,
                        offset: const Offset(0, 10),
                      ),
                  ],
                ),
                child: Container(
                  constraints: BoxConstraints(minHeight: height - 5),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(height / 2),
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: pressed && still
                          ? const [KeoBong.candyBottom, KeoBong.candyBottom]
                          : const [KeoBong.candyTop, KeoBong.candyBottom],
                    ),
                  ),
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Positioned(
                        left: 14,
                        right: 14,
                        top: 4,
                        height: (height - 5) * .38,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(99),
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                Colors.white.withValues(alpha: .5),
                                Colors.white.withValues(alpha: 0),
                              ],
                            ),
                          ),
                        ),
                      ),
                      Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: widget.compact ? 16 : 22,
                          vertical: 8,
                        ),
                        child: IconTheme.merge(
                          data: const IconThemeData(
                            color: Colors.white,
                            size: 22,
                          ),
                          child: DefaultTextStyle.merge(
                            style: TextStyle(
                              color: Colors.white,
                              fontFamily: KeoBong.body,
                              fontWeight: FontWeight.w900,
                              fontSize: widget.compact ? 15 : 17,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (widget.icon != null) ...[
                                  widget.icon!,
                                  const SizedBox(width: 8),
                                ],
                                Flexible(child: widget.label),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Section label on a paper ribbon with notched tails.
class Ribbon extends StatelessWidget {
  const Ribbon(this.text, {super.key, this.tone = CandyTone.primary});
  final String text;
  final CandyTone tone;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    final mint = tone == CandyTone.mint;
    final top = dark
        ? Color.alphaBlend(
            scheme.primary.withValues(alpha: .22),
            scheme.surface,
          )
        : mint
        ? const Color(0xffddf3d6)
        : Color.lerp(scheme.primaryContainer, Colors.white, .3)!;
    final bottom = dark
        ? Color.alphaBlend(scheme.primary.withValues(alpha: .3), scheme.surface)
        : mint
        ? const Color(0xffbfe5b4)
        : scheme.primaryContainer;
    final tail = dark
        ? Color.alphaBlend(
            scheme.primary.withValues(alpha: .45),
            scheme.surface,
          )
        : mint
        ? const Color(0xffa9d79c)
        : Color.lerp(scheme.primaryContainer, scheme.primary, .22)!;
    final textColor = dark
        ? scheme.onSurface
        : mint
        ? const Color(0xff2f5228)
        : scheme.onPrimaryContainer;
    final ribbon = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            left: -12,
            top: 6,
            bottom: -6,
            width: 16,
            child: CustomPaint(painter: _TailPainter(tail, left: true)),
          ),
          Positioned(
            right: -12,
            top: 6,
            bottom: -6,
            width: 16,
            child: CustomPaint(painter: _TailPainter(tail, left: false)),
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(14, 4, 14, 2),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(7),
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [top, bottom],
              ),
              boxShadow: [BoxShadow(color: tail, offset: const Offset(0, 3))],
            ),
            child: KineticText(
              text,
              delay: const Duration(milliseconds: 160),
              style: TextStyle(
                fontFamily: KeoBong.display,
                fontWeight: FontWeight.w800,
                fontSize: 18,
                height: 1.2,
                color: textColor,
              ),
            ),
          ),
        ],
      ),
    );
    if (still(context)) return ribbon;
    // The ribbon unrolls from its left tail the first time it shows.
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: .55, end: 1),
      duration: const Duration(milliseconds: 520),
      curve: Curves.easeOutBack,
      child: ribbon,
      builder: (context, t, child) => Transform(
        alignment: Alignment.centerLeft,
        transform: Matrix4.diagonal3Values(t, 1, 1),
        child: Opacity(
          opacity: ((t - .55) / .25).clamp(0.0, 1.0),
          child: child,
        ),
      ),
    );
  }

  static bool still(BuildContext context) => KeoBong.still(context);
}

class _TailPainter extends CustomPainter {
  _TailPainter(this.color, {required this.left});
  final Color color;
  final bool left;
  @override
  void paint(Canvas canvas, Size s) {
    final notch = left ? s.width * .45 : s.width * .55;
    final path = left
        ? (Path()
            ..moveTo(0, 0)
            ..lineTo(s.width, 0)
            ..lineTo(s.width, s.height)
            ..lineTo(0, s.height)
            ..lineTo(notch, s.height / 2)
            ..close())
        : (Path()
            ..moveTo(0, 0)
            ..lineTo(s.width, 0)
            ..lineTo(notch, s.height / 2)
            ..lineTo(s.width, s.height)
            ..lineTo(0, s.height)
            ..close());
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant _TailPainter old) => old.color != color;
}

/// A small tilted handwritten sticker, at most three words.
class Sticker extends StatelessWidget {
  const Sticker(
    this.text, {
    super.key,
    this.angle = .14,
    this.color = const Color(0xffffe58a),
    this.textColor = const Color(0xff5e4300),
  });
  final String text;
  final double angle;
  final Color color, textColor;
  @override
  Widget build(BuildContext context) => Transform.rotate(
    angle: KeoBong.still(context) ? 0 : angle,
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: Colors.white, width: 2),
        boxShadow: [
          BoxShadow(
            color: KeoBong.line.withValues(alpha: .2),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Text(
        text,
        style: TextStyle(
          fontFamily: KeoBong.hand,
          fontWeight: FontWeight.w700,
          fontSize: 12,
          color: textColor,
        ),
      ),
    ),
  );
}

/// The one big "candy" number on a screen: white outline and layered pink
/// shadows.
class PopNumber extends StatelessWidget {
  const PopNumber(this.text, {super.key, this.size = 76, this.color});
  final String text;
  final double size;
  final Color? color;
  @override
  Widget build(BuildContext context) {
    final o = max(2.0, size / 26);
    final d = o * .72;
    const white = Colors.white;
    return Text(
      text,
      textAlign: TextAlign.center,
      style: TextStyle(
        fontFamily: KeoBong.display,
        fontWeight: FontWeight.w800,
        fontSize: size,
        height: 1.05,
        color: color ?? KeoBong.strawberry,
        shadows: [
          Shadow(color: white, offset: Offset(o, 0)),
          Shadow(color: white, offset: Offset(-o, 0)),
          Shadow(color: white, offset: Offset(0, o)),
          Shadow(color: white, offset: Offset(0, -o)),
          Shadow(color: white, offset: Offset(d, d)),
          Shadow(color: white, offset: Offset(-d, d)),
          Shadow(color: white, offset: Offset(d, -d)),
          Shadow(color: white, offset: Offset(-d, -d)),
          Shadow(color: const Color(0xfff9c2cf), offset: Offset(0, o * 2)),
          Shadow(color: const Color(0xffee9ab0), offset: Offset(0, o * 3)),
          Shadow(
            color: KeoBong.strawberry.withValues(alpha: .3),
            offset: Offset(0, o * 5),
            blurRadius: size / 3,
          ),
        ],
      ),
    );
  }
}

Path sparklePath(Offset c, double r) => Path()
  ..moveTo(c.dx, c.dy - r)
  ..cubicTo(
    c.dx + r * .1,
    c.dy - r * .3,
    c.dx + r * .3,
    c.dy - r * .1,
    c.dx + r,
    c.dy,
  )
  ..cubicTo(
    c.dx + r * .3,
    c.dy + r * .1,
    c.dx + r * .1,
    c.dy + r * .3,
    c.dx,
    c.dy + r,
  )
  ..cubicTo(
    c.dx - r * .1,
    c.dy + r * .3,
    c.dx - r * .3,
    c.dy + r * .1,
    c.dx - r,
    c.dy,
  )
  ..cubicTo(
    c.dx - r * .3,
    c.dy - r * .1,
    c.dx - r * .1,
    c.dy - r * .3,
    c.dx,
    c.dy - r,
  )
  ..close();

Path _cloudPath(Offset o, double s) {
  Offset p(double x, double y) => Offset(o.dx + x * s, o.dy + y * s);
  return Path()
    ..moveTo(p(14, 62).dx, p(14, 62).dy)
    ..arcToPoint(p(18, 31), radius: Radius.circular(16 * s))
    ..arcToPoint(p(58, 19), radius: Radius.circular(22 * s))
    ..arcToPoint(p(91, 26), radius: Radius.circular(19 * s))
    ..arcToPoint(p(100, 62), radius: Radius.circular(17 * s))
    ..close();
}

Path heartPath(Offset c, double r) => Path()
  ..moveTo(c.dx, c.dy + r * .9)
  ..cubicTo(
    c.dx - r * 1.3,
    c.dy + r * .1,
    c.dx - r * 1.05,
    c.dy - r * 1.05,
    c.dx,
    c.dy - r * .45,
  )
  ..cubicTo(
    c.dx + r * 1.05,
    c.dy - r * 1.05,
    c.dx + r * 1.3,
    c.dy + r * .1,
    c.dx,
    c.dy + r * .9,
  )
  ..close();

/// Paints an outlined glossy heart.
void paintHeart(Canvas canvas, Offset c, double r, Color fill) {
  final path = heartPath(c, r);
  canvas.drawPath(path, Paint()..color = fill);
  canvas.drawPath(
    path,
    Paint()
      ..color = KeoBong.line
      ..style = PaintingStyle.stroke
      ..strokeWidth = max(1.2, r * .16)
      ..strokeJoin = StrokeJoin.round,
  );
  canvas.drawPath(
    Path()
      ..moveTo(c.dx - r * .62, c.dy - r * .25)
      ..quadraticBezierTo(
        c.dx - r * .55,
        c.dy - r * .6,
        c.dx - r * .28,
        c.dy - r * .62,
      ),
    Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = max(1.2, r * .16)
      ..strokeCap = StrokeCap.round,
  );
}

/// Decoration placed by [SkyDecor].
sealed class Deco {
  const Deco(this.at, this.size);
  final Offset at;
  final double size;
}

class CloudDeco extends Deco {
  const CloudDeco(super.at, super.size);
}

class SparkleDeco extends Deco {
  const SparkleDeco(super.at, super.size, {this.white = false});
  final bool white;
}

class HeartDeco extends Deco {
  const HeartDeco(super.at, super.size, {this.color = KeoBong.heart});
  final Color color;
}

/// Clouds, sparkles and hearts positioned as fractions of the box. In light
/// mode the clouds are painted art (`keobong/scene/cloud-*.webp`); dark mode
/// keeps faint vector clouds so the night palettes stay calm.
class SkyDecor extends StatelessWidget {
  const SkyDecor(this.items, {super.key});
  final List<Deco> items;

  /// The cloud sprites used, in turn, by successive [CloudDeco]s.
  static const clouds = [1, 2, 5, 9];

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    // Sparkles twinkle, hearts beat and clouds drift a little, one gentle
    // cycle every few seconds.
    return ExcludeSemantics(
      child: LayoutBuilder(
        builder: (context, box) {
          final size = box.biggest;
          return AmbientPulse(
            every: const Duration(milliseconds: 3600),
            length: const Duration(milliseconds: 1600),
            builder: (context, t, _) {
              final painter = CustomPaint(
                painter: _SkyPainter(items, dark, t, paintedClouds: !dark),
                size: Size.infinite,
              );
              if (dark || !size.isFinite) return painter;
              var n = 0;
              return Stack(
                clipBehavior: Clip.none,
                children: [
                  for (var i = 0; i < items.length; i++)
                    if (items[i] case final CloudDeco cloud)
                      _paintedCloud(cloud, size, i, t, clouds[n++ % 4]),
                  Positioned.fill(child: painter),
                ],
              );
            },
          );
        },
      ),
    );
  }

  Widget _paintedCloud(CloudDeco cloud, Size s, int i, double t, int art) {
    final scale = cloud.size / 100;
    final local = ((t * 1.4 - i * .08).clamp(0.0, 1.0));
    return Positioned(
      left: cloud.at.dx * s.width + 4 * scale + 5 * sin(pi * local),
      top: cloud.at.dy * s.height + 6 * scale,
      width: 100 * scale,
      height: 58 * scale,
      child: Image.asset(
        'assets/illustrations/keobong/scene/cloud-$art.webp',
        fit: BoxFit.contain,
        alignment: Alignment.bottomCenter,
        cacheWidth: 384,
        errorBuilder: (_, _, _) => const SizedBox(),
      ),
    );
  }
}

class _SkyPainter extends CustomPainter {
  _SkyPainter(this.items, this.dark, this.t, {this.paintedClouds = false});
  final List<Deco> items;
  final bool dark, paintedClouds;
  final double t;
  @override
  void paint(Canvas canvas, Size s) {
    for (var i = 0; i < items.length; i++) {
      final item = items[i];
      final local = ((t * 1.4 - i * .08).clamp(0.0, 1.0));
      final wave = sin(pi * local);
      var at = Offset(item.at.dx * s.width, item.at.dy * s.height);
      if (item is CloudDeco) at += Offset(5 * wave, 0);
      switch (item) {
        case CloudDeco() when paintedClouds:
          break;
        case CloudDeco():
          final scale = item.size / 100;
          final cloud = _cloudPath(at, scale);
          canvas.drawPath(
            cloud,
            Paint()
              ..color = dark
                  ? Colors.white.withValues(alpha: .1)
                  : Colors.white.withValues(alpha: .95),
          );
          if (!dark) {
            canvas.save();
            canvas.clipPath(cloud);
            canvas.drawRect(
              Rect.fromLTWH(at.dx, at.dy + 50 * scale, 100 * scale, 20 * scale),
              Paint()..color = const Color(0xfffce3ea),
            );
            canvas.restore();
          }
        case SparkleDeco():
          canvas.drawPath(
            sparklePath(at, item.size * (1 + .45 * wave)),
            Paint()
              ..color = item.white
                  ? Colors.white.withValues(alpha: dark ? .6 : 1)
                  : KeoBong.sparkle,
          );
        case HeartDeco():
          paintHeart(canvas, at, item.size * (1 + .22 * wave), item.color);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _SkyPainter old) =>
      old.items != items ||
      old.dark != dark ||
      old.t != t ||
      old.paintedClouds != paintedClouds;
}

/// Full-screen Kẹo bông backdrop: mesh blobs, a faint heart pattern at the
/// top and paper grain. Placed behind every route.
class KeoBongBackdrop extends StatelessWidget {
  const KeoBongBackdrop({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Stack(
      fit: StackFit.expand,
      children: [
        RepaintBoundary(
          child: CustomPaint(
            painter: _BackdropPainter(
              scheme.surface,
              scheme.primaryContainer,
              scheme.primary,
              scheme.brightness == Brightness.dark,
            ),
          ),
        ),
        child,
      ],
    );
  }
}

class _BackdropPainter extends CustomPainter {
  _BackdropPainter(this.surface, this.tint, this.primary, this.dark);
  final Color surface, tint, primary;
  final bool dark;
  @override
  void paint(Canvas canvas, Size s) {
    final area = Offset.zero & s;
    canvas.drawRect(area, Paint()..color = surface);
    void blob(Alignment at, double w, double h, Color color) {
      final center = at.alongSize(s);
      final rect = Rect.fromCenter(
        center: center,
        width: s.width * w * 2,
        height: s.height * h * 2,
      );
      canvas.drawRect(
        area,
        Paint()
          ..shader = RadialGradient(
            colors: [color, color.withValues(alpha: 0)],
          ).createShader(rect),
      );
    }

    final a = dark ? .22 : 1.0;
    blob(
      Alignment.topLeft,
      .66,
      .3,
      Color.lerp(tint, primary, .12)!.withValues(alpha: .9 * a),
    );
    blob(
      const Alignment(1, -.9),
      .6,
      .28,
      const Color(0xffffdec8).withValues(alpha: .9 * a),
    );
    blob(
      const Alignment(-.5, .2),
      .7,
      .3,
      Colors.white.withValues(alpha: dark ? 0 : .6),
    );
    blob(
      Alignment.bottomRight,
      .8,
      .32,
      const Color(0xffd9f1e0).withValues(alpha: .9 * a),
    );

    final pattern = Paint()
      ..color = primary.withValues(alpha: dark ? .05 : .06);
    for (var y = 20.0; y < 320; y += 64) {
      final fade = 1 - y / 340;
      pattern.color = primary.withValues(alpha: (dark ? .05 : .06) * fade);
      for (var x = 16.0; x < s.width; x += 64) {
        canvas.drawPath(heartPath(Offset(x, y), 4), pattern);
        canvas.drawCircle(Offset(x + 32, y + 30), 2, pattern);
      }
    }

    final random = Random(7);
    final grain = Paint();
    for (var i = 0; i < s.width * s.height / 90; i++) {
      grain.color = (dark ? Colors.white : KeoBong.line).withValues(
        alpha: .02 + random.nextDouble() * .04,
      );
      canvas.drawCircle(
        Offset(random.nextDouble() * s.width, random.nextDouble() * s.height),
        .6,
        grain,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _BackdropPainter old) =>
      old.surface != surface ||
      old.tint != tint ||
      old.primary != primary ||
      old.dark != dark;
}

/// Rolling hills with small flowers, placed at the bottom of tab screens.
class FlowerHill extends StatelessWidget {
  const FlowerHill({super.key, this.height = 150});
  final double height;
  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final vector = CustomPaint(painter: _HillPainter(dark));
    // Light mode shows the painted hill (`keobong/scene/hill.webp`); dark
    // mode keeps the faint vector hills.
    return ExcludeSemantics(
      child: SizedBox(
        height: height,
        width: double.infinity,
        child: dark
            ? vector
            : Image.asset(
                'assets/illustrations/keobong/scene/hill.webp',
                // Wider boxes crop grass off the bottom, never the crest.
                fit: BoxFit.cover,
                alignment: Alignment.topCenter,
                errorBuilder: (_, _, _) => vector,
              ),
      ),
    );
  }
}

class _HillPainter extends CustomPainter {
  _HillPainter(this.dark);
  final bool dark;
  @override
  void paint(Canvas canvas, Size s) {
    final w = s.width, h = s.height;
    final a = dark ? .18 : 1.0;
    Path hill(double y0, double y1, double y2) => Path()
      ..moveTo(0, h * y0)
      ..cubicTo(w * .3, h * y1, w * .6, h * y2, w, h * (y0 - .05))
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();
    canvas.drawPath(
      hill(.55, .3, .6),
      Paint()..color = const Color(0xffe6f5e4).withValues(alpha: a),
    );
    canvas.drawPath(
      hill(.72, .5, .75),
      Paint()..color = const Color(0xffcdebc6).withValues(alpha: a),
    );
    canvas.drawPath(
      hill(.88, .78, .9),
      Paint()..color = KeoBong.grass.withValues(alpha: a),
    );
    final random = Random(11);
    const petals = [Colors.white, Color(0xfff7a1b4), Color(0xffc9b6f2)];
    for (var i = 0; i < 7; i++) {
      final at = Offset(
        w * (.06 + i * .14 + random.nextDouble() * .04),
        h * (.62 + random.nextDouble() * .2),
      );
      final petal = Paint()..color = petals[i % 3].withValues(alpha: a);
      for (final d in const [
        Offset(-4, 0),
        Offset(4, 0),
        Offset(0, -4),
        Offset(0, 4),
      ]) {
        canvas.drawCircle(at + d, 3.6, petal);
      }
      canvas.drawCircle(
        at,
        2.5,
        Paint()..color = KeoBong.sparkle.withValues(alpha: a),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _HillPainter old) => old.dark != dark;
}

enum ChibiMood { smile, happy, love, wink, sleep, cry, angry, tired }

enum ChibiPose {
  none,
  wave,
  cheer,
  heart,
  camera,
  // Today's mood (lib/ui/today_mood.dart): a still and three idle frames
  // each, no 12 fps action frames.
  sulk,
  sorry,
  flowers,
  boba,
  sign,
  gift,
  hug,
  sad,
  tired,
  sit,
  dance;

  /// Poses drawn with the nine 12 fps action frames as well.
  bool get acts => index <= ChibiPose.camera.index;
}

/// Original chibi avatar drawn from the couple's avatar settings.
class Chibi extends StatelessWidget {
  const Chibi({
    super.key,
    this.config = const {},
    this.longHair = false,
    this.mood = ChibiMood.smile,
    this.pose = ChibiPose.none,
    this.full = false,
    this.size = 120,
    this.blink = false,
    this.frame = 0,
  });

  /// Builds a chibi from a stored avatar map: an avatar entry's wardrobe
  /// config or an older profile map, whose retired portrait keys are carried
  /// over by [normalizeAvatar] (lib/core/cloud_avatar.dart).
  factory Chibi.of(
    Json? avatar, {
    Key? key,
    bool partner = false,
    ChibiMood mood = ChibiMood.smile,
    ChibiPose pose = ChibiPose.none,
    bool full = false,
    double size = 120,
  }) {
    final config = avatar == null
        ? const <String, Object?>{}
        : normalizeAvatar(avatar);
    final hair = (config['hair'] as num?)?.toInt() ?? (partner ? 2 : 0);
    return Chibi(
      key: key,
      config: config,
      longHair: const {2, 3, 4}.contains(hair),
      mood: mood,
      pose: pose,
      full: full,
      size: size,
    );
  }

  final Json config;
  final bool longHair;
  final ChibiMood mood;
  final ChibiPose pose;
  final bool full;
  final double size;

  /// Draws closed eyes for one blink frame (see [LivelyChibi]).
  final bool blink;

  /// Idle animation frame of a full-body pose: 0 is the still (frame A),
  /// 1-3 are the hand-drawn B, C and D frames (see [LivelyChibi]).
  final int frame;

  Chibi copyWith({ChibiMood? mood, ChibiPose? pose, bool? blink, int? frame}) =>
      Chibi(
        key: key,
        config: config,
        longHair: longHair,
        mood: mood ?? this.mood,
        pose: pose ?? this.pose,
        full: full,
        size: size,
        blink: blink ?? this.blink,
        frame: frame ?? this.frame,
      );

  /// Bust moods that have hand-drawn idle frames (`-1`…`-3`) and 12 fps
  /// action frames (`-4`…`-12`). Every full-body pose has both.
  static const framedMoods = {ChibiMood.smile, ChibiMood.happy, ChibiMood.love};

  /// The nine 12 fps action drawings (one 3×3 Codex sheet per sprite, see
  /// `tool/chibi/action_frames.py`): blink and tilt, wave, hop, heartbeat…
  static const actionFrames = [4, 5, 6, 7, 8, 9, 10, 11, 12];

  /// Whether this chibi has [actionFrames] (base outfit only; costumes keep
  /// their 4-frame idle loop).
  bool get hasActions =>
      costume == null && (full ? pose.acts : framedMoods.contains(mood));

  /// Hand-drawn costume (wardrobe), which replaces the outfit, its colour
  /// and pattern, and — for full-body chibis — the pose.
  Costume? get costume => costumeOf(config);

  /// Whether this frame needs the outfit mask (a colour or a pattern).
  bool get _outfitLayer {
    if (costume != null) return false;
    final outfit = _choice('clothes', outfits.length);
    return outfit != null && outfit != (longHair ? 4 : 3) ||
        patternOf(config) != 'none';
  }

  /// Every layer file (sprite, tint masks and accessories) of one frame.
  List<String> files({int? frame}) {
    final path = copyWith(frame: frame).sprite;
    final skin = _choice('skin', skins.length);
    return [
      '$path.webp',
      if (skin != null && skin != 2) '$path-skin.webp',
      if (_outfitLayer) '$path-outfit.webp',
    ];
  }

  /// Decode width for this chibi on the current screen, so idle frames keep
  /// only display-sized bitmaps in the image cache.
  static int decodeWidth(BuildContext context, double size) =>
      (size * MediaQuery.devicePixelRatioOf(context)).ceil().clamp(48, 600);

  static const skins = [
    Color(0xfff7d7b5),
    Color(0xffffe9de),
    Color(0xffffe4d6),
    Color(0xffe3b089),
    Color(0xffb97e5a),
    Color(0xff8a5a40),
  ];
  static final outfits = [for (final c in outfitColors) c.$2];

  /// Painted sprite (Codex art in `assets/illustrations/keobong/`): An's
  /// look for short hair, Minh's for long hair. Skin tone and outfit colour
  /// are applied at runtime through the `-skin` / `-outfit` shading masks,
  /// so every avatar choice keeps the hand-drawn art.
  String get sprite {
    final who = longHair ? 'minh' : 'an';
    final dress = costume?.id;
    if (dress != null) {
      // Costumes have a standing idle loop and four bust faces.
      if (full) {
        final step = frame > 0 ? '-$frame' : '';
        return 'assets/illustrations/keobong/chibi-$who-$dress-stand$step';
      }
      final face = switch (mood) {
        ChibiMood.happy || ChibiMood.love => mood.name,
        ChibiMood.sleep || ChibiMood.angry || ChibiMood.tired => 'sleep',
        _ => blink ? 'sleep' : 'smile',
      };
      return 'assets/illustrations/keobong/chibi-$who-$dress-bust-$face';
    }
    if (full) {
      final name = pose == ChibiPose.none ? 'stand' : pose.name;
      final step = frame > 0 ? '-$frame' : '';
      return 'assets/illustrations/keobong/chibi-$who-$name$step';
    }
    final face = blink && const {ChibiMood.smile, ChibiMood.wink}.contains(mood)
        ? 'sleep'
        : mood.name;
    final step = frame > 0 && framedMoods.contains(mood) ? '-$frame' : '';
    return 'assets/illustrations/keobong/chibi-$who-bust-$face$step';
  }

  int? _choice(String key, int length) {
    return (config[key] as num?)?.toInt().clamp(0, length - 1);
  }

  double get _height => full ? size * 170 / 120 : size;
  double get _scale => size / (full ? 600 : 512);

  Color? get _skinTint {
    final skin = _choice('skin', skins.length);
    return skin == null || skin == 2 ? null : skins[skin];
  }

  Color? get _outfitTint {
    final outfit = costume == null ? _choice('clothes', outfits.length) : null;
    return outfit == null || outfit == (longHair ? 4 : 3)
        ? null
        : outfits[outfit];
  }

  String get _pattern => costume == null ? patternOf(config) : 'none';
  double _repeat(ChibiAnchor? anchor) => (anchor?.w ?? 190) * .26 * _scale;
  List<Wear> get _worn => [
    for (final slot in const [WearSlot.neck, WearSlot.face, WearSlot.head])
      ?wearOf(config, slot),
  ];

  Rect get _shadowRect => Rect.fromLTWH(
    size * .2,
    _height * .995 - size * .075,
    size * .6,
    size * .075,
  );
  static final _shadow = RadialGradient(
    colors: [
      KeoBong.line.withValues(alpha: .16),
      KeoBong.line.withValues(alpha: 0),
    ],
  );

  /// Bakes one full-body pose once, at the stage's decode size. The returned
  /// bounds are in logical sprite coordinates and include overflowing wear.
  Future<({ui.Image image, Rect bounds, Rect source})> composePose(
    ImageConfiguration configuration,
    int decode, {
    required String path,
  }) async {
    final skin = _skinTint, outfit = _outfitTint, pattern = _pattern;
    final anchor = ChibiAnchor.of(path);
    final worn = anchor == null ? const <Wear>[] : _worn;
    final files = await Future.wait([
      _poseLayer('$path.webp', decode, configuration),
      if (skin != null)
        _poseLayer('$path-skin.webp', decode, configuration)
      else
        Future<ui.Image?>.value(),
      if (outfit != null || pattern != 'none')
        _poseLayer('$path-outfit.webp', decode, configuration)
      else
        Future<ui.Image?>.value(),
      for (final wear in worn)
        _poseLayer(
          wear.asset,
          wearPlacement(wear, anchor!, _scale, decode).decode,
          configuration,
        ),
    ]);
    try {
      final body = Offset.zero & Size(size, _height);
      var bounds = body;
      final placements = [
        for (final wear in worn) wearPlacement(wear, anchor!, _scale, decode),
      ];
      for (final placement in placements) {
        final rect = placement.rect;
        final pivot = placement.pivot;
        final rotation = Matrix4.translationValues(pivot.dx, pivot.dy, 0)
          ..rotateZ(placement.angle)
          ..translateByDouble(-pivot.dx, -pivot.dy, 0, 1);
        bounds = bounds.expandToInclude(
          MatrixUtils.transformRect(rotation, rect),
        );
      }
      final ratio = decode / size;
      final width = (bounds.width * ratio).ceil();
      final height = (bounds.height * ratio).ceil();
      bounds = Rect.fromLTWH(
        bounds.left,
        bounds.top,
        width / ratio,
        height / ratio,
      );
      final fallback = files.first == null
          ? await vg.loadPicture(SvgStringLoader(svg), null)
          : null;
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder)
        ..scale(ratio)
        ..translate(-bounds.left, -bounds.top);
      void draw(
        ui.Image? image,
        Rect rect, {
        Color? tint,
        bool contain = true,
      }) {
        if (image == null) return;
        final source = Size(image.width.toDouble(), image.height.toDouble());
        final dest = contain
            ? Alignment.bottomCenter.inscribe(
                applyBoxFit(BoxFit.contain, source, rect.size).destination,
                rect,
              )
            : rect;
        canvas.drawImageRect(
          image,
          Offset.zero & source,
          dest,
          Paint()
            ..filterQuality = FilterQuality.medium
            ..colorFilter = tint == null
                ? null
                : ColorFilter.mode(tint, BlendMode.modulate),
        );
      }

      if (fallback != null) {
        canvas.save();
        canvas.scale(size / fallback.size.width);
        canvas.drawPicture(fallback.picture);
        canvas.restore();
      } else {
        canvas.drawOval(
          _shadowRect,
          Paint()..shader = _shadow.createShader(_shadowRect),
        );
        draw(files[0], body);
      }
      draw(files[1], body, tint: skin);
      if (outfit != null) draw(files[2], body, tint: outfit);
      if (pattern != 'none' && files[2] != null) {
        canvas.saveLayer(body, Paint());
        draw(files[2], body);
        canvas.drawRect(
          body,
          Paint()
            ..shader = outfitShader(
              pattern,
              patternInkOf(config),
              _repeat(anchor),
            )
            ..blendMode = BlendMode.modulate,
        );
        canvas.restore();
      }
      for (var i = 0; i < placements.length; i++) {
        final placement = placements[i];
        final pivot = placement.pivot;
        canvas.save();
        canvas.translate(pivot.dx, pivot.dy);
        canvas.rotate(placement.angle);
        canvas.translate(-pivot.dx, -pivot.dy);
        draw(files[i + 3], placement.rect, contain: false);
        canvas.restore();
      }
      final picture = recorder.endRecording();
      try {
        return (
          image: await picture.toImage(width, height),
          bounds: bounds,
          source: Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
        );
      } finally {
        picture.dispose();
        fallback?.picture.dispose();
      }
    } finally {
      for (final image in files) {
        image?.dispose();
      }
    }
  }

  static Future<ui.Image?> _poseLayer(
    String file,
    int decode,
    ImageConfiguration configuration,
  ) async {
    final stream = ResizeImage(
      AssetImage(file),
      width: decode,
    ).resolve(configuration);
    final ready = Completer<ui.Image?>();
    final listener = ImageStreamListener(
      (info, _) {
        if (ready.isCompleted) {
          info.dispose();
        } else {
          ready.complete(info.image);
        }
      },
      onError: (_, _) {
        if (!ready.isCompleted) ready.complete(null);
      },
    );
    stream.addListener(listener);
    try {
      return await ready.future;
    } finally {
      stream.removeListener(listener);
    }
  }

  @override
  Widget build(BuildContext context) {
    final height = _height;
    final path = sprite;
    final decode = decodeWidth(context, size);
    Widget layer(String file, [Color? tint]) => Image.asset(
      '$path$file.webp',
      width: size,
      height: height,
      cacheWidth: decode,
      fit: BoxFit.contain,
      alignment: Alignment.bottomCenter,
      filterQuality: FilterQuality.medium,
      color: tint,
      colorBlendMode: tint == null ? null : BlendMode.modulate,
      // Keeps the previous frame on screen while a blink frame decodes.
      gaplessPlayback: true,
      excludeFromSemantics: true,
      errorBuilder: (_, _, _) => tint == null
          ? SvgPicture.string(
              svg,
              width: size,
              height: height,
              allowDrawingOutsideViewBox: true,
            )
          : const SizedBox(),
    );
    final skin = _skinTint, outfit = _outfitTint, pattern = _pattern;
    final anchor = ChibiAnchor.of(path);
    final worn = _worn;
    Widget art = Stack(
      clipBehavior: Clip.none,
      children: [
        if (full)
          Positioned.fromRect(
            rect: _shadowRect,
            child: DecoratedBox(
              decoration: ShapeDecoration(
                shape: const OvalBorder(),
                gradient: _shadow,
              ),
            ),
          ),
        Positioned.fill(child: layer('')),
        // The paint is drawn in skin 2 and the default outfit, so only
        // other choices need a tint pass.
        if (skin != null) Positioned.fill(child: layer('-skin', skin)),
        if (outfit != null) Positioned.fill(child: layer('-outfit', outfit)),
        if (pattern != 'none')
          Positioned.fill(
            child: OutfitPattern(
              mask: '$path-outfit.webp',
              pattern: pattern,
              ink: patternInkOf(config),
              // One repeat is about a quarter of the face wide.
              tile: _repeat(anchor),
              width: size,
              height: height,
              decode: decode,
            ),
          ),
        if (anchor != null)
          for (final wear in worn) placeWear(wear, anchor, _scale, decode),
      ],
    );
    // A bust is cut at the shoulders: scarves and leis must not hang below
    // it (over the card it peeks from), while hats may rise above.
    if (!full && worn.isNotEmpty) {
      art = ClipRect(clipper: const _ClipBelow(), child: art);
    }
    return ExcludeSemantics(
      child: SizedBox(width: size, height: height, child: art),
    );
  }

  static String _hex(Color c) =>
      '#${(c.toARGB32() & 0xffffff).toRadixString(16).padLeft(6, '0')}';

  static Color _darker(Color c, double t) =>
      Color.lerp(c, const Color(0xff5e3340), t)!;

  String get svg {
    int pick(String key, int fallback, int length) =>
        ((config[key] as num?)?.toInt() ?? fallback).clamp(0, length - 1);
    final skinColor = skins[pick('skin', 2, skins.length)];
    final outfitColor =
        outfits[pick('clothes', longHair ? 4 : 3, outfits.length)];
    final skin = _hex(skinColor);
    final skinShade = _hex(_darker(skinColor, .1));
    final shirt = _hex(outfitColor);
    final shirtShade = _hex(_darker(outfitColor, .14));
    const l = '#5E3340';
    final b = StringBuffer(
      '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 120 ${full ? 170 : 120}">',
    );
    if (full) {
      b.write(
        '<ellipse cx="60" cy="166" rx="34" ry="5" fill="$l" opacity=".13"/>',
      );
    }
    if (longHair) {
      b.write(
        '<path d="M17 70C12 34 32 13 60 13s49 21 43 57l5 50H12z" fill="#7A4530" stroke="$l" stroke-width="2.5" stroke-linejoin="round"/>'
        '<path d="M90 60c8 14 10 34 10 58h8l-5-48c-2-6-7-9-13-10z" fill="#5F3322"/>',
      );
    }
    if (full && !longHair) {
      b.write(
        '<rect x="41" y="138" width="14" height="22" rx="5" fill="$skin" stroke="$l" stroke-width="2.4"/>'
        '<rect x="65" y="138" width="14" height="22" rx="5" fill="$skin" stroke="$l" stroke-width="2.4"/>'
        '<path d="M38 159c0-4 4-6 9-6h4c4 0 6 3 6 7v2H38zM63 159c0-4 4-6 9-6h4c4 0 6 3 6 7v2H63z" fill="$l"/>'
        '<path d="M36 128h48l2 14c-8 3-18 3-25 0-7 3-17 3-27 0z" fill="#6F8FCB" stroke="$l" stroke-width="2.4" stroke-linejoin="round"/>'
        '<path d="M33 132c0-26 11-42 27-42s27 16 27 42z" fill="$shirt" stroke="$l" stroke-width="2.5" stroke-linejoin="round"/>'
        '<path d="M72 96c8 6 13 18 14 34H74c1-12 0-24-2-34z" fill="$shirtShade"/>',
      );
    } else if (full) {
      b.write(
        '<rect x="44" y="140" width="12" height="20" rx="5" fill="$skin" stroke="$l" stroke-width="2.4"/>'
        '<rect x="64" y="140" width="12" height="20" rx="5" fill="$skin" stroke="$l" stroke-width="2.4"/>'
        '<path d="M41 159c0-4 4-6 8-6h3c4 0 6 3 6 7v2H41zM62 159c0-4 4-6 8-6h3c4 0 6 3 6 7v2H62z" fill="#C93F63"/>'
        '<path d="M44 92c10-5 22-5 32 0l16 50c-20 6-44 6-64 0z" fill="$shirt" stroke="$l" stroke-width="2.5" stroke-linejoin="round"/>'
        '<path d="M70 94l6-2 16 50c-6 2-12 3-18 3 1-18 0-36-4-51z" fill="$shirtShade"/>'
        '<path d="M32 136c18 4 38 4 56 0" stroke="#fff" stroke-width="2.4" stroke-dasharray="2 5" stroke-linecap="round" fill="none"/>',
      );
    } else {
      b.write(
        '<path d="M24 120c2-20 16-30 36-30s34 10 36 30z" fill="$shirt" stroke="$l" stroke-width="2.5" stroke-linejoin="round"/>'
        '<path d="M74 95c11 5 19 13 21 25H80c0-10-2-18-6-25z" fill="$shirtShade"/>',
      );
    }
    b.write(
      longHair
          ? '<path d="M52 92l8 8 8-8" fill="none" stroke="$l" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"/>'
          : '<path d="M50 91h20l-10 9z" fill="#fff" stroke="$l" stroke-width="2" stroke-linejoin="round"/>',
    );
    b.write(
      '<ellipse cx="60" cy="60" rx="38" ry="35" fill="$skin" stroke="$l" stroke-width="2.5"/>'
      '<path d="M86 44c8 12 9 30-6 44 9-4 15-11 17-20 1-9-3-18-11-24z" fill="$skinShade"/>'
      '<path d="M30 44a32 30 0 0 1 14-14" stroke="#fff" stroke-width="3" fill="none" stroke-linecap="round" opacity=".7"/>',
    );
    b.write(
      longHair
          ? '<path d="M22 60c1-26 17-40 38-40s37 14 38 40c-9-3-19-11-24-22-6 11-20 19-36 21-6 0-11 0-16 1z" fill="#7A4530" stroke="$l" stroke-width="2.5" stroke-linejoin="round"/>'
                '<path d="M74 38c5 11 15 19 24 22-1-8-4-15-8-20-5 1-11 0-16-2z" fill="#5F3322"/>'
                '<path d="M36 32q11-10 25-8" stroke="#B9805F" stroke-width="4" fill="none" stroke-linecap="round"/>'
                '<path d="M90 30c-3-5-10-3-8 2l8 7 8-7c2-5-5-7-8-2z" fill="#F0607A" stroke="$l" stroke-width="2" stroke-linejoin="round"/>'
          : '<path d="M21 62C16 32 34 16 60 16s46 15 40 45c-5-9-12-14-19-15 1 5-1 10-5 12-1-8-7-13-14-15-4 8-14 12-25 12 2-4 2-8 0-10-6 4-11 10-16 17z" fill="#8A5236" stroke="$l" stroke-width="2.5" stroke-linejoin="round"/>'
                '<path d="M81 46c7 1 14 6 19 15 2-10 1-18-3-25-4 3-9 6-16 10z" fill="#6E3E27"/>'
                '<path d="M36 32q12-11 28-9" stroke="#C99474" stroke-width="4" fill="none" stroke-linecap="round"/>',
    );
    const openEye =
        '<ellipse cx="45" cy="66" rx="5" ry="6.4" fill="#3A2229"/><circle cx="47" cy="63.4" r="2" fill="#fff"/><circle cx="43.4" cy="68.6" r=".9" fill="#fff"/>';
    const openEyeRight =
        '<ellipse cx="75" cy="66" rx="5" ry="6.4" fill="#3A2229"/><circle cx="77" cy="63.4" r="2" fill="#fff"/><circle cx="73.4" cy="68.6" r=".9" fill="#fff"/>';
    const arcs =
        '<path d="M39.5 67q5.5-7 11 0M69.5 67q5.5-7 11 0" stroke="#3A2229" stroke-width="2.8" fill="none" stroke-linecap="round"/>';
    const closed =
        '<path d="M39.5 66q5.5 4 11 0M69.5 66q5.5 4 11 0" stroke="#3A2229" stroke-width="2.8" fill="none" stroke-linecap="round"/>';
    final blinking =
        blink && const {ChibiMood.smile, ChibiMood.wink}.contains(mood);
    b.write(switch (mood) {
      _ when blinking => closed,
      ChibiMood.smile => openEye + openEyeRight,
      ChibiMood.happy => arcs,
      ChibiMood.wink =>
        '$openEye<path d="M69.5 67q5.5-7 11 0" stroke="#3A2229" stroke-width="2.8" fill="none" stroke-linecap="round"/>',
      ChibiMood.love =>
        '<path d="M45 72s-6-4-6-8a3.2 3.2 0 0 1 6-1.5 3.2 3.2 0 0 1 6 1.5c0 4-6 8-6 8zM75 72s-6-4-6-8a3.2 3.2 0 0 1 6-1.5 3.2 3.2 0 0 1 6 1.5c0 4-6 8-6 8z" fill="#F0607A" stroke="$l" stroke-width="1.2"/>',
      ChibiMood.sleep =>
        '<path d="M39.5 65q5.5 5 11 0M69.5 65q5.5 5 11 0" stroke="#3A2229" stroke-width="2.8" fill="none" stroke-linecap="round"/>'
            '<path d="M96 22h9l-9 10h9M108 8h6l-6 7h6" stroke="#8C77D8" stroke-width="2.6" fill="none" stroke-linecap="round" stroke-linejoin="round"/>',
      ChibiMood.cry =>
        '$openEye$openEyeRight<path d="M38 58l12 3M82 58l-12 3" stroke="#3A2229" stroke-width="2.2" stroke-linecap="round"/>'
            '<path d="M40 73q-4 7 0 10q4-3 0-10zM80 73q-4 7 0 10q4-3 0-10z" fill="#9AD5F7" stroke="$l" stroke-width="1.3"/>',
      ChibiMood.angry =>
        '$openEye$openEyeRight<path d="M37 56l13 5M83 56l-13 5" stroke="#3A2229" stroke-width="2.6" stroke-linecap="round"/>',
      ChibiMood.tired => closed,
    });
    b.write(
      '<ellipse cx="35" cy="77" rx="7" ry="4" fill="#FF9DB2" opacity=".7"/><ellipse cx="85" cy="77" rx="7" ry="4" fill="#FF9DB2" opacity=".7"/>'
      '<circle cx="33" cy="76" r="1.2" fill="#fff"/><circle cx="83" cy="76" r="1.2" fill="#fff"/>',
    );
    b.write(switch (mood) {
      ChibiMood.smile || ChibiMood.wink =>
        '<path d="M55 78q5 5.5 10 0" stroke="#3A2229" stroke-width="2.4" fill="none" stroke-linecap="round"/>',
      ChibiMood.happy || ChibiMood.love =>
        '<path d="M54 77.5q6 0 12 0q-1 7-6 7t-6-7z" fill="#C2405F" stroke="#3A2229" stroke-width="2" stroke-linejoin="round"/>',
      ChibiMood.cry =>
        '<path d="M55 82q5-4.5 10 0" stroke="#3A2229" stroke-width="2.4" fill="none" stroke-linecap="round"/>',
      ChibiMood.sleep || ChibiMood.tired =>
        '<ellipse cx="60" cy="80" rx="2.6" ry="2" fill="#3A2229"/>',
      ChibiMood.angry =>
        '<path d="M54 82q6-5 12 0" stroke="#3A2229" stroke-width="2.4" fill="none" stroke-linecap="round"/>',
    });
    String arm(String d) =>
        '<path d="$d" stroke="$l" stroke-width="13" stroke-linecap="round"/><path d="$d" stroke="$shirt" stroke-width="8" stroke-linecap="round"/>';
    String hand(double x, double y, [double r = 7]) =>
        '<circle cx="$x" cy="$y" r="$r" fill="$skin" stroke="$l" stroke-width="2.4"/>';
    b.write(switch (pose) {
      ChibiPose.none => '',
      ChibiPose.wave =>
        '${arm('M86 102L104 80')}${hand(106, 76)}<path d="M113 64q5 4 4 11M118 60q7 6 5 16" stroke="#F0607A" stroke-width="2.4" fill="none" stroke-linecap="round"/>',
      ChibiPose.cheer =>
        '${arm('M34 102L16 80M86 102L104 80')}${hand(14, 76)}${hand(106, 76)}',
      ChibiPose.heart =>
        '<path d="M60 118S44 109 44 100a8 8 0 0 1 16-3 8 8 0 0 1 16 3c0 9-16 18-16 18z" fill="#F0607A" stroke="$l" stroke-width="2.4" stroke-linejoin="round"/>'
            '${hand(45, 106, 6)}${hand(75, 106, 6)}',
      ChibiPose.camera =>
        '<rect x="38" y="96" width="44" height="28" rx="7" fill="#F7B7C3" stroke="$l" stroke-width="2.4"/>'
            '<circle cx="60" cy="110" r="8" fill="#fff" stroke="$l" stroke-width="2.2"/><circle cx="60" cy="110" r="3.6" fill="$l"/>'
            '${hand(37, 112, 6)}${hand(83, 112, 6)}',
      _ => '',
    });
    b.write('</svg>');
    return b.toString();
  }
}

/// Chibis doze off after [after] without a touch anywhere on screen: eyes
/// close, a "z" floats up every 6 s and their breathing stops, so a screen
/// nobody is touching stops redrawing at display rate. Any touch wakes them
/// with a hop. Watching starts with the first [LivelyChibi] when
/// [KeoBong.loops] is on (never under `flutter test`; tests set [dozing]).
abstract final class ChibiDoze {
  static const after = Duration(seconds: 40);
  static final dozing = ValueNotifier<bool>(false);
  static Timer? _timer;
  static bool _listening = false;

  static void watch() {
    if (!_listening) {
      _listening = true;
      GestureBinding.instance.pointerRouter.addGlobalRoute((event) {
        if (event is PointerDownEvent) poke();
      });
    }
    if (_timer == null && !dozing.value) _arm();
  }

  /// A touch: wake up and start counting again.
  static void poke() {
    if (dozing.value) dozing.value = false;
    if (_listening) _arm();
  }

  static void _arm() {
    _timer?.cancel();
    _timer = Timer(after, () {
      _timer = null;
      dozing.value = true;
    });
  }
}

/// Gives a [Chibi] ambient life (V2 §10.7):
/// - base sprites play hand-drawn 12 fps actions ([Chibi.actionFrames]:
///   blink and head tilt, wave, hop, heartbeat, laugh); costumes play their
///   4-frame idle loop; sprites without drawings blink by swapping faces;
/// - it breathes continuously, redrawn every display frame. Frame playback
///   and breathing are endless loops, so they only run when [KeoBong.loops]
///   allows (off under `flutter test`) and pause on hidden tabs;
/// - with [lean] (−1 left, 1 right) it now and then leans toward the
///   partner standing beside it;
/// - a tap makes it hop, tilt its head and smile ([hop] also hops on show);
/// - after [ChibiDoze.after] without a touch it dozes (no breathing, no
///   frame playback, a z now and then) until the next touch;
/// - Effects: Light keeps the drawings and tricks but drops the breathing.
/// Reduce Motion keeps only the tap mood change.
class LivelyChibi extends StatefulWidget {
  const LivelyChibi(
    this.chibi, {
    super.key,
    this.delay = Duration.zero,
    this.lean = 0,
    this.hop = false,
    this.acts = true,
    this.onTap,
  });
  final Chibi chibi;

  /// Idle tricks every few seconds (off for a sulking chibi).
  final bool acts;
  final Duration delay;
  final double lean;
  final bool hop;

  /// Called after the tap reaction starts (e.g. to open the avatar editor).
  final VoidCallback? onTap;
  @override
  State<LivelyChibi> createState() => _LivelyChibiState();
}

/// Clips only below the bottom edge.
class _ClipBelow extends CustomClipper<Rect> {
  const _ClipBelow();
  @override
  Rect getClip(Size size) =>
      Rect.fromLTRB(-size.width, -size.height, size.width * 2, size.height);
  @override
  bool shouldReclip(_ClipBelow oldClipper) => false;
}

/// One step of an idle loop: which frame (0 = A … 3 = D) and for how long.
typedef _Beat = (int frame, int ms);

/// Hand-drawn idle loop of a full-body pose: [beats] repeat, and after a
/// cycle one of the [rare] beats (blink, head tilt…) sometimes plays.
class _IdleLoop {
  const _IdleLoop(this.beats, this.rare);
  final List<_Beat> beats;
  final List<_Beat> rare;
}

/// How a sprite with 12 fps [Chibi.actionFrames] plays them: hold the
/// first drawing for [holdMin]–[holdMax] ms (code breathing keeps it alive),
/// then run the nine drawings [cycles] times.
class _Action {
  const _Action(this.holdMin, this.holdMax, {this.cycles = 1});
  final int holdMin, holdMax, cycles;
}

class _LivelyChibiState extends State<LivelyChibi>
    with TickerProviderStateMixin {
  // Frame meanings per pose (from the Codex sheets, see
  // docs/art-direction-keobong.md §4.2a):
  //   stand, camera: B breath in, C blink, D head tilt / camera up
  //   wave:          B hand out, C blink (Minh: hair sway), D hand in
  //   cheer:         B jump top, C landing squash, D arms sway
  //   heart:         B heart beat, C heart settle, D head tilt
  static const _breathe = _IdleLoop(
    [(0, 900), (1, 800)],
    [(2, 150), (3, 1100)],
  );
  // Today's mood poses: a calm loop through their three idle drawings.
  static const _bob = _IdleLoop(
    [(0, 520), (1, 420), (0, 380), (2, 460)],
    [(3, 900)],
  );
  static const _loops = {
    ChibiPose.none: _breathe,
    ChibiPose.camera: _breathe,
    ChibiPose.wave: _IdleLoop(
      [(0, 170), (1, 170), (0, 170), (3, 170)],
      [(2, 340)],
    ),
    ChibiPose.cheer: _IdleLoop(
      [(0, 170), (1, 240), (0, 170), (2, 220)],
      [(3, 520)],
    ),
    ChibiPose.heart: _IdleLoop(
      [(0, 380), (1, 240), (0, 200), (2, 420)],
      [(3, 1000)],
    ),
  };
  // Busts: smile B breath, C blink, D tilt; happy C is a little laugh;
  // love B/C pulse the heart eyes.
  static const _busts = {
    ChibiMood.smile: _breathe,
    ChibiMood.happy: _IdleLoop([(0, 800), (1, 700)], [(2, 220), (3, 1100)]),
    ChibiMood.love: _IdleLoop(
      [(0, 380), (1, 240), (0, 200), (2, 420)],
      [(3, 1000)],
    ),
  };

  // 12 fps actions of the base sprites (Chibi.actionFrames).
  static const _fps12 = 83;
  static const _calm = _Action(2500, 5000); // blink + head tilt
  static const _actions = {
    ChibiPose.none: _calm,
    ChibiPose.camera: _calm,
    ChibiPose.wave: _Action(1200, 2500, cycles: 2),
    ChibiPose.cheer: _Action(900, 1800),
    ChibiPose.heart: _Action(700, 1400),
  };
  static const _bustActions = {
    ChibiMood.smile: _calm,
    ChibiMood.happy: _Action(1800, 3600),
    ChibiMood.love: _Action(700, 1400),
  };

  final _random = Random();
  late final _jump = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 520),
  );

  /// A few hearts, sparkles or z's float up from the head (tap, idle act).
  late final _puff = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );
  _PuffKind _puffKind = _PuffKind.sparkle;

  /// Idle acts every 7-14 s so a chibi never just stands there: a hop, a
  /// look the other way, a laugh, a sway, sparkles; z's while asleep and,
  /// once in a while, hearts.
  late final _turn = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 360),
  );
  late final _sway = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1000),
  );
  Timer? _act, _actEnd;

  /// Continuous breathing (≈2.8 s per breath) drawn every display frame, on
  /// top of the hand-drawn frames. An endless loop, so it only runs when
  /// [KeoBong.loops] allows and Reduce Motion is off; TickerMode mutes it on
  /// hidden tabs.
  late final _breath = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2800),
  );
  Timer? _timer, _mood, _step, _zzz;
  bool _blink = false, _happy = false, _warm = false;
  bool _dozing = ChibiDoze.dozing.value;
  int _frame = 0, _beat = 0;
  _Beat? _extra;
  // Action playback: -1 while holding the first drawing.
  int _actionStep = -1, _cycle = 0;

  /// The chibi as currently shown (the tap swaps a bust to happy).
  Chibi get _shown =>
      _happy ? widget.chibi.copyWith(mood: ChibiMood.happy) : widget.chibi;

  _Action? get _action {
    final chibi = _shown;
    if (!chibi.hasActions) return null;
    return chibi.full ? _actions[chibi.pose] : _bustActions[chibi.mood];
  }

  _IdleLoop? get _loop {
    final chibi = widget.chibi;
    // Costumes: one standing idle loop; their busts have no idle frames.
    if (chibi.costume != null) return chibi.full ? _breathe : null;
    return chibi.full
        ? _loops[chibi.pose] ?? (chibi.pose.acts ? null : _bob)
        : _busts[_happy ? ChibiMood.happy : chibi.mood];
  }

  bool get _animated => _action != null || _loop != null;

  void _scheduleAct(Duration after) {
    _act?.cancel();
    _act = Timer(after, () {
      if (!mounted) return;
      if (widget.acts &&
          !_dozing &&
          !KeoBong.still(context) &&
          TickerMode.valuesOf(context).enabled) {
        _playAct();
      }
      _scheduleAct(Duration(milliseconds: 7000 + _random.nextInt(7000)));
    });
  }

  void _playAct() {
    if (widget.chibi.mood == ChibiMood.sleep) {
      _puffKind = _PuffKind.zzz;
      _puff.forward(from: 0);
      return;
    }
    final roll = _random.nextInt(100);
    if (roll < 22) {
      _jump.forward(from: 0);
    } else if (roll < 42) {
      // Look the other way for a moment, then back.
      _turn.forward(from: 0);
      _actEnd?.cancel();
      _actEnd = Timer(Duration(milliseconds: 1100 + _random.nextInt(900)), () {
        if (mounted) _turn.reverse();
      });
    } else if (roll < 62) {
      setState(() => _happy = true);
      _mood?.cancel();
      _mood = Timer(const Duration(milliseconds: 1400), () {
        if (mounted) setState(() => _happy = false);
      });
    } else if (roll < 78) {
      _sway.forward(from: 0);
    } else if (roll < 94) {
      _puffKind = _PuffKind.sparkle;
      _puff.forward(from: 0);
    } else {
      _puffKind = _PuffKind.heart;
      _puff.forward(from: 0);
    }
  }

  /// Whether the endless breathing may run now.
  bool get _breathes =>
      KeoBong.loops &&
      !_dozing &&
      !KeoBong.still(context) &&
      !MiyoriFeedback.effectsLight(context);

  void _dozeChanged() {
    if (!mounted) return;
    final dozing = ChibiDoze.dozing.value;
    if (dozing == _dozing) return;
    setState(() => _dozing = dozing);
    _step?.cancel();
    _zzz?.cancel();
    _actionStep = -1;
    if (dozing) {
      _breath.value = 0; // stops the endless breathing redraw
      _frame = 0;
      if (KeoBong.loops) {
        _zzz = Timer.periodic(const Duration(seconds: 6), (_) {
          if (!mounted ||
              KeoBong.still(context) ||
              !TickerMode.valuesOf(context).enabled) {
            return;
          }
          _puffKind = _PuffKind.zzz;
          _puff.forward(from: 0);
        });
      }
      return;
    }
    // Woken by a touch: a little hop, then back to life.
    if (!KeoBong.still(context)) _jump.forward(from: 0);
    if (_breathes && !_breath.isAnimating) _breath.repeat();
    if (_animated && KeoBong.loops) {
      if (_action != null) _frame = Chibi.actionFrames.first;
      _step = Timer(const Duration(milliseconds: 400), _next);
    }
  }

  @override
  void initState() {
    super.initState();
    ChibiDoze.dozing.addListener(_dozeChanged);
    _schedule(widget.delay + const Duration(seconds: 4));
    if (KeoBong.loops) {
      ChibiDoze.watch();
      _scheduleAct(
        widget.delay + Duration(milliseconds: 5000 + _random.nextInt(5000)),
      );
    }
    if (widget.hop) {
      _mood = Timer(const Duration(milliseconds: 350), () {
        if (mounted && !KeoBong.still(context)) _jump.forward(from: 0);
      });
    }
    if (_animated && KeoBong.loops && !_dozing) {
      // Start on the first action drawing so the sheet never pops in.
      if (_action != null) _frame = Chibi.actionFrames.first;
      _step = Timer(widget.delay + const Duration(milliseconds: 400), _next);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_breathes) {
      if (!_breath.isAnimating) _breath.repeat();
    } else if (_breath.isAnimating) {
      _breath.stop();
    }
    if (_warm || !_animated || !KeoBong.loops || KeoBong.still(context)) return;
    _warm = true;
    // Submit the visible frame before decoding the upcoming animation frames.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_animated || KeoBong.still(context)) return;
      final width = Chibi.decodeWidth(context, widget.chibi.size);
      final frames = _action != null ? Chibi.actionFrames : const [1, 2, 3];
      for (final frame in frames) {
        if (frame == _frame) continue;
        for (final file in _shown.files(frame: frame)) {
          precacheImage(
            ResizeImage.resizeIfNeeded(width, null, AssetImage(file)),
            context,
            onError: (_, _) {},
          );
        }
      }
    });
  }

  void _next() {
    if (!mounted || _dozing) return; // waking restarts playback
    if (KeoBong.still(context) || !TickerMode.valuesOf(context).enabled) {
      if (_frame != 0) setState(() => _frame = 0);
      _actionStep = -1;
      _step = Timer(const Duration(seconds: 2), _next);
      return;
    }
    final action = _action;
    if (action != null) {
      _play(action);
      return;
    }
    final loop = _loop;
    if (loop == null) return;
    final _Beat beat;
    if (_extra != null) {
      beat = _extra!;
      _extra = null;
    } else {
      // The tap reaction can swap a bust to another mood's loop.
      _beat %= loop.beats.length;
      beat = loop.beats[_beat];
      _beat = (_beat + 1) % loop.beats.length;
      if (_beat == 0 && _random.nextDouble() < .3) {
        _extra = loop.rare[_random.nextInt(loop.rare.length)];
      }
    }
    if (beat.$1 != _frame) setState(() => _frame = beat.$1);
    _step = Timer(Duration(milliseconds: beat.$2), _next);
  }

  /// One step of a 12 fps action: hold the first drawing, then run the
  /// nine drawings [_Action.cycles] times at 83 ms each, then hold again.
  void _play(_Action action) {
    final frames = Chibi.actionFrames;
    int wait;
    if (_actionStep < 0) {
      // Start a run (the hold just ended).
      _actionStep = 0;
      _cycle = 0;
      wait = _fps12;
    } else {
      _actionStep++;
      if (_actionStep == frames.length) {
        _cycle++;
        _actionStep = _cycle < action.cycles ? 0 : -1;
      }
      wait = _actionStep < 0
          ? action.holdMin +
                _random.nextInt(max(1, action.holdMax - action.holdMin))
          : _fps12;
    }
    final frame = frames[_actionStep < 0 ? 0 : _actionStep];
    if (frame != _frame) setState(() => _frame = frame);
    _step = Timer(Duration(milliseconds: wait), _next);
  }

  void _schedule(Duration after) {
    _timer?.cancel();
    _timer = Timer(after, () {
      if (!mounted) return;
      if (_dozing ||
          KeoBong.still(context) ||
          !TickerMode.valuesOf(context).enabled) {
        _schedule(const Duration(seconds: 5));
        return;
      }
      setState(() => _blink = true);
      _timer = Timer(const Duration(milliseconds: 140), () {
        if (!mounted) return;
        setState(() => _blink = false);
        _schedule(Duration(milliseconds: 4000 + _random.nextInt(2000)));
      });
    });
  }

  @override
  void didUpdateWidget(LivelyChibi old) {
    super.didUpdateWidget(old);
    // A wardrobe change can swap action drawings for a costume's 4-frame
    // loop (or back): restart playback on frames this sprite really has.
    if (old.chibi.hasActions != widget.chibi.hasActions ||
        old.chibi.pose != widget.chibi.pose ||
        old.chibi.full != widget.chibi.full) {
      _step?.cancel();
      _actionStep = -1;
      _beat = 0;
      _extra = null;
      _warm = false;
      _frame = _action != null && KeoBong.loops ? Chibi.actionFrames.first : 0;
      if (_animated && KeoBong.loops && !_dozing) {
        _step = Timer(const Duration(milliseconds: 400), _next);
      }
    }
  }

  void _tap() {
    // The global touch watcher wakes every chibi; this also covers tests.
    if (_dozing) ChibiDoze.poke();
    MiyoriFeedback.light(context);
    if (!KeoBong.still(context)) {
      _jump.forward(from: 0);
      // Hearts only now and then; sparkles otherwise.
      _puffKind = _random.nextInt(4) == 0 ? _PuffKind.heart : _PuffKind.sparkle;
      _puff.forward(from: 0);
    }
    setState(() => _happy = true);
    _mood?.cancel();
    _mood = Timer(const Duration(milliseconds: 900), () {
      if (mounted) setState(() => _happy = false);
    });
    widget.onTap?.call();
  }

  @override
  void dispose() {
    ChibiDoze.dozing.removeListener(_dozeChanged);
    _timer?.cancel();
    _mood?.cancel();
    _step?.cancel();
    _zzz?.cancel();
    _act?.cancel();
    _actEnd?.cancel();
    _jump.dispose();
    _puff.dispose();
    _turn.dispose();
    _sway.dispose();
    _breath.dispose();
    super.dispose();
  }

  /// Eyes closed: busts switch to their sleep face; standing, waving and
  /// camera poses hold their blink drawing (frame C); others hold still.
  Chibi get _dozingChibi {
    final chibi = widget.chibi;
    if (!chibi.full) return chibi.copyWith(mood: ChibiMood.sleep, frame: 0);
    const blinkFrame = {ChibiPose.none, ChibiPose.camera, ChibiPose.wave};
    final closed = chibi.costume == null && blinkFrame.contains(chibi.pose);
    return chibi.copyWith(frame: closed ? 2 : 0);
  }

  @override
  Widget build(BuildContext context) {
    final still = KeoBong.still(context);
    // Hand-drawn frames already breathe and blink; the squash pulse and the
    // sleep-face blink are for moods without frames.
    final framed = _animated && KeoBong.loops;
    final dozing = _dozing && !_happy;
    final chibi = dozing
        ? _dozingChibi
        : widget.chibi.copyWith(
            mood: _happy ? ChibiMood.happy : null,
            blink: _blink && !framed,
            frame: still ? 0 : _frame,
          );
    final size = widget.chibi.size;
    Widget body = AnimatedRotation(
      turns: _happy && !still
          ? .025
          : dozing && !still
          ? -.012
          : 0,
      alignment: Alignment.bottomCenter,
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutBack,
      child: still ? chibi : RepaintBoundary(child: chibi),
    );
    if (!still) {
      // Breathing every display frame (60/120 fps) over the 12 fps drawings:
      // a soft rise and fall anchored at the feet (or the bust's base).
      body = AnimatedBuilder(
        animation: _breath,
        child: body,
        builder: (context, child) {
          final b = sin(2 * pi * _breath.value);
          return Transform(
            alignment: Alignment.bottomCenter,
            transform: Matrix4.diagonal3Values(1 - .006 * b, 1 + .012 * b, 1),
            child: child,
          );
        },
      );
      if (widget.lean != 0) {
        body = AmbientPulse(
          every: const Duration(seconds: 7),
          length: const Duration(milliseconds: 1600),
          jitter: 3000,
          delay: widget.delay + const Duration(seconds: 3),
          child: body,
          builder: (context, t, child) => Transform.rotate(
            alignment: Alignment.bottomCenter,
            angle: widget.lean * .09 * sin(pi * t),
            child: child,
          ),
        );
      }
      body = AnimatedBuilder(
        animation: _turn,
        child: body,
        builder: (context, child) {
          final turn = Curves.easeInOut.transform(_turn.value);
          // Switch sides at the turn's narrowest pose without flattening
          // the sprite to a vertical line.
          final facing = turn < .5 ? 1.0 : -1.0;
          final width = .75 + .25 * (1 - 2 * turn).abs();
          return Transform(
            alignment: Alignment.bottomCenter,
            transform: Matrix4.diagonal3Values(facing * width, 1, 1),
            child: child,
          );
        },
      );
      body = AnimatedBuilder(
        animation: _sway,
        child: body,
        builder: (context, child) => _sway.isAnimating
            ? Transform.rotate(
                alignment: Alignment.bottomCenter,
                angle: .07 * sin(_sway.value * pi * 4) * (1 - _sway.value),
                child: child,
              )
            : child!,
      );
      body = AnimatedBuilder(
        animation: _jump,
        child: body,
        builder: (context, child) {
          final t = _jump.value;
          final up = sin(pi * t) * size * .14;
          final squash = t < .15
              ? 1 - .1 * sin(pi * t / .15)
              : t > .85
              ? 1 - .08 * sin(pi * (t - .85) / .15)
              : 1.0;
          return Transform.translate(
            offset: Offset(0, -up),
            child: Transform(
              alignment: Alignment.bottomCenter,
              transform: Matrix4.diagonal3Values(2 - squash, squash, 1),
              child: child,
            ),
          );
        },
      );
    }
    if (!still) {
      body = Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.topCenter,
        children: [
          body,
          AnimatedBuilder(
            animation: _puff,
            builder: (context, _) => _puff.isAnimating
                ? _Puff(_puff.value, size, _puffKind)
                : const SizedBox.shrink(),
          ),
        ],
      );
    }
    return GestureDetector(
      onTap: _tap,
      child: still ? body : RepaintBoundary(child: body),
    );
  }
}

enum _PuffKind { heart, sparkle, zzz }

/// Three small hearts, sparkles or z's rising out of the top of a chibi.
class _Puff extends StatelessWidget {
  const _Puff(this.t, this.size, this.kind);
  final double t, size;
  final _PuffKind kind;
  @override
  Widget build(BuildContext context) {
    final heart = size * .2;
    return IgnorePointer(
      child: SizedBox(
        width: size,
        height: heart,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            for (var i = 0; i < 3; i++)
              if (t > i * .14)
                Builder(
                  builder: (context) {
                    final p = ((t - i * .14) / (1 - i * .14)).clamp(0.0, 1.0);
                    final x = size / 2 - heart / 2 + (i - 1) * size * .22;
                    return Positioned(
                      left: x + sin(p * pi * 2 + i) * size * .05,
                      top: size * .05 - p * size * .45,
                      child: Opacity(
                        opacity: (p < .7 ? 1.0 : 1 - (p - .7) / .3).clamp(
                          0.0,
                          1.0,
                        ),
                        child: Transform.scale(
                          scale: .5 + .6 * sin(pi * min(1, p * 1.6)),
                          child: kind == _PuffKind.zzz
                              ? Text(
                                  'z',
                                  style: TextStyle(
                                    fontSize: heart * (.8 + i * .2),
                                    fontWeight: FontWeight.w900,
                                    color: const Color(0xff8a8fb8),
                                  ),
                                )
                              : Image.asset(
                                  kind == _PuffKind.heart
                                      ? 'assets/illustrations/keobong/stickers/sticker-heart.webp'
                                      : 'assets/illustrations/keobong/stickers/sticker-sparkle.webp',
                                  width: heart,
                                  height: heart,
                                  cacheWidth:
                                      (heart *
                                              MediaQuery.devicePixelRatioOf(
                                                context,
                                              ))
                                          .round(),
                                ),
                        ),
                      ),
                    );
                  },
                ),
          ],
        ),
      ),
    );
  }
}

/// One destination in [FloatingNavBar].
class FloatingNavItem {
  const FloatingNavItem(this.label, this.icon, this.selectedIcon);
  final String label;
  final IconData icon, selectedIcon;
}

/// Floating rounded tab bar whose selected tab rises above the bar as a
/// glossy candy button.
class FloatingNavBar extends StatelessWidget {
  const FloatingNavBar({
    super.key,
    required this.items,
    required this.selected,
    required this.onSelected,
    this.mascot,
  });
  final List<FloatingNavItem> items;
  final int selected;
  final ValueChanged<int> onSelected;

  /// A small chibi that sits on the raised tab and hops over the tabs in
  /// between when another tab is picked.
  final Widget? mascot;

  static const barHeight = 70.0;
  static const rise = 26.0;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    final still = KeoBong.still(context);
    final bottom = MediaQuery.paddingOf(context).bottom;
    // A landscape phone gets a slim flat bar so the page keeps its height.
    final slim = MediaQuery.sizeOf(context).height < 480;
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.2,
      child: slim
          ? _slimBar(context, scheme, bottom)
          : _bar(context, scheme, dark, still, bottom),
    );
  }

  Widget _slimBar(BuildContext context, ColorScheme scheme, double bottom) {
    final onColor = scheme.brightness == Brightness.dark
        ? scheme.primary
        : KeoBong.keyword;
    return Padding(
      padding: EdgeInsets.fromLTRB(12, 0, 12, max(4, bottom)),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: scheme.surface,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: scheme.outlineVariant),
        ),
        child: SizedBox(
          height: 44,
          child: Row(
            children: [
              for (var i = 0; i < items.length; i++)
                Expanded(
                  child: Semantics(
                    selected: i == selected,
                    button: true,
                    child: InkResponse(
                      onTap: () {
                        MiyoriFeedback.selection(context);
                        onSelected(i);
                      },
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            i == selected
                                ? items[i].selectedIcon
                                : items[i].icon,
                            size: 22,
                            color: i == selected
                                ? onColor
                                : scheme.onSurfaceVariant,
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              items[i].label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w800,
                                color: i == selected
                                    ? onColor
                                    : scheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _bar(
    BuildContext context,
    ColorScheme scheme,
    bool dark,
    bool still,
    double bottom,
  ) {
    return Padding(
      padding: EdgeInsets.fromLTRB(12, 0, 12, max(14, bottom + 6)),
      child: SizedBox(
        height: barHeight + rise,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(
              // The walking lane starts above the raised tabs.
              child: ChibiPerch(
                kind: ChibiPerchKind.counter,
                child: Padding(
                  padding: const EdgeInsets.only(top: rise),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(28),
                      border: Border.all(
                        color: dark ? scheme.outlineVariant : Colors.white,
                        width: 2,
                      ),
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: dark
                            ? [
                                Color.lerp(scheme.surface, Colors.white, .08)!,
                                Color.lerp(scheme.surface, Colors.white, .04)!,
                              ]
                            : const [Colors.white, Color(0xfffff4f7)],
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: scheme.primary.withValues(alpha: .08),
                          blurRadius: 4,
                          offset: const Offset(0, 2),
                        ),
                        BoxShadow(
                          color: (dark ? Colors.black : scheme.primary)
                              .withValues(alpha: dark ? .4 : .2),
                          blurRadius: 34,
                          offset: const Offset(0, 14),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            // Inset so the raised circle of the first and last tab stays
            // inside the bar's rounded ends instead of hanging off them.
            Positioned.fill(
              left: 8,
              right: 8,
              child: Row(
                children: [
                  for (var i = 0; i < items.length; i++)
                    Expanded(child: _tab(context, i, scheme, still)),
                ],
              ),
            ),
            if (mascot case final rider?)
              Positioned.fill(
                left: 8,
                right: 8,
                child: IgnorePointer(
                  child: ExcludeSemantics(
                    child: LayoutBuilder(
                      builder: (context, box) {
                        final slot = box.maxWidth / items.length;
                        return TweenAnimationBuilder<double>(
                          tween: Tween(end: selected.toDouble()),
                          duration: Duration(milliseconds: still ? 0 : 520),
                          curve: Curves.easeInOutCubic,
                          // The visitors on the chibi stage walk around it.
                          child: ChibiPerch(
                            kind: ChibiPerchKind.obstacle,
                            // Hidden while it is off meeting the visitor.
                            child: ValueListenableBuilder<bool>(
                              valueListenable: ChibiTraffic.hostOut,
                              child: rider,
                              builder: (context, out, child) => AnimatedOpacity(
                                opacity: out ? 0 : 1,
                                duration: const Duration(milliseconds: 120),
                                child: child,
                              ),
                            ),
                          ),
                          builder: (context, at, child) {
                            // One hop per tab crossed, turned toward where
                            // it is going: it looks round as it sets off
                            // and back at you as it lands.
                            final hop = sin(pi * (at - at.floorToDouble()));
                            final left = selected - at;
                            // Eased so the first frame does not snap round.
                            final turnTo = still
                                ? 0.0
                                : left.sign * min(1.0, left.abs() * 4);
                            return Stack(
                              clipBehavior: Clip.none,
                              children: [
                                // Peeks over the bar's top edge beside the
                                // raised tab, never over the page above.
                                Positioned(
                                  // Left of the last tab, so it stays
                                  // inside the bar's rounded end.
                                  left:
                                      slot * (at + .5) +
                                      (at > items.length - 1.5 ? -54 : 20),
                                  top: rise - 24 - hop * 18,
                                  child: TweenAnimationBuilder<double>(
                                    tween: Tween(end: turnTo),
                                    duration: const Duration(milliseconds: 140),
                                    child: child,
                                    builder: (context, yaw, child) => Transform(
                                      alignment: Alignment.bottomCenter,
                                      transform: ChibiFigure.turn(yaw, 34),
                                      child: child,
                                    ),
                                  ),
                                ),
                              ],
                            );
                          },
                        );
                      },
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _tab(BuildContext context, int i, ColorScheme scheme, bool still) {
    final item = items[i];
    final on = i == selected;
    final labelColor = on
        ? (scheme.brightness == Brightness.dark
              ? scheme.primary
              : KeoBong.keyword)
        : scheme.onSurfaceVariant;
    return Semantics(
      selected: on,
      button: true,
      child: InkResponse(
        onTap: () {
          MiyoriFeedback.selection(context);
          onSelected(i);
        },
        radius: 36,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            AnimatedContainer(
              duration: Duration(milliseconds: still ? 0 : 260),
              curve: Curves.easeOutCubic,
              // Without this the icon (and its burst) sits in the top-left
              // corner of the raised circle.
              alignment: Alignment.center,
              width: on ? 58 : 40,
              height: on ? 58 : 34,
              margin: EdgeInsets.only(bottom: on ? 6 : 2),
              decoration: on
                  ? BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 4),
                      gradient: const LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0xffee628a), KeoBong.candyBottom],
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: KeoBong.strawberry.withValues(alpha: .38),
                          blurRadius: 18,
                          offset: const Offset(0, 8),
                        ),
                      ],
                    )
                  : null,
              child: on
                  ? Burst(
                      key: ValueKey('burst$i'),
                      playOnMount: true,
                      count: 7,
                      radius: 40,
                      child: IconHop(
                        key: ValueKey('hop$i'),
                        style: i,
                        child: Icon(
                          item.selectedIcon,
                          size: 28,
                          color: Colors.white,
                        ),
                      ),
                    )
                  : Icon(item.icon, size: 24, color: scheme.onSurfaceVariant),
            ),
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: KineticText(
                item.label,
                key: ValueKey('label$i$on'),
                effect: on ? Kinetic.wave : Kinetic.drop,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: KeoBong.body,
                  fontWeight: FontWeight.w900,
                  fontSize: 11.5,
                  color: labelColor,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
