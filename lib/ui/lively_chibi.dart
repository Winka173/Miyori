import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../core/domain.dart' show Json;
import 'haptics.dart';
import 'keobong.dart';
import 'painted.dart';
import 'puppet.dart';
import 'wardrobe.dart' show ChibiAnchor;

/// Chibis doze off after [after] without a touch anywhere on screen: eyes
/// close, a "z" floats up every 6 s and their breathing stops, so a screen
/// nobody is touching stops redrawing at display rate. Any touch wakes them
/// in place. Watching starts with the first [LivelyChibi] when
/// [KeoBong.loops] is on (never under `flutter test`; tests set [dozing]).
abstract final class ChibiDoze {
  static const after = Duration(seconds: 40);
  static final dozing = ValueNotifier<bool>(false);

  /// Where the screen was touched last, for eyes to follow.
  static final touched = ValueNotifier<Offset?>(null);
  static Timer? _timer;
  static bool _listening = false;

  static void watch() {
    if (!_listening) {
      _listening = true;
      GestureBinding.instance.pointerRouter.addGlobalRoute((event) {
        if (event is! PointerDownEvent) return;
        touched.value = event.position;
        poke();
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

/// A fixed centre keeps arrival and departure in the same layout slot.
class ChibiArrival extends StatelessWidget {
  const ChibiArrival({super.key, required this.progress, required this.child});
  final double progress;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    if (KeoBong.still(context)) return child;
    final p = Curves.easeOut.transform(progress);
    return Opacity(
      opacity: p,
      child: Transform.scale(scale: .94 + .06 * p, child: child),
    );
  }
}

/// The two of them in one picture. Every so often they look at each other,
/// put their heads together or one catches the other looking, and when one
/// is touched or dressed the other one notices.
class ChibiCouple extends StatefulWidget {
  const ChibiCouple({super.key, required this.child});
  final Widget child;

  static _ChibiCoupleState? _of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_CoupleScope>()?.couple;

  /// Counts the happy things that happen beside the two, for a picture that
  /// shows both of them.
  static ValueNotifier<int>? joyOf(BuildContext context) => _of(context)?._joy;

  /// Something at [global] is lovely (Mochi is petted): both turn to it.
  static void delight(BuildContext context, Offset global) => context
      .getInheritedWidgetOfExactType<_CoupleScope>()
      ?.couple
      ._delight(global);

  @override
  State<ChibiCouple> createState() => _ChibiCoupleState();
}

class _CoupleScope extends InheritedWidget {
  const _CoupleScope({required this.couple, required super.child});
  final _ChibiCoupleState couple;
  @override
  bool updateShouldNotify(_CoupleScope old) => old.couple != couple;
}

class _ChibiCoupleState extends State<ChibiCouple> {
  final _members = <_LivelyChibiState>[];
  final _random = Random();
  final _joy = ValueNotifier(0);
  Timer? _beat;
  int _turn = 0;

  @override
  void initState() {
    super.initState();
    if (KeoBong.loops) _next(const Duration(milliseconds: 1800));
  }

  void _next(Duration after) {
    _beat = Timer(after, () {
      if (!mounted) return;
      play();
      _next(Duration(milliseconds: 4200 + _random.nextInt(2600)));
    });
  }

  /// One shared moment.
  void play() {
    final two = [
      for (final m in _members)
        if (m._free) m,
    ];
    if (two.length != 2) return;
    final (a, b) = (two[0], two[1]);
    final toB = a._sideOf(b._centre);
    if (toB == 0) return;
    switch (_turn++ % 4) {
      case 0:
        // Heads together.
        a._meet(toB, heart: true);
        b._meet(-toB);
      case 1:
        // One looks over, the other feels it and looks back.
        a._look(toB, hold: 2100, nod: .1);
        b._later(620, () => b._meet(-toB, hold: 1300, heart: true));
      case 2:
        // A wave, and one back. Busts and costumes nod and smile instead.
        a._greet(toB);
        b._later(700, () => b._greet(-toB));
      default:
        b._look(-toB, hold: 2100, nod: .1);
        a._later(620, () => a._meet(toB, hold: 1300, heart: true));
    }
  }

  /// [who] was touched or got new clothes: the other one turns to see.
  void _notice(_LivelyChibiState who, {bool admire = false}) {
    for (final other in _members) {
      if (other == who || !other._free) continue;
      final side = other._sideOf(who._centre);
      if (side == 0) continue;
      other._later(
        admire ? 160 : 240,
        () => other._meet(side, hold: admire ? 1700 : 1100, heart: admire),
      );
    }
  }

  void _delight(Offset global) {
    _joy.value++;
    for (final (i, one) in _members.indexed) {
      if (!one._free) continue;
      final side = one._sideOf(global);
      one._later(140 + 160 * i, () {
        one._meet(side, hold: 2100, heart: true, lean: .09);
        one._aim(nod: .7);
        one._bounce(.8);
      });
    }
  }

  @override
  void dispose() {
    _beat?.cancel();
    _joy.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      _CoupleScope(couple: this, child: widget.child);
}

/// A painted chibi that is there with you: it breathes, blinks, looks about,
/// follows a finger, enjoys being petted and changes clothes in a cloud. The
/// painting bends on a mesh ([Puppet]); its feet never leave their place.
class LivelyChibi extends StatefulWidget {
  /// Drive the same ambient timers at their minimum intervals in frame tests.
  static bool debugPlayIdle = false;
  const LivelyChibi(
    this.chibi, {
    super.key,
    this.delay = Duration.zero,
    this.acts = true,
    this.boop = 0,
    this.onTap,
  });
  final Chibi chibi;
  final Duration delay;
  final bool acts;
  final int boop;
  final VoidCallback? onTap;
  @override
  State<LivelyChibi> createState() => _LivelyChibiState();
}

class _LivelyChibiState extends State<LivelyChibi>
    with TickerProviderStateMixin {
  late final _puff = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );
  late final _arrival = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 240),
  );
  late final _cloud = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 980),
  )..addListener(_dressing);
  late final AnimationController _wipe = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 680),
  )..addListener(() => _driver.wipe = _wipe.value);
  late final Ticker _ticker = createTicker(_tick);

  final _driver = PuppetDriver();
  final _tilt = PuppetSpring(stiffness: 70, damping: 12);
  final _turn = PuppetSpring(stiffness: 85, damping: 15);
  final _nod = PuppetSpring(stiffness: 85, damping: 14);
  final _lean = PuppetSpring(stiffness: 50, damping: 10);
  final _squash = PuppetSpring(stiffness: 380, damping: 15);
  final _trail = PuppetSpring(stiffness: 46, damping: 6);
  late final _springs = [_tilt, _turn, _nod, _lean, _squash, _trail];

  final _random = Random();
  final _pending = <Timer>{};
  Timer? _blinkTimer, _idleTimer, _emotionTimer, _restTimer, _actTimer;
  _ChibiCoupleState? _couple;

  // What is worn now. New clothes are decoded first, then run up the figure.
  late Json _config = _base.config;
  late bool _long = _base.longHair;
  late ChibiMood _mood = _base.mood;
  ChibiMood? _face;
  ChibiPose? _act;
  int _step = 0, _idle = 0, _taps = 0, _change = 0;
  bool _closed = false, _changed = true;
  bool _running = false, _dozing = false;
  bool? _enabled;
  Duration? _last;
  double _clock = 0, _rub = 0;
  _PuffKind _kind = _PuffKind.heart;
  int _drift = 0;

  Chibi get _base => widget.chibi;
  bool get _stand =>
      _base.full && (_base.pose == ChibiPose.none || _base.costume != null);
  bool get _canBlink =>
      _stand ||
      (!_base.full && const {ChibiMood.smile, ChibiMood.happy}.contains(_mood));

  /// Whether the painting shown now has open eyes to shut.
  bool get _eyesOpen => _base.full || (_face ?? _mood) == ChibiMood.smile;
  bool get _breathes =>
      _running && !_dozing && !MiyoriFeedback.effectsLight(context);

  /// The smaller a chibi is shown, the wider it moves, or nobody sees it.
  double get _life => (130 / _base.size).clamp(.7, 1.5);

  /// Ready for a shared moment.
  bool get _free =>
      mounted &&
      _enabled == true &&
      !_dozing &&
      widget.acts &&
      _act == null &&
      _changed &&
      !_cloud.isAnimating;

  _PuffKind? get _emotion => _dozing
      ? _PuffKind.zzz
      : switch (_mood) {
          ChibiMood.love => _PuffKind.heart,
          ChibiMood.happy => _PuffKind.sparkle,
          ChibiMood.sleep => _PuffKind.zzz,
          _ => null,
        };

  @override
  void initState() {
    super.initState();
    ChibiDoze.dozing.addListener(_rest);
    ChibiDoze.touched.addListener(_follow);
    _dozing = ChibiDoze.dozing.value;
    _clock = widget.delay.inMilliseconds / 1000;
    if (KeoBong.loops) ChibiDoze.watch();
  }

  void _rest() {
    setState(() {
      _dozing = ChibiDoze.dozing.value;
      _schedule();
      if (_dozing) {
        // The head sinks a little.
        _nod.target = .8;
        _tilt.target = .07;
        _wake();
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final couple = ChibiCouple._of(context);
    if (_couple != couple) {
      _couple?._members.remove(this);
      _couple = couple?.._members.add(this);
    }
    final enabled =
        !KeoBong.still(context) && TickerMode.valuesOf(context).enabled;
    if (_enabled == enabled) return;
    if (_enabled == null && enabled) {
      _arrival.forward();
    } else {
      _arrival.value = 1;
    }
    _enabled = enabled;
    _running = enabled && (KeoBong.loops || LivelyChibi.debugPlayIdle);
    _schedule();
  }

  @override
  void didUpdateWidget(LivelyChibi old) {
    super.didUpdateWidget(old);
    final mood = _mood, config = _config, long = _long;
    if (old.chibi.mood != _base.mood ||
        old.chibi.pose != _base.pose ||
        old.chibi.full != _base.full ||
        old.acts != widget.acts ||
        old.chibi.size != _base.size) {
      _schedule();
    }
    if (old.chibi.pose != _base.pose || old.chibi.full != _base.full) {
      _bounce(1.5);
      if (_twoStep) _play();
    }
    if (mood != _base.mood) {
      _mood = mood;
      _feel();
    }
    if (!mapEquals(config, _base.config) || long != _base.longHair) {
      _config = config;
      _long = long;
      _dress();
    }
    if (old.boop != widget.boop) _react();
  }

  // ---- clothes -----------------------------------------------------------

  static const _paint = {'skin', 'clothes', 'pattern', 'patternInk'};

  void _dress() {
    final bare = _enabled != true || _arrival.value < 1;
    if (bare) {
      _config = _base.config;
      _long = _base.longHair;
      return;
    }
    final moved = {
      ..._config.keys,
      ..._base.config.keys,
    }.where((k) => _config[k] != _base.config[k]).toSet();
    final paintOnly = _long == _base.longHair && moved.every(_paint.contains);
    if (paintOnly) {
      // Another skin tone or cloth colour runs up the figure.
      _driver.keep();
      _config = _base.config;
      _wipe.forward(from: 0);
      _show(_PuffKind.sparkle);
      _look(0, nod: .7, hold: 700);
      _couple?._notice(this, admire: true);
      return;
    }
    // Another shape: a small dip, then the new one runs up the figure too.
    // The old one stays until the new one is decoded.
    _changed = false;
    final change = ++_change;
    void go() {
      if (!mounted || _changed || change != _change) return;
      _cloud.forward(from: _cloud.isAnimating ? min(_cloud.value, .1) : 0);
    }

    final late = _later(1200, go);
    unawaited(
      _precache([_wear(_base)]).then((_) {
        if (!late.isActive) return;
        late.cancel();
        _pending.remove(late);
        go();
      }),
    );
    _act = null;
    _squash.target = .09;
    _aim(tilt: 0, turn: 0, nod: .8);
  }

  void _dressing() {
    if (_changed || _cloud.value < .12) return;
    _changed = true;
    _driver.keep(shape: true);
    setState(() {
      _config = _base.config;
      _long = _base.longHair;
    });
    _wipe.forward(from: 0);
    _squash
      ..target = 0
      ..speed = -2.6;
    MiyoriFeedback.light(context);
    _couple?._notice(this, admire: true);
    // Looks down at the new clothes, then up again, pleased.
    _look(0, nod: .8, hold: 800);
    _later(760, () {
      _bounce(1);
      _meet(_taps.isEven ? 1 : -1, hold: 1000, lean: 0);
    });
  }

  // ---- faces -------------------------------------------------------------

  /// A new mood opens its eyes after a blink.
  void _feel() {
    if (_enabled != true || _base.full) {
      _mood = _base.mood;
      return;
    }
    _face = ChibiMood.sleep;
    _later(95, () {
      setState(() {
        _mood = _base.mood;
        _face = null;
      });
      _bounce(.8);
    });
  }

  void _smile(int hold, [ChibiMood mood = ChibiMood.happy]) {
    // Only a calm face lights up; sulking or crying is left alone.
    if (_base.full) {
      if (!_stand) return;
      setState(() => _closed = true);
      _later(hold, () => setState(() => _closed = false));
    } else if (const {ChibiMood.smile, ChibiMood.wink}.contains(_mood)) {
      setState(() => _face = mood);
      _later(hold, () => setState(() => _face = null));
    }
  }

  /// Nobody laughs all day: between laughs a happy face looks at you.
  void _calm() {
    final calm = switch (_mood) {
      ChibiMood.happy => ChibiMood.smile,
      ChibiMood.love => ChibiMood.happy,
      _ => null,
    };
    if (_base.full || calm == null || _face != null) return;
    setState(() => _face = ChibiMood.sleep);
    _later(95, () => setState(() => _face = calm));
    _later(2600, () {
      setState(() => _face = null);
      _bounce(.7);
    });
  }

  // ---- moving ------------------------------------------------------------

  void _aim({double? tilt, double? turn, double? nod, double? lean}) {
    _tilt.target = tilt ?? _tilt.target;
    _turn.target = turn ?? _turn.target;
    _nod.target = nod ?? _nod.target;
    _lean.target = lean ?? _lean.target;
    _wake();
  }

  /// Back to looking straight ahead after [hold] ms.
  void _release(int hold) {
    _restTimer?.cancel();
    _restTimer = Timer(Duration(milliseconds: hold), () {
      if (mounted) _aim(tilt: 0, turn: 0, nod: 0, lean: 0);
    });
  }

  void _look(
    double side, {
    double nod = 0,
    double tilt = 0,
    required int hold,
  }) {
    if (_enabled != true) return;
    _aim(turn: side * 1.0, nod: nod, tilt: tilt, lean: 0);
    _release(hold);
  }

  /// Turns to the partner on [side], leans in and smiles.
  void _meet(
    double side, {
    int hold = 1700,
    bool heart = false,
    double lean = .07,
  }) {
    if (_enabled != true) return;
    _aim(turn: side * .95, tilt: side * .18, nod: .15, lean: side * lean);
    _later(240, () {
      _smile(hold - 420);
      if (heart) _show(_PuffKind.heart, drift: side.sign.toInt());
    });
    _release(hold);
  }

  void _greet(double side) {
    if (!_free) return;
    _aim(turn: side * .6, tilt: side * .14, nod: 0, lean: 0);
    _perform(ChibiPose.wave, 1300);
    _bounce(.6);
    _release(1400);
  }

  void _bounce(double strength) {
    if (_enabled != true) return;
    _squash.speed += 2.2 * strength;
    _wake();
  }

  Offset? get _centre {
    final box = context.findRenderObject();
    return box is RenderBox && box.hasSize
        ? box.localToGlobal(box.size.center(Offset.zero))
        : null;
  }

  /// -1 or 1: where [other] is, as this chibi sees it.
  double _sideOf(Offset? other) {
    final a = context.findRenderObject(), own = _centre;
    if (a == null || own == null || other == null) return 0;
    final dx = other.dx - own.dx;
    // A mirrored chibi sees left as right.
    final mirror = a.getTransformTo(null).entry(0, 0).sign;
    return dx.abs() < 4 ? 0 : dx.sign * mirror;
  }

  /// Eyes follow a finger that lands somewhere else on the screen.
  void _follow() {
    final at = ChibiDoze.touched.value;
    if (at == null || !_free || !_running) return;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize || !box.attached) return;
    final local = box.globalToLocal(at);
    if ((Offset.zero & box.size).contains(local)) return;
    final to = local - box.size.center(Offset.zero);
    final reach = box.size.width * 2;
    _later(
      90,
      () => _look(
        (to.dx / reach).clamp(-1.0, 1.0),
        nod: (to.dy / reach).clamp(-1.0, 1.0),
        hold: 1100,
      ),
    );
  }

  void _wake() {
    if (_enabled == true && !_ticker.isActive) {
      _last = null;
      _ticker.start();
    }
  }

  void _tick(Duration now) {
    final dt = _last == null
        ? 0.0
        : ((now - _last!).inMicroseconds / 1e6).clamp(0.0, .05);
    _last = now;
    _trail.target = _tilt.value * 2.4 + _turn.value * .5 + _lean.value * 8;
    for (var i = 0; i < 4; i++) {
      for (final spring in _springs) {
        spring.step(dt / 4);
      }
    }
    final breathes = _breathes;
    final pose = _driver.pose;
    if (breathes) _clock += dt;
    // In quicker than out, like somebody at ease.
    final p = pow((_clock / 3.3) % 1, .82).toDouble();
    final target = breathes ? (1 - cos(2 * pi * p)) / 2 : 0.0;
    pose
      ..breath = breathes
          ? target
          : pose.breath * (1 - (dt * 4).clamp(0.0, 1.0))
      ..tilt = _tilt.value + (breathes ? .028 * _life * sin(_clock * 1.3) : 0)
      ..turn = _turn.value
      ..nod = _nod.value
      ..lean =
          _lean.value +
          (breathes ? (_base.full ? .02 : .006) * _life * sin(_clock * .95) : 0)
      ..squash = _squash.value.clamp(-.14, .16)
      ..sway = (_trail.value - _trail.target).clamp(-1.2, 1.2);
    final busy =
        breathes ||
        _wipe.isAnimating ||
        pose.breath > .01 ||
        _springs.any((s) => !s.rests);
    if (!busy) {
      for (final spring in _springs) {
        spring.settle();
      }
      pose
        ..breath = 0
        ..sway = 0;
      _ticker.stop();
    }
    _driver.tick();
  }

  // ---- idling ------------------------------------------------------------

  Timer _later(int ms, VoidCallback run) {
    late final Timer timer;
    timer = Timer(Duration(milliseconds: ms), () {
      _pending.remove(timer);
      if (mounted) run();
    });
    _pending.add(timer);
    return timer;
  }

  void _clear() {
    _blinkTimer?.cancel();
    _idleTimer?.cancel();
    _emotionTimer?.cancel();
    _actTimer?.cancel();
    _restTimer?.cancel();
    for (final timer in _pending) {
      timer.cancel();
    }
    _pending.clear();
  }

  void _schedule() {
    _clear();
    _closed = false;
    _face = null;
    _act = null;
    _step = 0;
    _mood = _base.mood;
    // A cancelled change of clothes still ends in the new ones.
    _changed = true;
    _config = _base.config;
    _long = _base.longHair;
    _cloud.reset();
    _puff.reset();
    _wipe.value = 1;
    _driver.wipe = 1;
    if (_enabled != true) {
      for (final spring in _springs) {
        spring
          ..target = 0
          ..settle();
      }
      return;
    }
    _squash.target = 0;
    _aim(tilt: 0, turn: 0, nod: 0, lean: 0);
    if (!_running) return;
    if (!_dozing) {
      if (_canBlink) _nextBlink();
      if (widget.acts) _nextIdle();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_running || _dozing) return;
        final now = _wear(_base);
        _precache([
          if (_canBlink) now.copyWith(blink: true),
          if (!_base.full) ...[
            now.copyWith(mood: ChibiMood.sleep),
            now.copyWith(mood: ChibiMood.happy),
            now.copyWith(mood: ChibiMood.smile),
          ],
          if (_twoStep) now.copyWith(step: 1),
          if (_poses)
            for (final pose in const [ChibiPose.wave, ChibiPose.heart])
              for (final step in const [0, 1])
                now.copyWith(pose: pose, step: step),
        ]);
      });
    }
    final kind = _emotion;
    if (kind != null && (widget.acts || _dozing)) {
      _emotionTimer = Timer.periodic(
        const Duration(seconds: 6) + widget.delay,
        (_) {
          if (!_puff.isAnimating) _show(kind);
        },
      );
    }
  }

  /// A wave, a heart or a cheer that is painted twice plays both.
  bool get _twoStep =>
      _base.full &&
      _base.costume == null &&
      Chibi.twoSteps.contains(_base.pose);

  void _play() {
    if (!_running || _dozing) return;
    var beats = 0;
    _actTimer?.cancel();
    _actTimer = Timer.periodic(const Duration(milliseconds: 260), (timer) {
      beats++;
      if (beats >= 6) timer.cancel();
      setState(() => _step = beats % 2);
    });
  }

  /// The default clothes are also painted waving and holding a heart.
  bool get _poses =>
      _base.full && _base.pose == ChibiPose.none && _base.costume == null;

  Chibi _wear(Chibi chibi) =>
      chibi.copyWith(config: _base.config, longHair: _base.longHair);

  Future<void> _precache(List<Chibi> frames) {
    final width = Chibi.decodeWidth(context, _base.size);
    return Future.wait([
      for (final frame in frames)
        for (final path in frame.files())
          precacheImage(
            ResizeImage.resizeIfNeeded(width, null, AssetImage(path)),
            context,
            onError: (_, _) {},
          ),
    ]);
  }

  int _spread(int ms) => LivelyChibi.debugPlayIdle ? 0 : _random.nextInt(ms);

  void _nextBlink() {
    _blinkTimer = Timer(Duration(milliseconds: 2600 + _spread(2600)), () {
      if (_closed || !_eyesOpen || _act != null || !_changed) {
        return _nextBlink();
      }
      final twice = _spread(4) == 1;
      setState(() => _closed = true);
      _blinkTimer = Timer(const Duration(milliseconds: 120), () {
        setState(() => _closed = false);
        if (!twice) return _nextBlink();
        _blinkTimer = Timer(const Duration(milliseconds: 130), () {
          setState(() => _closed = true);
          _blinkTimer = Timer(const Duration(milliseconds: 110), () {
            setState(() => _closed = false);
            _nextBlink();
          });
        });
      });
    });
  }

  void _nextIdle() {
    _idleTimer = Timer(Duration(milliseconds: 2200 + _spread(2000)), () {
      if (_free && _restTimer?.isActive != true) {
        final side = _idle.isEven ? 1.0 : -1.0;
        if (_twoStep && _idle.isEven) _play();
        _calm();
        switch (_idle++ % 5) {
          case 0:
            _look(side * .9, hold: 1300);
          case 1:
            _look(side * .35, tilt: side * .17, hold: 1600);
            _later(350, () => _smile(1000));
          case 2:
            _look(side * .5, nod: -.9, hold: 1200);
          case 3 when _poses && _couple == null:
            _greet(side);
          default:
            _look(side * .8, tilt: -side * .09, nod: .4, hold: 1100);
        }
      }
      _nextIdle();
    });
  }

  // ---- touch -------------------------------------------------------------

  void _show(_PuffKind kind, {int drift = 0}) {
    _kind = kind;
    _drift = drift;
    _puff.forward(from: 0);
  }

  /// Three answers to a tap, one after the other.
  void _react([Offset? at]) {
    if (_enabled != true) return;
    _squash.speed += 3.4;
    _wake();
    _show(_PuffKind.heart);
    _couple?._notice(this);
    if (_cloud.isAnimating) return;
    final width = _base.size;
    final side = at == null || (at.dx - width / 2).abs() < width * .08
        ? (_taps.isEven ? 1.0 : -1.0)
        : (at.dx - width / 2).sign;
    final turn = _taps++ % 3;
    if (!widget.acts) return;
    switch (turn) {
      case 0:
        _aim(turn: side * .5, tilt: side * .15, nod: 0);
        _perform(ChibiPose.wave, 1350);
      case 1:
        // Nuzzles the finger.
        _aim(turn: side * .2, tilt: side * .25, nod: .4);
        _perform(ChibiPose.heart, 1500);
      default:
        // Shy: looks away, smiling.
        _aim(turn: -side * 1.1, tilt: -side * .13, nod: .9);
        _smile(1100);
    }
    _release(1300);
  }

  /// Holds a painted pose for a moment where there is one, else smiles.
  void _perform(ChibiPose pose, int hold) {
    if (!_poses || !_running) return _smile(hold - 250, ChibiMood.happy);
    _actTimer?.cancel();
    setState(() {
      _act = pose;
      _step = 0;
      _closed = false;
    });
    var beats = 0;
    _actTimer = Timer.periodic(const Duration(milliseconds: 260), (timer) {
      beats++;
      final over = beats * 260 >= hold;
      if (over) timer.cancel();
      setState(() {
        _step = beats % 2;
        if (over) _act = null;
      });
      if (over) _bounce(.5);
    });
  }

  void _stroke(PointerMoveEvent event) {
    if (_enabled != true || !widget.acts) return;
    final before = _rub;
    _rub += event.localDelta.distance;
    if (_rub < 26) return;
    if (before < 26) setState(() => _closed = _stand);
    final x = (event.localPosition.dx / _base.size - .5).clamp(-.6, .6);
    _aim(tilt: x * .5, turn: x * .9, nod: .35);
    if (_base.full == false && _mood == ChibiMood.smile && _face == null) {
      setState(() => _face = ChibiMood.happy);
    }
    if (before ~/ 110 != _rub ~/ 110 && !_puff.isAnimating) {
      MiyoriFeedback.selection(context);
      _show(_PuffKind.heart);
    }
  }

  void _strokeEnd(PointerEvent _) {
    if (_rub >= 26) {
      _later(500, () {
        setState(() {
          _closed = false;
          _face = null;
        });
      });
      _release(700);
    }
    _rub = 0;
  }

  @override
  void dispose() {
    ChibiDoze.dozing.removeListener(_rest);
    ChibiDoze.touched.removeListener(_follow);
    _couple?._members.remove(this);
    _clear();
    _ticker.dispose();
    _wipe.dispose();
    _cloud.dispose();
    _puff.dispose();
    _arrival.dispose();
    _driver.dispose();
    super.dispose();
  }

  Chibi get _actor {
    final resting = _dozing && !_base.full;
    final doll = _base.copyWith(
      config: _config,
      longHair: _long,
      mood: resting ? ChibiMood.sleep : _face ?? _mood,
      pose: _act,
      step: _step,
    );
    return doll.copyWith(
      blink: _act == null && (_closed || (_dozing && _stand)),
    );
  }

  PuppetRig _rig(Chibi actor) {
    final full = actor.full;
    final k = actor.size / (full ? 600 : 512);
    final a =
        ChibiAnchor.of(actor.sprite) ??
        ChibiAnchor(
          full
              ? const [300, 365, 384, 224, 60, 0, 478]
              : const [255, 270, 342, 200, 25, 0, 390],
        );
    return PuppetRig(
      size: Size(actor.size, full ? actor.size * 170 / 120 : actor.size),
      face: Offset(a.x, a.y) * k,
      faceWidth: a.w * k,
      chin: a.chin * k,
      full: full,
    );
  }

  Widget _dressLayer(CustomPainter Function() painter) => Positioned.fill(
    child: AnimatedBuilder(
      animation: _cloud,
      builder: (context, _) => _cloud.isAnimating
          ? IgnorePointer(child: CustomPaint(painter: painter()))
          : const SizedBox.shrink(),
    ),
  );

  Widget _animated() {
    final actor = _actor;
    return AnimatedBuilder(
      animation: _arrival,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.topCenter,
        children: [
          _dressLayer(
            () => DressCloudPainter(
              _cloud.value,
              _changed ? _wipe.value : 0,
              full: _base.full,
            ),
          ),
          Puppet(rig: _rig(actor), driver: _driver, child: actor),
          _dressLayer(() => _DressStarPainter(_changed ? _wipe.value : 0)),
          AnimatedBuilder(
            animation: _puff,
            builder: (context, _) => _puff.isAnimating
                ? _Puff(_puff.value, _base.size, _kind, _drift)
                : const SizedBox.shrink(),
          ),
        ],
      ),
      builder: (context, child) =>
          ChibiArrival(progress: _arrival.value, child: child!),
    );
  }

  @override
  Widget build(BuildContext context) {
    final still = KeoBong.still(context);
    return Listener(
      onPointerMove: still ? null : _stroke,
      onPointerUp: still ? null : _strokeEnd,
      onPointerCancel: still ? null : _strokeEnd,
      child: GestureDetector(
        onTapUp: (details) {
          if (_dozing) ChibiDoze.poke();
          MiyoriFeedback.light(context);
          _react(details.localPosition);
          widget.onTap?.call();
        },
        child: still ? _base : RepaintBoundary(child: _animated()),
      ),
    );
  }
}

