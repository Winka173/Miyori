import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'keobong.dart';

/// Motions of the 3D-rendered chibi, mapped to clip names in the pack's
/// manifest.json.
enum ChibiMotion {
  idle('idle'),
  idleTilt('idle-tilt'),
  walk('walk'),
  turn('turn'),
  jump('jump'),
  wave('wave'),
  cheer('cheer'),
  sit('sit'),
  sad('sad'),
  angry('angry-stomp'),
  sway('sway'),
  heart('heart');

  const ChibiMotion(this.clip);
  final String clip;
}

/// One clip of the pack: rate, loop flag and per-view tight-box offsets.
@immutable
class SpriteClipInfo {
  const SpriteClipInfo({
    required this.name,
    required this.fps,
    required this.loop,
    required this.frameCount,
    required this.offsets,
  });

  final String name;
  final int fps;
  final bool loop;
  final int frameCount;

  /// view -> one [left, top, width, height] box per frame, in canvas pixels.
  final Map<String, List<Rect>> offsets;

  Duration get duration => Duration(microseconds: frameCount * 1000000 ~/ fps);

  /// Frame shown [elapsed] after the clip started. A looping clip wraps; a
  /// one-shot clip holds its last frame.
  int frameAt(Duration elapsed, {bool? loop}) {
    if (frameCount <= 0) return 0;
    final index = elapsed.inMicroseconds * fps ~/ 1000000;
    if (index < 0) return 0;
    if (loop ?? this.loop) return index % frameCount;
    return math.min(index, frameCount - 1);
  }

  /// True once a one-shot clip has shown its last frame for a full tick.
  bool isDone(Duration elapsed) =>
      elapsed.inMicroseconds * fps ~/ 1000000 >= frameCount;
}

/// Pure-Dart reading of the pack's manifest.json.
class SpriteClipManifest {
  const SpriteClipManifest({
    required this.canvas,
    required this.groundY,
    required this.views,
    required this.beautyScale,
    required this.maskScale,
    required this.clips,
  });

  factory SpriteClipManifest.parse(String source) {
    final json = jsonDecode(source) as Map<String, dynamic>;
    final canvas = (json['canvas'] as List).cast<num>();
    final clips = <String, SpriteClipInfo>{};
    (json['clips'] as Map<String, dynamic>).forEach((name, raw) {
      final c = raw as Map<String, dynamic>;
      final offsets = <String, List<Rect>>{};
      (c['offsets'] as Map<String, dynamic>).forEach((view, list) {
        offsets[view] = [
          for (final o in list as List)
            Rect.fromLTWH(
              (o[0] as num).toDouble(),
              (o[1] as num).toDouble(),
              (o[2] as num).toDouble(),
              (o[3] as num).toDouble(),
            ),
        ];
      });
      clips[name] = SpriteClipInfo(
        name: name,
        fps: (c['fps'] as num).toInt(),
        loop: c['loop'] as bool? ?? true,
        frameCount: (c['frames_per_view'] as num).toInt(),
        offsets: offsets,
      );
    });
    return SpriteClipManifest(
      canvas: Size(canvas[0].toDouble(), canvas[1].toDouble()),
      groundY: (json['ground_y'] as num).toDouble(),
      views: (json['views'] as List).cast<String>(),
      beautyScale: (json['beauty_scale'] as num?)?.toDouble() ?? 1,
      maskScale: (json['mask_scale'] as num?)?.toDouble() ?? 0.5,
      clips: clips,
    );
  }

  final Size canvas;
  final double groundY;
  final List<String> views;
  final double beautyScale;
  final double maskScale;
  final Map<String, SpriteClipInfo> clips;

  /// Asset path of a frame (1-based [frame] number as in the file names),
  /// or of its `skin` / `outfit` mask.
  String framePath(
    String root,
    String clip,
    String view,
    int frame, {
    String? mask,
  }) {
    final n = frame.toString().padLeft(4, '0');
    final suffix = mask == null ? '' : '-$mask';
    return '$root/$clip/$view/an3d-$clip-$view-$n$suffix.webp';
  }
}

/// Where a frame lands on the widget, in logical pixels.
class SpriteGeometry {
  const SpriteGeometry._();

  /// Scale from the 600 x 850 canvas to a widget of [height].
  static double scaleFor(Size canvas, double height) => height / canvas.height;

