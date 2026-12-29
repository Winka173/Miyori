import 'dart:async';
import 'dart:math';

import 'package:flutter/rendering.dart' show RenderProxyBox;
import 'package:material_ui/material_ui.dart';

import 'haptics.dart';
import 'painted.dart';

/// One of the couple's own things in a list ([id] is its record). In a
/// [Content] the list notices when one comes or goes: a new one rises from
/// the button into its place, a deleted one is let go with two balloons and
/// the rows below close the gap; Undo brings it back the way it came.
/// [view] names the list's filter or search, so that switching those never
/// looks like deleting.
class Kept extends StatelessWidget {
  Kept({required this.id, required this.child, this.view})
    : super(key: ValueKey('kept-$id'));
  final String id;
  final Object? view;
  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}

/// Tells what changed between two builds of a list. Only one thing coming or
/// going is a moment; anything larger (a sync, a restore, another filter)
/// just shows.
class KeptDiff<T> {
  Object? _view;
  List<(String, T)> _last = const [];
  (int, String, T)? _leaving;
  String? _arriving;
  bool _seen = false;

  /// The record that has just been added, until [done].
  String? get arriving => _arriving;

  /// The record that is on its way out, until [done].
  String? get leaving => _leaving?.$2;

  /// [next] with the one that is leaving still in its old place.
  List<(String, T)> merge(
    List<(String, T)> next, {
    Object? view,
    bool still = false,
  }) {
    final before = _last;
    final first = !_seen;
    _seen = true;
    // An empty list does not say which view it was.
    final same = view == _view || _view == null && before.isEmpty;
    _view = view;
    _last = next;
    if (first || !same || still) {
      _leaving = null;
      _arriving = null;
      return next;
    }
    final old = {for (final (id, _) in before) id};
    final now = {for (final (id, _) in next) id};
    if (now.contains(_leaving?.$2)) _leaving = null;
    if (!now.contains(_arriving)) _arriving = null;
    final gone = old.difference(now), come = now.difference(old);
    if (gone.length == 1 && come.isEmpty) {
      final at = before.indexWhere((e) => e.$1 == gone.single);
      _leaving = (at, before[at].$1, before[at].$2);
      _arriving = null;
    } else if (come.length == 1 && gone.isEmpty) {
      _arriving = come.single;
    } else if (gone.isNotEmpty || come.isNotEmpty) {
      _leaving = null;
      _arriving = null;
    }
    final (int, String, T)? out = _leaving;
    if (out == null) return next;
    return [...next]..insert(min(out.$1, next.length), (out.$2, out.$3));
  }

  void done(String id) {
    if (_leaving?.$2 == id) _leaving = null;
    if (_arriving == id) _arriving = null;
  }
}

enum KeptMove { rest, arrive, leave }

/// Plays a row's arrival or departure once its page is the one looked at: a
/// thing deleted or written on another page waits until that page is gone.
class KeptMotion extends StatefulWidget {
  const KeptMotion({
    super.key,
    required this.move,
    required this.onDone,
    required this.child,
    this.gap = true,
  });
  final KeptMove move;
  final VoidCallback onDone;
  final Widget child;

  /// Whether the row's height opens and closes (false in a grid).
  final bool gap;

  static const arrive = Duration(milliseconds: 560);
  static const leave = Duration(milliseconds: 640);

  /// Most of the page above has shrunk away by then.
  static const uncover = Duration(milliseconds: 260);

  @override
  State<KeptMotion> createState() => _KeptMotionState();
}

