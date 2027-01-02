import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import 'domain.dart';
import 'print_layers.dart';
import 'storage.dart';

/// A Photo Scrapbook page: an editable layered composition. Photos are
/// references to app-private media files (listed in `media` so backups and
/// transfers carry them); the rendered PNG is kept as `preview`.
const scrapbookKind = 'scrapbook';
const maxScrapbookLayers = 24;
const maxScrapbookPhotos = 8;

/// The largest stored document. Keeps inline data (for example image bytes
/// smuggled into a layer) out of the database and out of transfers.
const maxScrapbookBytes = 96 * 1024;

/// Page coordinates: every layer position and size is a fraction of this.
const scrapbookPage = Size(1080, 1350);

/// Export resolution multiplier (2160 × 2700 pixels).
const scrapbookExportScale = 2.0;

const scrapbookPapers = <(Color, String)>[
  (Color(0xfffffcf8), 'Milk White'),
  (Color(0xffffe1ed), 'Pink paper'),
  (Color(0xffffecc7), 'Cream'),
  (Color(0xffe1f7eb), 'Mint paper'),
  (Color(0xffe3efff), 'Sky paper'),
  (Color(0xffefe3ff), 'Lavender paper'),
];

const scrapbookPatterns = <String, String>{
  'plain': 'Plain',
  'dots': 'Polka dots',
  'grid': 'Grid',
  'lines': 'Notebook lines',
  'stripes': 'Stripes',
};

const scrapbookFrames = <String, String>{
  'none': 'No frame',
  'polaroid': 'Instant photo',
  'border': 'White border',
  'round': 'Rounded',
};

/// Washi tape styles: colour and pattern.
const scrapbookTapes = <(Color, String, String)>[
  (Color(0xfff59ab5), 'stripes', 'Pink stripes'),
  (Color(0xff8fd8b8), 'dots', 'Mint dots'),
  (Color(0xffffd36e), 'grid', 'Butter check'),
  (Color(0xffbfa6ee), 'plain', 'Lavender'),
  (Color(0xff8cc4f2), 'stripes', 'Sky stripes'),
];

/// Photo crop shapes (width / height); `null` keeps the original shape.
const scrapbookCrops = <String, double?>{
  'Original': null,
  'Square': 1,
  'Portrait': 4 / 5,
  'Landscape': 16 / 9,
};

const _photoScale = (.15, 1.0), _tapeScale = (.08, .8);
const _minAspect = .2, _maxAspect = 5.0;
final _mediaName = RegExp(
  r'^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}\.[a-z0-9]{1,8}$',
);

bool scrapbookMediaName(Object? name) =>
    name is String && _mediaName.hasMatch(name) && !isVideo(name);

enum ScrapLayerKind { photo, tape, print }

/// The part of a crop rectangle a drag holds: the body moves it, a corner
/// or an edge resizes it.
enum CropHandle {
  move,
  topLeft,
  top,
  topRight,
  right,
  bottomRight,
  bottom,
  bottomLeft,
  left,
}

/// A free-form crop of a photo as fractions of the original image
/// (0 to 1 on each side). The original file is never changed; the crop is
/// stored in the layer as `[left, top, right, bottom]`.
class ScrapCrop {
  const ScrapCrop(this.left, this.top, this.right, this.bottom);

  static const full = ScrapCrop(0, 0, 1, 1);

  /// The smallest side, so a crop never collapses to nothing.
  static const minSide = .05;

  final double left, top, right, bottom;

  double get width => right - left;
  double get height => bottom - top;
  bool get isFull =>
      left <= 1e-4 && top <= 1e-4 && right >= 1 - 1e-4 && bottom >= 1 - 1e-4;

  /// The cropped region of an image of [image] size, in pixels.
  Rect source(Size image) => Rect.fromLTRB(
    left * image.width,
    top * image.height,
    right * image.width,
    bottom * image.height,
  );

