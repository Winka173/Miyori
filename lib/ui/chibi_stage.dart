import 'dart:async';
import 'dart:math';

import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../core/domain.dart' show Json;
import 'chibi_walk.dart';
import 'keobong.dart';

/// Preference: the day the chibis last walked in to say hello.
const chibiGreetSetting = 'chibiGreetDay';

/// The little scenes the chibi stage plays (docs/CHIBI_MOTION_CONTRACT.md).
enum ChibiMoment {
  /// The partner's chibi walks in behind the tab bar on a new day.
  greet,

  /// The greeting with both chibis: they walk in from opposite edges, meet
  /// and hug.
  meet,

  /// A stroll behind the tab bar, stopping to look around.
  barWalk,

  /// Climbs onto a card's edge, walks along it and sits swinging its legs.
  ledgeSit,

  /// Peeks over the top edge of a card.
  peek,

  /// Naps on a card's corner while the app is untouched.
  nap,

  /// Follows a floating heart behind the tab bar and catches it.
  heartChase,
}

/// Decides when a moment may play: one at a time, a global gap between
/// ambient moments, a cooldown per moment, the greeting once a day.
class ChibiDirector {
  ChibiDirector({
    this.gap = const Duration(seconds: 75),
    Random? random,
    this.greetedDay,
  }) : _random = random ?? Random();

  final Duration gap;
  final Random _random;
  String? greetedDay;
  final _last = <ChibiMoment, DateTime>{};
  DateTime? _lastAmbient;

  static const cooldowns = {
    ChibiMoment.greet: Duration(hours: 20),
    ChibiMoment.meet: Duration(hours: 20),
    ChibiMoment.barWalk: Duration(minutes: 4),
    ChibiMoment.ledgeSit: Duration(minutes: 4),
    ChibiMoment.peek: Duration(minutes: 3),
    ChibiMoment.nap: Duration(minutes: 10),
    ChibiMoment.heartChase: Duration(minutes: 6),
  };

  /// Ambient moments wait for [gap]; the greeting and the nap answer an
  /// event (a new day, an idle app) and only respect their own cooldown.
  static bool ambient(ChibiMoment moment) =>
      moment != ChibiMoment.greet &&
      moment != ChibiMoment.meet &&
      moment != ChibiMoment.nap;

  bool ready(ChibiMoment moment, DateTime now) {
    final last = _last[moment];
    if (last != null && now.difference(last) < cooldowns[moment]!) {
      return false;
    }
    if (ambient(moment) &&
        _lastAmbient != null &&
        now.difference(_lastAmbient!) < gap) {
      return false;
    }
    return true;
  }

  void played(ChibiMoment moment, DateTime now) {
    _last[moment] = now;
    // Every moment pushes the next ambient one back.
    _lastAmbient = now;
  }

  /// Whether today still owes a greeting.
  bool owesGreeting(String day) => greetedDay != day;

  /// An ambient moment for now among [possible], or null.
  ChibiMoment? pick(DateTime now, Set<ChibiMoment> possible) {
    final ready = [
      for (final moment in possible)
        if (ambient(moment) && this.ready(moment, now)) moment,
    ];
    if (ready.isEmpty) return null;
    return ready[_random.nextInt(ready.length)];
  }
}

/// Whether the chibis must keep still: Reduce Motion, the feature off, a
/// text field in use or the keyboard up, or the app not in front.
bool chibiQuiet({
  required bool still,
  required bool enabled,
  required bool typing,
  required bool resumed,
}) => still || !enabled || typing || !resumed;

/// Whether someone is typing: a focused text field or an open [keyboard].
bool chibiTyping({bool keyboard = false}) {
  final focus = FocusManager.instance.primaryFocus?.context;
  final editing =
      focus != null &&
      focus.mounted &&
      (focus.widget is EditableText ||
          focus.findAncestorWidgetOfExactType<EditableText>() != null);
  return editing || keyboard;
}

/// Finds what a chibi would cover by hit-testing the real UI: text, icons,
/// pictures, small painted shapes (a raised tab, a chip) and button-sized
/// tap targets block; cards, scroll views, backgrounds and the invisible
/// tap area of a tab do not.
class ChibiProbe {
  ChibiProbe(this.stage, this.viewId, {required this.chibiArea});
  final RenderBox stage;
  final int viewId;

  /// A tap target smaller than four chibis counts as a control.
  final double chibiArea;

  /// Whether the point (stage coordinates) is over something to keep clear.
  bool blocked(Offset point) {
    final result = HitTestResult();
    WidgetsBinding.instance.hitTestInView(
      result,
      stage.localToGlobal(point),
      viewId,
    );
    for (final entry in result.path) {
      final target = entry.target;
      if (target is RenderParagraph ||
          target is RenderEditable ||
          target is RenderImage) {
        return true;
      }
      if (target is! RenderBox || !target.hasSize) continue;
      final area = target.size.width * target.size.height;
      if (area < chibiArea * 4 &&
          (target is RenderDecoratedBox ||
              target is RenderPhysicalShape ||
              target is RenderPhysicalModel)) {
        return true;
      }
      if (area > chibiArea * 1.2) continue;
      if (target is RenderSemanticsGestureHandler &&
          (target.onTap != null || target.onLongPress != null)) {
        return true;
      }
      if (target is RenderMouseRegion &&
          target.cursor == SystemMouseCursors.click) {
        return true;
      }
    }
    return false;
  }

