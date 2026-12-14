import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:material_ui/material_ui.dart';

import 'haptics.dart';
import 'keobong.dart';

/// A cut-out chibi animated in code (like Live2D or Rive): body-part
/// layers from `assets/illustrations/keobong/rig/` rotated around joints,
/// eyes that follow your finger, blinks, mouth shapes for talking and
/// emotions, and reactions to where you touch it.
///
/// Layers are 600x850 images drawn in place in the stand pose; the json
/// beside them names the drawing order, joint pivots, eye travel and which
/// layers move with which parent (tool/chibi/rig_parts.py).

class ChibiRig {
  ChibiRig._(this.who, this.order, this.pivots, this.eyes, this.parent);

  final String who;
  final List<String> order;
  final Map<String, Offset> pivots;

  /// Per eye ('l', 'r'): centre and how far the pupil may travel.
  final Map<String, (Offset, Offset)> eyes;

  /// Layer → the layer it moves with (face parts → head).
  final Map<String, String> parent;

  static const canvas = Size(600, 850);
  static final _cache = <String, Future<ChibiRig?>>{};

  static String path(String who, String part) =>
      'assets/illustrations/keobong/rig/rig-$who-$part.webp';

  /// The rig for 'an' or 'minh', or null when its art is not there.
  static Future<ChibiRig?> load(String who) =>
      _cache[who] ??= _load(who).catchError((Object _) => null);

  static Future<ChibiRig?> _load(String who) async {
    final text = await rootBundle.loadString(
      'assets/illustrations/keobong/rig/rig-$who.json',
    );
    final json = jsonDecode(text) as Map<String, dynamic>;
    Offset point(Object? v) {
      final list = (v as List).cast<num>();
      return Offset(list[0].toDouble(), list[1].toDouble());
    }

    final pivots = {
      for (final e in (json['pivots'] as Map).entries)
        e.key as String: point(e.value),
    };
    final eyes = {
      for (final e in (json['eyes'] as Map).entries)
        e.key as String: (
          point((e.value as Map)['center']),
          point((e.value as Map)['travel']),
        ),
    };
    final parent = <String, String>{};
    for (final e in ((json['children'] as Map?) ?? const {}).entries) {
      for (final child in (e.value as List).cast<String>()) {
        parent[child] = e.key as String;
      }
    }
    return ChibiRig._(
      who,
      (json['order'] as List).cast<String>(),
      pivots,
      eyes,
      parent,
    );
  }
}

/// What the face and body show: brows, mouth, blush and limbs.
enum RigEmotion { calm, happy, love, angry, sad, surprised, sleepy }

/// A one-off movement: a wave, a hop, a head-pat melt, a cheek poke, a
/// tickle wiggle, a nod.
enum RigAction { wave, hop, pat, poke, tickle, nod }

/// Drives a [RigChibi] from outside: emotions, actions, talking.
class RigController extends ChangeNotifier {
  RigEmotion _emotion = RigEmotion.calm;
  RigEmotion get emotion => _emotion;
  set emotion(RigEmotion value) {
    if (value == _emotion) return;
    _emotion = value;
    notifyListeners();
  }

  bool _talking = false;
  bool get talking => _talking;
  set talking(bool value) {
    if (value == _talking) return;
    _talking = value;
    notifyListeners();
  }

  /// How loud the voice is right now, 0 to 1, while [talking]: the mouth
  /// opens with it (lip-sync). Null: the mouth babbles at random.
  double? loudness;

  final _actions = StreamController<RigAction>.broadcast();
  Stream<RigAction> get actions => _actions.stream;
  void play(RigAction action) => _actions.add(action);

  @override
  void dispose() {
    unawaited(_actions.close());
    super.dispose();
  }
}

/// The mouth shape for a voice at [level] (0 to 1); [alt] varies the vowel
/// so a steady sound still moves.
String rigMouthFor(double level, bool alt) => switch (level) {
  < .12 => 'mouth-m',
  < .35 => alt ? 'mouth-e' : 'mouth-m',
  < .65 => alt ? 'mouth-open' : 'mouth-e',
  _ => alt ? 'mouth-o' : 'mouth-wide',
};

