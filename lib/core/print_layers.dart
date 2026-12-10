import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

const maxPrintLayers = 16;
const printLayerFonts = ['Fraunces', 'Jakarta'];

/// Painted Kẹo bông print stickers (`assets/illustrations/keobong/stickers/`)
/// and the glyph each one falls back to in older app versions, which only
/// read a layer's `text`.
const printStickers = <String, (String glyph, String label)>{
  'heart': ('♡', 'Heart'),
  'daisy': ('✿', 'Daisy'),
  'sparkle': ('✦', 'Sparkle'),
  'cloud': ('☁', 'Cloud'),
  'rainbow': ('✦', 'Rainbow'),
  'moon': ('☾', 'Moon'),
  'bow': ('⌁', 'Ribbon'),
  'blossom': ('✿', 'Blossom'),
  'snowflake': ('❄', 'Snowflake'),
  'strawberry': ('♡', 'Strawberry'),
  'sun': ('☀', 'Sun'),
  'loveletter': ('✉', 'Love letter'),
  'bubbletea': ('♡', 'Bubble tea'),
  'cupcake': ('♡', 'Cupcake'),
  'clover': ('✿', 'Clover'),
  'balloons': ('♡', 'Balloons'),
  'chick': ('♡', 'Chick'),
  'rose': ('✿', 'Rose'),
  'star': ('★', 'Star'),
  'leaf': ('❦', 'Leaf'),
  'butterfly': ('♡', 'Butterfly'),
  'shell': ('♡', 'Seashell'),
  'starfish': ('★', 'Starfish'),
  'mushroom': ('♡', 'Mushroom'),
  'cherry': ('♡', 'Cherries'),
  'lollipop': ('♡', 'Lollipop'),
  'ladybug': ('♡', 'Ladybug'),
};

final _stickerImages = <String, Future<ui.Image?>>{};

/// Decodes the painted stickers the [layers] use (cached for the session).
/// A sticker that fails to load is left out, so its glyph prints instead.
Future<Map<String, ui.Image>> loadPrintStickers(Iterable<PrintLayer> layers) =>
    loadStickerArt({for (final l in layers) ?l.art});

/// Decodes the painted stickers with these [printStickers] ids (cached).
Future<Map<String, ui.Image>> loadStickerArt(Iterable<String> ids) async {
  final images = <String, ui.Image>{};
  for (final id in ids.toSet()) {
    final image = await _stickerImages.putIfAbsent(id, () async {
      try {
        final data = await rootBundle.load(
          'assets/illustrations/keobong/stickers/sticker-$id.webp',
        );
        final codec = await ui.instantiateImageCodec(
          data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
          targetWidth: 384,
        );
        return (await codec.getNextFrame()).image;
      } catch (_) {
        return null;
      }
    });
    if (image != null) images[id] = image;
  }
  return images;
}

/// Freehand doodle limits: they keep a print recipe small enough to sync.
const maxDoodleStrokes = 48;
const maxStrokePoints = 400;
const maxDoodlePoints = 4000;

/// Brush widths are a fraction of the print width.
const minDoodleWidth = .003, maxDoodleWidth = .04;

/// One freehand stroke; [points] are normalised (0–1) print coordinates.
class PrintStroke {
  const PrintStroke(
    this.points, {
    this.color = const Color(0xffffffff),
    this.width = .01,
  });

  final List<Offset> points;
  final Color color;
  final double width;

  PrintStroke add(Offset point) =>
      PrintStroke([...points, point], color: color, width: width);

  Map<String, Object> toJson() => {
    'color': color.toARGB32(),
    'width': width,
    'points': [
      for (final point in points) ...[
        (point.dx * 10000).round() / 10000,
        (point.dy * 10000).round() / 10000,
      ],
    ],
  };

