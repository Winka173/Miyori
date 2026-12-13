import 'dart:math';

import 'package:material_ui/material_ui.dart';

import 'keobong.dart';
import 'keobong_icons.dart';

/// How a painted feature icon reacts when its tile is pressed: the whole
/// icon pops up out of the tile, and each icon has its own little act on
/// top (a letter slides out of its envelope, the bell rings, a coin jumps
/// out of the wallet). Parts and props may leave the tile's frame.
enum _Act {
  none,
  slideUp,
  slideRight,
  lift,
  swing,
  pencil,
  tear,
  flip,
  ring,
  spin,
  beat,
}

/// Icons cut into a base and a moving part
/// (`assets/illustrations/keobong/parts/<name>-base|part.webp`), with the
/// hinge of the part in 256 px icon space.
const _parts = <String, (_Act, Offset)>{
  'letter': (_Act.slideUp, Offset(128, 73)),
  'mailbox': (_Act.swing, Offset(164, 102)),
  'gift': (_Act.lift, Offset(128, 149)),
  'capsule': (_Act.lift, Offset(124, 81)),
  'journal': (_Act.pencil, Offset(145, 225)),
  'doodle': (_Act.pencil, Offset(125, 215)),
  'fortune': (_Act.slideRight, Offset(145, 180)),
  'coupon': (_Act.tear, Offset(166, 127)),
  'calendar': (_Act.flip, Offset(121, 102)),
};

/// Whole-icon acts for icons without parts.
const _wholeActs = <String, _Act>{
  'bell': _Act.ring,
  'settings': _Act.spin,
  'playlist': _Act.spin,
  'ping': _Act.beat,
  'voice': _Act.beat,
  'thumbkiss': _Act.beat,
  'compass': _Act.ring,
  'distance': _Act.ring,
  'wish': _Act.ring,
};

/// Props that fly out of an icon, beyond its tile.
enum _Prop { polaroid, coin, leaf, note, stamp, sparkle, heart }

const _props = <String, (_Prop, int)>{
  'camera': (_Prop.polaroid, 1),
  'expense': (_Prop.coin, 1),
  'tree': (_Prop.leaf, 2),
  'checkin': (_Prop.leaf, 2),
  'playlist': (_Prop.note, 3),
  'voice': (_Prop.note, 2),
  'passport': (_Prop.stamp, 1),
  'galaxy': (_Prop.sparkle, 4),
  'wishlist': (_Prop.sparkle, 3),
  'gift': (_Prop.heart, 3),
  'letter': (_Prop.heart, 2),
  'ping': (_Prop.heart, 3),
  'thumbkiss': (_Prop.heart, 2),
  'date': (_Prop.heart, 2),
};

