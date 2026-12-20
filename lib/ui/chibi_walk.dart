import 'dart:math';

import 'package:material_ui/material_ui.dart';

import 'chibi_frame_player.dart';
import 'chibi_poses.dart';
import 'keobong.dart';

/// How a chibi carries its body on one frame: which way it faces, how high
/// it is in its step, how squashed, how far it leans and how its legs
/// swing. Built by [ChibiStride] or by a scripted timeline
/// ([ChibiGait.walking], [ChibiGait.turning]) and drawn by [ChibiFigure].
@immutable
class ChibiGait {
  const ChibiGait({
    this.yaw = 0,
    this.bob = 0,
    this.squash = 1,
    this.lean = 0,
    this.legSwing = 0,
    this.lift = 0,
    this.walkFrame,
    this.walkBlend = 0,
    this.depth = 0,
    this.depthFrame,
    this.turning = false,
    this.settleProgress,
    this.paintedWalkFrame,
    this.paintedYaw,
    this.paintedSettleFrame,
  });

  /// Facing: -1 left profile, 0 the camera, 1 right profile.
  /// The fallback uses a shallower perspective turn.
  final double yaw;

  /// Rise above the ground, in pixels.
  final double bob;

  /// Vertical scale anchored at the feet (below 1 squashes, widening a
  /// little so the volume stays).
  final double squash;

  /// Rotation about the feet, in radians (positive leans right).
  final double lean;

  /// Rotation of the left leg about the hip, in radians; the right leg
  /// swings the opposite way.
  final double legSwing;

  /// How far the swinging leg lifts, as a share of the chibi's height.
  final double lift;

  /// Zero-based frame of the profile cycle during sideways travel.
  final int? walkFrame;
  final double walkBlend;

  /// A depth step toward the foreground (1) or away from it (-1).
  final double depth;
  final int? depthFrame;
  final bool turning;
  final double? settleProgress;
  final int? paintedWalkFrame;
  final double? paintedYaw;
  final int? paintedSettleFrame;

  (ChibiMotion, int, bool)? get paintedPose {
    final facing = paintedYaw ?? yaw;
    if (paintedSettleFrame case final index?) {
      return (ChibiMotion.settle, index, facing < 0);
    }
    if (paintedWalkFrame case final index?) {
      return (ChibiMotion.walkSide, index, facing < 0);
    }
    if (turning || (depth == 0 && facing != 0)) {
      const count = ChibiMotion.profile + 1;
      final index = (facing.abs() * count).floor().clamp(0, count - 1);
      return (ChibiMotion.paintedTurn, index, index != 0 && facing < 0);
    }
    return null;
  }

  static const still = ChibiGait();

  /// One contact-to-contact step every [stride] pixels: the body is highest
  /// as the legs pass and lowest, a little squashed, at each contact.
  factory ChibiGait.walking({
    required double distance,
    required double heading,
    required double size,
    double ease = 1,
    double yaw = double.nan,
    double depth = 0,
    double? elapsed,
  }) {
    final steps = distance / stride(size);
    final contact = cos(pi * steps).abs(); // 1 passing, 0 at contact
    final swing = sin(pi * steps);
    final facing = yaw.isNaN ? heading : yaw;
    return ChibiGait(
      yaw: facing,
      bob: contact * size * .055 * ease,
      squash: 1 - (1 - contact) * .045 * ease,
      lean: heading * .07 * ease,
      legSwing: swing * .28 * ease,
      lift: swing.abs() * .02 * ease,
      walkFrame: heading != 0 && facing == heading
          ? (steps * 3).floor() % ChibiPoses.walk.length
          : null,
      walkBlend: min(1, ease * 2),
      depth: depth,
      depthFrame: heading == 0 && depth != 0
          ? (steps * 3).floor() % ChibiPoses.walk.length
          : null,
      paintedWalkFrame: heading != 0 && facing == heading
          ? ChibiFrameClock.atSeconds(
              elapsed ?? distance / speed(size),
              ChibiMotion.walkSide.frameCount,
              loop: true,
            )
          : null,
    );
  }

  /// A turn from [from] to [to] at progress [t] (0-1): eased, with a small
  /// dip at the start (anticipation) and a rise as it comes round.
  factory ChibiGait.turning(
    double from,
    double to,
    double t, {
    double? elapsed,
  }) {
    final p = t.clamp(0.0, 1.0);
    final eased = Curves.easeInOutCubic.transform(p);
    final paintedProgress = elapsed == null
        ? p
        : (elapsed / _paintedTurnSeconds((to - from).abs())).clamp(0.0, 1.0);
    return ChibiGait(
      yaw: from + (to - from) * eased,
      squash: 1 - .06 * sin(pi * min(1.0, p * 1.6)),
      bob: p > .5 ? sin(pi * (p - .5) * 2) * 1.5 : 0,
      turning: from != to,
      paintedYaw: from + (to - from) * paintedProgress,
    );
  }

