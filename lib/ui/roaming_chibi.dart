import 'dart:math';

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../core/domain.dart' show Json;
import 'chibi_walk.dart';
import 'keobong.dart';

/// Preference: the partner's chibi visits the app now and then.
const roamerSetting = 'roamer';

enum _Mode { away, walking, sitting, waving }

/// Every minute or so a chibi walks in along the bottom of the screen,
/// wanders, sits, waves and walks off again. It turns toward where it goes
/// before it walks ([ChibiStride]), steps with its legs and turns back to
/// you when it stops. Nothing shows under Reduce Motion, while [enabled] is
/// off or while the chibi stage (`chibi_stage.dart`) is playing a moment.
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
  final _stride = ChibiStride(size: _size);
  final _frame = ValueNotifier<int>(0);
  Duration _last = Duration.zero;
  double _clock = 0;

  _Mode _mode = _Mode.away;
  // When the visit ends, when the current sit or wave ends, next visit.
  double _visitEnd = 0, _actEnd = 0, _nextVisit = 20, _poseAt = -1;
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
    _stride.painted = Chibi.of(widget.avatar).costume == null;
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
      if (!widget.enabled || KeoBong.still(context)) _mode = _Mode.away;
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _frame.dispose();
    super.dispose();
  }

  void _arrive() {
    final fromLeft = _random.nextBool();
    // Already facing the way it comes in (it turned off screen).
    _stride.place(
      Offset(fromLeft ? -_size : _area.width + _size, 0),
      yaw: fromLeft ? 1 : -1,
    );
    _leaving = false;
    _mode = _Mode.walking;
    _stride.walkTo(Offset(_area.width * (.2 + _random.nextDouble() * .6), 0));
  }

  void _decide() {
    if (_leaving) return;
    final roll = _random.nextDouble();
    _poseAt = _clock;
    if (_clock > _visitEnd && roll < .4) {
      // Time to go home: turn toward the nearer edge, then walk.
      _leaving = true;
      _mode = _Mode.walking;
      final x = _stride.position.dx;
      _stride.walkTo(
        Offset(x < _area.width / 2 ? -_size * 2 : _area.width + _size, 0),
        faceCamera: false,
      );
    } else if (roll < .5) {
      _mode = _Mode.walking;
      _stride.walkTo(
        Offset(_area.width * (.08 + _random.nextDouble() * .84), 0),
      );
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
        if (_clock > _nextVisit && ChibiTraffic.busy.value == null) {
          _arrive();
          _visitEnd = _clock + 14 + _random.nextDouble() * 12;
        } else {
          return;
        }
      case _Mode.walking:
        _stride.advance(dt);
        if (!_stride.moving) {
          if (_leaving) {
            _mode = _Mode.away;
            _nextVisit = _clock + 45 + _random.nextDouble() * 60;
          } else {
            _decide();
          }
        }
      case _Mode.sitting || _Mode.waving:
        // The stage started a moment: walk off now.
        if (ChibiTraffic.busy.value != null) _visitEnd = 0;
        if (_clock > _actEnd) _decide();
    }
    _frame.value++;
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: ExcludeSemantics(
      child: ClipRect(
        child: LayoutBuilder(
          builder: (context, box) {
            _area = Size(box.maxWidth, box.maxHeight - widget.floor);
            return RepaintBoundary(
              child: ValueListenableBuilder<int>(
                valueListenable: _frame,
                builder: (context, _, _) => _visit(),
              ),
            );
          },
        ),
      ),
    ),
  );

  Widget _visit() {
    if (_mode == _Mode.away || !widget.enabled || !_ticker.isActive) {
      return const SizedBox.expand();
    }
    final walking = _mode == _Mode.walking;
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
    // A pose change lands with a small squash.
    final since = _clock - _poseAt;
    final gait = walking
        ? _stride.gait
        : ChibiGait.settling(0, since < .2 ? since / .2 : 1);
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned(
          left: _stride.position.dx - _size / 2,
          bottom: widget.floor,
          child: walking
              ? ChibiFigure(chibi, gait: gait)
              : ChibiFigure(LivelyChibi(chibi, acts: false), gait: gait),
        ),
      ],
    );
  }
}