  /// Width / height of the cropped region of an image of [image] size,
  /// within the shapes a photo layer can take.
  double aspectOf(Size image) =>
      (width * image.width / max(height * image.height, 1e-6))
          .clamp(_minAspect, _maxAspect)
          .toDouble();

  /// Drags [handle] by a fraction of the image ([dx], [dy]). Moving keeps
  /// the size; resizing keeps the opposite side and at least [minSide].
  ScrapCrop drag(CropHandle handle, double dx, double dy) {
    if (handle == CropHandle.move) {
      final x = dx.clamp(-left, 1 - right).toDouble();
      final y = dy.clamp(-top, 1 - bottom).toDouble();
      return ScrapCrop(left + x, top + y, right + x, bottom + y);
    }
    var l = left, t = top, r = right, b = bottom;
    if (handle
        case CropHandle.topLeft || CropHandle.left || CropHandle.bottomLeft) {
      l = (l + dx).clamp(0, r - minSide).toDouble();
    }
    if (handle
        case CropHandle.topRight ||
            CropHandle.right ||
            CropHandle.bottomRight) {
      r = (r + dx).clamp(l + minSide, 1).toDouble();
    }
    if (handle
        case CropHandle.topLeft || CropHandle.top || CropHandle.topRight) {
      t = (t + dy).clamp(0, b - minSide).toDouble();
    }
    if (handle
        case CropHandle.bottomLeft ||
            CropHandle.bottom ||
            CropHandle.bottomRight) {
      b = (b + dy).clamp(t + minSide, 1).toDouble();
    }
    return ScrapCrop(l, t, r, b);
  }

  /// Grows or shrinks the crop around its centre by [step] of the image on
  /// each side, staying inside the image.
  ScrapCrop resize(double step) {
    final cx = (left + right) / 2, cy = (top + bottom) / 2;
    final w = (width + step * 2).clamp(minSide, 1).toDouble();
    final h = (height + step * 2).clamp(minSide, 1).toDouble();
    final l = (cx - w / 2).clamp(0, 1 - w).toDouble();
    final t = (cy - h / 2).clamp(0, 1 - h).toDouble();
    return ScrapCrop(l, t, l + w, t + h);
  }

  List<double> toJson() => [
    for (final value in [left, top, right, bottom])
      (value * 10000).round() / 10000,
  ];

  /// Leniently reads a stored crop. Values are clamped into the image;
  /// anything that is not four numbers or is too small reads as no crop.
  static ScrapCrop? read(Object? value) {
    if (value is! List || value.length != 4) return null;
    if (value.any((item) => item is! num || !item.isFinite)) return null;
    final [l, t, r, b] = [
      for (final item in value) (item as num).toDouble().clamp(0.0, 1.0),
    ];
    if (r - l < minSide - 1e-6 || b - t < minSide - 1e-6) return null;
    final crop = ScrapCrop(l, t, r, b);
    return crop.isFull ? null : crop;
  }

  /// Strict check of a stored crop (saves, imports).
  static bool valid(Object? value) =>
      value is List &&
      value.length == 4 &&
      value.every(
        (item) => item is num && item.isFinite && item >= 0 && item <= 1,
      ) &&
      (value[2] as num) - (value[0] as num) >= minSide - 1e-6 &&
      (value[3] as num) - (value[1] as num) >= minSide - 1e-6;

  @override
  bool operator ==(Object other) =>
      other is ScrapCrop &&
      other.left == left &&
      other.top == top &&
      other.right == right &&
      other.bottom == bottom;

  @override
  int get hashCode => Object.hash(left, top, right, bottom);
}