/// Small painted clouds behind a change of clothes: they puff out at the feet
/// and climb beside the figure with the new clothes, never in front of it.
class DressCloudPainter extends CustomPainter {
  const DressCloudPainter(this.t, this.front, {required this.full});

  /// The whole change, and how far up the new clothes have come.
  final double t, front;
  final bool full;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    void cloud(int i, Offset at, double wide, double alpha) {
      if (alpha <= 0 || wide <= 0) return;
      Painted.draw(
        canvas,
        const ['cloud', 'puff', 'puff-2'][i % 3],
        at,
        wide,
        alpha: alpha.clamp(0.0, 1.0),
        angle: (i.isEven ? 1 : -1) * .1,
      );
    }

    final grow = Curves.easeOutBack.transform((t / .22).clamp(0.0, 1.0));
    final go = Curves.easeOut.transform(((t - .3) / .6).clamp(0.0, 1.0));
    for (var i = 0; i < 4; i++) {
      final side = i.isEven ? -1 : 1;
      final x = w * (.5 + side * ((i < 2 ? .24 : .4) + .2 * go));
      cloud(
        i,
        Offset(x, h - w * (i < 2 ? .1 : .05)),
        w * (i < 2 ? .44 : .32) * grow * (1 - .3 * go),
        1 - go,
      );
    }
    if (front <= 0 || front >= 1) return;
    final high = full ? h * .92 : h;
    for (var i = 0; i < 4; i++) {
      final up = front - (i < 2 ? 0 : .16);
      if (up <= 0) continue;
      final side = i.isEven ? -1 : 1;
      cloud(
        i + 1,
        Offset(w * (.5 + side * (.36 + .06 * sin(up * pi))), h - high * up),
        w * (i < 2 ? .3 : .2),
        sin(pi * front) * 1.4,
      );
    }
  }

  @override
  bool shouldRepaint(DressCloudPainter old) =>
      old.t != t || old.front != front || old.full != full;
}

