import 'dart:async';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import 'haptics.dart';
import 'keobong.dart';

/// Where the joints of a painted character are, in the pixels of its box.
@immutable
class PuppetRig {
  const PuppetRig({
    required this.size,
    required this.face,
    required this.faceWidth,
    required this.chin,
    required this.full,
  });

  final Size size;

  /// Middle of the face, and the height of the chin (the neck joint).
  final Offset face;
  final double faceWidth, chin;

  /// A standing figure keeps its feet still; a bust keeps its bottom edge.
  final bool full;

  @override
  bool operator ==(Object other) =>
      other is PuppetRig &&
      other.size == size &&
      other.face == face &&
      other.faceWidth == faceWidth &&
      other.chin == chin &&
      other.full == full;
  @override
  int get hashCode => Object.hash(size, face, faceWidth, chin, full);

  static double _smooth(double t) {
    final x = t.clamp(0.0, 1.0);
    return x * x * (3 - 2 * x);
  }

  /// Where the painted point [p] is drawn while the puppet holds [pose].
  /// The bottom edge never moves.
  Offset map(Offset p, PuppetPose pose) {
    final w = size.width, h = size.height;
    final half = faceWidth / 2;
    var x = p.dx, y = p.dy;
    final side = (x - face.dx) / half;

    // 1 on the head, 0 on the body. Long hair beside the body follows the
    // head a little way down and then trails behind it.
    final band = h * .05;
    final hair = _smooth((side.abs() - .55) / .5) * h * (full ? .26 : .3);
    var head = 1 - _smooth((y - chin + band * .6) / (band * 1.4 + hair + .001));

    // A bust is cut straight across; the cut stays where it is.
    if (!full) head *= _smooth((h - y) / (h * .2));

    if (head > 0) {
      // Turning shifts the middle of the face further than its rim, which
      // reads as a round head looking aside.
      final up = (y - face.dy) / (faceWidth * .62);
      final round = (1 - side * side * .8).clamp(0.0, 1.0);
      final bulge = round * (1 - up * up * .7).clamp(0.0, 1.0);
      // A bust has only its head to speak with, so it turns further.
      final reach = faceWidth * head * (full ? 1 : 1.3);
      x += pose.turn * reach * (.034 + .1 * bulge);
      y += pose.nod * reach * (.02 + .078 * bulge);
      // Tilt about the neck.
      final angle = pose.tilt * head;
      final dx = x - face.dx, dy = y - chin;
      final c = cos(angle), s = sin(angle);
      x = face.dx + dx * c - dy * s;
      y = chin + dx * s + dy * c;
    }

    // Everything above the hips rises with a breath and the chest widens.
    final base = h * (full ? .93 : 1);
    final rise = _smooth((base - p.dy) / (base - chin));
    y -= pose.breath * h * (full ? .026 : .04) * rise;
    final chest = (p.dy - (chin + h * .1)) / (h * .13);
    x += (p.dx - face.dx) * pose.breath * .05 * exp(-chest * chest);

    // Hem and hair tips swing after the head.
    final hem = (p.dy - h * (full ? .66 : .86)) / (h * .14);
    final free = full ? 1.0 : _smooth((h - p.dy) / (h * .16));
    x +=
        pose.sway *
        w *
        .05 *
        free *
        exp(-hem * hem) *
        min(1.3, side.abs() + .25);

    // Leaning bends the whole figure from the feet up.
    final lift = ((base - p.dy) / h).clamp(0.0, 1.2);
    x += pose.lean * w * pow(lift, 1.5);

    // Squash and stretch about the bottom edge keeps the volume.
    final k = pose.squash;
    x = w / 2 + (x - w / 2) * (1 + k * .8);
    y = h - (h - y) * (1 - k);
    return Offset(x, y);
  }
}

/// What the puppet is doing now. Angles are radians, [lean] and the rest are
/// fractions, all 0 at rest.
class PuppetPose {
  double breath = 0;

  /// Head tilt, turn aside (-1 left, 1 right) and nod (-1 up, 1 down).
  double tilt = 0, turn = 0, nod = 0;
  double lean = 0, sway = 0, squash = 0;
}