class _KeptMotionState extends State<KeptMotion>
    with SingleTickerProviderStateMixin {
  late final _play = AnimationController(vsync: this, value: 1)
    ..addStatusListener((s) {
      if (s.isCompleted && _running) {
        _running = false;
        widget.onDone();
      }
    });
  Timer? _wait;
  bool _running = false, _asked = false, _covered = false;

  @override
  void initState() {
    super.initState();
    _play;
  }

  @override
  void didUpdateWidget(KeptMotion old) {
    super.didUpdateWidget(old);
    if (old.move == widget.move) return;
    _wait?.cancel();
    _wait = null;
    _asked = _running = false;
    // Undo in the middle of leaving: the row is whole again at once.
    if (widget.move == KeptMove.rest) _play.value = 1;
    _consider();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _consider();
  }

  void _consider() {
    if (widget.move == KeptMove.rest || _asked) return;
    _play.value = 0;
    final seen =
        ModalRoute.of(context)?.isCurrent != false &&
        TickerMode.valuesOf(context).enabled;
    if (!seen) {
      _covered = true;
      return;
    }
    _asked = true;
    _wait = Timer(_covered ? KeptMotion.uncover : Duration.zero, () {
      if (!mounted) return;
      _covered = false;
      _running = true;
      final arrives = widget.move == KeptMove.arrive;
      if (!arrives) MiyoriFeedback.sound(MiyoriSound.pop, context);
      _play
        ..duration = arrives ? KeptMotion.arrive : KeptMotion.leave
        ..forward(from: 0);
      if (arrives) {
        // One tick, as it lands.
        _wait = Timer(KeptMotion.arrive * .5, () {
          if (mounted) MiyoriFeedback.light(context);
        });
      }
    });
  }

  @override
  void dispose() {
    _wait?.cancel();
    _play.dispose();
    super.dispose();
  }

  static double _span(double t, double a, double b) =>
      ((t - a) / (b - a)).clamp(0.0, 1.0);

  @override
  Widget build(BuildContext context) {
    final leaving = widget.move == KeptMove.leave;
    return IgnorePointer(
      ignoring: leaving,
      child: ExcludeSemantics(
        excluding: leaving,
        child: AnimatedBuilder(
          animation: _play,
          child: widget.child,
          builder: (context, child) {
            final t = widget.move == KeptMove.rest ? 1.0 : _play.value;
            // The same tree at rest, so what is inside keeps its state.
            double room = 1, alpha = 1, scale = 1, angle = 0;
            var shift = Offset.zero;
            if (widget.move == KeptMove.arrive) {
              room = Curves.easeOutCubic.transform(_span(t, 0, .45));
              final rise = Curves.easeOutBack.transform(_span(t, .05, .8));
              alpha = _span(t, .05, .25);
              scale = .72 + .28 * rise;
              shift = Offset(0, 150 * (1 - rise));
              angle = .05 * (1 - rise);
            } else if (leaving) {
              final up = Curves.easeInCubic.transform(_span(t, .08, 1));
              room = 1 - Curves.easeInOutCubic.transform(_span(t, .42, 1));
              alpha = 1 - _span(t, .7, 1);
              scale = 1 - .45 * Curves.easeInOut.transform(_span(t, 0, .8));
              shift = Offset(sin(t * pi) * 14, -190 * up);
              angle = -.06 * sin(t * pi * 1.4);
            }
            return CustomPaint(
              foregroundPainter: widget.move == KeptMove.rest
                  ? null
                  : _KeptPainter(widget.move, t, shift, scale),
              child: _Room(
                factor: widget.gap ? room.clamp(0.0, 1.0) : 1,
                child: Opacity(
                  opacity: alpha,
                  child: Transform(
                    alignment: Alignment.center,
                    transform: Matrix4.identity()
                      ..translateByDouble(shift.dx, shift.dy, 0, 1)
                      ..rotateZ(angle)
                      ..scaleByDouble(scale, scale, 1, 1),
                    child: child,
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// The balloons that carry a row off, and the petals where one lands.
class _KeptPainter extends CustomPainter {
  _KeptPainter(this.move, this.t, this.shift, this.scale);
  final KeptMove move;
  final double t, scale;
  final Offset shift;

  @override
  void paint(Canvas canvas, Size size) {
    double span(double a, double b) => ((t - a) / (b - a)).clamp(0.0, 1.0);
    if (move == KeptMove.leave) {
      final tie = Curves.easeOutBack.transform(span(0, .22));
      if (tie <= 0) return;
      Painted.draw(
        canvas,
        'balloons',
        Offset(size.width / 2, 0) + shift + Offset(0, -34 * scale),
        92 * tie,
        alpha: 1 - span(.72, 1),
        angle: sin(t * pi * 2) * .1,
      );
      return;
    }
    final puff = span(.42, 1);
    if (puff <= 0 || puff >= 1) return;
    final out = Curves.easeOutCubic.transform(puff);
    for (var i = 0; i < 8; i++) {
      final side = i.isEven ? -1.0 : 1.0;
      final at = Offset(
        size.width / 2 + side * (size.width * .44 + out * (8 + 5 * i)),
        size.height * .3 - out * (22 + 7 * (i % 4)) + 34 * puff * puff,
      );
      Painted.draw(
        canvas,
        Painted.party[i % Painted.party.length],
        at,
        13 + 3.0 * (i % 3),
        alpha: 1 - span(.75, 1),
        angle: side * (out * 1.6 + i),
      );
    }
  }

  @override
  bool shouldRepaint(_KeptPainter old) => old.t != t || old.move != move;
}

/// Its child laid out as it always is, taking only [factor] of its height.
class _Room extends SingleChildRenderObjectWidget {
  const _Room({required this.factor, required super.child});
  final double factor;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderRoom(factor);

  @override
  void updateRenderObject(BuildContext context, _RenderRoom renderObject) =>
      renderObject.factor = factor;
}

class _RenderRoom extends RenderProxyBox {
  _RenderRoom(this._factor);
  double _factor;
  set factor(double value) {
    if (value == _factor) return;
    _factor = value;
    markNeedsLayout();
  }

  @override
  void performLayout() {
    child!.layout(constraints, parentUsesSize: true);
    size = constraints.constrain(
      Size(child!.size.width, child!.size.height * _factor),
    );
  }

  @override
  Size computeDryLayout(covariant BoxConstraints constraints) {
    final full = child!.getDryLayout(constraints);
    return constraints.constrain(Size(full.width, full.height * _factor));
  }
}