/// Which part of [crop], shown over an image laid out at [view] size, is
/// under [point]. Corners win over edges, edges over the body; [slop] is
/// the touch reach in logical pixels. Null outside the crop.
CropHandle? cropHandleAt(
  ScrapCrop crop,
  Offset point,
  Size view, {
  double slop = 24,
}) {
  final rect = crop.source(view);
  bool near(double a, double b) => (a - b).abs() <= slop;
  final inX = point.dx >= rect.left - slop && point.dx <= rect.right + slop;
  final inY = point.dy >= rect.top - slop && point.dy <= rect.bottom + slop;
  if (!inX || !inY) return null;
  final left = near(point.dx, rect.left), right = near(point.dx, rect.right);
  final top = near(point.dy, rect.top), bottom = near(point.dy, rect.bottom);
  if (top && left) return CropHandle.topLeft;
  if (top && right) return CropHandle.topRight;
  if (bottom && right) return CropHandle.bottomRight;
  if (bottom && left) return CropHandle.bottomLeft;
  if (top) return CropHandle.top;
  if (bottom) return CropHandle.bottom;
  if (left) return CropHandle.left;
  if (right) return CropHandle.right;
  return rect.contains(point) ? CropHandle.move : null;
}

class ScrapLayer {
  const ScrapLayer.photo(
    String this.media, {
    required this.aspect,
    this.frame = 'polaroid',
    this._x = .5,
    this._y = .5,
    this._scale = .6,
    this._rotation = 0,
    this._locked = false,
    this.crop,
  }) : kind = ScrapLayerKind.photo,
       style = 0,
       print = null;

  const ScrapLayer.tape(
    this.style, {
    this._x = .5,
    this._y = .5,
    this._scale = .35,
    this._rotation = -.2,
    this._locked = false,
  }) : kind = ScrapLayerKind.tape,
       crop = null,
       media = null,
       aspect = 1,
       frame = 'none',
       print = null;

  /// A text, sticker or date layer, painted by [paintPrintLayers].
  const ScrapLayer.print(PrintLayer this.print)
    : kind = ScrapLayerKind.print,
      crop = null,
      media = null,
      aspect = 1,
      frame = 'none',
      style = 0,
      _x = 0,
      _y = 0,
      _scale = 0,
      _rotation = 0,
      _locked = false;

  final ScrapLayerKind kind;
  final String? media;

  /// Displayed width / height of a photo (its crop).
  final double aspect;
  final String frame;
  final int style;
  final PrintLayer? print;

  /// The part of the photo shown; null shows the whole photo.
  final ScrapCrop? crop;
  final double _x, _y, _scale, _rotation;
  final bool _locked;

  double get x => print?.x ?? _x;
  double get y => print?.y ?? _y;
  double get scale => print?.scale ?? _scale;
  double get rotation => print?.rotation ?? _rotation;
  bool get locked => print?.locked ?? _locked;

  (double, double) get scaleRange => switch (kind) {
    ScrapLayerKind.photo => _photoScale,
    ScrapLayerKind.tape => _tapeScale,
    ScrapLayerKind.print => (.025, .23),
  };

  (double, double) get positionRange =>
      kind == ScrapLayerKind.print ? (.03, .97) : (0, 1);

  ScrapLayer copyWith({
    double? x,
    double? y,
    double? scale,
    double? rotation,
    bool? locked,
    double? aspect,
    String? frame,
    int? style,
    PrintLayer? print,
    ScrapCrop? crop,
  }) {
    final cropped = crop ?? this.crop;
    final (low, high) = scaleRange;
    final (start, end) = positionRange;
    final nx = x?.clamp(start, end), ny = y?.clamp(start, end);
    final ns = scale?.clamp(low, high);
    return switch (kind) {
      ScrapLayerKind.print => ScrapLayer.print(
        (print ?? this.print!).copyWith(
          x: nx,
          y: ny,
          scale: ns,
          rotation: rotation,
          locked: locked,
        ),
      ),
      ScrapLayerKind.photo => ScrapLayer.photo(
        media!,
        aspect: (aspect ?? this.aspect).clamp(_minAspect, _maxAspect),
        frame: frame ?? this.frame,
        x: nx ?? _x,
        y: ny ?? _y,
        scale: ns ?? _scale,
        rotation: rotation ?? _rotation,
        locked: locked ?? _locked,
        // [ScrapCrop.full] clears the crop.
        crop: cropped == null || cropped.isFull ? null : cropped,
      ),
      ScrapLayerKind.tape => ScrapLayer.tape(
        style ?? this.style,
        x: nx ?? _x,
        y: ny ?? _y,
        scale: ns ?? _scale,
        rotation: rotation ?? _rotation,
        locked: locked ?? _locked,
      ),
    };
  }

