import 'dart:async';
import 'dart:math';

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../core/cloud_avatar.dart' show myAvatar, partnerAvatar;
import '../core/domain.dart' show Json;
import '../core/tree_growth.dart';
import 'design.dart';
import 'haptics.dart';
import 'painted.dart';
import 'puppet.dart';
import 'strings.dart';

const _art = 'assets/illustrations/keobong/';

double _span(double t, double a, double b) =>
    ((t - a) / (b - a)).clamp(0.0, 1.0);

/// The painting for a growth [stage] of a [species]. Young plants look alike;
/// a willow shows its hanging branches once it is a tree.
String treePainting(int stage, Object? species) => species == 'Willow'
    ? switch (stage) {
        4 || 5 => '${_art}tree/willow-4.webp',
        6 => '${_art}tree/willow-6.webp',
        _ => '${_art}tree/tree-$stage.webp',
      }
    : '${_art}tree/tree-$stage.webp';

/// Width to height of each painting.
const _aspects = [1.6, 1.044, .716, .804, .845, .894, .904];
const _willows = {4: .826, 5: .826, 6: .933};

/// Height of the tree in the garden, as a share of the picture.
const _heights = [.17, .25, .36, .5, .62, .68, .74];

Color? _leaves(Json data) => switch (data['species']) {
  'Cherry blossom' => const Color(0xfff7a8c4),
  'Golden maple' => const Color(0xfff2b54d),
  _ => switch (data['season']) {
    'Autumn' => const Color(0xfff09a5d),
    'Winter' => const Color(0xffe2def6),
    _ => null,
  },
};

/// One tree in its colours, [height] high.
class TreeArt extends StatelessWidget {
  const TreeArt(
    this.stage, {
    super.key,
    this.data = const {},
    required this.height,
  });
  final int stage;
  final Json data;
  final double height;

  double get width =>
      height *
      (data['species'] == 'Willow'
          ? _willows[stage] ?? _aspects[stage]
          : _aspects[stage]);

  @override
  Widget build(BuildContext context) {
    final path = treePainting(stage, data['species']);
    final tint = stage == 0 ? null : _leaves(data);
    final decode = (height * MediaQuery.devicePixelRatioOf(context)).ceil();
    Widget layer(String path, [Color? tint]) => Image.asset(
      path,
      width: width,
      height: height,
      cacheHeight: decode,
      fit: BoxFit.fill,
      color: tint,
      colorBlendMode: tint == null ? null : BlendMode.modulate,
      filterQuality: FilterQuality.medium,
      gaplessPlayback: true,
      excludeFromSemantics: true,
      errorBuilder: (_, _, _) => const SizedBox.shrink(),
    );
    return SizedBox(
      width: width,
      height: height,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          layer(path),
          if (tint != null)
            layer(path.replaceFirst('.webp', '-leaf.webp'), tint),
        ],
      ),
    );
  }
}

/// The garden: a painted tree that sways, drops petals, shakes when it is
/// tapped and is watered each time a shared moment joins it. The two of them
/// stand beside it.
class LoveTree extends StatefulWidget {
  const LoveTree({
    super.key,
    required this.count,
    required this.data,
    this.height = 320,
  });
  final int count;
  final Json data;
  final double height;

  static int stageOf(int count) =>
      growthThresholds.lastIndexWhere((limit) => count >= limit);

  @override
  State<LoveTree> createState() => _LoveTreeState();
}