  static PrintStroke? fromJson(Object? value, int budget) {
    if (value is! Map) return null;
    final raw = value['points'];
    if (raw is! List) return null;
    final points = <Offset>[];
    for (var i = 0; i + 1 < raw.length; i += 2) {
      if (points.length >= min(maxStrokePoints, budget)) break;
      final x = raw[i], y = raw[i + 1];
      if (x is! num || y is! num || !x.isFinite || !y.isFinite) return null;
      points.add(Offset(x.toDouble().clamp(-1, 2), y.toDouble().clamp(-1, 2)));
    }
    if (points.isEmpty) return null;
    final color = value['color'], width = value['width'];
    return PrintStroke(
      points,
      color: color is int && color >= 0 && color <= 0xffffffff
          ? Color(color)
          : const Color(0xffffffff),
      width: width is num && width.isFinite
          ? width.toDouble().clamp(minDoodleWidth, maxDoodleWidth)
          : .01,
    );
  }
}

class PrintLayer {
  const PrintLayer(
    this.text, {
    this.x = .5,
    this.y = .5,
    this.scale = .065,
    this.rotation = 0,
    this.opacity = 1,
    this.color = const Color(0xffffffff),
    this.font = 'Fraunces',
    this.align = TextAlign.center,
    this.shadow = true,
    this.locked = false,
    this.art,
  }) : strokes = const [];

  /// A freehand layer: [strokes] are drawn in print space and then moved,
  /// scaled and rotated around the print centre like any other layer.
  const PrintLayer.doodle(
    this.strokes, {
    this.x = .5,
    this.y = .5,
    this.scale = .065,
    this.rotation = 0,
    this.opacity = 1,
    this.locked = false,
  }) : text = '',
       font = 'Fraunces',
       art = null,
       color = const Color(0xffffffff),
       align = TextAlign.center,
       shadow = false;

  final String text, font;

  /// Freehand strokes; non-empty only for doodle layers.
  final List<PrintStroke> strokes;
  bool get doodle => strokes.isNotEmpty;

  /// A [printStickers] id drawn instead of [text] when its image is loaded.
  final String? art;
  final double x, y, scale, rotation, opacity;
  final Color color;
  final TextAlign align;
  final bool shadow, locked;

  PrintLayer copyWith({
    String? text,
    double? x,
    double? y,
    double? scale,
    double? rotation,
    double? opacity,
    Color? color,
    String? font,
    TextAlign? align,
    bool? shadow,
    bool? locked,
    List<PrintStroke>? strokes,
  }) => doodle
      ? PrintLayer.doodle(
          strokes ?? this.strokes,
          x: x ?? this.x,
          y: y ?? this.y,
          scale: scale ?? this.scale,
          rotation: rotation ?? this.rotation,
          opacity: opacity ?? this.opacity,
          locked: locked ?? this.locked,
        )
      : PrintLayer(
          text ?? this.text,
          x: x ?? this.x,
          y: y ?? this.y,
          scale: scale ?? this.scale,
          rotation: rotation ?? this.rotation,
          opacity: opacity ?? this.opacity,
          color: color ?? this.color,
          font: font ?? this.font,
          align: align ?? this.align,
          shadow: shadow ?? this.shadow,
          locked: locked ?? this.locked,
          art: art,
        );

  /// Doodles carry no `text`, so app versions without doodles skip them.
  Map<String, Object> toJson() => doodle
      ? {
          'type': 'doodle',
          'x': x,
          'y': y,
          'scale': scale,
          'rotation': rotation,
          'opacity': opacity,
          'locked': locked,
          'strokes': [for (final stroke in strokes) stroke.toJson()],
        }
      : _textJson();

  Map<String, Object> _textJson() => {
    'text': text,
    'x': x,
    'y': y,
    'scale': scale,
    'rotation': rotation,
    'opacity': opacity,
    'color': color.toARGB32(),
    'font': font,
    'align': align.name,
    'shadow': shadow,
    'locked': locked,
    'art': ?art,
  };