/// Stars that fly off the figure when the new clothes are on.
class _DressStarPainter extends CustomPainter {
  const _DressStarPainter(this.front);
  final double front;

  @override
  void paint(Canvas canvas, Size size) {
    if (front <= 0 || front >= 1) return;
    const names = ['sparkle', 'heart', 'star', 'sparkle', 'blossom', 'star'];
    final w = size.width, h = size.height;
    for (var i = 0; i < 10; i++) {
      // Each leaves the outline as the new clothes pass it.
      final from = .08 + i * .075;
      final p = ((front - from) / .3).clamp(0.0, 1.0);
      if (p <= 0 || p >= 1) continue;
      final side = i.isEven ? -1 : 1;
      Painted.draw(
        canvas,
        names[i % names.length],
        Offset(
          w * (.5 + side * (.3 + .26 * Curves.easeOut.transform(p))),
          h * (1 - from) - w * .1 * p,
        ),
        w * (.12 + .03 * (i % 3)) * sin(pi * p),
        alpha: 1 - p * p,
        angle: p * side * 1.2,
      );
    }
  }

  @override
  bool shouldRepaint(_DressStarPainter old) => old.front != front;
}

enum _PuffKind { heart, sparkle, zzz }

/// Three small hearts, sparkles or z's rising out of the top of a chibi,
/// drifting toward the partner when they are meant for them.
class _Puff extends StatelessWidget {
  const _Puff(this.t, this.size, this.kind, this.drift);
  final double t, size;
  final _PuffKind kind;
  final int drift;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: SizedBox(
      width: size,
      height: size * .2,
      child: kind == _PuffKind.zzz
          ? _letters()
          : CustomPaint(painter: _PuffPainter(t, kind, drift)),
    ),
  );

  Widget _letters() => Stack(
    clipBehavior: Clip.none,
    children: [
      for (var i = 0; i < 3; i++)
        if (t > i * .14)
          Builder(
            builder: (context) {
              final p = ((t - i * .14) / (1 - i * .14)).clamp(0.0, 1.0);
              return Positioned(
                left: size * (.56 + .1 * i) + sin(p * pi + i) * size * .025,
                top: size * .05 - p * size * .26,
                child: Opacity(
                  opacity: p < .7 ? 1 : 1 - (p - .7) / .3,
                  child: Text(
                    'z',
                    textScaler: TextScaler.noScaling,
                    style: TextStyle(
                      inherit: false,
                      fontFamily: KeoBong.body,
                      height: 1,
                      fontSize: size * (.13 + i * .03),
                      fontWeight: FontWeight.w900,
                      color: const Color(0xff8a8fb8),
                    ),
                  ),
                ),
              );
            },
          ),
    ],
  );
}

