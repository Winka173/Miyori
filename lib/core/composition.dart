import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import 'print_layers.dart';

enum PrintLayout {
  strip,
  grid,
  split,
  heart,
  mirror,
  overlap,
  polaroid,
  film,
  editorial,
}

class PrintTemplate {
  const PrintTemplate(
    this.name,
    this.layout,
    this.paper,
    this.ink, {
    this.plus = false,
  });
  final String name;
  final PrintLayout layout;
  final Color paper, ink;
  final bool plus;
}

const templates = [
  PrintTemplate(
    'Silver Reel',
    PrintLayout.film,
    Color(0xff271e2d),
    Color(0xfff8f0dc),
  ),
  PrintTemplate(
    'Seoul Studio',
    PrintLayout.strip,
    Color(0xffeee2ff),
    Color(0xff412c54),
  ),
  PrintTemplate(
    'Sunday Polaroid',
    PrintLayout.polaroid,
    Color(0xffffecd0),
    Color(0xff563b43),
  ),
  PrintTemplate(
    'Quiet Monochrome',
    PrintLayout.grid,
    Color(0xfff6f4ee),
    Color(0xff19171d),
  ),
  PrintTemplate(
    'Apricot Split',
    PrintLayout.split,
    Color(0xffffd0b5),
    Color(0xff643749),
  ),
  PrintTemplate(
    'Two of a Kind',
    PrintLayout.mirror,
    Color(0xffdce9cf),
    Color(0xff24463a),
  ),
  PrintTemplate(
    'Rose Cutout',
    PrintLayout.heart,
    Color(0xffffc2d2),
    Color(0xff652546),
    plus: true,
  ),
  PrintTemplate(
    'Stay Close',
    PrintLayout.overlap,
    Color(0xffd6c9ff),
    Color(0xff3c285f),
    plus: true,
  ),
  PrintTemplate(
    'Small Hours',
    PrintLayout.editorial,
    Color(0xff292543),
    Color(0xfffef1da),
    plus: true,
  ),
  PrintTemplate(
    'Winter Letter',
    PrintLayout.polaroid,
    Color(0xffd9e6f2),
    Color(0xff273e6a),
    plus: true,
  ),
  PrintTemplate(
    'Orbit for Two',
    PrintLayout.split,
    Color(0xff332552),
    Color(0xfff2d4ff),
    plus: true,
  ),
  PrintTemplate(
    'Summer Daze',
    PrintLayout.grid,
    Color(0xffffdc85),
    Color(0xff572d61),
    plus: true,
  ),
  PrintTemplate(
    'Birthday Confetti',
    PrintLayout.overlap,
    Color(0xfff8b5ae),
    Color(0xff652b58),
    plus: true,
  ),
  PrintTemplate(
    'Anniversary Edition',
    PrintLayout.editorial,
    Color(0xff752c4f),
    Color(0xffffe0bd),
    plus: true,
  ),
  PrintTemplate(
    'After Midnight',
    PrintLayout.film,
    Color(0xff151e2d),
    Color(0xff8de1c5),
    plus: true,
  ),
  PrintTemplate(
    'Garden Sprites',
    PrintLayout.mirror,
    Color(0xffdff0db),
    Color(0xff39594c),
    plus: true,
  ),
];

class PrintStyle {
  const PrintStyle(
    this.template, {
    this.caption = '',
    this.sticker = '',
    this.date = '',
    this.filter = 'Original',
    this.brightness = 0,
    this.contrast = 1,
    this.saturation = 1,
    this.warmth = 0,
    this.grain = 0,
    this.blur = 0,
    this.vignette = 0,
    this.border = 18,
    this.background,
    this.frames = const {},
    this.layers = const [],
  });
  final PrintTemplate template;
  final String caption, sticker, date, filter;
  final double brightness,
      contrast,
      saturation,
      warmth,
      grain,
      blur,
      vignette,
      border;
  final Color? background;
  final Map<int, PrintFrameEdit> frames;
  final List<PrintLayer> layers;

  ColorFilter get grade {
    final sat = filter == 'Monochrome'
        ? 0.0
        : saturation * (filter == 'Faded' ? .63 : 1.0);
    final hot =
        warmth +
        (filter == 'Honey'
            ? 17
            : filter == 'Cool blue'
            ? -14
            : 0);
    final bias = brightness + 127 * (1 - contrast);
    final r = .213 * (1 - sat), g = .715 * (1 - sat), b = .072 * (1 - sat);
    return ColorFilter.matrix([
      (r + sat) * contrast,
      g * contrast,
      b * contrast,
      0,
      bias + hot,
      r * contrast,
      (g + sat) * contrast,
      b * contrast,
      0,
      bias + hot * .18,
      r * contrast,
      g * contrast,
      (b + sat) * contrast,
      0,
      bias - hot,
      0,
      0,
      0,
      1,
      0,
    ]);
  }
}