  /// Reads stored layers. Layer types this version does not know (from a
  /// newer app) are skipped instead of being shown as text.
  static List<PrintLayer> read(Object? value) {
    if (value is! List) return [];
    return [
      for (final item in value.whereType<Map>().take(maxPrintLayers))
        ?switch (item['type']) {
          null || 'text' => switch (item['text']) {
            final String text when text.trim().isNotEmpty => _decode(
              text,
              item,
            ),
            _ => null,
          },
          'doodle' => _decodeDoodle(item),
          _ => null,
        },
    ];
  }

  static PrintLayer? _decodeDoodle(Map data) {
    final raw = data['strokes'];
    if (raw is! List) return null;
    final strokes = <PrintStroke>[];
    var budget = maxDoodlePoints;
    for (final item in raw.take(maxDoodleStrokes)) {
      if (budget <= 0) break;
      final stroke = PrintStroke.fromJson(item, budget);
      if (stroke == null) continue;
      budget -= stroke.points.length;
      strokes.add(stroke);
    }
    if (strokes.isEmpty) return null;
    double number(String key, double fallback, double low, double high) {
      final value = data[key];
      return value is num && value.isFinite
          ? value.toDouble().clamp(low, high)
          : fallback;
    }

    return PrintLayer.doodle(
      strokes,
      x: number('x', .5, .03, .97),
      y: number('y', .5, .03, .97),
      scale: number('scale', .065, .025, .23),
      rotation: number('rotation', 0, -pi, pi),
      opacity: number('opacity', 1, .15, 1),
      locked: data['locked'] == true,
    );
  }

  static PrintLayer _decode(String text, Map data) {
    double number(String key, double fallback, double min, double max) {
      final value = data[key];
      return value is num && value.isFinite
          ? value.toDouble().clamp(min, max)
          : fallback;
    }

    final color = data['color'];
    return PrintLayer(
      text.characters.take(100).toString(),
      x: number('x', .5, .03, .97),
      y: number('y', .5, .03, .97),
      scale: number('scale', .065, .025, .23),
      rotation: number('rotation', 0, -pi, pi),
      opacity: number('opacity', 1, .15, 1),
      color: color is int && color >= 0 && color <= 0xffffffff
          ? Color(color)
          : const Color(0xffffffff),
      font: data['font'] == 'Jakarta' ? 'Jakarta' : 'Fraunces',
      align: switch (data['align']) {
        'left' => TextAlign.left,
        'right' => TextAlign.right,
        _ => TextAlign.center,
      },
      shadow: data['shadow'] != false,
      locked: data['locked'] == true,
      art: printStickers.containsKey(data['art'])
          ? data['art'] as String
          : null,
    );
  }
}

TextPainter _layerText(PrintLayer layer, Size canvas) {
  final size = canvas.width * layer.scale;
  return TextPainter(
    textAlign: layer.align,
    textDirection: TextDirection.ltr,
    maxLines: 4,
    ellipsis: '…',
    text: TextSpan(
      text: layer.text,
      style: TextStyle(
        fontSize: size,
        fontFamily: layer.font,
        color: layer.color.withValues(alpha: layer.color.a * layer.opacity),
        shadows: layer.shadow
            ? [
                Shadow(
                  color: Colors.black.withValues(alpha: .55 * layer.opacity),
                  offset: Offset(size * .06, size * .08),
                  blurRadius: size * .12,
                ),
              ]
            : null,
      ),
    ),
  )..layout(maxWidth: canvas.width * .78);
}

Offset _position(PrintLayer layer, Size size) =>
    Offset(size.width * layer.x, size.height * layer.y);

/// A doodle at the default layer scale draws its strokes one to one.
double _doodleFactor(PrintLayer layer) => layer.scale / .065;

/// Maps a print-space [point] into the normalised stroke space of a doodle
/// [layer], undoing its move, scale and rotation.
Offset doodlePoint(PrintLayer layer, Offset point, Size size) {
  final delta = point - _position(layer, size);
  final angle = -layer.rotation;
  final factor = _doodleFactor(layer);
  final local = Offset(
    (delta.dx * cos(angle) - delta.dy * sin(angle)) / factor,
    (delta.dx * sin(angle) + delta.dy * cos(angle)) / factor,
  );
  return Offset(
    (local.dx + size.width / 2) / size.width,
    (local.dy + size.height / 2) / size.height,
  );
}