  Json toJson() => switch (kind) {
    ScrapLayerKind.print => Json.from(print!.toJson()),
    ScrapLayerKind.photo => {
      'type': 'photo',
      'media': media,
      'aspect': _round(aspect),
      'frame': frame,
      ..._placement(),
      if (crop case final crop?) 'crop': crop.toJson(),
    },
    ScrapLayerKind.tape => {'type': 'tape', 'style': style, ..._placement()},
  };

  Json _placement() => {
    'x': _round(_x),
    'y': _round(_y),
    'scale': _round(_scale),
    'rotation': _round(_rotation),
    'locked': _locked,
  };

  static double _round(double value) => (value * 10000).round() / 10000;

  /// Leniently reads a stored layer (drafts, older or newer versions):
  /// values are clamped and unknown layer types are skipped.
  static ScrapLayer? read(Object? value) {
    if (value is! Map) return null;
    double number(String key, double fallback, double low, double high) {
      final item = value[key];
      return item is num && item.isFinite
          ? item.toDouble().clamp(low, high)
          : fallback;
    }

    switch (value['type']) {
      case null || 'text':
        final layer = PrintLayer.read([value]).firstOrNull;
        return layer == null || layer.doodle ? null : ScrapLayer.print(layer);
      case 'photo':
        final media = value['media'];
        if (!scrapbookMediaName(media)) return null;
        return ScrapLayer.photo(
          media as String,
          aspect: number('aspect', 1, _minAspect, _maxAspect),
          frame: scrapbookFrames.containsKey(value['frame'])
              ? value['frame'] as String
              : 'none',
          x: number('x', .5, 0, 1),
          y: number('y', .5, 0, 1),
          scale: number('scale', .6, _photoScale.$1, _photoScale.$2),
          rotation: number('rotation', 0, -pi, pi),
          locked: value['locked'] == true,
          crop: ScrapCrop.read(value['crop']),
        );
      case 'tape':
        final style = value['style'];
        return ScrapLayer.tape(
          style is int && style >= 0 && style < scrapbookTapes.length
              ? style
              : 0,
          x: number('x', .5, 0, 1),
          y: number('y', .5, 0, 1),
          scale: number('scale', .35, _tapeScale.$1, _tapeScale.$2),
          rotation: number('rotation', 0, -pi, pi),
          locked: value['locked'] == true,
        );
      default:
        return null;
    }
  }
}

class ScrapbookDoc {
  const ScrapbookDoc({
    this.paper = 0,
    this.pattern = 'dots',
    this.layers = const [],
  });

  final int paper;
  final String pattern;
  final List<ScrapLayer> layers;

  Color get paperColor => scrapbookPapers[paper].$1;

  List<String> get photos => [
    for (final layer in layers)
      if (layer.media != null) layer.media!,
  ];

  ScrapbookDoc copyWith({
    int? paper,
    String? pattern,
    List<ScrapLayer>? layers,
  }) => ScrapbookDoc(
    paper: paper ?? this.paper,
    pattern: pattern ?? this.pattern,
    layers: layers ?? this.layers,
  );

  Json toJson() => {
    'paper': paper,
    'pattern': pattern,
    'layers': [for (final layer in layers) layer.toJson()],
  };