String _propAsset(_Prop prop) => switch (prop) {
  _Prop.polaroid => 'assets/illustrations/keobong/parts/polaroid.webp',
  _Prop.coin => 'assets/illustrations/keobong/parts/coin.webp',
  _Prop.leaf => 'assets/illustrations/keobong/parts/leaf.webp',
  _Prop.note => 'assets/illustrations/keobong/parts/note.webp',
  _Prop.stamp => 'assets/illustrations/keobong/parts/stamp.webp',
  _Prop.sparkle => 'assets/illustrations/keobong/stickers/sticker-sparkle.webp',
  _Prop.heart => 'assets/illustrations/keobong/stickers/sticker-heart.webp',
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
  });
  final IconData icon;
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
    final art = featureArt[widget.icon];
    if (art == null || KeoBong.still(context)) {
      return CandyIcon(widget.icon, size: widget.size);
    }
    final size = widget.size;
    final part = _parts[art];
    final whole = _wholeActs[art] ?? _Act.none;
    final prop = _props[art];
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
            final children = <Widget>[
              if (prop != null && _pop.isAnimating)
                for (var i = 0; i < prop.$2; i++)
                  _flyingProp(prop.$1, i, prop.$2, t, size, behind: true),
              Transform.translate(
                offset: Offset(0, -size * .2 * rise),
                child: Transform.scale(
                  scale: 1 + .2 * rise,
                  child: _wholeAct(
                    whole,
                    t,
                    part == null
                        ? CandyIcon(widget.icon, size: size)
                        : _layered(art, part, rise, t, size),
                  ),
                ),
              ),
              if (prop != null && _pop.isAnimating)
                for (var i = 0; i < prop.$2; i++)
                  _flyingProp(prop.$1, i, prop.$2, t, size, behind: false),
            ];
            return SizedBox(
              width: size,
              height: size,
              child: Stack(
                clipBehavior: Clip.none,
                alignment: Alignment.center,
                children: children,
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

  Widget _layered(
    String art,
    (_Act, Offset) part,
    double rise,
    double t,
    double size,
  ) {
    final k = size / 256;
    final pivot = part.$2 * k;
    final whole = CandyIcon(widget.icon, size: size);
    Widget layer(String which) => Image.asset(
      'assets/illustrations/keobong/parts/$art-$which.webp',
      width: size,
      height: size,
      cacheWidth: (size * MediaQuery.devicePixelRatioOf(context)).round(),
      filterQuality: FilterQuality.medium,
      gaplessPlayback: true,
      errorBuilder: (_, _, _) => which == 'base' ? whole : const SizedBox(),
    );
    Matrix4 around(Matrix4 m) =>
        Matrix4.translationValues(pivot.dx, pivot.dy, 0)
          ..multiply(m)
          ..multiply(Matrix4.translationValues(-pivot.dx, -pivot.dy, 0));
    final wiggle = sin(t * pi * 6) * (1 - t);
    final m = switch (part.$1) {
      _Act.slideUp => Matrix4.translationValues(0, -size * .34 * rise, 0),
      _Act.lift => Matrix4.translationValues(
        size * .04 * rise,
        -size * .3 * rise,
        0,
      )..multiply(around(Matrix4.rotationZ(-.28 * rise))),
      _Act.slideRight => Matrix4.translationValues(
        size * .24 * rise,
        size * .06 * rise,
        0,
      )..multiply(around(Matrix4.rotationZ(.25 * rise))),
      // The mailbox flag waves on its hinge.
      _Act.swing => around(Matrix4.rotationZ(.6 * sin(t * pi * 5) * (1 - t))),
      _Act.pencil => Matrix4.translationValues(
        size * .22 * rise,
        -size * .22 * rise,
        0,
      )..multiply(around(Matrix4.rotationZ(.35 * wiggle))),
      _Act.tear => Matrix4.translationValues(
        size * .2 * rise,
        size * .06 * rise,
        0,
      )..multiply(around(Matrix4.rotationZ(.45 * rise))),
      _Act.flip => around(
        Matrix4.identity()
          ..setEntry(3, 2, .004)
          ..rotateX(-pi * .55 * rise),
      ),
      _ => Matrix4.identity(),
    };
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          layer('base'),
          Transform(transform: m, child: layer('part')),
        ],
      ),
    );
  }

  /// One prop of [count] flying out of the icon at time [t].
  Widget _flyingProp(
    _Prop prop,
    int index,
    int count,
    double t,
    double size, {
    required bool behind,
  }) {
    // Polaroids slide out from under the camera; everything else flies in
    // front of the icon.
    if ((prop == _Prop.polaroid) != behind) return const SizedBox.shrink();
    final start = .08 + index * .12;
    final p = ((t - start) / (1 - start)).clamp(0.0, 1.0);
    if (p <= 0) return const SizedBox.shrink();
    final side = count == 1 ? 0.0 : (index / (count - 1)) * 2 - 1;
    final fade = p < .75 ? 1.0 : 1 - (p - .75) / .25;
    final e = Curves.easeOutCubic.transform(p);
    final (Offset at, double scale, double angle, double box) = switch (prop) {
      _Prop.polaroid => (
        Offset(0, size * (.1 + .55 * e)),
        1.0,
        .12 * e,
        size * .62,
      ),
      _Prop.coin => (
        Offset(size * .45 * e, -size * (1.1 * sin(pi * min(1, p * 1.3)))),
        1.0,
        pi * 2 * e,
        size * .38,
      ),
      _Prop.leaf => (
        Offset(side * size * .7 * e, -size * .5 * sin(pi * p) + size * .4 * p),
        1.0,
        side * .8 * sin(p * pi * 2),
        size * .3,
      ),
      _Prop.note => (
        Offset(
          side * size * .45 + size * .12 * sin(p * pi * 3),
          -size * 1.05 * e,
        ),
        .8 + .3 * e,
        .3 * sin(p * pi * 2),
        size * .32,
      ),
      _Prop.stamp => (
        Offset(size * .42, -size * .32),
        p < .25 ? 1.8 - 3.2 * p : 1.0,
        -.25,
        size * .5,
      ),
      _Prop.sparkle => (
        Offset.fromDirection(
          -pi / 2 + side * 1.1 + index * .4,
          size * (.35 + .55 * e),
        ),
        .5 + .6 * sin(pi * p),
        p * 2,
        size * .3,
      ),
      _Prop.heart => (
        Offset(side * size * .5 * e, -size * (.4 + .75 * e)),
        .6 + .4 * sin(pi * p),
        side * .3,
        size * .3,
      ),
    };
    return Transform.translate(
      offset: at,
      child: Opacity(
        opacity: fade.clamp(0.0, 1.0),
        child: Transform.rotate(
          angle: angle,
          child: Transform.scale(
            scale: scale,
            child: Image.asset(
              _propAsset(prop),
              width: box,
              height: box,
              cacheWidth: (box * MediaQuery.devicePixelRatioOf(context))
                  .round(),
              errorBuilder: (_, _, _) => const SizedBox(),
            ),
          ),
        ),
      ),
    );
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