class PrintFrameEdit {
  const PrintFrameEdit({
    this.zoom = 1,
    this.x = 0,
    this.y = 0,
    this.turns = 0,
    this.flip = false,
    this.fit = false,
  });

  final double zoom, x, y;
  final int turns;
  final bool flip, fit;

  PrintFrameEdit copyWith({
    double? zoom,
    double? x,
    double? y,
    int? turns,
    bool? flip,
    bool? fit,
  }) => PrintFrameEdit(
    zoom: zoom ?? this.zoom,
    x: x ?? this.x,
    y: y ?? this.y,
    turns: turns ?? this.turns,
    flip: flip ?? this.flip,
    fit: fit ?? this.fit,
  );

  Map<String, Object> toJson() => {
    'zoom': zoom,
    'x': x,
    'y': y,
    'turns': turns,
    'flip': flip,
    'fit': fit,
  };

  factory PrintFrameEdit.fromJson(Object? value) {
    final data = value is Map ? value : const {};
    double number(String key, double fallback, double low, double high) {
      final value = data[key];
      return value is num && value.isFinite
          ? value.toDouble().clamp(low, high)
          : fallback;
    }

    return PrintFrameEdit(
      zoom: number('zoom', 1, 1, 3),
      x: number('x', 0, -1, 1),
      y: number('y', 0, -1, 1),
      turns: number('turns', 0, 0, 3).toInt(),
      flip: data['flip'] == true,
      fit: data['fit'] == true,
    );
  }
}

void paintPrintFrame(
  Canvas canvas,
  ui.Image image,
  Rect slot,
  PrintFrameEdit edit,
  Paint paint,
) {
  final rotated = edit.turns.isOdd;
  final original = Size(image.width.toDouble(), image.height.toDouble());
  final frame = rotated ? Size(slot.height, slot.width) : slot.size;
  final size = applyBoxFit(
    edit.fit ? BoxFit.contain : BoxFit.cover,
    original,
    frame,
  );
  final alignment = switch (edit.turns) {
    1 => Alignment(edit.y, -edit.x),
    2 => Alignment(-edit.x, -edit.y),
    3 => Alignment(-edit.y, edit.x),
    _ => Alignment(edit.x, edit.y),
  };
  final crop = alignment.inscribe(
    size.source / edit.zoom,
    Offset.zero & original,
  );
  final destination = Alignment.center.inscribe(
    size.destination,
    Rect.fromCenter(
      center: Offset.zero,
      width: frame.width,
      height: frame.height,
    ),
  );
  canvas.save();
  canvas.translate(slot.center.dx, slot.center.dy);
  if (edit.flip) canvas.scale(-1, 1);
  canvas.rotate(edit.turns * pi / 2);
  canvas.drawImageRect(image, crop, destination, paint);
  canvas.restore();
}

class PrintGeometry {
  PrintGeometry(this.layout, this.count, this.margin);

  final PrintLayout layout;
  final int count;
  final double margin;

  bool get _strip => layout == PrintLayout.strip || layout == PrintLayout.film;
  double get width => _strip ? 345 : 600;
  double get rowHeight => _strip ? 285 : 260;
  int get columns => _strip
      ? 1
      : layout == PrintLayout.grid
      ? min(4, count)
      : 2;
  double get cellWidth => (width - 2 * margin) / columns;
  Size get size => Size(width, 100 + rowHeight * (count / columns).ceil());

  bool mirrored(int index) =>
      layout == PrintLayout.mirror && index % columns == 1;

  Rect frame(int index) {
    final column = index % columns;
    final displacement = layout == PrintLayout.overlap
        ? (column == 0 ? 16.0 : -14.0)
        : 0.0;
    return Rect.fromLTWH(
      margin + column * cellWidth + displacement,
      62 + index ~/ columns * rowHeight,
      cellWidth - (columns > 1 && layout != PrintLayout.split ? 10 : 0),
      rowHeight - (layout == PrintLayout.polaroid ? 31 : 12),
    );
  }
}