/// Holds the pose and the change of paint between two looks.
class PuppetDriver extends ChangeNotifier {
  final pose = PuppetPose();

  /// 0 shows the picture kept by [keep], 1 the picture painted now. Between
  /// them the new paint runs up the figure from the feet.
  double wipe = 1;
  bool _keep = false, _shape = false;

  /// Keeps the picture drawn now for the coming wipe. With [shape] the two
  /// pictures have different outlines, so the old one leaves as the new comes.
  void keep({bool shape = false}) {
    _keep = true;
    _shape = shape;
    wipe = 0;
    notifyListeners();
  }

  void tick() => notifyListeners();
}

/// Draws [child] as one picture on a soft mesh, so a flat painting can
/// breathe, look about and bend without leaving its place. The child is
/// painted again only when it changes.
class Puppet extends SingleChildRenderObjectWidget {
  const Puppet({
    super.key,
    required this.rig,
    required this.driver,
    required super.child,
  });
  final PuppetRig rig;
  final PuppetDriver driver;

  @override
  RenderPuppet createRenderObject(BuildContext context) =>
      RenderPuppet(rig, driver, MediaQuery.devicePixelRatioOf(context));

  @override
  void updateRenderObject(BuildContext context, RenderPuppet renderObject) =>
      renderObject
        ..rig = rig
        ..driver = driver
        ..pixelRatio = MediaQuery.devicePixelRatioOf(context);
}

class RenderPuppet extends RenderProxyBox {
  RenderPuppet(this._rig, this._driver, this._pixelRatio);

  static const _columns = 16, _rows = 20;

  PuppetRig _rig;
  set rig(PuppetRig value) {
    if (_rig == value) return;
    _rig = value;
    markNeedsPaint();
  }

  PuppetDriver _driver;
  set driver(PuppetDriver value) {
    if (_driver == value) return;
    if (attached) {
      _driver.removeListener(_move);
      value.addListener(_move);
    }
    _driver = value;
    markNeedsPaint();
  }

  double _pixelRatio;
  set pixelRatio(double value) {
    if (_pixelRatio == value) return;
    _pixelRatio = value;
    markNeedsPaint();
  }

  ui.Image? _image, _before;
  bool _stale = true;

  /// The child, or this box, has new paint: take the picture again. Moving
  /// the mesh goes through [_move] and keeps the picture.
  @override
  void markNeedsPaint() {
    _stale = true;
    super.markNeedsPaint();
  }

  void _move() {
    if (_driver._keep) {
      _driver._keep = false;
      _before?.dispose();
      _before = _image?.clone();
    }
    super.markNeedsPaint();
  }