  /// Destination of [box] (canvas pixels) in a widget scaled by [scale]. A
  /// mirrored (left-facing) frame is flipped about the canvas centre, so the
  /// feet baseline (y) never moves.
  static Rect destRect(
    Rect box,
    double scale,
    Size canvas, {
    bool mirrored = false,
  }) {
    var left = box.left;
    if (mirrored) left = canvas.width - box.right;
    return Rect.fromLTWH(
      left * scale,
      box.top * scale,
      box.width * scale,
      box.height * scale,
    );
  }
}

/// Reads asset bytes; tests pass a fake.
abstract class SpriteBundle {
  Future<Uint8List> bytes(String path);
  Future<String> text(String path);
}

class AssetSpriteBundle implements SpriteBundle {
  const AssetSpriteBundle([AssetBundle? bundle]) : _bundle = bundle;
  final AssetBundle? _bundle;
  AssetBundle get _b => _bundle ?? rootBundle;

  @override
  Future<Uint8List> bytes(String path) async =>
      (await _b.load(path)).buffer.asUint8List();

  @override
  Future<String> text(String path) => _b.loadString(path);
}

typedef SpriteFramesLoader = Future<List<ui.Image>> Function(
  String clip,
  String view,
);

/// Keeps decoded frames of at most [maxClips] (clip, view) pairs: the one in
/// use and the next. Everything else is disposed.
class SpriteFrameCache {
  SpriteFrameCache({required this.load, this.maxClips = 2});

  /// Decodes the beauty frames of one clip/view (index 0 = frame 0001).
  final SpriteFramesLoader load;
  final int maxClips;

  final LinkedHashMap<String, Future<List<ui.Image>>> _entries =
      LinkedHashMap();
  final Map<String, List<ui.Image>> _ready = {};

  factory SpriteFrameCache.fromBundle(
    SpriteBundle bundle,
    SpriteClipManifest manifest,
    String root, {
    int maxClips = 2,
  }) {
    return SpriteFrameCache(
      maxClips: maxClips,
      load: (clip, view) async {
        final count = manifest.clips[clip]!.frameCount;
        final out = <ui.Image>[];
        for (var i = 1; i <= count; i++) {
          final data = await bundle.bytes(
            manifest.framePath(root, clip, view, i),
          );
          final codec = await ui.instantiateImageCodec(data);
          out.add((await codec.getNextFrame()).image);
          codec.dispose();
        }
        return out;
      },
    );
  }

  static String key(String clip, String view) => '$clip/$view';

  Iterable<String> get residentKeys => _entries.keys;

  /// Frames if already decoded.
  List<ui.Image>? peek(String clip, String view) => _ready[key(clip, view)];

  /// Loads [clip]/[view] (marking it most recent) and evicts the oldest
  /// entries beyond [maxClips], never the one just requested.
  Future<List<ui.Image>> prepare(String clip, String view) {
    final k = key(clip, view);
    final existing = _entries.remove(k);
    final future =
        existing ??
        load(clip, view).then((frames) {
          if (_entries.containsKey(k)) {
            _ready[k] = frames;
          } else {
            for (final f in frames) {
              f.dispose();
            }
          }
          return frames;
        });
    _entries[k] = future;
    while (_entries.length > maxClips) {
      _evict(_entries.keys.first);
    }
    return future;
  }

  void _evict(String k) {
    _entries.remove(k);
    final frames = _ready.remove(k);
    if (frames != null) {
      for (final f in frames) {
        f.dispose();
      }
    }
  }

  void clear() {
    for (final k in _entries.keys.toList()) {
      _evict(k);
    }
  }
}

/// Chooses what the player shows. `play` swaps clip at the next frame
/// boundary with a plain cut.
class SpriteClipController extends ChangeNotifier {
  SpriteClipController({
    ChibiMotion motion = ChibiMotion.idle,
    this.view = 'front',
    this.mirrored = false,
  }) : clip = motion.clip,
       loop = null;

  String clip;
  String view;
  bool mirrored;

  /// null = use the clip's own loop flag.
  bool? loop;
  VoidCallback? onDone;
  int _serial = 0;

  /// Bumps on every [play] so the player restarts from frame 0.
  int get serial => _serial;

  void play(
    ChibiMotion motion, {
    String? view,
    bool? loop,
    bool? mirrored,
    VoidCallback? onDone,
  }) {
    clip = motion.clip;
    if (view != null) this.view = view;
    if (mirrored != null) this.mirrored = mirrored;
    this.loop = loop;
    this.onDone = onDone;
    _serial++;
    notifyListeners();
  }
}