  /// Stop squash after a walk or a landing, [t] 0-1.
  factory ChibiGait.settling(double yaw, double t) =>
      ChibiGait(yaw: yaw, squash: 1 - .07 * sin(pi * t.clamp(0.0, 1.0)));

  /// Pixels a chibi of [size] covers per step.
  static double stride(double size) => size * .48;

  /// Walking speed of a chibi of [size], in pixels per second.
  static double speed(double size) => size * 1.7;

  static double _paintedTurnSeconds(double sweep) => ChibiFrameClock.seconds(
    max(1, (sweep * (ChibiMotion.profile + 1)).ceil()),
  );

  ChibiGait copyWith({
    double? yaw,
    double? bob,
    double? squash,
    bool mirror = false,
  }) => ChibiGait(
    yaw: mirror ? -this.yaw : yaw ?? this.yaw,
    bob: bob ?? this.bob,
    squash: squash ?? this.squash,
    lean: mirror ? -lean : lean,
    legSwing: mirror ? -legSwing : legSwing,
    lift: lift,
    walkFrame: walkFrame,
    walkBlend: walkBlend,
    depth: depth,
    depthFrame: depthFrame,
    turning: turning,
    settleProgress: settleProgress,
    paintedWalkFrame: paintedWalkFrame,
    paintedYaw: mirror ? -(paintedYaw ?? this.yaw) : yaw ?? paintedYaw,
    paintedSettleFrame: paintedSettleFrame,
  );
}

/// What a [ChibiStride] is doing.
enum StridePhase { idle, turning, walking, settling }

/// Locomotion of one chibi, as plain state (no widgets, no clock of its
/// own): call [advance] every frame. A walk to a point behind the chibi
/// first turns it around on the spot, then walks, then settles with a small
/// stop squash and turns back to the camera. The position only ever moves
/// the way the chibi faces: it never slides sideways or backwards.
class ChibiStride {
  ChibiStride({Offset position = Offset.zero, this.size = 40, this.yaw = 0})
    // ignore: prefer_initializing_formals
    : _position = position;

  static const turnTime = .22;
  static const settleTime = .18;

  /// Under this horizontal distance a walk keeps its facing (walking toward
  /// or away from the camera, or a short shuffle).
  double get _deadZone => size * .2;

  double size;

  /// The base stop clip already faces front on its final drawing.
  bool painted = false;

  /// Current facing ([ChibiGait.yaw]).
  double yaw;
  Offset _position;
  Offset get position => _position;

  StridePhase _phase = StridePhase.idle;
  StridePhase get phase => _phase;
  bool get moving => _phase != StridePhase.idle;

  Offset? _target;
  Offset? get target => _target;
  bool _faceCamera = true;

  // Turn: from, to, progress 0-1.
  double _yawFrom = 0, _yawTo = 0, _turn = 1;
  double _settle = 1;
  ChibiGait _arrival = ChibiGait.still;

  /// Time spent walking this leg (steps ease in over the first quarter
  /// second) and distance walked (drives the step cycle).
  double _walked = 0, _distance = 0;
  double _depth = 0, _pace = 1;

  /// The direction of travel: -1 left, 1 right, 0 toward or away from the
  /// camera.
  double _heading = 0;
  double get heading => _target == null ? 0 : _heading;

  /// Puts the chibi somewhere at once (an entrance off screen).
  void place(Offset position, {double? yaw}) {
    _position = position;
    if (yaw != null) this.yaw = yaw;
    _target = null;
    _phase = StridePhase.idle;
  }

  /// Walks to [target]: turns first when the chibi is not already facing
  /// that way. With [faceCamera] it turns back to the camera on arrival.
  void walkTo(Offset target, {bool faceCamera = true, double pace = 1}) {
    _target = target;
    _faceCamera = faceCamera;
    _pace = pace;
    final dx = target.dx - _position.dx;
    _heading = dx.abs() < _deadZone ? 0 : dx.sign;
    _depth = _heading == 0 ? (target.dy - _position.dy).sign : 0;
    final want = heading;
    if ((yaw - want).abs() > .01 && want != 0) {
      _startTurn(want);
    } else {
      if (_phase != StridePhase.walking) _walked = 0;
      _phase = StridePhase.walking;
    }
  }

