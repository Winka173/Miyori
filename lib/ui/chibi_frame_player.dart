import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import 'chibi_poses.dart';
import 'keobong.dart';
import 'wardrobe.dart' show WearSlot;

abstract final class ChibiFrameClock {
  static const fps = 24;

  static double seconds(int frames) => frames / fps;

  static Duration duration(int frames) => Duration(
    microseconds: (frames * Duration.microsecondsPerSecond + fps - 1) ~/ fps,
  );

  static int atSeconds(double elapsed, int frames, {bool loop = false}) {
    final frame = elapsed <= 0 ? 0 : (elapsed * fps).floor();
    return _index(frame, frames, loop);
  }

  static int frameAt(Duration elapsed, int frames, {bool loop = false}) =>
      _index(
        elapsed.isNegative
            ? 0
            : elapsed.inMicroseconds * fps ~/ Duration.microsecondsPerSecond,
        frames,
        loop,
      );

  static int _index(int frame, int frames, bool loop) =>
      loop ? frame % frames : frame.clamp(0, frames - 1);
}

/// Plays a painted clip on its own ticker. Stage and travel timelines use
/// the same clock and pass their frame directly to [ChibiMotionFrame].
class ChibiFramePlayer extends StatefulWidget {
  const ChibiFramePlayer({
    super.key,
    required this.chibi,
    required this.motion,
    this.fallback,
    this.loop = false,
    this.returnToStart = false,
    this.onDone,
  });

  final Chibi chibi;
  final ChibiMotion motion;
  final Widget? fallback;
  final bool loop;
  final bool returnToStart;
  final VoidCallback? onDone;

  @override
  State<ChibiFramePlayer> createState() => _ChibiFramePlayerState();
}

class _ChibiFramePlayerState extends State<ChibiFramePlayer>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_tick);
  int _frame = 0;
  bool _done = false;

  void _tick(Duration elapsed) {
    final count = widget.motion.frameCount;
    final length = widget.returnToStart && count > 1 ? 2 * (count - 1) : count;
    if (!widget.loop &&
        elapsed.inMicroseconds * ChibiFrameClock.fps >=
            length * Duration.microsecondsPerSecond) {
      _ticker.stop();
      setState(() => _done = true);
      widget.onDone?.call();
      return;
    }
    final step = ChibiFrameClock.frameAt(elapsed, length, loop: widget.loop);
    final next = step < count ? step : length - step;
    if (next != _frame) setState(() => _frame = next);
  }

  void _sync() {
    if (KeoBong.still(context) || !TickerMode.valuesOf(context).enabled) {
      _ticker.stop();
      _frame = 0;
    } else if (!_done && !_ticker.isActive) {
      _ticker.start();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(ChibiFramePlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.motion != widget.motion ||
        oldWidget.loop != widget.loop ||
        oldWidget.returnToStart != widget.returnToStart) {
      _ticker.stop();
      _frame = 0;
      _done = false;
      _sync();
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _done || !_ticker.isActive
      ? widget.fallback ?? widget.chibi.copyWith(frame: 0)
      : ChibiMotionFrame(widget.chibi, widget.motion, _frame);
}

/// Uses the same size, masks, wardrobe anchors and Flutter image cache as
/// the standing avatar. Only the active clip's used layers are warmed.
class ChibiMotionFrame extends StatefulWidget {
  const ChibiMotionFrame(
    this.chibi,
    this.motion,
    this.frame, {
    super.key,
    this.mirror = false,
  });

  final Chibi chibi;
  final ChibiMotion motion;
  final int frame;
  final bool mirror;

  @override
  State<ChibiMotionFrame> createState() => _ChibiMotionFrameState();
}

class _ChibiMotionFrameState extends State<ChibiMotionFrame> {
  (AssetBundle, ChibiMotion, String, int, bool, bool)? _warmed;

  @override
  Widget build(BuildContext context) {
    final chibi = widget.chibi;
    final motion = widget.motion;
    final who = chibi.longHair ? 'minh' : 'an';
    final outfit = chibi.costume?.id ?? 'default';
    if (KeoBong.still(context) ||
        (motion.isPaintedBase && outfit != 'default')) {
      _warmed = null;
      return chibi.copyWith(frame: 0);
    }
    final path = motion.sprite(who, outfit, widget.frame);
    final rear =
        motion == ChibiMotion.backWalk ||
        (motion == ChibiMotion.turn && widget.frame == 3) ||
        (motion == ChibiMotion.paintedTurn &&
            widget.frame > ChibiMotion.profile);
    final sprite = _MotionChibi(
      chibi,
      path,
      rear: rear,
      painted: motion.isPaintedBase,
    );
    final bundle = DefaultAssetBundle.of(context);
    final width = sprite.frameDecodeWidth(context);
    final layers = chibi.files(path: path);
    final skin = layers.contains('$path-skin.webp');
    final outfitMask = layers.contains('$path-outfit.webp');
    final request = (bundle, motion, '$who-$outfit', width, skin, outfitMask);
    if (_warmed != request) {
      _warmed = request;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _warmed != request || KeoBong.still(context)) return;
        for (var i = 0; i < motion.frameCount; i++) {
          final next = motion.sprite(who, outfit, i);
          if (next == path) continue;
          for (final file in chibi.files(path: next)) {
            precacheImage(
              ResizeImage.resizeIfNeeded(
                width,
                null,
                AssetImage(file, bundle: bundle),
              ),
              context,
              onError: (_, _) {},
            );
          }
        }
      });
    }
    final frame = Transform.flip(flipX: widget.mirror, child: sprite);
    if (chibi.full) return frame;
    // Busts show the same head and shoulders during the clip.
    return ClipRect(
      child: SizedBox.square(
        dimension: chibi.size,
        child: OverflowBox(
          alignment: Alignment.topCenter,
          maxHeight: chibi.size * 170 / 120,
          child: frame,
        ),
      ),
    );
  }
}

class _MotionChibi extends Chibi {
  _MotionChibi(
    Chibi chibi,
    this.sprite, {
    required bool rear,
    required this.painted,
  }) : super(
         config: rear
             ? (Map.of(chibi.config)
                 ..remove(WearSlot.face.key)
                 ..remove(WearSlot.neck.key))
             : chibi.config,
         longHair: chibi.longHair,
         size: chibi.size,
         full: true,
       );

  @override
  final String sprite;
  final bool painted;

  @override
  int frameDecodeWidth(BuildContext context) {
    final width = super.frameDecodeWidth(context);
    return painted ? width.clamp(48, 450) : width;
  }
}