/// Plays one clip/view of the 3D pack with a single [Ticker].
///
/// Needs the manifest and a [SpriteFrameCache]; it never loads other clips
/// than the one in use (and the one passed as [next], if any).
class SpriteClipPlayer extends StatefulWidget {
  const SpriteClipPlayer({
    super.key,
    required this.manifest,
    required this.cache,
    required this.controller,
    required this.height,
    this.next,
  });

  final SpriteClipManifest manifest;
  final SpriteFrameCache cache;
  final SpriteClipController controller;
  final double height;

  /// Clip to preload after the current one.
  final ChibiMotion? next;

  @override
  State<SpriteClipPlayer> createState() => _SpriteClipPlayerState();
}

class _SpriteClipPlayerState extends State<SpriteClipPlayer>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_tick);
  int _frame = 0;
  int _seen = -1;
  List<ui.Image>? _frames;
  String? _shownClip;
  String? _shownView;
  Duration _elapsed = Duration.zero;
  bool _done = false;
  bool _still = false;

  SpriteClipInfo? get _info => widget.manifest.clips[_shownClip];

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_sync);
    _sync();
  }

  @override
  void didUpdateWidget(SpriteClipPlayer old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller.removeListener(_sync);
      widget.controller.addListener(_sync);
      _seen = -1;
      _sync();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final still = KeoBong.still(context);
    if (still != _still) {
      _still = still;
      _restart();
    }
  }

  void _sync() {
    if (_seen == widget.controller.serial && _frames != null) return;
    _seen = widget.controller.serial;
    final c = widget.controller;
    final clip = c.clip;
    final view = c.view;
    widget.cache.prepare(clip, view).then((frames) {
      if (!mounted || _seen != widget.controller.serial) return;
      setState(() {
        _frames = frames;
        _shownClip = clip;
        _shownView = view;
      });
      _restart();
      final next = widget.next;
      if (next != null) widget.cache.prepare(next.clip, view);
    });
  }

  void _restart() {
    _elapsed = Duration.zero;
    _done = false;
    _frame = 0;
    _ticker.stop();
    if (_still || _frames == null) {
      if (mounted) setState(() {});
      return;
    }
    _ticker.start();
  }

  void _tick(Duration elapsed) {
    final info = _info;
    if (info == null) return;
    final loop = widget.controller.loop;
    final frame = info.frameAt(elapsed, loop: loop);
    final finished = !(loop ?? info.loop) && info.isDone(elapsed);
    if (frame != _frame) setState(() => _frame = frame);
    if (finished && !_done) {
      _done = true;
      _ticker.stop();
      widget.controller.onDone?.call();
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_sync);
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.manifest;
    final scale = SpriteGeometry.scaleFor(m.canvas, widget.height);
    final size = Size(m.canvas.width * scale, widget.height);
    final frames = _frames;
    final boxes = _info?.offsets[_shownView];
    return RepaintBoundary(
      child: SizedBox.fromSize(
        size: size,
        child: frames == null || frames.isEmpty || boxes == null
            ? null
            : CustomPaint(
                painter: _SpritePainter(
                  image: frames[math.min(_frame, frames.length - 1)],
                  box: boxes[math.min(_frame, boxes.length - 1)],
                  canvas: m.canvas,
                  scale: scale,
                  mirrored: widget.controller.mirrored,
                ),
              ),
      ),
    );
  }
}

class _SpritePainter extends CustomPainter {
  _SpritePainter({
    required this.image,
    required this.box,
    required this.canvas,
    required this.scale,
    required this.mirrored,
  });

  final ui.Image image;
  final Rect box;
  final Size canvas;
  final double scale;
  final bool mirrored;

  @override
  void paint(Canvas c, Size size) {
    // TODO(miyori-3d): skin/outfit recolour through the half-scale -skin and
    // -outfit masks (alpha = coverage, gray = shading). Rendered unmasked.
    final dst = SpriteGeometry.destRect(box, scale, canvas, mirrored: mirrored);
    final src = Rect.fromLTWH(
      0,
      0,
      image.width.toDouble(),
      image.height.toDouble(),
    );
    c.save();
    if (mirrored) {
      c.translate(dst.left + dst.right, 0);
      c.scale(-1, 1);
    }
    c.drawImageRect(
      image,
      src,
      dst,
      Paint()..filterQuality = FilterQuality.medium,
    );
    c.restore();
  }

  @override
  bool shouldRepaint(_SpritePainter old) =>
      old.image != image ||
      old.box != box ||
      old.scale != scale ||
      old.mirrored != mirrored;
}