  /// Whether [rect] is clear, sampled every [step] pixels.
  bool clear(Rect rect, {double step = 7}) {
    for (var y = rect.top; y <= rect.bottom; y += step) {
      for (var x = rect.left; x <= rect.right; x += step) {
        if (blocked(Offset(x, y))) return false;
      }
    }
    return true;
  }

  /// How tall the clear space above [edge] is around [x] (up to [most]).
  double clearAbove(double edge, double x, double width, double most) {
    var height = 0.0;
    const step = 4.0;
    while (height < most) {
      final y = edge - height - step / 2;
      for (var dx = -width / 2; dx <= width / 2; dx += 7) {
        if (blocked(Offset(x + dx, y))) return height;
      }
      height += step;
    }
    return most;
  }

  /// Columns ([column] pixels wide) across [from]-[to] above [edge] that
  /// are blocked within [height].
  List<bool> lane(double edge, double from, double to, double height) {
    const column = 6.0;
    return [
      for (var x = from; x < to; x += column)
        // Three samples a column: just above the edge, the middle and the
        // top of the band.
        [
          for (final y in [edge - 3, edge - height / 2, edge - height + 3])
            Offset(x + 3, y),
        ].any(blocked),
    ];
  }
}

/// One chibi on the stage.
class _Actor {
  _Actor(this.avatar, {required this.partner, required this.size})
    : stride = ChibiStride(size: size);
  final Json? avatar;
  final bool partner;
  final double size;
  final ChibiStride stride;
  ChibiPose pose = ChibiPose.none;
  ChibiMood mood = ChibiMood.smile;

  /// Feet below the perch's top edge (positive is lower).
  double sink = 0;

  /// Drawn only above the edge, as if behind the perch.
  bool behind = true;
  bool seated = false, asleep = false;
  double jump = 0, opacity = 1, sway = 0, hold = 0, clock = 0;

  double get height => size * 170 / 120;
  double get x => stride.position.dx;

  ChibiGait get gait {
    if (seated) {
      // Sits cross-legged on the edge, rocking a little; asleep, its head
      // drops to one side.
      return ChibiGait(
        yaw: stride.yaw,
        lean: asleep ? -.09 : sin(clock * pi) * .05 + sway,
        bob: jump,
      );
    }
    final g = stride.gait;
    return ChibiGait(
      yaw: g.yaw,
      bob: g.bob + jump,
      squash: g.squash,
      lean: g.lean + sway,
      legSwing: g.legSwing,
      lift: g.lift,
    );
  }

  Widget figure() {
    var chibi = Chibi.of(
      avatar,
      partner: partner,
      full: true,
      size: size,
      pose: seated
          ? ChibiPose.sit
          : hold > .3
          ? ChibiPose.cheer
          : pose,
      mood: mood,
    );
    // Frame C of the sitting sprite has its eyes shut; awake, it blinks
    // every few seconds.
    if (seated && (asleep || clock % 4 > 3.85)) {
      chibi = chibi.copyWith(frame: 2);
    }
    return ChibiFigure(chibi, gait: gait);
  }
}

/// A floating heart, sparkles or a sleepy z on the stage.
class _Fx {
  _Fx(this.kind, this.at, {this.life = 1.2});
  final String kind; // heart, pop, z
  Offset at;
  final double life;
  double age = 0;
  bool get done => age >= life;
}

/// One step of a moment's script: [update] returns true when finished.
typedef _Beat = bool Function(double dt);

/// A moment being played: its perch, its actors and its script.
class _Show {
  _Show(this.moment, this.perch, this.actors, {required this.edgeY});
  final ChibiMoment moment;
  final ChibiPerchState perch;
  final List<_Actor> actors;
  final fx = <_Fx>[];
  final beats = <_Beat Function()>[];
  _Beat? current;
  double edgeY;
  double? lastEdge;
  double velocity = 0;

  /// Obstacles above the edge to draw the chibis behind (counter lanes).
  List<Rect> hidden = const [];
  double visible = 0;
  bool ending = false;
  double probeClock = 0;

  bool step(double dt) {
    while (true) {
      current ??= beats.isEmpty ? null : beats.removeAt(0)();
      final beat = current;
      if (beat == null) return true;
      if (!beat(dt)) return false;
      current = null;
      dt = 0;
    }
  }
}

/// Plays the chibi moments over the whole shell
/// (docs/CHIBI_MOTION_CONTRACT.md): the partner's chibi walks in behind the
/// tab bar on a new day (with yours, to meet and hug), strolls, chases a
/// heart, climbs onto a card to sit and swing its legs, peeks over a card
/// or naps on its corner while the app is untouched. Never over text or a
/// control, never while typing, never under Reduce Motion; the ticker runs
/// only while a moment plays.
class ChibiStage extends StatefulWidget {
  const ChibiStage({
    super.key,
    required this.visitor,
    this.host,
    this.enabled = true,
    this.autoplay,
    this.greetedDay,
    this.onGreeted,
  });

