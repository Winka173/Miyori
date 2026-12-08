import 'dart:math';

import 'package:material_ui/material_ui.dart';

const maxPrintLayers = 16;
const printLayerFonts = ['Fraunces', 'Jakarta'];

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
  });

  final String text, font;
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
  }) => PrintLayer(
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
  );

  Map<String, Object> toJson() => {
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
  };

  static List<PrintLayer> read(Object? value) {
    if (value is! List) return [];
    return [
      for (final item in value.whereType<Map>().take(maxPrintLayers))
        if (item['text'] case final String text when text.trim().isNotEmpty)
          _decode(text, item),
    ];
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

void paintPrintLayers(
  Canvas canvas,
  Size size,
  List<PrintLayer> layers, {
  int? selected,
  Color? guide,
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
    final painter = _layerText(layer, size);
    final bounds = Rect.fromCenter(
      center: Offset.zero,
      width: painter.width,
      height: painter.height,
    );
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(layer.rotation);
    painter.paint(canvas, bounds.topLeft);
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
    painter.dispose();
  }
  canvas.restore();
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
    final painter = _layerText(layer, size);
    final bounds = Rect.fromCenter(
      center: Offset.zero,
      width: painter.width,
      height: painter.height,
    ).inflate(12);
    painter.dispose();
    if (bounds.contains(rotated)) return index;
  }
  return null;
}