  /// Leniently reads a stored or drafted document.
  static ScrapbookDoc read(Json data) {
    final paper = data['paper'];
    final layers = <ScrapLayer>[];
    var photos = 0;
    for (final item in (data['layers'] as List? ?? const []).take(
      maxScrapbookLayers,
    )) {
      final layer = ScrapLayer.read(item);
      if (layer == null) continue;
      if (layer.kind == ScrapLayerKind.photo && ++photos > maxScrapbookPhotos) {
        continue;
      }
      layers.add(layer);
    }
    return ScrapbookDoc(
      paper: paper is int && paper >= 0 && paper < scrapbookPapers.length
          ? paper
          : 0,
      pattern: scrapbookPatterns.containsKey(data['pattern'])
          ? data['pattern'] as String
          : 'plain',
      layers: layers,
    );
  }
}

/// The stored data of a scrapbook entry. `media` lists every referenced
/// photo plus the rendered [preview], so backups and transfers include them.
Json scrapbookData(
  ScrapbookDoc doc, {
  required String title,
  required String date,
  String? preview,
  String? journal,
  String? createdAt,
}) => {
  ...doc.toJson(),
  'title': title,
  'date': date,
  'createdAt': ?createdAt,
  'preview': ?preview,
  'journal': ?journal,
  'media': {?preview, ...doc.photos}.toList(),
};

/// Strict, bounded check of a stored scrapbook (imports, transfers, saves).
bool validScrapbook(Json data) {
  if (data['purged'] == true) return true;
  final title = data['title'], date = data['date'], paper = data['paper'];
  final layers = data['layers'], media = data['media'];
  final preview = data['preview'], journal = data['journal'];
  final created = data['createdAt'];
  if (title is! String ||
      title.trim().isEmpty ||
      title.length > 170 ||
      date is! String ||
      date.length != 10 ||
      DateTime.tryParse(date) == null ||
      created != null &&
          (created is! String || DateTime.tryParse(created) == null) ||
      paper is! int ||
      paper < 0 ||
      paper >= scrapbookPapers.length ||
      !scrapbookPatterns.containsKey(data['pattern']) ||
      layers is! List ||
      layers.length > maxScrapbookLayers ||
      media is! List ||
      media.length > maxScrapbookPhotos + 1 ||
      media.any((name) => !scrapbookMediaName(name)) ||
      media.toSet().length != media.length ||
      preview != null &&
          (!scrapbookMediaName(preview) || !media.contains(preview)) ||
      journal != null && (journal is! String || journal.length != 36)) {
    return false;
  }
  try {
    if (utf8.encode(jsonEncode(data)).length > maxScrapbookBytes) return false;
  } catch (_) {
    return false;
  }
  final photos = <String>{};
  for (final layer in layers) {
    if (layer is! Map) return false;
    switch (layer['type']) {
      case null || 'text':
        if (!validPrintTextLayer(layer)) return false;
      case 'photo':
        final name = layer['media'];
        if (!scrapbookMediaName(name) ||
            !media.contains(name) ||
            !_placement(layer, _photoScale) ||
            !_inRange(layer['aspect'], _minAspect, _maxAspect) ||
            !scrapbookFrames.containsKey(layer['frame']) ||
            layer.containsKey('crop') && !ScrapCrop.valid(layer['crop']) ||
            layer.length > (layer.containsKey('crop') ? 10 : 9)) {
          return false;
        }
        photos.add(name as String);
        if (photos.length > maxScrapbookPhotos) return false;
      case 'tape':
        final style = layer['style'];
        if (style is! int ||
            style < 0 ||
            style >= scrapbookTapes.length ||
            !_placement(layer, _tapeScale) ||
            layer.length > 7) {
          return false;
        }
      default:
        return false;
    }
  }
  // Every attachment is a placed photo or the rendered preview.
  return media.every((name) => name == preview || photos.contains(name));
}

bool _inRange(Object? value, double low, double high) =>
    value is num && value.isFinite && value >= low && value <= high;

bool _placement(Map layer, (double, double) scale) =>
    _inRange(layer['x'], 0, 1) &&
    _inRange(layer['y'], 0, 1) &&
    _inRange(layer['scale'], scale.$1, scale.$2) &&
    _inRange(layer['rotation'], -pi - 1e-6, pi + 1e-6) &&
    (layer['locked'] == null || layer['locked'] is bool);