Future<Uint8List> composePrint(
  List<File> files,
  PrintStyle style, {
  int width = 1600,
  ui.Image? decoration,
}) async {
  if (![2, 4, 6, 8].contains(files.length) || width < 320 || width > 2400) {
    throw const FormatException('Choose 2, 4, 6, or 8 frames.');
  }
  final template = style.template;
  final geometry = PrintGeometry(template.layout, files.length, style.border);
  final h = geometry.rowHeight,
      w = geometry.width,
      height = geometry.size.height;
  final columns = geometry.columns;
  // Keep long strips within a single texture and a bounded raster allocation.
  final outputWidth = min(
    width,
    min((8192 * w / height).floor(), sqrt(12000000 * w / height).floor()),
  );
  final scale = outputWidth / w;
  final paper = style.background ?? template.paper;
  final foreground = style.background == null
      ? template.ink
      : paper.computeLuminance() > .42
      ? Colors.black
      : Colors.white;
  final recorder = ui.PictureRecorder();
  final c = Canvas(recorder)..scale(scale);
  final images = <ui.Image>[];
  try {
    c.drawRect(Rect.fromLTWH(0, 0, w, height), Paint()..color = paper);
    final margin = style.border;
    final cellWidth = geometry.cellWidth;
    for (var i = 0; i < files.length; i++) {
      final content = await files[i].readAsBytes();
      final codec = await ui.instantiateImageCodec(
        content,
        targetWidth: min(1120, (cellWidth * scale).ceil()),
        allowUpscaling: false,
      );
      late final ui.FrameInfo frame;
      try {
        frame = await codec.getNextFrame();
      } finally {
        codec.dispose();
      }
      final image = frame.image;
      images.add(image);
      final row = i ~/ columns, col = i % columns;
      final rect = geometry.frame(i);
      c.save();
      c.translate(rect.center.dx, rect.center.dy);
      final angle = template.layout == PrintLayout.overlap
          ? (col == 0 ? -.11 : .094)
          : template.layout == PrintLayout.polaroid
          ? (i.isEven ? -.026 : .022)
          : 0.0;
      c.rotate(angle);
      c.translate(-rect.center.dx, -rect.center.dy);
      if (template.layout == PrintLayout.polaroid ||
          template.layout == PrintLayout.overlap) {
        c.drawRect(
          Rect.fromLTRB(
            rect.left - 4,
            rect.top - 4,
            rect.right + 4,
            rect.bottom + 19,
          ),
          Paint()..color = Colors.white,
        );
      }
      if (template.layout == PrintLayout.heart) {
        final x = rect.left, y = rect.top, dx = rect.width, dy = rect.height;
        c.clipPath(
          Path()
            ..moveTo(x + dx * .5, y + dy * .94)
            ..cubicTo(
              x + dx * .16,
              y + dy * .71,
              x - dx * .15,
              y + dy * .32,
              x + dx * .15,
              y + dy * .16,
            )
            ..cubicTo(
              x + dx * .30,
              y + dy * .04,
              x + dx * .43,
              y + dy * .09,
              x + dx * .5,
              y + dy * .26,
            )
            ..cubicTo(
              x + dx * .75,
              y - dy * .09,
              x + dx * 1.1,
              y + dy * .13,
              x + dx * .95,
              y + dy * .49,
            )
            ..cubicTo(
              x + dx * .84,
              y + dy * .67,
              x + dx * .67,
              y + dy * .82,
              x + dx * .5,
              y + dy * .94,
            )
            ..close(),
        );
      } else {
        final radius = template.layout == PrintLayout.strip
            ? 12.0
            : template.layout == PrintLayout.grid
            ? 4.0
            : 0.0;
        c.clipRRect(RRect.fromRectAndRadius(rect, Radius.circular(radius)));
      }
      if (geometry.mirrored(i)) {
        c.translate(rect.center.dx * 2, 0);
        c.scale(-1, 1);
      }
      paintPrintFrame(
        c,
        image,
        rect,
        style.frames[i] ?? const PrintFrameEdit(),
        Paint()
          ..filterQuality = FilterQuality.medium
          ..colorFilter = style.grade
          ..imageFilter = (style.blur > 0
              ? ui.ImageFilter.blur(sigmaX: style.blur, sigmaY: style.blur)
              : null),
      );
      if (style.vignette > 0) {
        c.drawRect(
          rect,
          Paint()
            ..shader = RadialGradient(
              colors: [
                Colors.transparent,
                Colors.black.withValues(alpha: style.vignette),
              ],
              radius: .71,
            ).createShader(rect),
        );
      }
      final grain = Random(i + 110);
      for (var j = 0; j < (style.grain * 2000).round(); j++) {
        c.drawCircle(
          Offset(
            rect.left + grain.nextDouble() * rect.width,
            rect.top + grain.nextDouble() * rect.height,
          ),
          .63,
          Paint()
            ..color = (j.isEven ? Colors.black : Colors.white).withValues(
              alpha: .25,
            ),
        );
      }
      c.restore();
      if (template.layout == PrintLayout.film) {
        for (var hole = 0; hole < 7; hole++) {
          for (final x in [5.0, w - 12]) {
            c.drawRRect(
              RRect.fromRectAndRadius(
                Rect.fromLTWH(x, 67 + h * row + hole * 37, 7, 14),
                const Radius.circular(2),
              ),
              Paint()..color = foreground.withValues(alpha: .82),
            );
          }
        }
      }
    }
    void printText(
      String value,
      double x,
      double y,
      double size,
      TextAlign align, {
      double? maxWidth,
    }) {
      if (value.isEmpty) return;
      final text = TextPainter(
        textDirection: TextDirection.ltr,
        textAlign: align,
        maxLines: 1,
        ellipsis: '…',
        text: TextSpan(
          text: value,
          style: TextStyle(
            color: foreground,
            fontFamily: 'Fraunces',
            fontSize: size,
          ),
        ),
      );
      final available = maxWidth ?? w - 2 * margin;
      text.layout(minWidth: available, maxWidth: available);
      text.paint(c, Offset(x, y));
      text.dispose();
    }

    printText(
      template.layout == PrintLayout.editorial
          ? 'MIYORI / TWO PEOPLE'
          : 'Miyori',
      margin,
      15,
      template.layout == PrintLayout.editorial ? 31 : 22,
      TextAlign.left,
    );
    if (decoration != null) {
      c.drawImageRect(
        decoration,
        Rect.fromLTWH(
          0,
          0,
          decoration.width.toDouble(),
          decoration.height.toDouble(),
        ),
        Rect.fromLTWH(w - max(80.0, margin + 62), 0, 64, 62),
        Paint()..filterQuality = FilterQuality.medium,
      );
    } else {
      printText(style.sticker, w - 84, 12, 25, TextAlign.right, maxWidth: 65);
    }
    printText(
      style.caption,
      margin,
      height - 32,
      15,
      TextAlign.left,
      maxWidth: w * .58,
    );
    printText(
      style.date,
      w - 135,
      height - 31,
      13,
      TextAlign.right,
      maxWidth: 119,
    );
    paintPrintLayers(c, geometry.size, style.layers);
    final picture = recorder.endRecording();
    try {
      final result = await picture.toImage(
        outputWidth,
        (height * scale).round(),
      );
      try {
        final bytes = await result.toByteData(format: ui.ImageByteFormat.png);
        return bytes!.buffer.asUint8List(
          bytes.offsetInBytes,
          bytes.lengthInBytes,
        );
      } finally {
        result.dispose();
      }
    } finally {
      picture.dispose();
    }
  } finally {
    for (final image in images) {
      image.dispose();
    }
  }
}

