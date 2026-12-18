import 'dart:math';

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../core/domain.dart' show Json;
import 'keobong.dart';

/// Preference: the partner's chibi visits the app now and then.
const roamerSetting = 'roamer';

enum _Mode { away, walking, sitting, waving }

/// Every minute or so a chibi walks in along the bottom of the screen,
/// wanders, sits, waves and walks off again.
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
  late final Ticker _ticker = createTicker(_tick);
  final _random = Random();
  Duration _last = Duration.zero;
  double _clock = 0;

  _Mode _mode = _Mode.away;
  double _x = -80;
  // When the visit ends, when the current sit or wave ends, next visit.
  double _target = 0, _visitEnd = 0, _actEnd = 0, _nextVisit = 20;
  int _facing = 1;
  bool _leaving = false;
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
    }
    setState(() {});
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: ExcludeSemantics(
      child: ClipRect(
        child: LayoutBuilder(
          builder: (context, box) {
            _area = Size(box.maxWidth, box.maxHeight - widget.floor);
            if (_mode == _Mode.away || !widget.enabled || !_ticker.isActive) {
              return const SizedBox.expand();
            }
            final walking = _mode == _Mode.walking;
            final bob = walking ? (sin(_clock * 11)).abs() * 5 : 0.0;
            final tilt = walking ? sin(_clock * 11) * .06 : 0.0;
            final pose = switch (_mode) {
              _Mode.sitting => ChibiPose.sit,
              _Mode.waving => ChibiPose.wave,
              _ => ChibiPose.none,
            };
            final chibi = Chibi.of(
              widget.avatar,
              full: true,
              size: _size,
              pose: pose,
              mood: ChibiMood.smile,
            );
            return Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned(
                  left: _x,
                  bottom: widget.floor + bob,
                  child: Transform.rotate(
                    angle: tilt,
                    child: Transform.flip(
                      flipX: _facing < 0,
                      child: LivelyChibi(chibi, acts: !walking),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    ),
  );
}
