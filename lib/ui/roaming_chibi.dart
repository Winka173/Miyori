import 'dart:math';

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../core/domain.dart' show Json;
import 'haptics.dart';
import 'keobong.dart';

/// Preference: the partner's chibi visits the app now and then.
const roamerSetting = 'roamer';

enum _Mode { away, walking, sitting, waving, held, flying }

/// Every minute or so a chibi walks in along the bottom of the screen,
/// wanders, sits, waves and walks off again. Pick it up and throw it: it
/// flies with gravity, bounces off the sides and lands with a squash.
/// Nothing shows under Reduce Motion or while [enabled] is off.
class RoamingChibi extends StatefulWidget {
  const RoamingChibi({
    super.key,
    required this.avatar,
    this.enabled = true,
    this.floor = 8,
  });

  final Json? avatar;
  final bool enabled;

  /// Distance of the ground line from the bottom of the area.
  final double floor;

  @override
  State<RoamingChibi> createState() => _RoamingChibiState();
}

class _RoamingChibiState extends State<RoamingChibi>
    with SingleTickerProviderStateMixin {
  static const _size = 54.0;
  static const _gravity = 2600.0;
  late final Ticker _ticker = createTicker(_tick);
  final _random = Random();
  Duration _last = Duration.zero;
  double _clock = 0;

  _Mode _mode = _Mode.away;
  double _x = -80, _y = 0; // y: height above the floor
  double _vx = 0, _vy = 0, _spin = 0, _angle = 0;
  // When the visit ends, when the current sit or wave ends, next visit.
  double _target = 0, _visitEnd = 0, _actEnd = 0, _nextVisit = 20;
  int _facing = 1;
  bool _leaving = false;
  double _landed = -1; // clock time of the last landing (squash)
  double _swing = 0;
  Size _area = Size.zero;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(RoamingChibi old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() {
    final run =
        widget.enabled &&
        KeoBong.loops &&
        !KeoBong.still(context) &&
        TickerMode.valuesOf(context).enabled;
    if (run && !_ticker.isActive) {
      _last = Duration.zero;
      _ticker.start();
    } else if (!run && _ticker.isActive) {
      _ticker.stop();
      if (!widget.enabled) _mode = _Mode.away;
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  void _arrive() {
    _facing = _random.nextBool() ? 1 : -1;
    _x = _facing > 0 ? -_size : _area.width;
    _y = 0;
    _leaving = false;
    _mode = _Mode.walking;
    _target = _area.width * (.2 + _random.nextDouble() * .6);
  }

  void _decide() {
    if (_leaving) return;
    final roll = _random.nextDouble();
    if (_clock > _visitEnd && roll < .4) {
      // Time to go home.
      _leaving = true;
      _mode = _Mode.walking;
      _target = _x < _area.width / 2 ? -_size * 2 : _area.width + _size;
    } else if (roll < .5) {
      _mode = _Mode.walking;
      _target = _area.width * (.08 + _random.nextDouble() * .84);
    } else if (roll < .8) {
      _mode = _Mode.sitting;
      _actEnd = _clock + 3 + _random.nextDouble() * 4;
    } else {
      _mode = _Mode.waving;
      _actEnd = _clock + 1.6;
    }
  }

  void _tick(Duration elapsed) {
    final dt = _last == Duration.zero
        ? 0.016
        : ((elapsed - _last).inMicroseconds / 1e6).clamp(0.0, .05);
    _last = elapsed;
    _clock += dt;
    if (_area.isEmpty) return;
    switch (_mode) {
      case _Mode.away:
        if (_clock > _nextVisit) {
          _arrive();
          _visitEnd = _clock + 14 + _random.nextDouble() * 12;
        } else {
          return;
        }
      case _Mode.walking:
        final d = _target - _x;
        _facing = d >= 0 ? 1 : -1;
        final step = 46 * dt;
        if (d.abs() <= step) {
          _x = _target;
          if (_leaving) {
            _mode = _Mode.away;
            _nextVisit = _clock + 45 + _random.nextDouble() * 60;
          } else {
            _decide();
          }
        } else {
          _x += step * _facing;
        }
      case _Mode.sitting || _Mode.waving:
        if (_clock > _actEnd) _decide();
      case _Mode.held:
        break;
      case _Mode.flying:
        _vy -= _gravity * dt;
        _x += _vx * dt;
        _y += _vy * dt;
        _angle += _spin * dt;
        // Bounce off the sides.
        final right = _area.width - _size;
        if (_x < 0 || _x > right) {
          _x = _x.clamp(0, right);
          _vx = -_vx * .55;
          _spin = -_spin * .6;
          MiyoriFeedback.selection(context);
        }
        if (_y <= 0) {
          _y = 0;
          if (_vy.abs() > 380) {
            // Bounce, smaller each time.
            _vy = -_vy * .38;
            _vx *= .7;
          } else {
            _vy = 0;
            _vx = 0;
            _spin = 0;
            _angle = 0;
            _mode = _Mode.sitting;
            _actEnd = _clock + 2.5;
          }
          _landed = _clock;
          MiyoriFeedback.light(context);
        }
    }
    setState(() {});
  }

  void _pick(DragStartDetails d) {
    if (_mode == _Mode.away) return;
    MiyoriFeedback.medium(context);
    setState(() {
      _mode = _Mode.held;
      _swing = 0;
      _angle = 0;
    });
  }

  void _drag(DragUpdateDetails d) {
    if (_mode != _Mode.held) return;
    setState(() {
      _x = (_x + d.delta.dx).clamp(0, _area.width - _size);
      _y = (_y - d.delta.dy).clamp(0, _area.height - _size * 1.5);
      _swing = (_swing * .75 - d.delta.dx * .04).clamp(-.7, .7);
    });
  }

  void _throw(DragEndDetails d) {
    if (_mode != _Mode.held) return;
    final v = d.velocity.pixelsPerSecond;
    setState(() {
      _mode = _Mode.flying;
      _vx = v.dx.clamp(-2200, 2200);
      _vy = (-v.dy).clamp(-2200, 2600);
      _spin = _vx / 260;
      _swing = 0;
      _visitEnd = max(_visitEnd, _clock + 6);
    });
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      _area = Size(box.maxWidth, box.maxHeight - widget.floor);
      if (_mode == _Mode.away || !widget.enabled || !_ticker.isActive) {
        return const SizedBox.expand();
      }
      final walking = _mode == _Mode.walking;
      final bob = walking ? (sin(_clock * 11)).abs() * 5 : 0.0;
      final tilt = walking ? sin(_clock * 11) * .06 : 0.0;
      final squashT = _clock - _landed;
      final squash = squashT >= 0 && squashT < .18
          ? 1 - .2 * sin(pi * squashT / .18)
          : 1.0;
      final pose = switch (_mode) {
        _Mode.sitting => ChibiPose.sit,
        _Mode.waving => ChibiPose.wave,
        _Mode.flying || _Mode.held => ChibiPose.cheer,
        _ => ChibiPose.none,
      };
      final chibi = Chibi.of(
        widget.avatar,
        full: true,
        size: _size,
        pose: pose,
        mood: _mode == _Mode.flying || _mode == _Mode.held
            ? ChibiMood.happy
            : ChibiMood.smile,
      );
      return Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            left: _x,
            bottom: widget.floor + _y + bob,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onPanStart: _pick,
              onPanUpdate: _drag,
              onPanEnd: _throw,
              child: Transform.rotate(
                angle: _mode == _Mode.held ? _swing : _angle + tilt,
                alignment: _mode == _Mode.held
                    ? Alignment.topCenter
                    : Alignment.center,
                child: Transform(
                  alignment: Alignment.bottomCenter,
                  transform: Matrix4.diagonal3Values(2 - squash, squash, 1),
                  child: Transform.flip(
                    flipX: _facing < 0,
                    child: Semantics(
                      label: 'Chibi visiting',
                      child: LivelyChibi(chibi, acts: !walking),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    },
  );
}