  @override
  bool get isRepaintBoundary => true;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _driver.addListener(_move);
  }

  @override
  void detach() {
    _driver.removeListener(_move);
    _drop();
    super.detach();
  }

  void _drop() {
    _image?.dispose();
    _before?.dispose();
    _image = _before = null;
    _stale = true;
  }

  @override
  void dispose() {
    _drop();
    super.dispose();
  }

  // Hats and hair may stand out of the box on every side but the bottom.
  double get _pad => size.width * .2;
  Rect get _area => Rect.fromLTRB(
    -_pad,
    -_pad * 1.4,
    size.width + _pad,
    size.height + (_rig.full ? 2 : 0),
  );

  ui.Image _picture() {
    final layer = OffsetLayer();
    final inner = PaintingContext(layer, _area);
    super.paint(inner, Offset.zero);
    // ignore: invalid_use_of_protected_member
    inner.stopRecordingIfNeeded();
    final image = layer.toImageSync(_area, pixelRatio: _pixelRatio);
    layer.dispose();
    return image;
  }

  static final Uint16List _indices = () {
    final list = Uint16List(_columns * _rows * 6);
    var i = 0;
    for (var r = 0; r < _rows; r++) {
      for (var c = 0; c < _columns; c++) {
        final a = r * (_columns + 1) + c, b = a + _columns + 1;
        list
          ..[i++] = a
          ..[i++] = a + 1
          ..[i++] = b
          ..[i++] = a + 1
          ..[i++] = b + 1
          ..[i++] = b;
      }
    }
    return list;
  }();

  final _positions = Float32List((_columns + 1) * (_rows + 1) * 2);
  final _texture = Float32List((_columns + 1) * (_rows + 1) * 2);

  @override
  void paint(PaintingContext context, Offset offset) {
    if (child == null || size.isEmpty) return;
    if (_stale || _image == null) {
      final next = _picture();
      _image?.dispose();
      _image = next;
      _stale = false;
    }
    final area = _area, pose = _driver.pose;
    var i = 0;
    for (var r = 0; r <= _rows; r++) {
      for (var c = 0; c <= _columns; c++) {
        final p = Offset(
          area.left + area.width * c / _columns,
          area.top + area.height * r / _rows,
        );
        final q = _rig.map(p, pose);
        _texture[i] = (p.dx - area.left) * _pixelRatio;
        _positions[i++] = q.dx + offset.dx;
        _texture[i] = (p.dy - area.top) * _pixelRatio;
        _positions[i++] = q.dy + offset.dy;
      }
    }
    final wipe = _driver.wipe, before = _before;
    if (wipe >= 1 || before == null) {
      _before?.dispose();
      _before = null;
      _draw(context.canvas, _image!);
      return;
    }
    // The new paint fades in over a fifth of the height, feet first. Two
    // outlines meet on a narrow edge, or a face would show twice.
    final band = _driver._shape ? .1 : .25;
    Int32List fade(double Function(double come) alpha) {
      final colors = Int32List((_columns + 1) * (_rows + 1));
      for (var r = 0; r <= _rows; r++) {
        final up = 1 - r / _rows;
        final come = ((wipe * (1 + band) - up) / band).clamp(0.0, 1.0);
        colors.fillRange(
          r * (_columns + 1),
          (r + 1) * (_columns + 1),
          (alpha(come) * 255).round() << 24 | 0xffffff,
        );
      }
      return colors;
    }

    // An old outline stays whole until the new one is half there.
    _draw(
      context.canvas,
      before,
      _driver._shape ? fade((come) => min(1, 2 - 2 * come)) : null,
    );
    _draw(context.canvas, _image!, fade((come) => come));
  }

  void _draw(Canvas canvas, ui.Image image, [Int32List? colors]) {
    final vertices = ui.Vertices.raw(
      VertexMode.triangles,
      _positions,
      textureCoordinates: _texture,
      colors: colors,
      indices: _indices,
    );
    final shader = ui.ImageShader(
      image,
      TileMode.decal,
      TileMode.decal,
      Matrix4.identity().storage,
      filterQuality: FilterQuality.medium,
    );
    canvas.drawVertices(vertices, BlendMode.modulate, Paint()..shader = shader);
    shader.dispose();
    vertices.dispose();
  }
}

/// A value pulled to [target] like a soft spring.
class PuppetSpring {
  PuppetSpring({this.stiffness = 120, this.damping = 16});
  final double stiffness, damping;
  double value = 0, speed = 0, target = 0;

  void step(double dt) {
    speed += ((target - value) * stiffness - speed * damping) * dt;
    value += speed * dt;
  }

  bool get rests => (value - target).abs() < .0008 && speed.abs() < .004;

  void settle() {
    value = target;
    speed = 0;
  }
}

/// A painting that is not a chibi (Mochi, the two in one picture) breathing
/// in place. [face] is the middle of its head and [chin] its neck, as
/// fractions of the box. Tap or [poke] squashes it softly.
class LivingArt extends StatefulWidget {
  const LivingArt({
    super.key,
    required this.size,
    required this.child,
    this.face = const Offset(.5, .3),
    this.faceWidth = .5,
    this.chin = .5,
    this.seconds = 3.4,
    this.depth = 1,
    this.looks = true,
    this.rock = 0,
    this.rubs = false,
    this.poke = 0,
  });
  final Size size;
  final Widget child;
  final Offset face;
  final double faceWidth, chin, seconds, depth;

  /// Whether the head also turns and tilts now and then.
  final bool looks;

  /// How far the figure rocks from side to side all the time (1 is a slow
  /// dance), for paintings shown small.
  final double rock;

  /// Being petted: the head rubs against the hand.
  final bool rubs;
  final int poke;