  /// The partner's avatar (the one who visits) and yours (meets it).
  final Json? visitor, host;
  final bool enabled;

  /// Schedules moments on its own (default: [KeoBong.loops], off in tests).
  final bool? autoplay;
  final String? greetedDay;
  final ValueChanged<String>? onGreeted;

  @override
  State<ChibiStage> createState() => ChibiStageState();
}

class ChibiStageState extends State<ChibiStage>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final Ticker _ticker = createTicker(_tick);
  final _frame = ValueNotifier<int>(0);
  final _random = Random();
  late final ChibiDirector director = ChibiDirector(
    greetedDay: widget.greetedDay,
  );
  _Show? _show;
  Timer? _next;
  Duration _last = Duration.zero;
  bool _quiet = true;
  bool _keyboard = false;
  int _viewId = 0;
  double _topInset = 0;

  /// The moment playing now, if any.
  ChibiMoment? get playing => _show?.moment;

  bool get _autoplay => widget.autoplay ?? KeoBong.loops;

  double _sizeFor(double width) => width < 600 ? 40 : 46;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ChibiDoze.dozing.addListener(_dozeChanged);
    FocusManager.instance.addListener(_focusChanged);
  }

  // Typing (a focused text field) quiets the stage until it is done.
  void _focusChanged() {
    if (mounted) _sync();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(ChibiStage oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _sync();
    } else {
      _end(); // nothing is drawn in the background
      _next?.cancel();
    }
  }

  void _sync() {
    _keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    _viewId = View.of(context).viewId;
    _topInset = MediaQuery.paddingOf(context).top + kToolbarHeight;
    final resumed =
        WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    _quiet = chibiQuiet(
      still: KeoBong.still(context),
      enabled: widget.enabled,
      typing: chibiTyping(keyboard: _keyboard),
      resumed: resumed,
    );
    if (_quiet) {
      _end();
      _next?.cancel();
      _next = null;
      return;
    }
    if (_autoplay && _next == null && _show == null) {
      _schedule(const Duration(milliseconds: 1600));
    }
  }

  void _schedule(Duration after) {
    _next?.cancel();
    _next = Timer(after, () {
      _next = null;
      if (!mounted) return;
      _tryPlay();
      if (_show == null) {
        _schedule(Duration(seconds: 18 + _random.nextInt(14)));
      }
    });
  }

  void _dozeChanged() {
    if (!mounted) return;
    if (ChibiDoze.dozing.value) {
      if (_show == null &&
          _autoplay &&
          !_quiet &&
          ChibiTraffic.busy.value == null &&
          !chibiTyping(keyboard: _keyboard)) {
        final now = DateTime.now();
        if (director.ready(ChibiMoment.nap, now)) play(ChibiMoment.nap);
      }
    }
    // Waking is read by the nap's own script.
  }

  String _today() {
    final now = DateTime.now();
    return '${now.year}-${now.month}-${now.day}';
  }

  void _tryPlay() {
    if (_show != null || _quiet || ChibiTraffic.busy.value != null) return;
    if (chibiTyping(keyboard: _keyboard)) return;
    final now = DateTime.now();
    final day = _today();
    if (director.owesGreeting(day)) {
      final duo = widget.host != null;
      if (play(duo ? ChibiMoment.meet : ChibiMoment.greet) ||
          (duo && play(ChibiMoment.greet))) {
        director.greetedDay = day;
        widget.onGreeted?.call(day);
      }
      return;
    }
    final moment = director.pick(now, {
      ChibiMoment.barWalk,
      ChibiMoment.ledgeSit,
      ChibiMoment.peek,
      ChibiMoment.heartChase,
    });
    if (moment != null) play(moment);
  }

  RenderBox? get _box {
    final box = context.findRenderObject();
    return box is RenderBox && box.hasSize ? box : null;
  }

  /// Starts [moment] now if a perch can hold it; returns whether it did.
  /// Public for tests and review shots.
  bool play(ChibiMoment moment) {
    final box = _box;
    if (box == null || _show != null || _quiet) return false;
    final width = box.size.width;
    final size = _sizeFor(width);
    final probe = ChibiProbe(box, _viewId, chibiArea: size * size * 170 / 120);
    final show = switch (moment) {
      ChibiMoment.greet ||
      ChibiMoment.meet ||
      ChibiMoment.barWalk ||
      ChibiMoment.heartChase => _counterShow(moment, box, probe, size),
      ChibiMoment.ledgeSit ||
      ChibiMoment.peek ||
      ChibiMoment.nap => _ledgeShow(moment, box, probe, size),
    };
    if (show == null) return false;
    _show = show;
    director.played(moment, DateTime.now());
    ChibiTraffic.busy.value = this;
    _last = Duration.zero;
    if (!_ticker.isActive) unawaited(_ticker.start());
    _frame.value++;
    return true;
  }

  Iterable<(ChibiPerchState, Rect)> _perches(
    RenderBox box,
    ChibiPerchKind kind,
  ) sync* {
    for (final perch in ChibiPerch.all.toList()) {
      if (perch.kind != kind) continue;
      final rect = perch.rectIn(box);
      if (rect == null || rect.isEmpty) continue;
      if (rect.top < 0 || rect.top > box.size.height) continue;
      yield (perch, rect);
    }
  }

  List<Rect> _obstacles(RenderBox box) => [
    for (final (_, rect) in _perches(box, ChibiPerchKind.obstacle)) rect,
  ];

  // ---- Moments behind the tab bar -------------------------------------

  _Show? _counterShow(
    ChibiMoment moment,
    RenderBox box,
    ChibiProbe probe,
    double size,
  ) {
    final counter = _perches(box, ChibiPerchKind.counter).firstOrNull;
    if (counter == null) return null;
    final (perch, rect) = counter;
    final width = box.size.width;
    final height = size * 170 / 120;
    final edge = rect.top;
    // Only the head shows, like walking behind a counter: as much as the
    // clear band above the bar allows, at most 62 % of the chibi.
    final visible = [
      for (final x in [.2, .5, .8])
        probe.clearAbove(edge, width * x, 8, height * .62),
    ].reduce(max);
    if (visible < height * .3) return null;
    final blocked = probe.lane(edge, 0, width, visible);
    final obstacles = _obstacles(box);
    const column = 6.0;
    bool freeAt(double x) {
      final i = (x / column).floor();
      if (i < 0 || i >= blocked.length) return true;
      if (blocked[i]) return false;
      return !obstacles.any((o) => o.left - 4 <= x && x <= o.right + 4);
    }

    bool clearSpan(double x, double half) {
      for (var dx = -half; dx <= half; dx += column) {
        if (!freeAt(x + dx)) return false;
      }
      return true;
    }

    // The nearest spot where a chibi (or two) can stand in full view.
    double? spot(double near, double half) {
      for (var d = 0.0; d < width / 2; d += column) {
        for (final x in [near + d, near - d]) {
          if (x - half < 0 || x + half > width) continue;
          if (clearSpan(x, half)) return x;
        }
      }
      return null;
    }

    final sink = height - visible;
    final hidden = _hidden(blocked, obstacles, edge, height);
    _Actor actor(Json? avatar, {required bool partner}) =>
        _Actor(avatar, partner: partner, size: size)
          ..sink = sink
          ..behind = true;
    bool pathFree(double a, double b) {
      for (var x = min(a, b); x <= max(a, b); x += column) {
        if (!freeAt(x)) return false;
      }
      return true;
    }

    // Comes in from the side whose way is clear (not behind the raised
    // tab or the mascot), so it is seen from its first step.
    // How far in from its edge it stops: a third of a phone, capped so a
    // desktop visit does not take half a minute.
    final reach = moment == ChibiMoment.heartChase
        ? min(width * .7, 300.0)
        : min(width * .32, 220.0);
    double? stopFor(bool right) =>
        spot(right ? width - reach : reach, size * .45);
    bool sideFree(bool right) {
      final to = stopFor(right);
      return to != null && pathFree(right ? width : 0, to);
    }

    final rightFree = sideFree(true);
    final leftFree = sideFree(false);
    final fromRight = rightFree == leftFree ? _random.nextBool() : rightFree;
    final offLeft = -size, offRight = width + size;
    final show = _Show(moment, perch, [], edgeY: edge)
      ..hidden = hidden
      ..visible = visible;
    switch (moment) {
      case ChibiMoment.meet:
        if (widget.host == null) return null;
        // Your chibi is the mascot on the raised tab: it hops down behind
        // the bar where it sits and walks over; with no mascot it walks in.
        final mascot = obstacles.firstOrNull;
        final home = mascot?.center.dx;
        final themFromRight = home == null || home < width / 2;
        final meSide = themFromRight ? -1.0 : 1.0;
        // On a wide screen they meet near the mascot, and the visitor pops
        // up from behind the bar on the way instead of a long walk.
        final near = min(width * .25, 170.0);
        final middle = spot(
          home == null
              ? width / 2
              : (width < 700
                    ? (home + (themFromRight ? width : 0)) / 2
                    : home - meSide * near),
          size * .9,
        );
        if (middle == null) return null;
        final edgeX = themFromRight ? offRight : offLeft;
        final popAt = middle - meSide * near;
        final pops = (edgeX - middle).abs() > 360 && popAt > 0 && popAt < width;
        final me = actor(widget.host, partner: false)
          ..stride.place(
            Offset(home ?? (themFromRight ? offLeft : offRight), 0),
            yaw: home == null ? -meSide : 0,
          );
        final them = actor(widget.visitor, partner: true)
          ..stride.place(Offset(pops ? popAt : edgeX, 0), yaw: meSide);
        if (pops) them.sink = height;
        if (home != null) {
          // Drawn in front of where the mascot sat.
          show.hidden = _hidden(blocked, const [], edge, height);
        }
        show.actors.addAll([me, them]);
        show.beats.addAll([
          () => _call(() => ChibiTraffic.hostOut.value = home != null),
          if (pops) () => _sink(them, sink, .35, Curves.easeOutBack),
          () => _together([
            _walk(me, middle + meSide * size * .36, faceCamera: false),
            _walk(them, middle - meSide * size * .36, faceCamera: false),
          ]),
          () => _call(() {
            for (final a in [me, them]) {
              a
                ..pose = ChibiPose.hug
                ..mood = ChibiMood.happy;
            }
            show.fx.add(
              _Fx('heart', Offset(middle, edge - visible * .8), life: 1.6),
            );
          }),
          () => _together([_hop(me, 5), _hop(them, 5)]),
          () => _wait(1.6),
          () => _call(() {
            for (final a in [me, them]) {
              a
                ..pose = ChibiPose.none
                ..mood = ChibiMood.smile;
            }
          }),
          () => _together([
            _walk(
              me,
              home ?? (themFromRight ? offLeft : offRight),
              faceCamera: home != null,
            ),
            _walk(them, pops ? popAt : edgeX, faceCamera: false),
          ]),
          // Ducks back behind the bar where it popped up.
          if (pops) () => _sink(them, height, .3, Curves.easeInCubic),
          () => _call(() => ChibiTraffic.hostOut.value = false),
        ]);
      case ChibiMoment.greet || ChibiMoment.barWalk:
        final first = stopFor(fromRight);
        if (first == null) return null;
        final visitor = actor(widget.visitor, partner: true)
          ..stride.place(
            Offset(fromRight ? offRight : offLeft, 0),
            yaw: fromRight ? -1 : 1,
          );
        show.actors.add(visitor);
        final exit = moment == ChibiMoment.greet
            ? (fromRight ? offRight : offLeft)
            : (fromRight ? offLeft : offRight);
        show.beats.addAll([
          () => _walk(visitor, first),
          if (moment == ChibiMoment.greet) ...[
            () => _call(() => visitor.mood = ChibiMood.happy),
            () => _hop(visitor, 5),
            () => _hop(visitor, 5),
            () => _call(() => visitor.pose = ChibiPose.wave),
            () => _wait(1.5),
            () => _call(() => visitor.pose = ChibiPose.none),
          ] else ...[
            () => _turn(visitor, -.55),
            () => _wait(.5),
            () => _turn(visitor, .55),
            () => _wait(.5),
            () => _turn(visitor, 0),
            () => _wait(.6),
          ],
          () => _walk(visitor, exit, faceCamera: false),
        ]);
      case ChibiMoment.heartChase:
        final catchAt = stopFor(fromRight);
        if (catchAt == null) return null;
        final dir = fromRight ? -1.0 : 1.0;
        final visitor = actor(widget.visitor, partner: true)
          ..stride.place(Offset(fromRight ? offRight : offLeft, 0), yaw: dir);
        final heart = _Fx(
          'heart',
          Offset(fromRight ? width + 10 : -10, edge - visible * .55),
          life: 99,
        );
        show
          ..actors.add(visitor)
          ..fx.add(heart);
        final stop = catchAt + dir * size * .55;
        final speed = ChibiGait.speed(size) * .8;
        show.beats.addAll([
          // The heart drifts in and the chibi follows it.
          () {
            var started = false;
            return (dt) {
              final left = (stop - heart.at.dx) * dir;
              if (left > 0) {
                heart.at = heart.at.translate(dir * min(left, speed * dt), 0);
              }
              heart.at = Offset(
                heart.at.dx,
                edge - visible * .55 + sin(heart.age * 5) * 3,
              );
              final gap = (heart.at.dx - (fromRight ? width : 0)) * dir;
              if (!started && gap > size * 1.2) {
                started = true;
                visitor.stride.walkTo(Offset(catchAt, 0), faceCamera: false);
              }
              return started &&
                  left <= 0 &&
                  visitor.stride.phase == StridePhase.idle;
            };
          },
          () => _hop(visitor, 7),
          () => _call(() {
            heart.age = heart.life;
            show.fx.add(_Fx('pop', heart.at, life: .6));
            visitor.mood = ChibiMood.happy;
          }),
          () => _turn(visitor, 0),
          () => _wait(.9),
          () => _call(() => visitor.mood = ChibiMood.smile),
          () =>
              _walk(visitor, fromRight ? offLeft : offRight, faceCamera: false),
        ]);
      default:
        return null;
    }
    return show;
  }

  /// Rects (stage coordinates) a chibi behind the bar is drawn behind.
  static List<Rect> _hidden(
    List<bool> blocked,
    List<Rect> obstacles,
    double edge,
    double height,
  ) => [
    for (var i = 0; i < blocked.length; i++)
      if (blocked[i])
        Rect.fromLTWH(i * 6.0 - 2, edge - height * 2, 10, height * 2),
    for (final o in obstacles) o.inflate(4),
  ];

  // ---- Moments on a card's edge ---------------------------------------

  _Show? _ledgeShow(
    ChibiMoment moment,
    RenderBox box,
    ChibiProbe probe,
    double size,
  ) {
    final height = size * 170 / 120;
    final legs = height * (1 - ChibiFigure.hip);
    final bottomLimit =
        _perches(box, ChibiPerchKind.counter).firstOrNull?.$2.top ??
        box.size.height;
    final options = [
      for (final (perch, rect) in _perches(box, ChibiPerchKind.ledge))
        if (rect.top - height > _topInset && rect.top + legs + 8 < bottomLimit)
          (perch, rect),
    ]..shuffle(_random);
    for (final (perch, rect) in options) {
      final edge = rect.top;
      final inset = size * .7;
      if (rect.width < size * 4) continue;
      switch (moment) {
        case ChibiMoment.peek:
          final x =
              rect.left +
              inset +
              _random.nextDouble() * (rect.width - inset * 2);
          final room = probe.clearAbove(edge, x, size * .7, height * .6);
          if (room < height * .42) continue;
          final visitor = _Actor(widget.visitor, partner: true, size: size)
            ..stride.place(Offset(x, 0))
            ..behind = true
            ..sink = height;
          final up = height - room;
          final show = _Show(moment, perch, [visitor], edgeY: edge);
          show.beats.addAll([
            () => _sink(visitor, up, .38, Curves.easeOutBack),
            () => _wait(.35),
            () => _turn(visitor, -.6),
            () => _wait(.55),
            () => _turn(visitor, .6),
            () => _wait(.55),
            () => _turn(visitor, 0),
            () => _call(() => visitor.mood = ChibiMood.happy),
            () => _wait(.7),
            () => _sink(visitor, height, .3, Curves.easeInCubic),
          ]);
          return show;
        case ChibiMoment.ledgeSit || ChibiMoment.nap:
          // Sits at a corner (nap) or walks from one end to a seat.
          final rightEnd = rect.right - inset;
          final seat = moment == ChibiMoment.nap
              ? rightEnd
              : rect.left + rect.width * (.3 + _random.nextDouble() * .25);
          final start = rightEnd;
          final span = Rect.fromLTRB(
            min(seat, start) - size * .5,
            edge - height,
            max(seat, start) + size * .5,
            edge - 4,
          );
          if (!probe.clear(span)) continue;
          final visitor = _Actor(widget.visitor, partner: true, size: size)
            ..stride.place(Offset(start, 0))
            ..behind = true
            ..sink = height;
          final show = _Show(moment, perch, [visitor], edgeY: edge);
          void sit() => visitor
            ..seated = true
            ..behind = false
            ..sink = height * .02;
          void stand() => visitor
            ..seated = false
            ..asleep = false
            ..sink = 0;
          show.beats.addAll([
            // Climbs up from behind the card.
            () => _sink(visitor, height * .45, .3, Curves.easeOut),
            () => _wait(.15),
            () => _call(() => visitor.behind = false),
            () => _sink(visitor, 0, .32, Curves.easeOutBack),
            if (seat != start) () => _walk(visitor, seat),
            () => _call(sit),
            if (moment == ChibiMoment.nap) ...[
              () => _wait(1.4),
              () => _call(() => visitor.asleep = true),
              () => _nap(show, visitor),
              () => _call(() {
                visitor
                  ..asleep = false
                  ..mood = ChibiMood.happy;
              }),
              () => _hop(visitor, 8),
            ] else
              () => _wait(5 + _random.nextDouble() * 3),
            () => _call(stand),
            () => _call(() => visitor.mood = ChibiMood.smile),
            () => _walk(visitor, rightEnd, faceCamera: false),
            () => _turn(visitor, 0),
            () => _call(() => visitor.behind = true),
            () => _sink(visitor, height, .35, Curves.easeInBack),
          ]);
          return show;
        default:
          return null;
      }
    }
    return null;
  }

  // ---- Script beats ---------------------------------------------------

  _Beat _walk(_Actor actor, double x, {bool faceCamera = true}) {
    actor.stride.walkTo(
      Offset(x, actor.stride.position.dy),
      faceCamera: faceCamera,
    );
    return (dt) => actor.stride.phase == StridePhase.idle;
  }

  _Beat _turn(_Actor actor, double yaw) {
    actor.stride.turnTo(yaw);
    return (dt) => actor.stride.phase == StridePhase.idle;
  }

  _Beat _wait(double seconds) {
    var left = seconds;
    return (dt) => (left -= dt) <= 0;
  }

  _Beat _call(VoidCallback action) {
    action();
    return (dt) => true;
  }

  /// A small hop on the spot: a crouch, up, and a landing squash.
  _Beat _hop(_Actor actor, double height) {
    var t = 0.0;
    return (dt) {
      t = min(1, t + dt / .42);
      actor.jump = t < .15 ? 0 : sin(pi * (t - .15) / .85) * height;
      return t >= 1;
    };
  }

  _Beat _sink(_Actor actor, double to, double seconds, Curve curve) {
    final from = actor.sink;
    var t = 0.0;
    return (dt) {
      t = min(1, t + dt / seconds);
      actor.sink = from + (to - from) * curve.transform(t);
      return t >= 1;
    };
  }

  /// Runs beats side by side until all are done.
  _Beat _together(List<_Beat> beats) {
    final done = List.filled(beats.length, false);
    return (dt) {
      for (var i = 0; i < beats.length; i++) {
        if (!done[i]) done[i] = beats[i](dt);
      }
      return !done.contains(false);
    };
  }

  /// Sleeps until the next touch (or three minutes), a z now and then.
  _Beat _nap(_Show show, _Actor actor) {
    // The first z comes half a second after it nods off.
    var t = 0.0, z = 1.0;
    return (dt) {
      t += dt;
      z += dt;
      if (z > 1.5) {
        z = 0;
        show.fx.add(
          _Fx(
            'z',
            Offset(actor.x + actor.size * .3, show.edgeY - actor.height * .8),
            life: 1.4,
          ),
        );
      }
      return !ChibiDoze.dozing.value || t > 180;
    };
  }

  // ---- Clock ----------------------------------------------------------

  void _tick(Duration elapsed) {
    final show = _show;
    final box = _box;
    if (show == null || box == null) {
      _end();
      return;
    }
    final dt = _last == Duration.zero
        ? .016
        : ((elapsed - _last).inMicroseconds / 1e6).clamp(0.0, .05);
    _last = elapsed;
    final rect = show.perch.rectIn(box);
    if (rect == null || chibiTyping(keyboard: _keyboard)) {
      _end();
      return;
    }
    show.edgeY = rect.top;
    if (show.lastEdge != null && dt > 0) {
      final v = (rect.top - show.lastEdge!) / dt;
      show.velocity = show.velocity * .7 + v * .3;
    }
    show.lastEdge = rect.top;
    for (final actor in show.actors) {
      actor
        ..clock += dt
        ..stride.advance(dt);
      // Holds on while its card scrolls fast, swaying with the lag.
      if (!actor.behind) {
        final fast = (show.velocity.abs() / 900).clamp(0.0, 1.0);
        actor.hold = max(fast, actor.hold - dt * 2);
        final target = (show.velocity / 2600).clamp(-.3, .3);
        actor.sway += (target - actor.sway) * min(1.0, dt * 9);
      }
    }
    for (final fx in show.fx) {
      fx.age += dt;
      if (fx.kind != 'heart' || fx.life < 50) {
        fx.at = fx.at.translate(0, -dt * (fx.kind == 'z' ? 14 : 18));
      }
    }
    show.fx.removeWhere((fx) => fx.done);
    // The card left the screen or something to keep clear came under the
    // chibi (a list grew, text scaled): duck behind the edge and go.
    show.probeClock += dt;
    if (!show.ending && show.probeClock > .4) {
      show.probeClock = 0;
      if (rect.top < 0 ||
          rect.top > box.size.height ||
          !_stillClear(show, box)) {
        _leave(show);
      }
    }
    if (show.step(dt)) {
      _end();
      return;
    }
    _frame.value++;
  }

  bool _stillClear(_Show show, RenderBox box) {
    final first = show.actors.first;
    final probe = ChibiProbe(
      box,
      _viewId,
      chibiArea: first.size * first.height,
    );
    if (show.perch.kind == ChibiPerchKind.counter) {
      // A tab picked meanwhile moves the raised circle: redraw behind it.
      // Only the columns around the chibis matter (the clip is theirs).
      final xs = [for (final a in show.actors) a.x];
      final width = box.size.width;
      final from = (xs.reduce(min) - first.size * 1.5).clamp(0.0, width);
      final to = (xs.reduce(max) + first.size * 1.5).clamp(0.0, width);
      final start = (from / 6).floor() * 6.0;
      final near = probe.lane(show.edgeY, start, to, show.visible);
      show.hidden = [
        for (var i = 0; i < near.length; i++)
          if (near[i])
            Rect.fromLTWH(
              start + i * 6.0 - 2,
              show.edgeY - first.height * 2,
              10,
              first.height * 2,
            ),
        if (!ChibiTraffic.hostOut.value)
          for (final o in _obstacles(box)) o.inflate(4),
      ];
      return true;
    }
    for (final actor in show.actors) {
      final top = show.edgeY + actor.sink - actor.height;
      final bottom = actor.behind
          ? show.edgeY - 4
          : show.edgeY + actor.sink - 2;
      if (bottom - top < 8) continue;
      final rect = Rect.fromLTRB(
        actor.x - actor.size * .35,
        top + actor.height * .1,
        actor.x + actor.size * .35,
        bottom,
      );
      if (!probe.clear(rect, step: 9)) return false;
    }
    return true;
  }

  void _leave(_Show show) {
    show
      ..ending = true
      ..current = null
      ..beats.clear();
    for (final actor in show.actors) {
      actor
        ..seated = false
        ..asleep = false
        ..behind = true;
      actor.stride.turnTo(0);
    }
    show.beats.add(
      () => _together([
        for (final actor in show.actors)
          _sink(actor, actor.height, .25, Curves.easeIn),
      ]),
    );
  }

  void _end() {
    if (_ticker.isActive) _ticker.stop();
    if (_show == null) return;
    _show = null;
    ChibiTraffic.hostOut.value = false;
    if (ChibiTraffic.busy.value == this) ChibiTraffic.busy.value = null;
    if (mounted) {
      _frame.value++;
      if (_autoplay && !_quiet) {
        _schedule(Duration(seconds: 20 + _random.nextInt(15)));
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    ChibiDoze.dozing.removeListener(_dozeChanged);
    FocusManager.instance.removeListener(_focusChanged);
    _next?.cancel();
    _ticker.dispose();
    if (ChibiTraffic.busy.value == this) {
      ChibiTraffic.busy.value = null;
      ChibiTraffic.hostOut.value = false;
    }
    _frame.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: ExcludeSemantics(
      child: RepaintBoundary(
        child: ValueListenableBuilder<int>(
          valueListenable: _frame,
          builder: (context, _, _) {
            final show = _show;
            if (show == null) return const SizedBox.expand();
            return Stack(
              clipBehavior: Clip.none,
              children: [
                for (final actor in show.actors) _place(show, actor),
                Positioned.fill(
                  child: CustomPaint(painter: _FxPainter(show.fx)),
                ),
              ],
            );
          },
        ),
      ),
    ),
  );

  Widget _place(_Show show, _Actor actor) {
    final size = actor.size, height = actor.height;
    final left = actor.x - size / 2;
    final top = show.edgeY + actor.sink - height;
    Widget figure = actor.figure();
    if (actor.behind) {
      // Only what is above the edge, and not behind an obstacle.
      final edge = show.edgeY - top;
      figure = ClipPath(
        clipper: _Behind(
          edge: edge,
          hidden: [for (final r in show.hidden) r.shift(Offset(-left, -top))],
        ),
        child: figure,
      );
    }
    return Positioned(
      left: left,
      top: top,
      width: size,
      height: height,
      child: Opacity(opacity: actor.opacity, child: figure),
    );
  }
}

/// Keeps the part of a chibi above the perch's edge, minus obstacles.
class _Behind extends CustomClipper<Path> {
  const _Behind({required this.edge, required this.hidden});
  final double edge;
  final List<Rect> hidden;
  @override
  Path getClip(Size size) {
    var path = Path()
      ..addRect(Rect.fromLTRB(-size.width, -size.height, size.width * 2, edge));
    for (final rect in hidden) {
      path = Path.combine(
        PathOperation.difference,
        path,
        Path()..addRect(rect),
      );
    }
    return path;
  }

  @override
  bool shouldReclip(_Behind old) => true;
}

class _FxPainter extends CustomPainter {
  _FxPainter(this.fx);
  final List<_Fx> fx;

  @override
  void paint(Canvas canvas, Size size) {
    for (final f in fx) {
      final t = (f.age / f.life).clamp(0.0, 1.0);
      final fade = f.life > 50 ? 1.0 : (1 - t);
      switch (f.kind) {
        case 'heart':
          final s = 9.0 * (f.life > 50 ? 1.0 : (.6 + .6 * min(1.0, t * 4)));
          _heart(canvas, f.at, s, KeoBong.heart.withValues(alpha: fade));
        case 'pop':
          final paint = Paint()
            ..color = KeoBong.sparkle.withValues(alpha: fade)
            ..strokeWidth = 2
            ..strokeCap = StrokeCap.round;
          for (var i = 0; i < 6; i++) {
            final a = i * pi / 3;
            final r1 = 4 + 10 * t, r2 = 7 + 14 * t;
            canvas.drawLine(
              f.at + Offset(cos(a) * r1, sin(a) * r1),
              f.at + Offset(cos(a) * r2, sin(a) * r2),
              paint,
            );
          }
        case 'z':
          final painter = TextPainter(
            text: TextSpan(
              text: 'z',
              style: TextStyle(
                fontFamily: KeoBong.display,
                fontWeight: FontWeight.w800,
                fontSize: 11 + 5 * t,
                color: KeoBong.line.withValues(alpha: .75 * fade),
              ),
            ),
            textDirection: TextDirection.ltr,
          )..layout();
          painter.paint(canvas, f.at.translate(4 * sin(t * pi * 2), 0));
          painter.dispose();
      }
    }
  }

  static void _heart(Canvas canvas, Offset c, double s, Color color) {
    final path = Path()
      ..moveTo(c.dx, c.dy + s * .9)
      ..cubicTo(
        c.dx - s * 1.4,
        c.dy - s * .1,
        c.dx - s * .7,
        c.dy - s * 1.1,
        c.dx,
        c.dy - s * .35,
      )
      ..cubicTo(
        c.dx + s * .7,
        c.dy - s * 1.1,
        c.dx + s * 1.4,
        c.dy - s * .1,
        c.dx,
        c.dy + s * .9,
      )
      ..close();
    canvas
      ..drawPath(path, Paint()..color = color)
      ..drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4
          ..color = KeoBong.line.withValues(alpha: color.a),
      );
  }

  @override
  bool shouldRepaint(_FxPainter old) => true;
}