/// Checks a scrapbook record, including trashed and purged tombstones.
bool validScrapbookEntry(Entry entry) =>
    entry.kind == scrapbookKind && validScrapbook(entry.data);

// ---------------------------------------------------------------------------
// Painting (shared by the editor, the export and tests).

/// The photo rectangle itself (inside any frame), around the layer centre.
Rect _photoRect(ScrapLayer layer, Size size) {
  final width = layer.scale * size.width;
  return Rect.fromCenter(
    center: Offset.zero,
    width: width,
    height: width / layer.aspect,
  );
}

EdgeInsets _framePadding(ScrapLayer layer, Size size) {
  final width = layer.scale * size.width;
  return switch (layer.frame) {
    'polaroid' => EdgeInsets.fromLTRB(
      width * .05,
      width * .05,
      width * .05,
      width * .2,
    ),
    'border' => EdgeInsets.all(width * .035),
    _ => EdgeInsets.zero,
  };
}

Rect _tapeRect(ScrapLayer layer, Size size) {
  final width = layer.scale * size.width;
  return Rect.fromCenter(
    center: Offset.zero,
    width: width,
    height: min(width * .3, size.width * .075),
  );
}

/// A layer's bounds around its own centre, before rotation.
Rect scrapLayerBounds(ScrapLayer layer, Size size) => switch (layer.kind) {
  ScrapLayerKind.photo => _framePadding(
    layer,
    size,
  ).inflateRect(_photoRect(layer, size)),
  ScrapLayerKind.tape => _tapeRect(layer, size),
  ScrapLayerKind.print => printLayerBounds(layer.print!, size),
};

/// The topmost unlocked-or-locked layer under [point] (page coordinates).
int? hitScrapLayer(Offset point, Size size, List<ScrapLayer> layers) {
  for (var index = layers.length - 1; index >= 0; index--) {
    final layer = layers[index];
    final delta = point - Offset(layer.x * size.width, layer.y * size.height);
    final angle = -layer.rotation;
    final local = Offset(
      delta.dx * cos(angle) - delta.dy * sin(angle),
      delta.dx * sin(angle) + delta.dy * cos(angle),
    );
    if (scrapLayerBounds(layer, size).inflate(10).contains(local)) {
      return index;
    }
  }
  return null;
}

void _paintPattern(Canvas canvas, Rect area, String pattern, Color base) {
  final hsl = HSLColor.fromColor(base);
  final ink = hsl
      .withLightness((hsl.lightness - .12).clamp(0, 1))
      .toColor()
      .withValues(alpha: .55);
  final paint = Paint()
    ..color = ink
    ..strokeWidth = max(1, area.width * .003);
  final step = area.width / 18;
  switch (pattern) {
    case 'dots':
      for (var y = area.top + step / 2; y < area.bottom; y += step) {
        final shift = ((y - area.top) / step).floor().isOdd ? step / 2 : 0;
        for (var x = area.left + step / 2 + shift; x < area.right; x += step) {
          canvas.drawCircle(Offset(x, y), step * .09, paint);
        }
      }
    case 'grid':
      for (var x = area.left + step; x < area.right; x += step) {
        canvas.drawLine(Offset(x, area.top), Offset(x, area.bottom), paint);
      }
      for (var y = area.top + step; y < area.bottom; y += step) {
        canvas.drawLine(Offset(area.left, y), Offset(area.right, y), paint);
      }
    case 'lines':
      for (var y = area.top + step * 1.4; y < area.bottom; y += step) {
        canvas.drawLine(Offset(area.left, y), Offset(area.right, y), paint);
      }
      canvas.drawLine(
        Offset(area.left + step * 1.6, area.top),
        Offset(area.left + step * 1.6, area.bottom),
        Paint()
          ..color = const Color(0xffef8fa8).withValues(alpha: .6)
          ..strokeWidth = paint.strokeWidth,
      );
    case 'stripes':
      final band = Paint()..color = ink.withValues(alpha: .18);
      for (var x = area.left; x < area.right; x += step * 2) {
        canvas.drawRect(Rect.fromLTWH(x, area.top, step, area.height), band);
      }
  }
}