/// The strokes' bounds around the layer centre, before rotation.
Rect _doodleBounds(PrintLayer layer, Size size) {
  final factor = _doodleFactor(layer);
  var bounds = Rect.zero;
  var first = true;
  for (final stroke in layer.strokes) {
    final pad = stroke.width * size.width / 2;
    for (final point in stroke.points) {
      final at = Rect.fromCircle(
        center: Offset(
          (point.dx - .5) * size.width,
          (point.dy - .5) * size.height,
        ),
        radius: pad,
      );
      bounds = first ? at : bounds.expandToInclude(at);
      first = false;
    }
  }
  return Rect.fromLTRB(
    bounds.left * factor,
    bounds.top * factor,
    bounds.right * factor,
    bounds.bottom * factor,
  );
}

void _paintDoodle(Canvas canvas, PrintLayer layer, Size size) {
  canvas.save();
  final factor = _doodleFactor(layer);
  canvas.scale(factor);
  canvas.translate(-size.width / 2, -size.height / 2);
  for (final stroke in layer.strokes) {
    final paint = Paint()
      ..color = stroke.color.withValues(alpha: stroke.color.a * layer.opacity)
      ..strokeWidth = stroke.width * size.width
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke
      ..isAntiAlias = true;
    final points = [
      for (final point in stroke.points)
        Offset(point.dx * size.width, point.dy * size.height),
    ];
    if (points.length == 1) {
      canvas.drawCircle(
        points.single,
        paint.strokeWidth / 2,
        paint..style = PaintingStyle.fill,
      );
      continue;
    }
    final path = Path()..moveTo(points.first.dx, points.first.dy);
    for (var i = 1; i < points.length - 1; i++) {
      final middle = (points[i] + points[i + 1]) / 2;
      path.quadraticBezierTo(points[i].dx, points[i].dy, middle.dx, middle.dy);
    }
    path.lineTo(points.last.dx, points.last.dy);
    canvas.drawPath(path, paint);
  }
  canvas.restore();
}

/// Side of a painted sticker: about as tall as its glyph would be.
double _artSide(PrintLayer layer, Size size) => size.width * layer.scale * 1.6;

void paintPrintLayers(
  Canvas canvas,
  Size size,
  List<PrintLayer> layers, {
  int? selected,
  Color? guide,
  Map<String, ui.Image> art = const {},
}) {
  canvas.save();
  canvas.clipRect(Offset.zero & size);
  if (guide != null && selected != null) {
    final safe = Paint()
      ..color = guide.withValues(alpha: .70)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    canvas.drawRect(
      Rect.fromLTRB(
        size.width * .05,
        size.height * .025,
        size.width * .95,
        size.height * .975,
      ),
      safe,
    );
    final layer = layers[selected];
    if (layer.x == .5) {
      canvas.drawLine(
        Offset(size.width / 2, 0),
        Offset(size.width / 2, size.height),
        safe,
      );
    }
    if (layer.y == .5) {
      canvas.drawLine(
        Offset(0, size.height / 2),
        Offset(size.width, size.height / 2),
        safe,
      );
    }
  }
  for (var index = 0; index < layers.length; index++) {
    final layer = layers[index];
    final center = _position(layer, size);
    final image = art[layer.art];
    final painter = image == null && !layer.doodle
        ? _layerText(layer, size)
        : null;
    final side = _artSide(layer, size);
    final bounds = layer.doodle
        ? _doodleBounds(layer, size)
        : Rect.fromCenter(
            center: Offset.zero,
            width: painter?.width ?? side,
            height: painter?.height ?? side,
          );
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(layer.rotation);
    if (layer.doodle) {
      _paintDoodle(canvas, layer, size);
    } else if (image != null) {
      final fit = image.width / image.height;
      final dst = Rect.fromCenter(
        center: Offset.zero,
        width: fit >= 1 ? side : side * fit,
        height: fit >= 1 ? side / fit : side,
      );
      canvas.drawImageRect(
        image,
        Offset.zero & Size(image.width.toDouble(), image.height.toDouble()),
        dst,
        Paint()
          ..filterQuality = FilterQuality.medium
          ..color = Color.fromRGBO(0, 0, 0, layer.opacity),
      );
    } else {
      painter!.paint(canvas, bounds.topLeft);
    }
    if (selected == index && guide != null) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(bounds.inflate(5), const Radius.circular(4)),
        Paint()
          ..color = guide
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
    }
    canvas.restore();
    painter?.dispose();
  }
  canvas.restore();
}