  /// Turns on the spot to [to] (0 faces the camera); cancels any walk.
  void turnTo(double to) {
    _target = null;
    if ((yaw - to).abs() <= .01) {
      yaw = to;
      _phase = StridePhase.idle;
      return;
    }
    _startTurn(to);
  }

  void _startTurn(double to) {
    _yawFrom = yaw;
    _yawTo = to;
    _turn = 0;
    _phase = StridePhase.turning;
  }

  /// Moves the clock on by [dt] seconds.
  void advance(double dt) {
    switch (_phase) {
      case StridePhase.idle:
        return;
      case StridePhase.turning:
        // A half turn (camera to side) takes the whole time; a full turn
        // around takes a little longer.
        final sweep = (_yawTo - _yawFrom).abs();
        final span = max(1.0, sweep);
        final duration = painted
            ? ChibiGait._paintedTurnSeconds(sweep)
            : turnTime * (.6 + .4 * span);
        _turn = min(1, _turn + dt / duration);
        yaw =
            _yawFrom +
            (_yawTo - _yawFrom) * Curves.easeInOutCubic.transform(_turn);
        if (_turn >= 1) {
          yaw = _yawTo;
          if (_target != null) {
            _walked = 0;
            _phase = StridePhase.walking;
          } else {
            _phase = StridePhase.idle;
          }
        }
      case StridePhase.walking:
        final target = _target!;
        final want = heading;
        // Something changed the target behind it: stop and turn first.
        if (want != 0 && (yaw - want).abs() > .01) {
          _startTurn(want);
          return;
        }
        _walked += dt;
        final step =
            ChibiGait.speed(size) *
            _pace *
            dt *
            (painted && want != 0 ? 1 : .35 + .65 * _ease);
        final d = target - _position;
        final remaining = d.distance;
        if (remaining <= step) {
          _distance += remaining;
          _arrival = _walkingGait(want);
          _position = target;
          _target = null;
          _settle = 0;
          _phase = StridePhase.settling;
        } else {
          var move = d / remaining * step;
          // Never against the facing: a sideways move is only ever forward.
          if (d.dx.abs() >= _deadZone &&
              yaw.abs() > .5 &&
              move.dx.sign == -yaw.sign) {
            move = Offset(0, move.dy);
          }
          _position += move;
          _distance += step;
        }
      case StridePhase.settling:
        final duration = _paintedSettle
            ? ChibiFrameClock.seconds(ChibiMotion.settle.frameCount)
            : settleTime;
        _settle = min(1, _settle + dt / duration);
        if (_settle >= 1) {
          if (_paintedSettle) {
            yaw = 0;
            _phase = StridePhase.idle;
          } else if (_faceCamera && yaw != 0) {
            _startTurn(0);
          } else {
            _phase = StridePhase.idle;
          }
        }
    }
  }

  double get _ease => min(1, _walked / .25);

  ChibiGait _walkingGait(double heading) => ChibiGait.walking(
    distance: _distance,
    heading: heading,
    size: size,
    ease: _ease,
    yaw: yaw,
    depth: _depth,
    elapsed: _walked,
  );

  bool get _paintedSettle =>
      painted && _faceCamera && _arrival.paintedWalkFrame != null;

  ChibiGait get _settlingGait {
    final weight = 1 - Curves.easeOut.transform(_settle);
    return ChibiGait(
      yaw: yaw,
      bob: _arrival.bob * weight,
      lean: _arrival.lean * weight,
      legSwing: _arrival.legSwing * weight,
      lift: _arrival.lift * weight,
      squash: 1 + (_arrival.squash - 1) * weight - .07 * sin(pi * _settle),
      walkFrame: _arrival.walkFrame,
      walkBlend: _arrival.walkBlend * weight,
      depth: _arrival.depth,
      depthFrame: _arrival.depthFrame,
      settleProgress: _settle,
      paintedSettleFrame: _paintedSettle
          ? (_settle * ChibiMotion.settle.frameCount).floor().clamp(
              0,
              ChibiMotion.settle.frameCount - 1,
            )
          : null,
    );
  }

  /// The body on this frame.
  ChibiGait get gait => switch (_phase) {
    StridePhase.idle => ChibiGait(yaw: yaw),
    StridePhase.turning => ChibiGait.turning(_yawFrom, _yawTo, _turn),
    StridePhase.walking => _walkingGait(heading),
    StridePhase.settling => _settlingGait,
  };
}

