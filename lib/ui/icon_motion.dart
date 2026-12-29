import 'dart:math';

import 'package:material_ui/material_ui.dart';

import 'keobong.dart';
import 'keobong_icons.dart';

/// How a feature icon reacts when its tile is pressed: it pops up out of the
/// tile, and some have a little act on top (the pin rocks, the record spins).
enum _Act { none, ring, spin, beat }

const _acts = <String, _Act>{
  'bell': _Act.ring,
  'settings': _Act.spin,
  'playlist': _Act.spin,
  'ping': _Act.beat,
  'voice': _Act.beat,
  'thumbkiss': _Act.beat,
  'gift': _Act.ring,
  'coupon': _Act.ring,
  'fortune': _Act.ring,
  'doodle': _Act.ring,
  'compass': _Act.spin,
  'distance': _Act.ring,
  'wish': _Act.ring,
};

/// A [CandyIcon] that pops out of its tile. [trigger] changing plays the
/// pop; [pressed] sinks it while a finger is down and [tilt] (-1…1) leans
/// it toward the finger. Still under Reduce Motion.
class PopIcon extends StatefulWidget {
  const PopIcon(
    this.icon, {
    super.key,
    this.size = 52,
    this.trigger = 0,
    this.pressed = false,
    this.tilt = 0,
    this.color,
  });
  final IconData icon;
  final Color? color;
  final double size;
  final int trigger;
  final bool pressed;
  final double tilt;

  @override
  State<PopIcon> createState() => _PopIconState();
}

class _PopIconState extends State<PopIcon> with SingleTickerProviderStateMixin {
  late final _pop = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );

  @override
  void didUpdateWidget(PopIcon old) {
    super.didUpdateWidget(old);
    if (widget.trigger != old.trigger && !KeoBong.still(context)) {
      _pop.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _pop.dispose();
    super.dispose();
  }

  /// 0 → 1 → 0: up fast with a little overshoot, hold, settle.
  static double _rise(double t) {
    if (t < .28) return Curves.easeOutBack.transform(t / .28);
    if (t < .62) return 1;
    return 1 - Curves.easeInOutCubic.transform((t - .62) / .38);
  }

  @override
  Widget build(BuildContext context) {
    final icon = CandyIcon(widget.icon, size: widget.size, color: widget.color);
    if (KeoBong.still(context)) return icon;
    final act = _acts[featureArt[widget.icon]] ?? _Act.none;
    return AnimatedScale(
      scale: widget.pressed ? .9 : 1,
      duration: Duration(milliseconds: widget.pressed ? 80 : 220),
      curve: widget.pressed ? Curves.easeOut : Curves.elasticOut,
      child: AnimatedRotation(
        turns: widget.pressed ? widget.tilt * .03 : 0,
        duration: const Duration(milliseconds: 160),
        child: AnimatedBuilder(
          animation: _pop,
          builder: (context, _) {
            final t = _pop.value;
            final rise = _pop.isAnimating ? _rise(t) : 0.0;
            return Transform.translate(
              offset: Offset(0, -widget.size * .2 * rise),
              child: Transform.scale(
                scale: 1 + .2 * rise,
                child: _wholeAct(act, t, icon),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _wholeAct(_Act act, double t, Widget child) {
    if (!_pop.isAnimating) return child;
    final fade = 1 - t;
    return switch (act) {
      _Act.ring => Transform.rotate(
        alignment: Alignment.topCenter,
        angle: .32 * sin(t * pi * 7) * fade,
        child: child,
      ),
      _Act.spin => Transform.rotate(
        angle: 2 * pi * Curves.easeOutCubic.transform(t),
        child: child,
      ),
      _Act.beat => Transform.scale(
        scale: 1 + .16 * sin(t * pi * 4).abs() * fade,
        child: child,
      ),
      _ => child,
    };
  }
}

/// A mood face that acts out its mood once when [active] turns on: angry
/// shakes, sad droops with a tear, happy hops, loved beats, tired sinks.
class MoodMotion extends StatefulWidget {
  const MoodMotion({
    super.key,
    required this.mood,
    required this.active,
    required this.child,
  });
  final String mood;
  final bool active;
  final Widget child;
  @override
  State<MoodMotion> createState() => _MoodMotionState();
}

class _MoodMotionState extends State<MoodMotion>
    with SingleTickerProviderStateMixin {
  late final _act = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1000),
  );

  @override
  void didUpdateWidget(MoodMotion old) {
    super.didUpdateWidget(old);
    if (widget.active && !old.active && !KeoBong.still(context)) {
      _act.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _act.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _act,
    child: widget.child,
    builder: (context, child) {
      if (!_act.isAnimating) return child!;
      final t = _act.value;
      final fade = 1 - t;
      final hop = sin(pi * min(1, t * 2)).abs();
      Matrix4 m = Matrix4.identity();
      Widget? extra;
      switch (widget.mood) {
        case 'Angry' || 'Stressed' || 'Overwhelmed':
          m = Matrix4.translationValues(6 * sin(t * pi * 14) * fade, 0, 0);
        case 'Sad' || 'Lonely' || 'Missing you':
          m = Matrix4.rotationZ(-.12 * sin(pi * t));
          extra = Positioned(
            right: 8,
            top: 18 + 30 * t,
            child: Opacity(
              opacity: fade,
              child: const Icon(
                Icons.water_drop_rounded,
                size: 12,
                color: Color(0xff7fb7ef),
              ),
            ),
          );
        case 'Happy' || 'Excited':
          m = Matrix4.translationValues(0, -14 * hop, 0)
            ..multiply(
              Matrix4.rotationZ(
                widget.mood == 'Excited'
                    ? 2 * pi * Curves.easeOut.transform(t)
                    : 0,
              ),
            );
        case 'Loved' || 'Grateful':
          final s = 1 + .2 * sin(t * pi * 4).abs() * fade;
          m = Matrix4.diagonal3Values(s, s, 1);
        case 'Tired':
          m = Matrix4.translationValues(0, 6 * sin(pi * t), 0)
            ..multiply(Matrix4.rotationZ(.18 * sin(pi * t)));
        case 'Anxious' || 'Not sure':
          m = Matrix4.rotationZ(.14 * sin(t * pi * 6) * fade);
        default:
          final s = 1 + .1 * sin(pi * t);
          m = Matrix4.diagonal3Values(s, s, 1);
      }
      return Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          Transform(alignment: Alignment.center, transform: m, child: child),
          ?extra,
        ],
      );
    },
  );
}

/// Carries the icon of the tile a page was opened from, so the page's title
/// can show the same icon (it flies there as a [Hero]).
class FeatureMark extends InheritedWidget {
  const FeatureMark({
    super.key,
    required this.icon,
    required this.tag,
    required super.child,
  });
  final IconData icon;
  final Object tag;

  static FeatureMark? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<FeatureMark>();

  @override
  bool updateShouldNotify(FeatureMark old) =>
      icon != old.icon || tag != old.tag;
}