/// Strictly checks one stored text or sticker layer (as written by
/// [PrintLayer.toJson]) without clamping, for validators of other kinds
/// that embed print layers. Doodle layers are rejected.
bool validPrintTextLayer(Object? value) {
  if (value is! Map || value.length > 12) return false;
  if (value['type'] != null && value['type'] != 'text') return false;
  const keys = {
    'type',
    'text',
    'x',
    'y',
    'scale',
    'rotation',
    'opacity',
    'color',
    'font',
    'align',
    'shadow',
    'locked',
    'art',
  };
  if (value.keys.any((key) => !keys.contains(key))) return false;
  bool number(String key, double low, double high) {
    final item = value[key];
    return item == null ||
        item is num && item.isFinite && item >= low && item <= high;
  }

  final text = value['text'], color = value['color'], art = value['art'];
  return text is String &&
      text.trim().isNotEmpty &&
      text.characters.length <= 100 &&
      number('x', .03, .97) &&
      number('y', .03, .97) &&
      number('scale', .025, .23) &&
      number('rotation', -pi - 1e-6, pi + 1e-6) &&
      number('opacity', .15, 1) &&
      (color == null || color is int && color >= 0 && color <= 0xffffffff) &&
      (value['font'] == null || printLayerFonts.contains(value['font'])) &&
      (value['align'] == null ||
          const {'left', 'center', 'right'}.contains(value['align'])) &&
      (value['shadow'] == null || value['shadow'] is bool) &&
      (value['locked'] == null || value['locked'] is bool) &&
      (art == null || printStickers.containsKey(art));
}

/// The [layer]'s bounds around its own centre, before rotation, on a canvas
/// of [size]. Editors that mix print layers with other layer kinds use it
/// for hit tests and selection outlines.
Rect printLayerBounds(PrintLayer layer, Size size) {
  if (layer.doodle) return _doodleBounds(layer, size);
  if (layer.art != null) {
    final side = _artSide(layer, size);
    return Rect.fromCenter(center: Offset.zero, width: side, height: side);
  }
  final painter = _layerText(layer, size);
  final bounds = Rect.fromCenter(
    center: Offset.zero,
    width: painter.width,
    height: painter.height,
  );
  painter.dispose();
  return bounds;
}

int? hitPrintLayer(Offset point, Size size, List<PrintLayer> layers) {
  for (var index = layers.length - 1; index >= 0; index--) {
    final layer = layers[index];
    final delta = point - _position(layer, size);
    final angle = -layer.rotation;
    final rotated = Offset(
      delta.dx * cos(angle) - delta.dy * sin(angle),
      delta.dx * sin(angle) + delta.dy * cos(angle),
    );
    final Rect bounds;
    if (layer.doodle) {
      bounds = _doodleBounds(layer, size).inflate(12);
    } else if (layer.art != null) {
      final side = _artSide(layer, size);
      bounds = Rect.fromCenter(
        center: Offset.zero,
        width: side,
        height: side,
      ).inflate(12);
    } else {
      final painter = _layerText(layer, size);
      bounds = Rect.fromCenter(
        center: Offset.zero,
        width: painter.width,
        height: painter.height,
      ).inflate(12);
      painter.dispose();
    }
    if (bounds.contains(rotated)) return index;
  }
  return null;
}
