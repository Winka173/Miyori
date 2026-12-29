import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:material_ui/material_ui.dart';

import 'haptics.dart';
import 'keobong.dart';

const _strokes = AssetImage('assets/illustrations/keobong/looks/strokes.webp');
const _brushArt = AssetImage('assets/illustrations/keobong/looks/brush.webp');

/// Where the wide brush goes: strokes from side to side on a slant, from the
/// top down. The painted map (strokes.webp, made with the same numbers) says
/// when each point is reached.
abstract final class BrushPath {
  static const strokes = 5, slant = 14 * pi / 180;

  /// The part of a stroke's time the brush is on the paper.
  static const down = .84;

  /// The middle of the brush at [t] over a picture of [size], and which way
  /// it goes (−1 left, 1 right). Between strokes it swings round.
  static (Offset, double) at(double t, Size size) {
    final x = t.clamp(0.0, .9999) * strokes;
    final n = x.floor(), f = x - n;
    final (from, to) = _ends(n, size);
    final way = n.isEven ? 1.0 : -1.0;
    if (f <= down) return (Offset.lerp(from, to, f / down)!, way);
    final next = n + 1 < strokes ? _ends(n + 1, size).$1 : to;
    final g = (f - down) / (1 - down);
    return (
      Offset.lerp(to, next, Curves.easeInOut.transform(g))! +
          Offset(way * sin(g * pi) * size.width * .08, 0),
      ui.lerpDouble(way, -way, g)!,
    );
  }

  static (Offset, Offset) _ends(int n, Size s) {
    final c = cos(slant), d = sin(slant);
    final half = s.width / 2 * c + s.height / 2 * d;
    final deep = s.width / 2 * d + s.height / 2 * c;
    final v = -deep + (n + .5) * 2 * deep / strokes;
    Offset point(double u) => s.center(Offset(u * c + v * d, -u * d + v * c));
    final a = point(-half * 1.05), b = point(half * 1.05);
    return n.isEven ? (a, b) : (b, a);
  }
}

/// The whole app painted over with its new look: when [look] changes (another
/// palette, light to dark), a wide brush wipes the old screen off the new
/// one. Wraps the app's navigator. Nothing moves under reduced motion or
/// where the brush cannot run: the new look is simply there.
class PaintOver extends StatefulWidget {
  const PaintOver({super.key, required this.look, required this.child});
  final Object look;
  final Widget child;

  static const length = Duration(milliseconds: 950);

  @override
  State<PaintOver> createState() => PaintOverState();
}

@visibleForTesting
class PaintOverState extends State<PaintOver>
    with SingleTickerProviderStateMixin {
  // Read once for the app's life; null where the brush cannot run.
  static ui.FragmentProgram? _program;

  final _whole = GlobalKey();
  late final _play =
      AnimationController(vsync: this, duration: PaintOver.length)
        ..addStatusListener((s) {
          if (s.isCompleted) _clear();
        });
  ui.FragmentShader? _shader;
  ImageStream? _stream;
  ImageInfo? _map;
  ui.Image? _old;
  late final _listener = ImageStreamListener((info, _) {
    _map?.dispose();
    _map = info;
  }, onError: (_, _) {});

  /// True while the brush is at work.
  bool get painting => _old != null;
  bool get ready => _shader != null && _map != null;

  @override
  void initState() {
    super.initState();
    _play;
    if (_program case final program?) {
      _shader = program.fragmentShader();
    } else {
      ui.FragmentProgram.fromAsset('shaders/brush_reveal.frag').then((p) {
        _program = p;
        if (mounted) _shader = p.fragmentShader();
      }, onError: (_, _) {});
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // The strokes and the brush are small and wait in memory, so the first
    // frame after a tap already paints.
    if (_stream != null) return;
    _stream = _strokes.resolve(createLocalImageConfiguration(context))
      ..addListener(_listener);
    precacheImage(_brushArt, context, onError: (_, _) {});
  }

  @override
  void didUpdateWidget(PaintOver oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.look == widget.look || !ready || KeoBong.still(context)) {
      return;
    }
    final box = _whole.currentContext?.findRenderObject();
    if (box is! RenderRepaintBoundary) return;
    try {
      final shot = box.toImageSync(
        pixelRatio: min(2, MediaQuery.devicePixelRatioOf(context)),
      );
      _old?.dispose();
      _old = shot;
      _play.forward(from: 0);
    } catch (_) {
      // Not painted yet: the new look simply shows.
    }
  }

  void _clear() {
    _old?.dispose();
    _old = null;
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _play.dispose();
    _old?.dispose();
    _stream?.removeListener(_listener);
    _map?.dispose();
    _shader?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.passthrough,
    children: [
      RepaintBoundary(key: _whole, child: widget.child),
      if (_old case final old?)
        Positioned.fill(
          child: IgnorePointer(
            child: CustomPaint(
              painter: _WipePainter(_play, _shader!, old, _map!.image),
            ),
          ),
        ),
      if (_old != null)
        Positioned.fill(
          child: IgnorePointer(
            child: ExcludeSemantics(
              child: ClipRect(child: _BrushTip(animation: _play)),
            ),
          ),
        ),
    ],
  );
}