  @override
  State<LivingArt> createState() => _LivingArtState();
}

class _LivingArtState extends State<LivingArt>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_tick);
  final _driver = PuppetDriver();
  final _tilt = PuppetSpring(stiffness: 60, damping: 11);
  final _turn = PuppetSpring(stiffness: 70, damping: 13);
  final _squash = PuppetSpring(stiffness: 340, damping: 14);
  late final _springs = [_tilt, _turn, _squash];
  final _random = Random();
  Timer? _look, _back;
  Duration? _last;
  double _clock = 0, _rub = 0;
  bool _on = false;

  bool get _breathes => _on && KeoBong.loops && !ChibiDoze.dozing.value;

  @override
  void initState() {
    super.initState();
    _clock = _random.nextDouble() * widget.seconds;
    ChibiDoze.dozing.addListener(_wake);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _on =
        !KeoBong.still(context) &&
        TickerMode.valuesOf(context).enabled &&
        !MiyoriFeedback.effectsLight(context);
    _look?.cancel();
    if (!_on) return;
    if (widget.looks && KeoBong.loops) _next();
    _wake();
  }

  void _next() {
    _look = Timer(Duration(milliseconds: 1700 + _random.nextInt(2300)), () {
      if (!mounted) return;
      final side = _random.nextBool() ? 1.0 : -1.0;
      _tilt.target = side * (.1 + .1 * _random.nextDouble());
      _turn.target = side * _random.nextDouble();
      _wake();
      _back = Timer(const Duration(milliseconds: 1300), () {
        if (!mounted) return;
        _tilt.target = _turn.target = 0;
        _wake();
      });
      _next();
    });
  }

  @override
  void didUpdateWidget(LivingArt old) {
    super.didUpdateWidget(old);
    if (old.poke != widget.poke && _on) {
      _squash.speed += 3.2;
      _wake();
    }
  }

  void _wake() {
    if (!mounted || !_on || _ticker.isActive) return;
    _last = null;
    _ticker.start();
  }

  void _tick(Duration now) {
    final dt = _last == null
        ? 0.0
        : ((now - _last!).inMicroseconds / 1e6).clamp(0.0, .05);
    _last = now;
    for (var i = 0; i < 4; i++) {
      for (final spring in _springs) {
        spring.step(dt / 4);
      }
    }
    final pose = _driver.pose;
    if (_breathes) {
      _clock += dt;
      pose.breath =
          widget.depth * (1 - cos(2 * pi * _clock / widget.seconds)) / 2;
    } else {
      pose.breath *= 1 - (dt * 4).clamp(0.0, 1.0);
    }
    _rub += ((widget.rubs ? 1 : 0) - _rub) * (dt * 7).clamp(0.0, 1.0);
    final live = _breathes ? 1.0 : 0.0;
    final swing = sin(2 * pi * _clock / (widget.seconds * 1.35));
    final rub = sin(_clock * 8.5) * _rub * live;
    final rock = widget.rock * live;
    pose
      ..tilt = _tilt.value + swing * .05 * rock + rub * .2
      ..turn = _turn.value + rub * .7
      ..nod = _rub * live * (.35 + .35 * cos(_clock * 8.5))
      ..lean = swing * .035 * rock + rub * .025
      ..sway = sin(_clock * 3.1) * .5 * rock + rub
      ..squash = _squash.value.clamp(-.14, .16);
    if (!_breathes && pose.breath < .01 && _springs.every((s) => s.rests)) {
      pose.breath = 0;
      _ticker.stop();
    }
    _driver.tick();
  }

  @override
  void dispose() {
    ChibiDoze.dozing.removeListener(_wake);
    _look?.cancel();
    _back?.cancel();
    _ticker.dispose();
    _driver.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final child = SizedBox.fromSize(size: widget.size, child: widget.child);
    if (KeoBong.still(context)) return child;
    final w = widget.size.width, h = widget.size.height;
    return Puppet(
      rig: PuppetRig(
        size: widget.size,
        face: Offset(widget.face.dx * w, widget.face.dy * h),
        faceWidth: widget.faceWidth * w,
        chin: widget.chin * h,
        full: true,
      ),
      driver: _driver,
      child: child,
    );
  }
}