class _PuffPainter extends CustomPainter {
  const _PuffPainter(this.t, this.kind, this.drift);
  final double t;
  final _PuffKind kind;
  final int drift;
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final count = drift == 0 ? 4 : 3;
    for (var i = 0; i < count; i++) {
      final start = i * .13;
      final p = ((t - start) / (1 - start)).clamp(0.0, 1.0);
      if (p <= 0 || p >= 1) continue;
      final e = Curves.easeOutCubic.transform(p);
      final x = drift == 0
          ? w * (.5 + (i - (count - 1) / 2) * .26) +
                sin(p * 5 + i * 2) * w * .03
          : w * (.5 + drift * (.22 + .2 * e + .17 * i * e));
      final y =
          w * .14 -
          e * w * (drift == 0 ? .42 : .2 + .1 * i) -
          (i % 2) * w * .05;
      final pop = Curves.easeOutBack.transform((p / .3).clamp(0.0, 1.0));
      Painted.draw(
        canvas,
        kind == _PuffKind.heart ? 'heart' : 'sparkle',
        Offset(x, y),
        w * (.17 + .04 * (i % 2)) * pop,
        alpha: p < .65 ? 1 : 1 - (p - .65) / .35,
        angle: sin(p * 6 + i) * .22,
      );
    }
  }

  @override
  bool shouldRepaint(_PuffPainter old) => old.t != t;
}
