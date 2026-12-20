import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../core/domain.dart' show Json;
import 'chibi_frame_player.dart';
import 'chibi_poses.dart';
import 'chibi_walk.dart';
import 'keobong.dart';
import 'wardrobe.dart' show WearSlot, patternOf, wearOf;

/// Preference: the day the chibis last walked in to say hello.
const chibiGreetSetting = 'chibiGreetDay';

/// The little scenes the chibi stage plays (docs/CHIBI_MOTION_CONTRACT.md).
enum ChibiMoment {
  /// The partner's chibi walks in above the tab bar on a new day.
  greet,

  /// The greeting with both chibis: they walk in from opposite edges, meet
  /// and hug.
  meet,

  /// A stroll above the tab bar, stopping to look around.
  barWalk,

  /// Climbs onto a card's edge, walks along it and sits swinging its legs.
  ledgeSit,

  /// Peeks over the top edge of a card.
  peek,

  /// Naps on a card's corner while the app is untouched.
  nap,

  /// Follows a floating heart above the tab bar and catches it.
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
        blocked(Offset(x + 3, edge - 3)) ||
            blocked(Offset(x + 3, edge - height / 2)) ||
            blocked(Offset(x + 3, edge - height + 3)),
    ];
  }
}

typedef _PoseImage = ({ui.Image image, Rect bounds, Rect source});
typedef _PoseKey = (AssetBundle?, String, String, double, int);

/// Owns a bounded set of composed poses across moments. Actors hold their
/// own image handles so eviction can happen while a moment is playing.
class _PoseCache {
  static const _budget = 6 * 1024 * 1024;
  final _poses = <_PoseKey, _PoseImage>{};
  int _bytes = 0;
  int _generation = 0;

  int _sizeOf(_PoseImage pose) => pose.image.width * pose.image.height * 4;

  Future<_PoseImage> load(
    Chibi chibi,
    String path,
    ImageConfiguration config,
    int decode,
  ) async {
    final key = (
      config.bundle,
      path,
      jsonEncode(chibi.config),
      chibi.size,
      decode,
    );
    final cached = _poses.remove(key);
    if (cached != null) {
      _poses[key] = cached;
      return (
        image: cached.image.clone(),
        bounds: cached.bounds,
        source: cached.source,
      );
    }
    final generation = _generation;
    final pose = await chibi.composePose(config, decode, path: path);
    if (generation == _generation && _sizeOf(pose) <= _budget) {
      _remove(key);
      while (_bytes + _sizeOf(pose) > _budget) {
        _remove(_poses.keys.first);
      }
      _poses[key] = (
        image: pose.image.clone(),
        bounds: pose.bounds,
        source: pose.source,
      );
      _bytes += _sizeOf(pose);
    }
    return pose;
  }

  void _remove(_PoseKey key) {
    final pose = _poses.remove(key);
    if (pose == null) return;
    _bytes -= _sizeOf(pose);
    pose.image.dispose();
  }

  void clear() {
    _generation++;
    for (final pose in _poses.values) {
      pose.image.dispose();
    }
    _poses.clear();
    _bytes = 0;
  }
}

/// One chibi on the stage.
class _Actor {
  _Actor(Json? avatar, {required bool partner, required this.size})
    : stride = ChibiStride(size: size),
      chibi = Chibi.of(avatar, partner: partner, full: true, size: size);
  final Chibi chibi;
  final double size;
  final ChibiStride stride;
  ChibiPose pose = ChibiPose.none;
  final art = <(ChibiPose, int), _PoseImage>{};
  final motionArt = <ChibiMotion, List<_PoseImage>>{};
  double peekOffset = 0;
  bool danglingAllowed = false;

  /// Feet below the perch's top edge (positive is lower).
  double sink = 0;

  /// Drawn only above the edge, as if behind the perch.
  bool behind = true;
  bool seated = false, asleep = false;
  bool running = false;
  ChibiMotion? travelMotion;
  ChibiMotion? scriptedGesture;
  int gestureFrame = 0;
  double jump = 0, sway = 0, hold = 0, clock = 0;

  double get height => size * 170 / 120;
  double get x => stride.position.dx;
  double get paintSink =>
      gesture?.dangling == true && motionArt.containsKey(gesture)
      ? sink + height * .15
      : sink;

  ChibiGait get gait {
    if (seated) {
      // Sits cross-legged on the edge, rocking a little; asleep, its head
      // drops to one side.
      return ChibiGait(
        yaw: stride.yaw,
        lean: asleep ? -.09 : sin(clock * pi) * .05,
      );
    }
    return stride.gait;
  }

  (ChibiPose, int) get drawing {
    // Frame C of the sitting sprite has its eyes shut; awake, it blinks
    // every few seconds.
    if (seated) return (ChibiPose.sit, asleep || clock % 4 > 3.85 ? 2 : 0);
    return (hold > .3 ? ChibiPose.cheer : pose, 0);
  }