/// Draws a full-body chibi turned, lifted, squashed and leaning about its
/// feet. The two legs can swing separately for supported poses.
class ChibiFigure extends StatelessWidget {
  const ChibiFigure(
    this.chibi, {
    super.key,
    this.gait = ChibiGait.still,
    this.travelMotion,
    this.alternateTravelMotion,
    this.gesture,
    this.gestureFrame = 0,
    this.gestureFallback,
  });
  final Widget chibi;
  final ChibiGait gait;
  final ChibiMotion? travelMotion;
  final ChibiMotion? alternateTravelMotion;
  final ChibiMotion? gesture;
  final int gestureFrame;
  final Widget? gestureFallback;

  /// The hip line of the painted sprites (share of the height): below the
  /// shorts or the skirt, above the knees.
  static const hip = .815;

  /// Whether [chibi] has legs that can swing on their own.
  static bool swings(Widget chibi) =>
      chibi is Chibi &&
      chibi.full &&
      chibi.costume == null &&
      const {
        ChibiPose.none,
        ChibiPose.wave,
        ChibiPose.heart,
        ChibiPose.camera,
        ChibiPose.gift,
        ChibiPose.flowers,
        ChibiPose.boba,
      }.contains(chibi.pose);

  /// Perspective `rotateY` for a [yaw]: 35° at a full three-quarter turn,
  /// with enough depth that the far side reads smaller.
  static Matrix4 turn(double yaw, double width) =>
      setTurn(Matrix4.identity(), yaw, width);

  static Matrix4 setTurn(Matrix4 transform, double yaw, double width) =>
      transform
        ..setIdentity()
        ..setEntry(3, 2, .55 / max(width, 1))
        ..rotateY(yaw * .61);

  @override
  Widget build(BuildContext context) {
    final avatar = chibi;
    final frame = gait.walkFrame ?? gait.depthFrame;
    if (KeoBong.still(context)) return gestureFallback ?? chibi;
    if (avatar is! Chibi || !avatar.full) return _transformed();
    final painted = gait.paintedPose;
    if (avatar.costume == null && gesture?.isPaintedBase == true) {
      return ChibiMotionFrame(avatar, gesture!, gestureFrame);
    }
    if (avatar.costume == null &&
        gesture == null &&
        painted != null &&
        (travelMotion == null || painted.$1 != ChibiMotion.walkSide)) {
      final (motion, index, mirror) = painted;
      return ChibiMotionFrame(avatar, motion, index, mirror: mirror);
    }
    final motion =
        gesture ??
        (gait.turning && avatar.pose == ChibiPose.none
            ? ChibiMotion.turn
            : null) ??
        (frame == null
            ? null
            : travelMotion ??
                  (avatar.pose != ChibiPose.none
                      ? null
                      : switch (gait.depth) {
                          < 0 => ChibiMotion.backWalk,
                          > 0 => ChibiMotion.frontWalk,
                          _ => ChibiMotion.walk,
                        }));
    if (motion == null) return _transformed();
    final character = avatar.longHair ? 'minh' : 'an';
    final outfit = avatar.costume?.id ?? 'default';
    return FutureBuilder(
      future: ChibiPoses.assets(DefaultAssetBundle.of(context)),
      builder: (context, snapshot) {
        final assets = snapshot.data;
        if (assets == null ||
            !ChibiPoses.hasMotion(assets, character, outfit, motion)) {
          return _transformed();
        }
        final alternate = frame == null ? null : alternateTravelMotion;
        var picked =
            alternate != null &&
                ChibiPoses.hasMotion(assets, character, outfit, alternate)
            ? alternate
            : motion;
        var index = gesture != null
            ? gestureFrame.clamp(0, motion.frames.length - 1)
            : gait.turning
            ? (gait.yaw.abs() * 2).round().clamp(0, 2)
            : picked.step(frame!);
        if (motion == ChibiMotion.backWalk &&
            gait.walkBlend < .6 &&
            ChibiPoses.hasMotion(assets, character, outfit, ChibiMotion.turn)) {
          picked = ChibiMotion.turn;
          index = 3;
        }
        return Transform(
          alignment: Alignment.bottomCenter,
          transform: Matrix4.translationValues(0, -gait.bob, 0)
            ..rotateZ(gait.lean)
            ..scaleByDouble(2 - gait.squash, gait.squash, 1, 1),
          child: ChibiMotionFrame(
            avatar,
            picked,
            index,
            mirror:
                (gait.depth == 0 || picked == ChibiMotion.turn) && gait.yaw < 0,
          ),
        );
      },
    );
  }