class _LoveTreeState extends State<LoveTree> with TickerProviderStateMixin {
  late final _water = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 3000),
  )..addListener(_pouring);
  late final _grow = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );
  late final _shed = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2000),
  );
  late final Ticker _ticker = createTicker(_tick);
  final _driver = PuppetDriver();
  final _clock = ValueNotifier<double>(0);
  final _bend = PuppetSpring(stiffness: 42, damping: 4.4);
  final _squash = PuppetSpring(stiffness: 260, damping: 11);
  final _trail = PuppetSpring(stiffness: 26, damping: 3.4);
  Duration? _last;
  int _stage = 0, _drops = 0, _landed = 0, _cheer = 0;
  bool _ready = false, _on = false;

  bool get _ambient =>
      _on && KeoBong.loops && !MiyoriFeedback.effectsLight(context);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _on = !KeoBong.still(context) && TickerMode.valuesOf(context).enabled;
    if (_ready) {
      _wake();
      return;
    }
    _ready = true;
    final world = WorldScope.of(context);
    final seen = world.preferences['treeSeen'];
    _stage = LoveTree.stageOf(widget.count);
    // First visit: nothing to water yet.
    final fresh = seen is int && widget.count > seen && _on;
    if (fresh) _stage = LoveTree.stageOf(seen);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _seen();
      if (!_on) return;
      _grow.forward(from: fresh ? .35 : 0);
      _squash.speed = 1.6;
      _wake();
      if (fresh) _pour(widget.count - seen, after: 700);
    });
  }

  void _seen() {
    final world = WorldScope.of(context);
    if (world.preferences['treeSeen'] != widget.count) {
      unawaited(world.setting('treeSeen', widget.count));
    }
  }

  @override
  void didUpdateWidget(LoveTree old) {
    super.didUpdateWidget(old);
    if (old.count == widget.count) return;
    final more = widget.count - old.count;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _seen();
      if (more <= 0 || !_on) {
        setState(() => _stage = LoveTree.stageOf(widget.count));
        return;
      }
      // Bring the tree into view: this is what the moment was for.
      unawaited(
        Scrollable.ensureVisible(
          context,
          alignment: .3,
          duration: const Duration(milliseconds: 420),
          curve: Curves.easeInOutCubic,
        ),
      );
      _pour(more, after: 430);
    });
  }

  Timer? _soon;
  void _pour(int moments, {required int after}) {
    _soon?.cancel();
    _soon = Timer(Duration(milliseconds: after), () {
      if (!mounted) return;
      setState(() {
        _drops = (moments + 4).clamp(5, 9);
        _landed = 0;
      });
      _water.forward(from: 0);
    });
  }

  static double _dropStart(int i) => .26 + i * .045;

  void _pouring() {
    final t = _water.value;
    while (_landed < _drops && t > _dropStart(_landed) + .1) {
      _landed++;
      _bend.speed += _landed.isEven ? .5 : -.5;
      _squash.speed += .9;
      _wake();
      if (_landed.isOdd) MiyoriFeedback.selection(context);
    }
    final next = LoveTree.stageOf(widget.count);
    if (t > .74 && _stage != next) {
      setState(() {
        _stage = next;
        _cheer++;
      });
      MiyoriFeedback.medium(context);
      MiyoriFeedback.sound(MiyoriSound.chime, context);
      _grow.forward(from: 0);
      _shed.forward(from: 0);
      _squash.speed = -3.4;
      _wake();
    } else if (t > .74 && _cheer == 0) {
      setState(() => _cheer++);
      _squash.speed = -1.8;
      _wake();
    }
  }

  /// A tap shakes the tree: it bends, rustles and lets a few petals go.
  void _shake(TapUpDetails details) {
    if (!_on || _water.isAnimating) return;
    MiyoriFeedback.light(context);
    MiyoriFeedback.sound(MiyoriSound.rustle, context);
    final side = details.localPosition.dx < context.size!.width / 2 ? 1 : -1;
    _bend.speed += side * 1.5;
    _squash.speed += 1.5;
    _shed.forward(from: 0);
    _wake();
  }

  void _wake() {
    if (!_on || _ticker.isActive) return;
    _last = null;
    _ticker.start();
  }

  void _tick(Duration now) {
    final dt = _last == null
        ? 0.0
        : ((now - _last!).inMicroseconds / 1e6).clamp(0.0, .05);
    _last = now;
    final ambient = _ambient;
    if (ambient) _clock.value += dt;
    final c = _clock.value;
    // Two slow winds of different lengths never repeat the same way.
    final wind = ambient ? .022 * sin(c * .9) + .012 * sin(c * 1.7 + 1) : 0.0;
    _trail.target = _bend.value + wind;
    for (var i = 0; i < 4; i++) {
      _bend.step(dt / 4);
      _squash.step(dt / 4);
      _trail.step(dt / 4);
    }
    _driver.pose
      ..tilt = (_bend.value + wind).clamp(-.22, .22)
      ..lean = (_bend.value + wind) * .12
      ..squash = _squash.value.clamp(-.16, .14)
      ..breath = ambient ? .3 * (1 - cos(c * 1.2)) : 0
      ..sway = ((_trail.value - _trail.target) * 9).clamp(-1.4, 1.4);
    _driver.tick();
    if (!ambient && _bend.rests && _squash.rests && _trail.rests) {
      _ticker.stop();
    }
  }

  @override
  void dispose() {
    _soon?.cancel();
    _ticker.dispose();
    _water.dispose();
    _grow.dispose();
    _shed.dispose();
    _clock.dispose();
    _driver.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final data = widget.data;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final season = data['season'] ?? 'Spring';
    final winter = season == 'Winter';
    final ground = winter
        ? 'snow'
        : switch (data['yard']) {
            'Hills' => 'hills',
            'Lakeside' => 'lake',
            _ => 'meadow',
          };
    return LayoutBuilder(
      builder: (context, box) {
        final w = box.maxWidth, h = widget.height;
        // On a wide page the garden gets wider, the tree keeps its size.
        final lake = ground == 'lake';
        // The pond leaves only its near bank to stand on.
        final floor = h * (lake ? .93 : .885);
        final strip = max(w, h * 1.25);
        final high = h * _heights[_stage];
        final tree = TreeArt(_stage, data: data, height: high);
        final small = (w * .19).clamp(54.0, 74.0);
        final away = max(w * .30, tree.width * .26 + small * .75);
        Widget painting = SizedBox(
          width: tree.width,
          height: high,
          child: Stack(
            clipBehavior: Clip.none,
            children: [tree, ..._decor(data['decor'], tree.width, high)],
          ),
        );
        if (_on) {
          painting = Puppet(
            rig: PuppetRig(
              size: Size(tree.width, high),
              face: Offset(tree.width / 2, high * .36),
              faceWidth: tree.width * .8,
              chin: high * (_stage < 3 ? .8 : .62),
              full: true,
            ),
            driver: _driver,
            child: painting,
          );
        }
        return SizedBox(
          height: h,
          child: Stack(
            fit: StackFit.expand,
            clipBehavior: Clip.hardEdge,
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: dark
                        ? const [Color(0xff2b2350), Color(0xff6a4a7c)]
                        : switch (season) {
                            'Winter' => const [
                              Color(0xffcfdcf7),
                              Color(0xfff6f1ff),
                            ],
                            'Autumn' => const [
                              Color(0xffffd2b0),
                              Color(0xfffff3e0),
                            ],
                            'Summer' => const [
                              Color(0xffa9dcf7),
                              Color(0xfffdf6e0),
                            ],
                            _ => const [Color(0xffffc9da), Color(0xfffff4ec)],
                          },
                  ),
                ),
              ),
              RepaintBoundary(
                child: CustomPaint(painter: _SkyPainter(_clock, dark: dark)),
              ),
              Positioned(
                left: (w - strip) / 2,
                bottom: 0,
                width: strip,
                height: lake ? strip * 489 / 1300 : h * .36,
                child: Image.asset(
                  '${_art}tree/ground-$ground.webp',
                  fit: BoxFit.cover,
                  alignment: Alignment.topCenter,
                  color: dark
                      ? const Color(0xff9a8fc4)
                      : season == 'Autumn'
                      ? const Color(0xffffe9b8)
                      : null,
                  colorBlendMode: BlendMode.modulate,
                  gaplessPlayback: true,
                  excludeFromSemantics: true,
                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                ),
              ),
              Positioned(
                left: (w - tree.width) / 2,
                top: floor - high,
                child: Semantics(
                  image: true,
                  label: context.miyoriLabel(growthStages[_stage]),
                  child: GestureDetector(
                    onTapUp: _shake,
                    child: AnimatedBuilder(
                      animation: _grow,
                      child: painting,
                      builder: (context, child) {
                        if (!_on) return child!;
                        final g = Curves.easeOutBack.transform(
                          _span(_grow.value, 0, .55),
                        );
                        return Transform.scale(
                          scale: .5 + .5 * g,
                          alignment: Alignment.bottomCenter,
                          child: child,
                        );
                      },
                    ),
                  ),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                top: floor - small * 170 / 120 + h * (lake ? .035 : .05),
                height: small * 170 / 120,
                child: ChibiCouple(
                  child: Stack(
                    children: [
                      for (final partner in [false, true])
                        Positioned(
                          left: w / 2 + (partner ? away : -away) - small / 2,
                          child: LivelyChibi(
                            Chibi.of(
                              partner ? partnerAvatar(world) : myAvatar(world),
                              partner: partner,
                              full: true,
                              size: small,
                            ),
                            boop: _cheer,
                            delay: Duration(milliseconds: partner ? 1400 : 0),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              IgnorePointer(
                child: RepaintBoundary(
                  child: CustomPaint(
                    painter: _AirPainter(
                      _clock,
                      _shed,
                      kind: _kind(season, data['species']),
                      weather: data['weather'],
                      dark: dark,
                      loose: _ambient,
                      tree: Rect.fromLTWH(
                        (w - tree.width) / 2,
                        floor - high,
                        tree.width,
                        high,
                      ),
                    ),
                  ),
                ),
              ),
              if (_on)
                IgnorePointer(
                  child: RepaintBoundary(
                    child: CustomPaint(
                      painter: _CanPainter(
                        _water,
                        drops: _drops,
                        land: floor - high * (_stage < 3 ? .75 : .8),
                        foot: floor,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  static List<String> _kind(Object? season, Object? species) =>
      switch (species) {
        'Cherry blossom' => const ['petal', 'petal-2'],
        'Golden maple' => const ['leaf'],
        _ => switch (season) {
          'Winter' => const ['snowflake'],
          'Autumn' => const ['leaf'],
          'Summer' => const ['daisy', 'petal'],
          _ => const ['petal', 'petal-2', 'blossom'],
        },
      };

  /// What hangs on the tree. A plant too small to carry it has it beside.
  List<Widget> _decor(Object? decor, double w, double h) {
    Widget piece(String name, double x, double y, double size) => Positioned(
      left: w * x - size / 2,
      top: y,
      child: Image.asset(
        '${_art}fx/$name.webp',
        width: size,
        cacheWidth: 256,
        gaplessPlayback: true,
        excludeFromSemantics: true,
        errorBuilder: (_, _, _) => const SizedBox.shrink(),
      ),
    );
    final tree = _stage >= 3;
    return switch (decor) {
      'Lanterns' when tree => [
        piece('lantern-pink', .1, h * .5, h * .13),
        piece('lantern-gold', .9, h * .5, h * .13),
        piece('lantern-gold', .33, h * .56, h * .1),
        piece('lantern-pink', .67, h * .56, h * .1),
      ],
      'Lanterns' => [piece('lantern-pink', 1.25, h - 34, 28)],
      'Ribbon' when tree => [piece('bow', .5, h * .68, h * .17)],
      'Ribbon' => [piece('bow', .5, h * .62, 30)],
      'Birdhouse' when tree => [piece('birdhouse', .76, h * .46, h * .2)],
      'Birdhouse' => [piece('birdhouse', 1.3, h - 38, 34)],
      _ => const [],
    };
  }
}

/// Sun or moon, painted clouds that drift, and stars at night.
class _SkyPainter extends CustomPainter {
  _SkyPainter(this.clock, {required this.dark}) : super(repaint: clock);
  final ValueNotifier<double> clock;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final c = clock.value, w = size.width, h = size.height;
    if (dark) {
      for (var i = 0; i < 9; i++) {
        final glow = .55 + .45 * sin(c * (1 + i % 3 * .4) + i * 2);
        Painted.draw(
          canvas,
          'star',
          Offset(w * ((i * 37 % 100) / 100), h * (.05 + (i * 23 % 34) / 100)),
          7 + 3.0 * (i % 3),
          alpha: glow,
        );
      }
    }
    Painted.draw(
      canvas,
      dark ? 'moon' : 'sun',
      Offset(w * .85, h * .15 + 3 * sin(c * .8)),
      h * .17,
      angle: dark ? .06 * sin(c * .5) : c * .12,
    );
    for (final (x, y, k, name, speed) in const [
      (.12, .14, .25, 'cloud', .006),
      (.55, .08, .17, 'puff-2', .009),
      (.9, .3, .14, 'cloud', .012),
    ]) {
      final at = (x + c * speed + .2) % 1.4 - .2;
      Painted.draw(
        canvas,
        name,
        Offset(w * at, h * y + 2 * sin(c * .7 + x * 9)),
        h * k,
        alpha: dark ? .45 : 1,
      );
    }
  }

  @override
  bool shouldRepaint(_SkyPainter old) => old.dark != dark;
}

/// What falls through the air: petals, leaves or snow, rain, fireflies and a
/// butterfly, and what the tree drops when it is shaken.
class _AirPainter extends CustomPainter {
  _AirPainter(
    this.clock,
    this.shed, {
    required this.kind,
    required this.weather,
    required this.dark,
    required this.loose,
    required this.tree,
  }) : super(repaint: Listenable.merge([clock, shed]));
  final ValueNotifier<double> clock;
  final Animation<double> shed;
  final List<String> kind;
  final Object? weather;
  final bool dark, loose;
  final Rect tree;

  @override
  void paint(Canvas canvas, Size size) {
    final c = clock.value, w = size.width, h = size.height;
    if (loose) {
      for (var i = 0; i < 9; i++) {
        final p = (c * (.07 + .012 * (i % 4)) + i * .137) % 1;
        final x = (i * 61 % 100) / 100 + .07 * sin(c * .8 + i * 1.9);
        Painted.draw(
          canvas,
          kind[i % kind.length],
          Offset(w * x, h * (-.06 + 1.02 * p)),
          9 + 2.5 * (i % 3),
          alpha: p > .86 ? (1 - p) / .14 : 1,
          angle: c * (i.isEven ? .9 : -.7) + i,
        );
      }
      if (weather == 'Rain') {
        for (var i = 0; i < 22; i++) {
          final p = (c * (1.1 + .13 * (i % 4)) + i * .173) % 1;
          Painted.draw(
            canvas,
            'drop',
            Offset(w * ((i * 47 % 100) / 100) - p * 10, h * (-.05 + p * .98)),
            6 + (i % 3) * 1.5,
            alpha: .85,
            angle: .1,
          );
        }
      } else if (weather == 'Snow') {
        for (var i = 0; i < 20; i++) {
          final p = (c * (.11 + .02 * (i % 4)) + i * .091) % 1;
          Painted.draw(
            canvas,
            'snowflake',
            Offset(
              w * ((i * 53 % 100) / 100 + .03 * sin(c + i)),
              h * (-.05 + p),
            ),
            8 + 3.0 * (i % 3),
            alpha: p > .88 ? (1 - p) / .12 : .95,
            angle: c * .4 + i,
          );
        }
      }
      if (dark) {
        for (var i = 0; i < 6; i++) {
          final at = Offset(
            w * (.5 + .42 * sin(c * (.23 + i * .03) + i * 2.1)),
            h * (.62 + .18 * sin(c * (.31 + i * .04) + i)),
          );
          final glow = (.5 + .5 * sin(c * 2.1 + i * 1.7)).clamp(.15, 1.0);
          canvas.drawCircle(
            at,
            13,
            Paint()
              ..shader = RadialGradient(
                colors: [
                  const Color(0xfffff0a0).withValues(alpha: .6 * glow),
                  const Color(0x00fff0a0),
                ],
              ).createShader(Rect.fromCircle(center: at, radius: 13)),
          );
          Painted.draw(canvas, 'firefly', at, 11);
        }
      } else if (weather != 'Rain' && weather != 'Snow') {
        // A butterfly crosses now and then, wings closing as it goes.
        final p = (c / 15) % 1;
        if (p < .6) {
          final q = p / .6;
          final at = Offset(
            w * (-.1 + 1.2 * q),
            h * (.56 + .12 * sin(q * 9) - .05 * sin(c * 5)),
          );
          canvas
            ..save()
            ..translate(at.dx, at.dy)
            ..rotate(.25 * sin(q * 9 + 1))
            ..scale(.55 + .45 * sin(c * 11).abs(), 1);
          Painted.draw(canvas, 'butterfly', Offset.zero, 20);
          canvas.restore();
        }
      }
    }
    final t = shed.value;
    if (t <= 0 || t >= 1) return;
    for (var i = 0; i < 16; i++) {
      final start = (i % 5) * .05;
      final p = _span(t, start, .8 + start);
      if (p <= 0 || p >= 1) continue;
      final from = Offset(
        tree.left + tree.width * (.1 + .8 * ((i * 31 % 100) / 100)),
        tree.top + tree.height * (.08 + .42 * ((i * 57 % 100) / 100)),
      );
      final side = (from.dx - tree.center.dx) / tree.width;
      Painted.draw(
        canvas,
        i % 6 == 5 ? 'heart' : kind[i % kind.length],
        from +
            Offset(
              side * 90 * Curves.easeOut.transform(p) + 12 * sin(p * 9 + i),
              -16 * sin(pi * min(1, p * 2)) +
                  (tree.bottom - from.dy) * Curves.easeIn.transform(p),
            ),
        13 + 3.0 * (i % 3),
        alpha: p > .8 ? (1 - p) / .2 : 1,
        angle: p * (i.isEven ? 5 : -5) + i,
      );
    }
  }

  @override
  bool shouldRepaint(_AirPainter old) => true;
}

/// The watering can that comes when new moments join: it tips, pours and
/// slips away.
class _CanPainter extends CustomPainter {
  _CanPainter(
    this.water, {
    required this.drops,
    required this.land,
    required this.foot,
  }) : super(repaint: water);
  final Animation<double> water;
  final int drops;
  final double land, foot;

  @override
  void paint(Canvas canvas, Size size) {
    final t = water.value;
    if (!water.isAnimating || drops == 0) return;
    final w = size.width, h = size.height;
    final wide = h * .27;
    final come = Curves.easeOutBack.transform(_span(t, 0, .16));
    final go = Curves.easeInBack.transform(_span(t, .78, .94));
    final tip =
        Curves.easeInOut.transform(_span(t, .15, .26)) -
        Curves.easeInOut.transform(_span(t, .7, .8));
    final rest = Offset(w / 2 + wide * .95, max(h * .16, land - h * .22));
    final at =
        rest +
        Offset((1 - come + go) * w * .6, 4 * sin(t * 40) * tip - go * h * .1);
    for (var i = 0; i < drops * 2; i++) {
      final p = _span(t, .255 + i * .0225, .375 + i * .0225);
      if (p <= 0 || p >= 1) continue;
      final from = rest + Offset(-wide * .52, wide * .2);
      Painted.draw(
        canvas,
        'drop',
        from +
            Offset(
              -wide * (.3 + .12 * (i % 3)) * p,
              (foot - h * .1 - from.dy) * p * p,
            ),
        10 + 2.0 * (i % 3),
        alpha: p > .85 ? (1 - p) / .15 : 1,
        angle: .5 * (1 - p),
      );
    }
    Painted.draw(canvas, 'can', at, wide, angle: -.55 * tip);
    // Sparkles where the water went in.
    final shine = _span(t, .62, .98);
    if (shine > 0 && shine < 1) {
      for (var i = 0; i < 10; i++) {
        final a = pi + pi * i / 9;
        final far = h * (.2 + .1 * (i % 3)) * Curves.easeOut.transform(shine);
        Painted.draw(
          canvas,
          i % 3 == 1 ? 'heart' : 'sparkle',
          Offset(w / 2 + cos(a) * far * 1.5, foot - h * .1 + sin(a) * far),
          h * .05 * sin(pi * shine) * (1 + .3 * (i % 2)),
          angle: shine * 2,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_CanPainter old) => true;
}