  ChibiMotion? get gesture {
    if (peekOffset > 0) return ChibiMotion.peek;
    if (asleep) return ChibiMotion.nap;
    if (scriptedGesture != null) return scriptedGesture;
    if (seated && danglingAllowed) {
      return motionArt.containsKey(ChibiMotion.sitUpward)
          ? ChibiMotion.sitUpward
          : ChibiMotion.sit;
    }
    if (pose == ChibiPose.wave) return ChibiMotion.wave;
    return null;
  }

  Future<void> prepare(
    ChibiMoment moment,
    _PoseCache cache,
    ImageConfiguration config,
    int decode,
    Set<String> assets,
    bool Function() cancelled,
  ) async {
    final drawings = [
      (ChibiPose.none, 0),
      if (moment == ChibiMoment.meet) (ChibiPose.hug, 0),
      if (moment == ChibiMoment.greet) (ChibiPose.wave, 0),
      if (moment == ChibiMoment.ledgeSit || moment == ChibiMoment.nap) ...[
        (ChibiPose.cheer, 0),
        (ChibiPose.sit, 0),
        (ChibiPose.sit, 2),
      ],
    ];
    final bySprite = <String, List<(ChibiPose, int)>>{};
    for (final drawing in drawings) {
      final path = chibi.copyWith(pose: drawing.$1, frame: drawing.$2).sprite;
      (bySprite[path] ??= []).add(drawing);
    }
    await Future.wait(
      bySprite.entries.map((entry) async {
        final (pose, frame) = entry.value.first;
        final composed = await cache.load(
          chibi.copyWith(pose: pose, frame: frame),
          entry.key,
          config,
          decode,
        );
        if (cancelled()) {
          composed.image.dispose();
        } else {
          for (final key in entry.value) {
            art[key] = composed;
          }
        }
      }),
    );
    final character = chibi.longHair ? 'minh' : 'an';
    final outfit = chibi.costume?.id ?? 'default';
    if (cancelled()) return;
    final base = chibi.costume == null;
    final motions = [
      if (moment != ChibiMoment.peek && moment != ChibiMoment.nap) ...[
        if (base) ...[
          ChibiMotion.walkSide,
          ChibiMotion.settle,
        ] else
          ChibiMotion.walk,
      ],
      if (base && moment != ChibiMoment.nap) ChibiMotion.paintedTurn,
      if (base &&
          const {
            ChibiMoment.greet,
            ChibiMoment.meet,
            ChibiMoment.heartChase,
          }.contains(moment))
        ChibiMotion.jump,
      if (moment == ChibiMoment.greet) ...[
        ChibiMotion.wave,
        if (!base) ChibiMotion.skipHop,
      ],
      if (!base && moment == ChibiMoment.barWalk) ChibiMotion.tiptoe,
      if (moment == ChibiMoment.heartChase) ...[
        ChibiMotion.run,
        ChibiMotion.brake,
        if (!base) ChibiMotion.jumpLand,
        ChibiMotion.catchHeart,
        ChibiMotion.trip,
      ],
      if (moment == ChibiMoment.meet && sink == height)
        stride.yaw < 0 ? ChibiMotion.tabPeekLeft : ChibiMotion.tabPeekRight,
      if (moment == ChibiMoment.peek) ChibiMotion.peek,
      if (moment == ChibiMoment.ledgeSit || moment == ChibiMoment.nap) ...[
        ChibiMotion.sit,
        ChibiMotion.climb,
        ChibiMotion.hang,
        ChibiMotion.slide,
      ],
      if (moment == ChibiMoment.ledgeSit) ChibiMotion.sitUpward,
      if (moment == ChibiMoment.nap) ...[
        ChibiMotion.nap,
        ChibiMotion.sitKnees,
        ChibiMotion.stretchYawn,
      ],
    ];
    for (final motion in motions) {
      if (cancelled()) return;
      if (!ChibiPoses.hasMotion(assets, character, outfit, motion)) continue;
      final frames = await Future.wait([
        for (var frame = 0; frame < motion.frameCount; frame++)
          cache.load(
            chibi,
            motion.sprite(character, outfit, frame),
            config,
            decode,
          ),
      ], cleanUp: (frame) => frame.image.dispose());
      if (cancelled()) {
        for (final frame in frames) {
          frame.image.dispose();
        }
        return;
      }
      motionArt[motion] = frames;
    }
    stride.painted =
        motionArt.containsKey(ChibiMotion.paintedTurn) &&
        motionArt.containsKey(ChibiMotion.settle);
  }