void _paintTape(Canvas canvas, ScrapLayer layer, Size size) {
  final rect = _tapeRect(layer, size);
  final (color, pattern, _) = scrapbookTapes[layer.style];
  final teeth = 7;
  final tooth = rect.height / teeth;
  final depth = tooth * .6;
  final path = Path()..moveTo(rect.left, rect.top);
  path.lineTo(rect.right, rect.top);
  for (var i = 0; i < teeth; i++) {
    path.lineTo(rect.right - depth, rect.top + tooth * (i + .5));
    path.lineTo(rect.right, rect.top + tooth * (i + 1));
  }
  path.lineTo(rect.left, rect.bottom);
  for (var i = teeth - 1; i >= 0; i--) {
    path.lineTo(rect.left + depth, rect.top + tooth * (i + .5));
    path.lineTo(rect.left, rect.top + tooth * i);
  }
  path.close();
  canvas.save();
  canvas.clipPath(path);
  canvas.drawRect(rect, Paint()..color = color.withValues(alpha: .82));
  final mark = Paint()
    ..color = const Color(0xffffffff).withValues(alpha: .55)
    ..strokeWidth = rect.height * .12;
  switch (pattern) {
    case 'stripes':
      for (
        var x = rect.left - rect.height;
        x < rect.right;
        x += rect.height * .55
      ) {
        canvas.drawLine(
          Offset(x, rect.bottom),
          Offset(x + rect.height, rect.top),
          mark,
        );
      }
    case 'dots':
      for (
        var x = rect.left + rect.height * .3;
        x < rect.right;
        x += rect.height * .5
      ) {
        canvas.drawCircle(Offset(x, rect.center.dy), rect.height * .1, mark);
      }
    case 'grid':
      mark.strokeWidth = rect.height * .07;
      for (var x = rect.left; x < rect.right; x += rect.height * .33) {
        canvas.drawLine(Offset(x, rect.top), Offset(x, rect.bottom), mark);
      }
      for (var y = rect.top; y < rect.bottom; y += rect.height * .33) {
        canvas.drawLine(Offset(rect.left, y), Offset(rect.right, y), mark);
      }
  }
  canvas.restore();
}

void _paintPhoto(Canvas canvas, ScrapLayer layer, Size size, ui.Image? image) {
  final photo = _photoRect(layer, size);
  final outer = _framePadding(layer, size).inflateRect(photo);
  final radius = layer.frame == 'round' ? photo.width * .08 : photo.width * .01;
  final shadow = RRect.fromRectAndRadius(
    outer.shift(Offset(size.width * .004, size.width * .006)),
    Radius.circular(radius),
  );
  canvas.drawRRect(
    shadow,
    Paint()
      ..color = const Color(0x33000000)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, size.width * .006),
  );
  if (layer.frame == 'polaroid' || layer.frame == 'border') {
    canvas.drawRRect(
      RRect.fromRectAndRadius(outer, Radius.circular(photo.width * .01)),
      Paint()..color = const Color(0xfffffdfa),
    );
  }
  canvas.save();
  canvas.clipRRect(RRect.fromRectAndRadius(photo, Radius.circular(radius)));
  if (image == null) {
    canvas.drawRect(photo, Paint()..color = const Color(0xffe8dde2));
    final icon = Paint()
      ..color = const Color(0xffb9a3ad)
      ..style = PaintingStyle.stroke
      ..strokeWidth = photo.shortestSide * .02;
    canvas.drawCircle(photo.center, photo.shortestSide * .15, icon);
  } else {
    final source = Size(image.width.toDouble(), image.height.toDouble());
    final region = layer.crop?.source(source) ?? Offset.zero & source;
    final fitted = applyBoxFit(BoxFit.cover, region.size, photo.size);
    final src = Alignment.center.inscribe(fitted.source, region);
    canvas.drawImageRect(
      image,
      src,
      photo,
      Paint()..filterQuality = FilterQuality.medium,
    );
  }
  canvas.restore();
}