class RigChibi extends StatefulWidget {
  const RigChibi({
    super.key,
    required this.longHair,
    this.size = 200,
    this.controller,
    this.fallback,
    this.lookAt,
    this.touchable = true,
  });

  final bool longHair;
  final double size;
  final RigController? controller;

  /// Shown until (or instead of, when missing) the rig art.
  final Widget? fallback;

  /// A point in global coordinates to look at (a finger, the partner).
  final ValueListenable<Offset?>? lookAt;

  /// Taps react by region: head → pat, cheeks → poke, body → tickle.
  final bool touchable;

  @override
  State<RigChibi> createState() => _RigChibiState();
}

class _RigChibiState extends State<RigChibi>
    with SingleTickerProviderStateMixin {
  ChibiRig? _rig;
  late final Ticker _ticker = createTicker(_tick);
  final _random = Random();
  Duration _now = Duration.zero;
  double get _t => _now.inMicroseconds / 1e6;

  // Smoothed state.
  Offset _look = Offset.zero, _lookTarget = Offset.zero;
  double _headTilt = 0, _hairLag = 0, _hairVel = 0;
  double _blinkUntil = 0, _nextBlink = 2;
  double _nextGlance = 3;
  String _talkMouth = 'mouth-m';
  double _nextTalk = 0;

  // The running action and when it started.
  RigAction? _action;
  double _actionAt = 0;
  StreamSubscription<RigAction>? _actions;

  RigController? get _c => widget.controller;

  @override
  void initState() {
    super.initState();
    unawaited(
      ChibiRig.load(widget.longHair ? 'minh' : 'an').then((rig) {
        if (!mounted || rig == null) return;
        setState(() => _rig = rig);
        _precache(rig);
      }),
    );
    _bind();
    widget.lookAt?.addListener(_lookChanged);
  }

  void _precache(ChibiRig rig) {
    final width = Chibi.decodeWidth(context, widget.size);
    for (final part in [...rig.order, ..._extraParts]) {
      precacheImage(
        ResizeImage.resizeIfNeeded(
          width,
          null,
          AssetImage(ChibiRig.path(rig.who, part)),
        ),
        context,
        onError: (_, _) {},
      );
    }
  }

  static const _extraParts = [
    'mouth-smile', 'mouth-open', 'mouth-o', 'mouth-wide', 'mouth-flat', //
    'mouth-frown', 'mouth-pout', 'mouth-e', 'mouth-m', 'lid-l', 'lid-r',
    'brow-l-angry', 'brow-r-angry', 'brow-l-sad', 'brow-r-sad', 'blush',
  ];

  void _bind() {
    _actions?.cancel();
    _actions = _c?.actions.listen(_play);
    _c?.addListener(_changed);
  }

  @override
  void didUpdateWidget(RigChibi old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller?.removeListener(_changed);
      _bind();
    }
    if (old.lookAt != widget.lookAt) {
      old.lookAt?.removeListener(_lookChanged);
      widget.lookAt?.addListener(_lookChanged);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final run = !KeoBong.still(context) && KeoBong.loops;
    if (run && !_ticker.isActive) _ticker.start();
    if (!run && _ticker.isActive) _ticker.stop();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  void _play(RigAction action) {
    if (!mounted) return;
    setState(() {
      _action = action;
      _actionAt = _t;
    });
    if (!_ticker.isActive) {
      // Reduce Motion: show the action's face for a moment, no movement.
      Timer(const Duration(milliseconds: 900), () {
        if (mounted) setState(() => _action = null);
      });
    }
  }

  /// Turns a global point into a look direction (-1…1) from the face.
  void _lookChanged() {
    final point = widget.lookAt?.value;
    final box = context.findRenderObject() as RenderBox?;
    if (point == null || box == null || !box.hasSize) {
      _lookTarget = Offset.zero;
      return;
    }
    final local = box.globalToLocal(point);
    final face = Offset(box.size.width / 2, box.size.height * .33);
    final d = local - face;
    _lookTarget = Offset(
      (d.dx / (box.size.width * .9)).clamp(-1, 1),
      (d.dy / (box.size.height * .6)).clamp(-1, 1),
    );
    _nextGlance = _t + 4;
  }

  void _tick(Duration elapsed) {
    final dt = (elapsed - _now).inMicroseconds / 1e6;
    _now = elapsed;
    // Idle glances when nobody is pointing.
    if (widget.lookAt?.value == null && _t > _nextGlance) {
      _lookTarget = _random.nextDouble() < .45
          ? Offset.zero
          : Offset(_random.nextDouble() * 2 - 1, _random.nextDouble() - .6);
      _nextGlance = _t + 1.5 + _random.nextDouble() * 3;
    }
    final k = 1 - exp(-dt * 10);
    _look = Offset.lerp(_look, _lookTarget, k)!;
    final tiltTarget = _look.dx * .1 + (_actionTilt());
    _headTilt += (tiltTarget - _headTilt) * (1 - exp(-dt * 6));
    // Hair follows the head on a spring, so it swings after a turn.
    final pull = (_headTilt - _hairLag) * 60 - _hairVel * 7;
    _hairVel += pull * dt;
    _hairLag += _hairVel * dt;
    if (_t > _nextBlink) {
      _blinkUntil = _t + .12;
      // Sometimes a double blink.
      _nextBlink =
          _t +
          (_random.nextDouble() < .2 ? .25 : 2.4 + _random.nextDouble() * 3);
    }
    if ((_c?.talking ?? false) && _t > _nextTalk) {
      final level = _c?.loudness;
      if (level == null) {
        const shapes = [
          'mouth-e',
          'mouth-o',
          'mouth-m',
          'mouth-open',
          'mouth-e',
        ];
        _talkMouth = shapes[_random.nextInt(shapes.length)];
        _nextTalk = _t + .07 + _random.nextDouble() * .09;
      } else {
        _talkMouth = rigMouthFor(level, _random.nextBool());
        _nextTalk = _t + .06;
      }
    }
    if (_action != null && _t - _actionAt > _actionLength(_action!)) {
      _action = null;
    }
    setState(() {});
  }

  double _actionLength(RigAction a) => switch (a) {
    RigAction.wave => 1.6,
    RigAction.hop => .7,
    RigAction.pat => 1.4,
    RigAction.poke => .8,
    RigAction.tickle => 1.1,
    RigAction.nod => .8,
  };

  /// 0…1 progress of the running action, or null.
  double? get _p => _action == null
      ? null
      : ((_t - _actionAt) / _actionLength(_action!)).clamp(0, 1);

  double _actionTilt() => switch (_action) {
    RigAction.pat => .12 * sin(pi * (_p ?? 0)),
    RigAction.poke => -.14 * sin(pi * (_p ?? 0)),
    RigAction.tickle => .1 * sin((_p ?? 0) * pi * 8),
    _ => 0,
  };

  void _tap(TapUpDetails details) {
    if (!widget.touchable) return;
    final box = context.findRenderObject() as RenderBox?;
    if (box == null) return;
    final p = details.localPosition;
    final w = box.size.width, h = box.size.height;
    final head = p.dy < h * .5;
    final cheek = head && p.dy > h * .28 && (p.dx < w * .36 || p.dx > w * .64);
    MiyoriFeedback.light(context);
    _play(
      cheek
          ? RigAction.poke
          : head
          ? RigAction.pat
          : RigAction.tickle,
    );
  }

  @override
  void dispose() {
    _c?.removeListener(_changed);
    unawaited(_actions?.cancel());
    widget.lookAt?.removeListener(_lookChanged);
    _ticker.dispose();
    super.dispose();
  }

  // Face of the moment: emotion, then an action's face over it.
  (String brows, String mouth, bool eyesClosed, double blush) _face() {
    final emotion = _c?.emotion ?? RigEmotion.calm;
    var brows = switch (emotion) {
      RigEmotion.angry => 'angry',
      RigEmotion.sad || RigEmotion.sleepy => 'sad',
      _ => 'neutral',
    };
    var mouth = switch (emotion) {
      RigEmotion.happy => 'mouth-open',
      RigEmotion.love => 'mouth-wide',
      RigEmotion.angry => 'mouth-pout',
      RigEmotion.sad => 'mouth-frown',
      RigEmotion.surprised => 'mouth-o',
      RigEmotion.sleepy => 'mouth-flat',
      RigEmotion.calm => 'mouth-smile',
    };
    var closed = emotion == RigEmotion.sleepy;
    var blush = emotion == RigEmotion.love ? 1.0 : 0.0;
    switch (_action) {
      case RigAction.pat:
        closed = true;
        mouth = 'mouth-wide';
        blush = 1;
        brows = 'neutral';
      case RigAction.poke:
        mouth = 'mouth-o';
        blush = .6;
      case RigAction.tickle:
        closed = true;
        mouth = 'mouth-wide';
      case RigAction.wave || RigAction.hop:
        mouth = 'mouth-open';
      case RigAction.nod || null:
        break;
    }
    if (_c?.talking ?? false) mouth = _talkMouth;
    if (_t < _blinkUntil) closed = true;
    return (brows, mouth, closed, blush);
  }

  @override
  Widget build(BuildContext context) {
    final rig = _rig;
    final height = widget.size * ChibiRig.canvas.height / ChibiRig.canvas.width;
    if (rig == null) {
      return SizedBox(
        width: widget.size,
        height: height,
        child: widget.fallback,
      );
    }
    final decode = Chibi.decodeWidth(context, widget.size);
    final p = _p ?? 0;
    final emotion = _c?.emotion ?? RigEmotion.calm;
    final breath = sin(_t * 2 * pi / 2.8);
    final (brows, mouth, closed, blush) = _face();

    // Body: hop and squash, breathing, a droop when sad.
    final double hop = _action == RigAction.hop
        ? sin(pi * p) * 36
        : emotion == RigEmotion.happy
        ? max(0, sin(_t * 2 * pi / 1.1)) * 6
        : 0.0;
    final double squash = _action == RigAction.hop && (p < .12 || p > .88)
        ? .92
        : 1 + .012 * breath;
    final droop = emotion == RigEmotion.sad ? 10.0 : 0.0;

    // Joint angles in radians.
    // arm-r hangs on the viewer's left: a positive angle lifts it outward.
    final wave = _action == RigAction.wave
        ? 2.2 + .35 * sin(p * pi * 6)
        : emotion == RigEmotion.love
        ? .5
        : 0.0;
    final armR = wave + .04 * breath;
    final armL =
        (emotion == RigEmotion.happy ? .25 * sin(_t * 5.7) : 0) -
        .04 * breath +
        (_action == RigAction.tickle ? .5 * sin(p * pi * 10) : 0);
    final head =
        _headTilt +
        (_action == RigAction.nod ? .12 * sin(p * pi * 4) : 0) +
        (emotion == RigEmotion.sad ? .08 : 0) +
        .015 * breath;

    Matrix4 around(String joint, double angle, {Offset shift = Offset.zero}) {
      final pivot = rig.pivots[joint] ?? Offset.zero;
      return Matrix4.identity()
        ..translateByDouble(pivot.dx + shift.dx, pivot.dy + shift.dy, 0, 1)
        ..rotateZ(angle)
        ..translateByDouble(-pivot.dx, -pivot.dy, 0, 1);
    }

    final headMatrix = around('head', head, shift: Offset(0, droop));
    final transforms = <String, Matrix4>{
      'head': headMatrix,
      'hair-front': headMatrix.multiplied(
        around('hair-front', (_hairLag - _headTilt) * .6),
      ),
      'hair-back': around('hair-back', head * .6 - (_hairLag - _headTilt)),
      'arm-l': around('arm-l', armL),
      'arm-r': around('arm-r', armR),
      'leg-l': around(
        'leg-l',
        _action == RigAction.tickle ? .15 * sin(p * pi * 9) : 0,
      ),
      'leg-r': around(
        'leg-r',
        _action == RigAction.tickle ? -.15 * sin(p * pi * 9) : 0,
      ),
    };

    // Which file each slot shows now.
    final layers = <(String slot, String file, double opacity)>[];
    for (final part in rig.order) {
      if (part.startsWith('brow-') || part.startsWith('mouth-')) continue;
      if (part.startsWith('lid-')) continue;
      if ((part.startsWith('pupil-') || part.startsWith('eye-white')) &&
          closed) {
        continue;
      }
      if (part == 'blush') {
        if (blush > 0) layers.add((part, part, blush));
        continue;
      }
      if (part == 'hair-front') {
        // The face sits under the fringe.
        for (final side in ['l', 'r']) {
          if (closed) layers.add(('lid-$side', 'lid-$side', 1));
          layers.add(('brow-$side', 'brow-$side-$brows', 1));
        }
        layers.add(('mouth', mouth, 1));
      }
      layers.add((part, part, 1));
    }

    Widget layer(String slot, String file, double opacity) {
      var matrix =
          transforms[slot] ??
          transforms[rig.parent[slot] ?? rig.parent[file] ?? ''] ??
          (slot.startsWith('brow') ||
                  slot.startsWith('lid') ||
                  slot == 'mouth' ||
                  slot.startsWith('pupil') ||
                  slot.startsWith('eye-white') ||
                  slot == 'blush'
              ? headMatrix
              : Matrix4.identity());
      // Turning the head without 3D: the face slides toward the look,
      // the fringe a little less (parallax), the pupils a little more.
      final face =
          slot.startsWith('brow') ||
          slot.startsWith('lid') ||
          slot == 'mouth' ||
          slot.startsWith('pupil') ||
          slot.startsWith('eye-white') ||
          slot == 'blush';
      if (face || slot == 'hair-front') {
        final k = face ? 1.0 : .45;
        matrix = matrix.multiplied(
          Matrix4.translationValues(_look.dx * 11 * k, _look.dy * 6 * k, 0),
        );
      }
      if (slot.startsWith('pupil-')) {
        final eye = rig.eyes[slot.substring(6)];
        if (eye != null) {
          matrix = matrix.multiplied(
            Matrix4.translationValues(
              _look.dx * eye.$2.dx,
              _look.dy * eye.$2.dy,
              0,
            ),
          );
        }
      }
      return Positioned.fill(
        child: Transform(
          transform: matrix,
          child: Opacity(
            opacity: opacity,
            child: Image.asset(
              ChibiRig.path(rig.who, file),
              width: ChibiRig.canvas.width,
              height: ChibiRig.canvas.height,
              cacheWidth: (decode * ChibiRig.canvas.width / widget.size)
                  .round()
                  .clamp(64, 1200),
              fit: BoxFit.fill,
              filterQuality: FilterQuality.medium,
              gaplessPlayback: true,
              excludeFromSemantics: true,
              errorBuilder: (_, _, _) => const SizedBox.shrink(),
            ),
          ),
        ),
      );
    }

    final art = SizedBox(
      width: ChibiRig.canvas.width,
      height: ChibiRig.canvas.height,
      child: Stack(
        clipBehavior: Clip.none,
        children: [for (final (s, f, o) in layers) layer(s, f, o)],
      ),
    );
    return GestureDetector(
      onTapUp: _tap,
      child: SizedBox(
        width: widget.size,
        height: height,
        child: Transform.translate(
          offset: Offset(0, -hop),
          child: Transform(
            alignment: Alignment.bottomCenter,
            transform: Matrix4.diagonal3Values(2 - squash, squash, 1),
            child: FittedBox(
              alignment: Alignment.bottomCenter,
              child: Transform.scale(scale: 1, child: art),
            ),
          ),
        ),
      ),
    );
  }

  // Used by debug tooling: current scale for the art box.
  double get debugScale => widget.size / ChibiRig.canvas.width;
}

/// Tracks the last pointer anywhere below it, for chibis to look at.
class PointerFocus extends StatefulWidget {
  const PointerFocus({super.key, required this.builder});
  final Widget Function(BuildContext context, ValueListenable<Offset?> point)
  builder;
  @override
  State<PointerFocus> createState() => _PointerFocusState();
}

class _PointerFocusState extends State<PointerFocus> {
  final _point = ValueNotifier<Offset?>(null);
  Timer? _forget;

  void _at(Offset global) {
    _point.value = global;
    _forget?.cancel();
    _forget = Timer(const Duration(seconds: 2), () => _point.value = null);
  }

  @override
  void dispose() {
    _forget?.cancel();
    _point.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Listener(
    behavior: HitTestBehavior.translucent,
    onPointerDown: (e) => _at(e.position),
    onPointerMove: (e) => _at(e.position),
    onPointerHover: (e) => _at(e.position),
    child: widget.builder(context, _point),
  );
}