const boothModes = <String, List<String>>{
  'Matching Pose': [
    'Face center',
    'Tilt your head slightly in',
    'Lift one hand',
    'Match the expression',
  ],
  'Heart Challenge': [
    'Raise one hand beside your face',
    'Curve your arm toward the middle',
    'Point your fingers inward',
    'Make a tiny hand heart',
  ],
  'Long Distance Hug': [
    'Reach toward the middle',
    'Open your arms wide',
    'Lean in and smile',
    'Close your eyes and pretend they’re there',
  ],
  'Mirror Pose': [
    'Turn your shoulder inward',
    'Hold your hand up',
    'Look toward the middle',
    'Copy the shape in reverse',
  ],
  'Surprise Photobooth': [
    'Pull a funny face',
    'Make a silent cheer',
    'Choose your own angle',
    'Finish with a surprise',
  ],
  'Same Moment': [
    'Agree on a time together',
    'Show what is around you',
    'Capture how today feels',
    'Take a portrait for each other',
  ],
  'Custom Pose': ['Follow your custom instruction'],
  'Free Style': ['Take the photo your way'],
};
const photoChallenges = [
  'Show the light where you are',
  'Match your favorite color',
  'Show something from your morning',
  'Recreate a photo from your first month',
  'Photograph your view of the sky',
  'Try an exaggerated mirror pose',
  'Make a postcard for your partner',
  'Hold up something that reminds you of them',
];