  void releaseArt() {
    for (final image in art.values.map((pose) => pose.image).toSet()) {
      image.dispose();
    }
    art.clear();
    for (final frames in motionArt.values) {
      for (final frame in frames) {
        frame.image.dispose();
      }
    }
    motionArt.clear();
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
  final pair = <ChibiPairMotion, List<ui.Image>>{};
  ui.Image? heartArt;
  double? pairClock;
  final fx = <_Fx>[];
  final beats = <_Beat Function()>[];
  late final Future<void> prepared;
  VoidCallback? onStarted;
  _Beat? current;
  double edgeY;
  double? lastEdge;
  double velocity = 0;

  /// Obstacles above the edge to draw the chibis behind (counter lanes).
  List<Rect> hidden = const [];
  bool ending = false;
  double probeClock = 0;

  void releaseArt() {
    heartArt?.dispose();
    for (final actor in actors) {
      actor.releaseArt();
    }
    for (final frames in pair.values) {
      for (final image in frames) {
        image.dispose();
      }
    }
    pair.clear();
  }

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
/// (docs/CHIBI_MOTION_CONTRACT.md): the partner's chibi walks in above the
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
  final _poses = _PoseCache();
  late final _painter = _StagePainter(
    () => _ticker.isActive ? _show : null,
    _frame,
  );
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

  /// Completes when the current moment's art is ready and its clock can run.
  Future<void>? get prepared => _show?.prepared;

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

  @override
  void didHaveMemoryPressure() => _poses.clear();

  void _sync() {
    _keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    _viewId = View.of(context).viewId;
    _topInset = MediaQuery.paddingOf(context).top + kToolbarHeight;
    final resumed =
        WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    _quiet = chibiQuiet(
      still: KeoBong.still(context),
      enabled: widget.enabled && TickerMode.valuesOf(context).enabled,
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
        _show!.onStarted = () {
          director.greetedDay = day;
          widget.onGreeted?.call(day);
        };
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

  /// Queues [moment] if a perch can hold it; starts after the art is ready.
  /// Public for tests and review shots.
  bool play(ChibiMoment moment) {
    final box = _box;
    if (box == null ||
        _show != null ||
        _quiet ||
        ChibiTraffic.busy.value != null) {
      return false;
    }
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
    ChibiTraffic.busy.value = this;
    show.prepared = _prepare(
      show,
      createLocalImageConfiguration(context),
      Chibi.decodeWidth(context, size),
    );
    return true;
  }

  Future<void> _prepare(
    _Show show,
    ImageConfiguration config,
    int decode,
  ) async {
    try {
      final assets = await ChibiPoses.assets(config.bundle!)
          .onError((_, _) => <String>{});
      if (_show != show) return;
      await Future.wait([
        for (final actor in show.actors)
          actor.prepare(
            show.moment,
            _poses,
            config,
            decode,
            assets,
            () => _show != show,
          ),
      ]);
      if (_show != show) return;
      if (show.moment == ChibiMoment.meet) {
        await _preparePair(show, config, decode, assets);
      }
      if (_show == show &&
          (show.moment == ChibiMoment.meet ||
              show.moment == ChibiMoment.heartChase)) {
        await _prepareHeart(show, config.bundle!, assets);
      }
      if (_show != show) return;
      final box = _box;
      if (box == null || show.perch.rectIn(box) == null) {
        _end();
        return;
      }
      if (show.moment == ChibiMoment.nap) _painter.prepareSleepGlyph(decode);
    } catch (_) {
      if (_show == show) _end();
      return;
    }
    director.played(show.moment, DateTime.now());
    _last = Duration.zero;
    unawaited(_ticker.start());
    show.onStarted?.call();
  }

  Future<void> _prepareHeart(
    _Show show,
    AssetBundle bundle,
    Set<String> assets,
  ) async {
    final path = ChibiProp.heartMedium.path;
    if (!assets.contains(path)) return;
    try {
      final data = await bundle.load(path);
      final codec = await ui.instantiateImageCodec(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
        targetWidth: 64,
      );
      try {
        final image = (await codec.getNextFrame()).image;
        if (_show == show) {
          show.heartArt = image;
        } else {
          image.dispose();
        }
      } finally {
        codec.dispose();
      }
    } catch (_) {
      // Optional art. The stage can still paint its existing heart.
    }
  }

  Future<void> _preparePair(
    _Show show,
    ImageConfiguration config,
    int decode,
    Set<String> assets,
  ) async {
    final first = show.actors.first.chibi, last = show.actors.last.chibi;
    if (first.longHair == last.longHair) return;
    final an = first.longHair ? last : first;
    final minh = first.longHair ? first : last;
    final outfit = an.costume?.id ?? 'default';
    if ((minh.costume?.id ?? 'default') != outfit ||
        [an, minh].any(
          (avatar) =>
              patternOf(avatar.config) != 'none' ||
              WearSlot.values.any(
                (slot) => wearOf(avatar.config, slot) != null,
              ),
        )) {
      return;
    }
    Color? tint(Chibi avatar, String key, List<Color> colors, int base) {
      final index = (avatar.config[key] as num?)?.toInt().clamp(
        0,
        colors.length - 1,
      );
      return index == null || index == base ? null : colors[index];
    }

    final tints = <String, Color?>{
      '': null,
      '-an-skin': tint(an, 'skin', Chibi.skins, 2),
      '-minh-skin': tint(minh, 'skin', Chibi.skins, 2),
      if (outfit == 'default') ...{
        '-an-outfit': tint(an, 'clothes', Chibi.outfits, 3),
        '-minh-outfit': tint(minh, 'clothes', Chibi.outfits, 4),
      },
    };
    final width = (decode * 1.5).round();
    final height = (decode * 850 / 600).round();
    for (final action in ChibiPairMotion.values) {
      if (!action.availableIn(assets, outfit)) continue;
      final frames = <ui.Image>[];
      try {
        for (var i = 0; i < action.frames && _show == show; i++) {
          final layers = <(ui.Image, Color?)>[];
          try {
            for (final tint in tints.entries) {
              if (tint.key.isNotEmpty && tint.value == null) continue;
              final data = await config.bundle!.load(
                action.path(outfit, i, tint.key),
              );
              final codec = await ui.instantiateImageCodec(
                data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
                targetWidth: width,
                targetHeight: height,
              );
              try {
                layers.add(((await codec.getNextFrame()).image, tint.value));
              } finally {
                codec.dispose();
              }
            }
            final recorder = ui.PictureRecorder();
            final canvas = Canvas(recorder);
            for (final (image, tint) in layers) {
              canvas.drawImage(
                image,
                Offset.zero,
                Paint()
                  ..colorFilter = tint == null
                      ? null
                      : ColorFilter.mode(tint, BlendMode.modulate),
              );
            }
            final picture = recorder.endRecording();
            try {
              frames.add(picture.toImageSync(width, height));
            } finally {
              picture.dispose();
            }
          } finally {
            for (final (image, _) in layers) {
              image.dispose();
            }
          }
        }
        if (_show == show) {
          show.pair[action] = frames;
          continue;
        }
      } catch (_) {
        // A failed optional decode leaves the normal two-actor greeting.
      }
      for (final frame in frames) {
        frame.dispose();
      }
    }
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

  // ---- Moments above the tab bar --------------------------------------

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
    final blocked = probe.lane(edge, 0, width, height);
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

    final hidden = _hidden(blocked, obstacles, edge, height);
    _Actor actor(Json? avatar, {required bool partner}) =>
        _Actor(avatar, partner: partner, size: size)..behind = true;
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
    final show = _Show(moment, perch, [], edgeY: edge)..hidden = hidden;
    switch (moment) {
      case ChibiMoment.meet:
        if (widget.host == null) return null;
        // Your chibi starts above its tab, or walks in from the side when
        // the bar has no mascot.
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
          if (pops) () => _tabEntrance(them),
          () => _together([
            _walk(me, middle + meSide * size * .36, faceCamera: false),
            _walk(them, middle - meSide * size * .36, faceCamera: false),
          ]),
          () => _call(() {
            show.pairClock = 0;
            for (final a in [me, them]) {
              a.pose = ChibiPose.hug;
            }
            show.fx.add(
              _Fx('heart', Offset(middle, edge - height * .8), life: 1.6),
            );
          }),
          () => _together([_hop(me, 5), _hop(them, 5)]),
          () => _wait(1.6),
          () => _call(() {
            show.pairClock = null;
            for (final a in [me, them]) {
              a.pose = ChibiPose.none;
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
          () => _call(() {
            visitor.travelMotion = moment == ChibiMoment.greet
                ? ChibiMotion.skipHop
                : ChibiMotion.tiptoe;
          }),
          () => _walk(visitor, first),
          () => _call(() => visitor.travelMotion = null),
          if (moment == ChibiMoment.greet) ...[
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
          Offset(fromRight ? width + 10 : -10, edge - height * .55),
          life: 99,
        );
        show
          ..actors.add(visitor)
          ..fx.add(heart);
        final stop = catchAt + dir * size * .55;
        show.beats.addAll([
          // The heart drifts in and the chibi follows it.
          () {
            var started = false;
            final hasRun = visitor.motionArt.containsKey(ChibiMotion.run);
            final pace = hasRun ? 1.32 : 1.0;
            final speed = ChibiGait.speed(size) * .8 * pace;
            return (dt) {
              final left = (stop - heart.at.dx) * dir;
              if (left > 0) {
                heart.at = heart.at.translate(dir * min(left, speed * dt), 0);
              }
              heart.at = Offset(
                heart.at.dx,
                edge - height * .55 + sin(heart.age * 5) * 3,
              );
              final gap = (heart.at.dx - (fromRight ? width : 0)) * dir;
              if (!started && gap > size * 1.2) {
                started = true;
                visitor.running = hasRun;
                visitor.stride.walkTo(
                  Offset(catchAt, 0),
                  faceCamera: false,
                  pace: pace,
                );
              }
              return started &&
                  left <= 0 &&
                  visitor.stride.phase == StridePhase.idle;
            };
          },
          () =>
              visitor.running &&
                  visitor.motionArt.containsKey(ChibiMotion.trip) &&
                  _random.nextInt(4) == 0
              ? _gesture(visitor, ChibiMotion.trip, .62)
              : _hop(visitor, 7),
          () => _call(() {
            visitor.running = false;
            heart.age = heart.life;
            show.fx.add(_Fx('pop', heart.at, life: .6));
          }),
          () => _gesture(visitor, ChibiMotion.catchHeart, .65),
          () => _turn(visitor, 0),
          () => _wait(.9),
          () =>
              _walk(visitor, fromRight ? offLeft : offRight, faceCamera: false),
        ]);
      default:
        return null;
    }
    return show;
  }

  /// Obstacles in stage coordinates along the walking lane.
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
            ..sink = height
            ..peekOffset = height - room;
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
            ..danglingAllowed = probe.clear(
              Rect.fromLTRB(
                seat - size * .35,
                edge,
                seat + size * .35,
                edge + height * .17,
              ),
              step: 5,
            )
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
          bool drawnClimb() => visitor.motionArt.containsKey(ChibiMotion.climb);
          show.beats.addAll([
            // Climbs up from behind the card.
            () => _call(() {
              if (drawnClimb()) {
                visitor.scriptedGesture = ChibiMotion.climb;
                visitor.gestureFrame = 0;
              }
            }),
            () => _sink(
              visitor,
              height * (drawnClimb() ? .55 : .45),
              .3,
              Curves.easeOut,
            ),
            () => _call(() => visitor.gestureFrame = 1),
            () => _wait(.15),
            () => _call(() {
              visitor.gestureFrame = 2;
              visitor.behind = drawnClimb();
            }),
            () => _sink(visitor, 0, .32, Curves.easeOutBack),
            () => _call(() {
              visitor.gestureFrame = 3;
              visitor.behind = false;
            }),
            () => _wait(drawnClimb() ? .13 : 0),
            () => _call(() => visitor.scriptedGesture = null),
            if (seat != start) () => _walk(visitor, seat),
            () => _call(sit),
            if (moment == ChibiMoment.nap) ...[
              () => _gesture(visitor, ChibiMotion.sitKnees, .55),
              () => _gesture(
                visitor,
                ChibiMotion.stretchYawn,
                1.4,
                fallback: 1.4,
              ),
              () => _call(() => visitor.asleep = true),
              () => _nap(show, visitor),
              () => _call(() => visitor.asleep = false),
              () => _hop(visitor, 8),
            ] else
              () => _wait(5 + _random.nextDouble() * 3),
            () => _call(stand),
            () => _walk(visitor, rightEnd, faceCamera: false),
            () => _turn(visitor, 0),
            () => _call(() => visitor.behind = true),
            () => _ledgeDescent(visitor),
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
    final tiptoeing =
        actor.travelMotion == ChibiMotion.tiptoe &&
        actor.motionArt.containsKey(ChibiMotion.tiptoe);
    actor.stride.walkTo(
      Offset(x, actor.stride.position.dy),
      faceCamera: faceCamera,
      pace: tiptoeing ? .76 : 1,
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

  _Beat _gesture(
    _Actor actor,
    ChibiMotion motion,
    double seconds, {
    double fallback = 0,
  }) {
    final frames = actor.motionArt[motion];
    if (frames == null) return _wait(fallback);
    var time = 0.0;
    actor.scriptedGesture = motion;
    actor.gestureFrame = 0;
    return (dt) {
      time += dt;
      if (time >= seconds) {
        actor.scriptedGesture = null;
        return true;
      }
      actor.gestureFrame = (time / seconds * frames.length).floor();
      return false;
    };
  }

  _Beat _call(VoidCallback action) {
    action();
    return (dt) => true;
  }

  /// A small hop on the spot: a crouch, up, and a landing squash.
  _Beat _hop(_Actor actor, double height) {
    if (actor.motionArt.containsKey(ChibiMotion.jump)) {
      return _gesture(
        actor,
        ChibiMotion.jump,
        ChibiFrameClock.seconds(ChibiMotion.jump.frameCount),
      );
    }
    var t = 0.0;
    final frames = actor.motionArt[ChibiMotion.jumpLand];
    if (frames != null) {
      actor.scriptedGesture = ChibiMotion.jumpLand;
      actor.gestureFrame = 0;
    }
    return (dt) {
      t = min(1, t + dt / .42);
      actor.jump = t < .15 ? 0 : sin(pi * (t - .15) / .85) * height;
      if (frames != null) {
        actor.gestureFrame = (t * frames.length).floor().clamp(
          0,
          frames.length - 1,
        );
        if (t == 1) actor.scriptedGesture = null;
      }
      return t >= 1;
    };
  }

  _Beat _tabEntrance(_Actor actor) {
    final peek = actor.stride.yaw < 0
        ? ChibiMotion.tabPeekLeft
        : ChibiMotion.tabPeekRight;
    final frames = actor.motionArt[peek];
    if (frames == null) return _sink(actor, 0, .35, Curves.easeOutBack);
    var elapsed = 0.0;
    actor.scriptedGesture = peek;
    actor.gestureFrame = 0;
    _Beat? rise;
    return (dt) {
      if (rise != null) return rise!(dt);
      elapsed += dt;
      if (elapsed < .36) {
        actor.gestureFrame = (elapsed / .36 * frames.length).floor();
        return false;
      }
      actor.scriptedGesture = null;
      actor.sink = actor.height * .44;
      rise = _sink(actor, 0, .22, Curves.easeOutCubic);
      return false;
    };
  }

  _Beat _ledgeDescent(_Actor actor) {
    final hang = actor.motionArt[ChibiMotion.hang];
    final slide = actor.motionArt[ChibiMotion.slide];
    if (hang == null || slide == null) {
      return _sink(actor, actor.height, .35, Curves.easeInBack);
    }
    const grip = .65;
    var time = 0.0;
    return (dt) {
      time += dt;
      if (time < .20) {
        actor.sink = actor.height * grip * Curves.easeOut.transform(time / .20);
      } else if (time < .48) {
        actor.sink = actor.height * grip;
        actor.scriptedGesture = ChibiMotion.hang;
        actor.gestureFrame = time < .34 ? 0 : 1;
      } else if (time < .75) {
        final progress = (time - .48) / .27;
        actor.sink = actor.height * (grip + (1 - grip) * progress);
        actor.scriptedGesture = ChibiMotion.slide;
        actor.gestureFrame = (progress * slide.length).floor();
      } else {
        actor.sink = actor.height;
        actor.scriptedGesture = null;
        return true;
      }
      return false;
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
    final dt = ((elapsed - _last).inMicroseconds / 1e6).clamp(0.0, .05);
    _last = elapsed;
    final rect = show.perch.rectIn(box);
    if (rect == null) {
      _end();
      return;
    }
    show.edgeY = rect.top;
    if (show.pairClock case final time?) show.pairClock = time + dt;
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
      final near = probe.lane(show.edgeY, start, to, first.height);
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
      final top = show.edgeY + actor.paintSink - actor.height;
      final bottom = actor.behind
          ? show.edgeY - 4
          : show.edgeY + actor.paintSink - 2;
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
      ..pairClock = null
      ..current = null
      ..beats.clear();
    for (final actor in show.actors) {
      actor
        ..seated = false
        ..asleep = false
        ..scriptedGesture = null
        ..travelMotion = null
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
    final show = _show;
    if (show == null) return;
    _show = null;
    show.releaseArt();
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
    _poses.clear();
    final show = _show;
    _show = null;
    if (show != null) {
      show.releaseArt();
    }
    if (ChibiTraffic.busy.value == this) {
      ChibiTraffic.busy.value = null;
      ChibiTraffic.hostOut.value = false;
    }
    _frame.dispose();
    _painter.disposeArt();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: ExcludeSemantics(
      child: RepaintBoundary(
        child: SizedBox.expand(child: CustomPaint(painter: _painter)),
      ),
    ),
  );
}

/// The ticker marks this boundary for paint without rebuilding or laying out
/// the stage, its sprites, or the page beneath it.
class _StagePainter extends CustomPainter {
  _StagePainter(this.current, Listenable frame) : super(repaint: frame);
  final _Show? Function() current;
  final _spritePaint = Paint()..filterQuality = FilterQuality.medium;
  final _turn = Matrix4.identity();
  final _fxPaint = Paint();
  final _outlinePaint = Paint()..style = PaintingStyle.stroke;
  static final _heartPath = Path()
    ..moveTo(0, .9)
    ..cubicTo(-1.4, -.1, -.7, -1.1, 0, -.35)
    ..cubicTo(.7, -1.1, 1.4, -.1, 0, .9)
    ..close();
  static final _rays = [
    for (var i = 0; i < 6; i++) Offset.fromDirection(i * pi / 3),
  ];
  _PoseImage? _sleepGlyph;
  int? _sleepDecode;

  void prepareSleepGlyph(int decode) {
    if (_sleepDecode == decode) return;
    final text = TextPainter(
      text: const TextSpan(
        text: 'z',
        style: TextStyle(
          fontFamily: KeoBong.display,
          fontWeight: FontWeight.w800,
          fontSize: 16,
          color: KeoBong.line,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final ratio = max(1.0, decode / 40);
    final width = (text.width * ratio).ceil();
    final height = (text.height * ratio).ceil();
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)..scale(ratio);
    text.paint(canvas, Offset.zero);
    text.dispose();
    final picture = recorder.endRecording();
    try {
      final image = picture.toImageSync(width, height);
      disposeArt();
      _sleepGlyph = (
        image: image,
        bounds: Rect.fromLTWH(0, 0, width / ratio, height / ratio),
        source: Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
      );
      _sleepDecode = decode;
    } finally {
      picture.dispose();
    }
  }

  void disposeArt() {
    _sleepGlyph?.image.dispose();
    _sleepGlyph = null;
    _sleepDecode = null;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final show = current();
    if (show == null) return;
    if (!_pair(canvas, show)) {
      for (final actor in show.actors) {
        _actor(canvas, show, actor);
      }
    }
    _paintFx(canvas, show.fx, show.heartArt);
  }

  bool _pair(Canvas canvas, _Show show) {
    final clock = show.pairClock;
    if (clock == null || show.pair.isEmpty) return false;
    final hands = show.pair[ChibiPairMotion.holdHands];
    final hug = show.pair[ChibiPairMotion.hugFront];
    final holding = clock < .32 && hands != null;
    final frames = holding ? hands : hug;
    if (frames == null) return false;
    final age = holding || hands == null ? clock : clock - .32;
    final index = (age * 7).floor().clamp(0, frames.length - 1);
    final image = frames[index];
    final a = show.actors.first, b = show.actors.last;
    final x = (a.x + b.x) / 2;
    final bottom =
        show.edgeY + (a.sink + b.sink - a.jump - b.jump) / 2 - a.height * .014;
    final width = a.size * 1.5;
    final rect = Rect.fromLTWH(-width / 2, bottom - a.height, width, a.height);
    final mirror = a.x < b.x ? a.chibi.longHair : b.chibi.longHair;
    canvas.save();
    canvas.clipRect(Rect.fromLTRB(x - width, rect.top, x + width, show.edgeY));
    for (final hidden in show.hidden) {
      canvas.clipRect(hidden, clipOp: ui.ClipOp.difference);
    }
    canvas.translate(x, 0);
    if (mirror) canvas.scale(-1, 1);
    _drawPose(canvas, (
      image: image,
      bounds: rect,
      source: Rect.fromLTWH(
        0,
        0,
        image.width.toDouble(),
        image.height.toDouble(),
      ),
    ), 1);
    canvas.restore();
    return true;
  }

  void _actor(Canvas canvas, _Show show, _Actor actor) {
    final drawing = actor.drawing;
    final gait = actor.gait;
    final frame = gait.walkFrame;
    final gesture = actor.gesture;
    final gestures = actor.motionArt[gesture];
    final painted = gesture == ChibiMotion.jump
        ? (ChibiMotion.jump, actor.gestureFrame, false)
        : gestures == null && !actor.running
        ? gait.paintedPose
        : null;
    final paintedFrames = painted == null ? null : actor.motionArt[painted.$1];
    final settle = gait.settleProgress;
    final braking =
        actor.running &&
        settle != null &&
        actor.motionArt.containsKey(ChibiMotion.brake);
    final travel = braking
        ? ChibiMotion.brake
        : actor.running
        ? ChibiMotion.run
        : actor.motionArt.containsKey(actor.travelMotion)
        ? actor.travelMotion!
        : ChibiMotion.walk;
    final profileFrames = actor.motionArt[travel];
    final art = gestures == null
        ? actor.art[drawing]
        : gestures[actor.scriptedGesture == null
              ? (actor.clock * 3).floor() % gestures.length
              : actor.gestureFrame];
    if (art == null) return;
    final profile =
        frame != null && drawing.$1 == ChibiPose.none && profileFrames != null
        ? profileFrames[braking ? (settle < .55 ? 0 : 1) : travel.step(frame)]
        : null;
    final blend = profile == null
        ? 0.0
        : braking
        ? 1.0
        : gait.walkBlend;
    final width = actor.size, height = actor.height;
    final left = actor.x - width / 2;
    final isPeeking = gestures != null && gesture == ChibiMotion.peek;
    final tabPeek = gestures != null && gesture?.tabPeek == true;
    final top =
        show.edgeY +
        (tabPeek ? 0 : actor.paintSink) -
        height -
        (isPeeking ? actor.peekOffset : 0);
    canvas.save();
    if (actor.behind) {
      final band = Rect.fromLTRB(
        left - width,
        isPeeking ? show.edgeY - height + actor.peekOffset : top - height,
        left + 2 * width,
        show.edgeY,
      );
      if (band.isEmpty) {
        canvas.restore();
        return;
      }
      canvas.clipRect(band);
      for (final rect in show.hidden) {
        if (rect.overlaps(band)) {
          canvas.clipRect(rect, clipOp: ui.ClipOp.difference);
        }
      }
    }
    if (painted != null && paintedFrames != null) {
      canvas.translate(actor.x, top);
      if (painted.$3) canvas.scale(-1, 1);
      canvas.translate(-width / 2, 0);
      _drawPose(canvas, paintedFrames[painted.$2], 1);
      canvas.restore();
      return;
    }
    canvas.translate(actor.x, top + height - gait.bob - actor.jump);
    canvas.rotate(gait.lean + (actor.asleep ? 0 : actor.sway));
    if (profile != null && blend > 0) {
      canvas.save();
      if (gait.yaw < 0) canvas.scale(-1, 1);
      canvas.scale(2 - gait.squash, gait.squash);
      canvas.translate(-width / 2, -height);
      // Travel, lift, lean and squash interpolate on every vsync between
      // drawings. Blend the small sprite into and out of the profile cycle.
      _drawPose(canvas, profile, blend);
      canvas.restore();
    }
    if (blend >= 1) {
      canvas.restore();
      return;
    }
    final directional =
        gestures != null &&
        (gesture == ChibiMotion.catchHeart || gesture == ChibiMotion.trip);
    final facing = tabPeek || gesture == ChibiMotion.jumpLand || directional
        ? 0.0
        : gait.yaw;
    ChibiFigure.setTurn(_turn, facing, width);
    canvas.transform(_turn.storage);
    if (directional && gait.yaw < 0) canvas.scale(-1, 1);
    canvas.scale(2 - gait.squash, gait.squash);
    canvas.translate(-width / 2, -height);

    if (blend == 0 &&
        gait.legSwing != 0 &&
        actor.chibi.costume == null &&
        const {ChibiPose.none, ChibiPose.wave}.contains(drawing.$1)) {
      final hip = height * ChibiFigure.hip;
      for (final leftLeg in const [true, false]) {
        final angle = leftLeg ? gait.legSwing : -gait.legSwing;
        final pivot = width * (leftLeg ? .42 : .58);
        canvas.save();
        canvas.translate(pivot, hip - (angle > 0 ? gait.lift * height : 0));
        canvas.rotate(angle);
        canvas.translate(-pivot, -hip);
        canvas.clipRect(
          Rect.fromLTRB(
            leftLeg ? -width : width / 2,
            hip - height * .015,
            leftLeg ? width / 2 : width * 2,
            height,
          ),
          doAntiAlias: false,
        );
        _drawPose(canvas, art, 1);
        canvas.restore();
      }
      canvas.clipRect(
        Rect.fromLTRB(-width, -height, width * 2, hip),
        doAntiAlias: false,
      );
    }
    _drawPose(canvas, art, 1 - blend);
    canvas.restore();
  }

  void _drawPose(Canvas canvas, _PoseImage pose, double opacity) {
    _spritePaint.color = const Color(0xffffffff).withValues(alpha: opacity);
    canvas.drawImageRect(pose.image, pose.source, pose.bounds, _spritePaint);
  }

  void _paintFx(Canvas canvas, List<_Fx> fx, ui.Image? heart) {
    for (final f in fx) {
      final t = (f.age / f.life).clamp(0.0, 1.0);
      final fade = f.life > 50 ? 1.0 : (1 - t);
      switch (f.kind) {
        case 'heart':
          final s = 9.0 * (f.life > 50 ? 1.0 : (.6 + .6 * min(1.0, t * 4)));
          if (heart == null) {
            _heart(canvas, f.at, s, KeoBong.heart.withValues(alpha: fade));
          } else {
            final side = s * 2.6;
            _drawPose(canvas, (
              image: heart,
              bounds: Rect.fromCenter(center: f.at, width: side, height: side),
              source: Rect.fromLTWH(
                0,
                0,
                heart.width.toDouble(),
                heart.height.toDouble(),
              ),
            ), fade);
          }
        case 'pop':
          _fxPaint
            ..color = KeoBong.sparkle.withValues(alpha: fade)
            ..strokeWidth = 2
            ..strokeCap = StrokeCap.round;
          final r1 = 4 + 10 * t, r2 = 7 + 14 * t;
          for (final ray in _rays) {
            canvas.drawLine(f.at + ray * r1, f.at + ray * r2, _fxPaint);
          }
        case 'z':
          final glyph = _sleepGlyph;
          if (glyph == null) break;
          final size = (11 + 5 * t) / 16;
          canvas.save();
          canvas.translate(f.at.dx + 4 * sin(t * pi * 2), f.at.dy);
          canvas.scale(size);
          _drawPose(canvas, glyph, .75 * fade);
          canvas.restore();
      }
    }
  }

  void _heart(Canvas canvas, Offset c, double s, Color color) {
    _fxPaint.color = color;
    _outlinePaint
      ..strokeWidth = 1.4 / s
      ..color = KeoBong.line.withValues(alpha: color.a);
    canvas
      ..save()
      ..translate(c.dx, c.dy)
      ..scale(s)
      ..drawPath(_heartPath, _fxPaint)
      ..drawPath(_heartPath, _outlinePaint)
      ..restore();
  }

  @override
  bool shouldRepaint(_StagePainter old) => old != this;
}