/// Paints [doc] on a canvas of [size] (page units scaled to [size]).
/// [photos] maps media names to decoded images; missing ones paint a
/// placeholder. [art] holds decoded painted stickers.
void paintScrapbook(
  Canvas canvas,
  Size size,
  ScrapbookDoc doc, {
  Map<String, ui.Image> photos = const {},
  Map<String, ui.Image> art = const {},
  int? selected,
  Color? guide,
}) {
  final area = Offset.zero & size;
  canvas.save();
  canvas.clipRect(area);
  canvas.drawRect(area, Paint()..color = doc.paperColor);
  _paintPattern(canvas, area, doc.pattern, doc.paperColor);
  for (var index = 0; index < doc.layers.length; index++) {
    final layer = doc.layers[index];
    if (layer.kind == ScrapLayerKind.print) {
      paintPrintLayers(canvas, size, [layer.print!], art: art);
    } else {
      canvas.save();
      canvas.translate(layer.x * size.width, layer.y * size.height);
      canvas.rotate(layer.rotation);
      if (layer.kind == ScrapLayerKind.photo) {
        _paintPhoto(canvas, layer, size, photos[layer.media]);
      } else {
        _paintTape(canvas, layer, size);
      }
      canvas.restore();
    }
    if (index == selected && guide != null) {
      canvas.save();
      canvas.translate(layer.x * size.width, layer.y * size.height);
      canvas.rotate(layer.rotation);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          scrapLayerBounds(layer, size).inflate(6),
          const Radius.circular(6),
        ),
        Paint()
          ..color = guide
          ..style = PaintingStyle.stroke
          ..strokeWidth = max(2, size.width * .004),
      );
      canvas.restore();
    }
  }
  canvas.restore();
}

/// Paints with [paint] into a [width] × [height] image and encodes a PNG.
Future<Uint8List> renderPng(
  int width,
  int height,
  void Function(Canvas canvas) paint,
) async {
  final recorder = ui.PictureRecorder();
  paint(Canvas(recorder));
  final picture = recorder.endRecording();
  try {
    final image = await picture.toImage(width, height);
    try {
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      if (bytes == null) throw StateError('PNG encoding failed');
      return bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes);
    } finally {
      image.dispose();
    }
  } finally {
    picture.dispose();
  }
}

/// Renders [doc] at [scrapbookExportScale] (2160 × 2700) as a PNG.
Future<Uint8List> renderScrapbookPng(
  ScrapbookDoc doc, {
  Map<String, ui.Image> photos = const {},
  Map<String, ui.Image> art = const {},
  double scale = scrapbookExportScale,
}) => renderPng(
  (scrapbookPage.width * scale).round(),
  (scrapbookPage.height * scale).round(),
  (canvas) {
    canvas.scale(scale);
    paintScrapbook(canvas, scrapbookPage, doc, photos: photos, art: art);
  },
);

/// Decodes an image file, scaled down so its longer side is at most
/// [maxSide] pixels. Returns null when the file is missing or unreadable.
Future<ui.Image?> decodeImageFile(String path, {int maxSide = 1600}) async {
  try {
    final buffer = await ui.ImmutableBuffer.fromFilePath(path);
    final descriptor = await ui.ImageDescriptor.encoded(buffer);
    try {
      final longest = max(descriptor.width, descriptor.height);
      final factor = longest <= maxSide ? 1.0 : maxSide / longest;
      final codec = await descriptor.instantiateCodec(
        targetWidth: max(1, (descriptor.width * factor).round()),
        targetHeight: max(1, (descriptor.height * factor).round()),
      );
      try {
        return (await codec.getNextFrame()).image;
      } finally {
        codec.dispose();
      }
    } finally {
      descriptor.dispose();
      buffer.dispose();
    }
  } catch (_) {
    return null;
  }
}