  Widget _transformed() {
    final size = chibi is Chibi ? (chibi as Chibi).size : 60.0;
    final height = chibi is Chibi && (chibi as Chibi).full
        ? size * 170 / 120
        : size;
    Widget body = gestureFallback ?? chibi;
    if (gait.legSwing != 0 && swings(chibi)) {
      final hipY = height * hip;
      Widget part(Rect clip) => ClipRect(clipper: _Part(clip), child: chibi);
      Widget leg(bool left) {
        final angle = left ? gait.legSwing : -gait.legSwing;
        final up = (left ? max(0.0, gait.legSwing) : max(0.0, -gait.legSwing));
        final lift = gait.legSwing == 0
            ? 0.0
            : up / gait.legSwing.abs() * gait.lift * height;
        return Transform.translate(
          offset: Offset(0, -lift),
          child: Transform(
            origin: Offset(size * (left ? .42 : .58), hipY),
            transform: Matrix4.rotationZ(angle),
            child: part(
              left
                  ? Rect.fromLTRB(-size, hipY - height * .015, size / 2, height)
                  : Rect.fromLTRB(
                      size / 2,
                      hipY - height * .015,
                      size * 2,
                      height,
                    ),
            ),
          ),
        );
      }

      body = SizedBox(
        width: size,
        height: height,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            leg(true),
            leg(false),
            part(Rect.fromLTRB(-size, -height, size * 2, hipY)),
          ],
        ),
      );
    }
    final squash = gait.squash;
    final transform = Matrix4.translationValues(0, -gait.bob, 0)
      ..multiply(Matrix4.rotationZ(gait.lean))
      ..multiply(turn(gait.yaw, size))
      ..multiply(Matrix4.diagonal3Values(2 - squash, squash, 1));
    return Transform(
      alignment: Alignment.bottomCenter,
      transform: transform,
      child: body,
    );
  }
}

class _Part extends CustomClipper<Rect> {
  const _Part(this.rect);
  final Rect rect;
  @override
  Rect getClip(Size size) => rect;
  @override
  bool shouldReclip(_Part old) => old.rect != rect;
}

/// Who holds the stage: the stage and the roaming visitor never play at
/// the same time.
abstract final class ChibiTraffic {
  static final busy = ValueNotifier<Object?>(null);

  /// The nav-bar mascot (your chibi) has hopped down behind the bar to
  /// meet the visitor: the bar hides it until it is back.
  static final hostOut = ValueNotifier<bool>(false);
}

/// What a chibi may do with a [ChibiPerch].
enum ChibiPerchKind {
  /// A surface to walk behind, like a counter: only what shows above its
  /// top edge is drawn (the tab bar).
  counter,

  /// A card: a chibi may stand or sit on its top edge, or peek over it.
  ledge,

  /// Decoration a passing chibi stays clear of (the nav-bar mascot).
  obstacle,
}

/// Marks a real piece of UI the chibi stage (`chibi_stage.dart`) may use.
/// The stage reads its rect from the render tree on every frame, so a
/// chibi standing on it follows scrolling, rotation and text scaling. A
/// perch on a hidden tab or under another page reports nothing.
class ChibiPerch extends StatefulWidget {
  const ChibiPerch({
    super.key,
    required this.child,
    this.kind = ChibiPerchKind.ledge,
  });
  final Widget child;
  final ChibiPerchKind kind;

  /// Every perch on screen now.
  static final Set<ChibiPerchState> all = {};

  @override
  State<ChibiPerch> createState() => ChibiPerchState();
}

class ChibiPerchState extends State<ChibiPerch> {
  ChibiPerchKind get kind => widget.kind;

  @override
  void initState() {
    super.initState();
    ChibiPerch.all.add(this);
  }

  @override
  void dispose() {
    ChibiPerch.all.remove(this);
    super.dispose();
  }

  /// This perch's rect in [stage]'s coordinates, or null when it is not
  /// laid out, on a hidden tab or under another route.
  Rect? rectIn(RenderBox stage) {
    if (!mounted || !_ticking || _route?.isCurrent == false) return null;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    if (!stage.attached) return null;
    return MatrixUtils.transformRect(
      box.getTransformTo(stage),
      Offset.zero & box.size,
    );
  }

  bool _ticking = true;
  ModalRoute<Object?>? _route;

  @override
  Widget build(BuildContext context) {
    _ticking = TickerMode.valuesOf(context).enabled;
    _route = ModalRoute.of(context);
    return widget.child;
  }
}