class _WipePainter extends CustomPainter {
  _WipePainter(this.play, this.shader, this.old, this.map)
    : super(repaint: play);
  final Animation<double> play;
  final ui.FragmentShader shader;
  final ui.Image old, map;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    // Drawn by the canvas and then cut: a picture taken of the screen may be
    // upside down for a shader (OpenGL ES).
    final all = Offset.zero & size;
    canvas
      ..saveLayer(all, Paint())
      ..drawImageRect(
        old,
        Offset.zero & Size(old.width.toDouble(), old.height.toDouble()),
        all,
        Paint()..filterQuality = FilterQuality.low,
      );
    shader
      ..setFloat(0, size.width)
      ..setFloat(1, size.height)
      ..setFloat(2, play.value)
      ..setFloat(3, 0)
      ..setFloat(4, 0)
      ..setFloat(5, 1)
      ..setFloat(6, 1)
      ..setImageSampler(0, map)
      ..setImageSampler(1, map, filterQuality: FilterQuality.low);
    canvas
      ..drawRect(
        all,
        Paint()
          ..shader = shader
          ..blendMode = BlendMode.dstOut,
      )
      ..restore();
  }

  @override
  bool shouldRepaint(_WipePainter old) =>
      old.play != play || old.old != this.old || old.map != map;
}

/// The painted brush itself, its bristles where the paint goes on.
class _BrushTip extends StatelessWidget {
  const _BrushTip({required this.animation});
  final Animation<double> animation;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => AnimatedBuilder(
      animation: animation,
      child: Image(
        image: _brushArt,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => const SizedBox.shrink(),
      ),
      builder: (context, child) {
        final t = animation.value;
        if (t <= 0 || t >= 1) return const SizedBox.shrink();
        final (at, way) = BrushPath.at(t, box.biggest);
        final wide = min(box.maxWidth * .74, 460.0);
        // It comes down onto the paper and lifts off at the end.
        final off =
            (1 - (t / .05).clamp(0.0, 1.0)) + ((t - .95) / .05).clamp(0.0, 1.0);
        return Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              left: at.dx - wide * .1 + off * wide * .3,
              top: at.dy - wide * .9 - off * wide * .5,
              width: wide,
              height: wide,
              child: Opacity(
                opacity: 1 - off,
                child: Transform.rotate(
                  alignment: const Alignment(-.8, .8),
                  angle: -.12 - way * .26,
                  child: child,
                ),
              ),
            ),
          ],
        );
      },
    ),
  );
}

/// The stickers of a look just chosen: they fly in from outside as the brush
/// passes, stand round the edges for a moment and drift off. One tick as the
/// first ones land; touches go through to the page.
class LookPieces extends StatefulWidget {
  const LookPieces({super.key, required this.pieces, required this.onDone});
  final List<String> pieces;
  final VoidCallback onDone;

  static const length = Duration(milliseconds: 2400);

  static void play(OverlayState overlay, List<String> pieces) {
    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) => LookPieces(
        pieces: pieces,
        onDone: () {
          entry
            ..remove()
            ..dispose();
        },
      ),
    );
    overlay.insert(entry);
  }

  @override
  State<LookPieces> createState() => _LookPiecesState();
}

class _LookPiecesState extends State<LookPieces>
    with SingleTickerProviderStateMixin {
  late final _play = AnimationController(
    vsync: this,
    duration: LookPieces.length,
  );
  bool _ticked = false;

  // Where each stands (parts of the window), how big, and where from.
  static const _spots = [
    (Offset(.10, .24), 92.0, Offset(-1, -.5)),
    (Offset(.90, .16), 104.0, Offset(1, -.7)),
    (Offset(.89, .76), 98.0, Offset(1, .5)),
    (Offset(.11, .80), 88.0, Offset(-1, .6)),
    (Offset(.93, .46), 64.0, Offset(1.1, 0)),
    (Offset(.07, .52), 60.0, Offset(-1.1, .1)),
  ];

  @override
  void initState() {
    super.initState();
    _play
      ..addListener(() {
        if (_ticked || _play.value < .42) return;
        _ticked = true;
        MiyoriFeedback.medium(context);
      })
      ..forward().whenCompleteOrCancel(() {
        if (mounted) widget.onDone();
      });
  }

  @override
  void dispose() {
    _play.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final window = MediaQuery.sizeOf(context);
    final grow = (window.shortestSide / 390).clamp(.8, 1.5);
    return IgnorePointer(
      child: ExcludeSemantics(
        child: AnimatedBuilder(
          animation: _play,
          builder: (context, _) => Stack(
            children: [
              for (final (n, (at, size, from)) in _spots.indexed)
                _one(window, grow, n, at, size * grow, from),
            ],
          ),
        ),
      ),
    );
  }

  Widget _one(
    Size window,
    double grow,
    int n,
    Offset at,
    double size,
    Offset from,
  ) {
    double span(double a, double b) =>
        ((_play.value - a) / (b - a)).clamp(0.0, 1.0);
    // The brush is past the top by then.
    final start = .14 + n * .035;
    final come = Curves.easeOutBack.transform(span(start, start + .24));
    final go = Curves.easeInCubic.transform(span(.72 + n * .02, .9 + n * .02));
    final sway = sin(_play.value * pi * 5 + n) * .10;
    final far = window.shortestSide * .55;
    return Positioned(
      left: at.dx * window.width - size / 2 + from.dx * far * (1 - come),
      top:
          at.dy * window.height -
          size / 2 +
          from.dy * far * (1 - come) -
          go * 160,
      child: Opacity(
        opacity: span(start, start + .05) * (1 - go),
        child: Transform.rotate(
          angle: sway + (1 - come) * from.dx * 2,
          child: Image.asset(
            widget.pieces[n % widget.pieces.length],
            width: size,
            height: size,
            cacheWidth: 384,
            gaplessPlayback: true,
            errorBuilder: (_, _, _) => const SizedBox.shrink(),
          ),
        ),
      ),
    );
  }
}
