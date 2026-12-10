import 'dart:typed_data';
import 'dart:ui' as ui;

import 'domain.dart';

/// Couple Wallpapers: sizes, templates and the pair split. Rendering lives in
/// `lib/ui/wallpaper.dart`; this file has no widgets.
enum WallpaperTemplate {
  counter('Day counter'),
  hill('Our flower hill'),
  photo('Photo with a date stamp'),
  pair('Matching pair'),
  quote('Quote');

  const WallpaperTemplate(this.label);
  final String label;

  static WallpaperTemplate parse(Object? value) =>
      values.where((item) => item.name == value).firstOrNull ?? counter;
}

/// Which half of a matching pair one phone shows.
enum WallpaperSide { left, right }

/// A wallpaper size in physical pixels (portrait).
class WallpaperTarget {
  const WallpaperTarget(this.label, this.width, this.height);
  final String label;
  final int width, height;

  /// The device screen, rounded to whole pixels and kept portrait.
  factory WallpaperTarget.screen(ui.Size physical) {
    final a = physical.width.round(), b = physical.height.round();
    final width = (a < b ? a : b).clamp(minWallpaperSide, maxWallpaperSide);
    final height = (a < b ? b : a).clamp(minWallpaperSide, maxWallpaperSide);
    return WallpaperTarget('This phone', width, height);
  }

  @override
  bool operator ==(Object other) =>
      other is WallpaperTarget &&
      other.width == width &&
      other.height == height;

  @override
  int get hashCode => Object.hash(width, height);
}

const minWallpaperSide = 320;
const maxWallpaperSide = 4096;

/// Common phone screens, for a partner whose phone differs from this one.
const commonWallpaperTargets = [
  WallpaperTarget('1080 × 2400', 1080, 2400),
  WallpaperTarget('1170 × 2532', 1170, 2532),
  WallpaperTarget('1440 × 3200', 1440, 3200),
  WallpaperTarget('720 × 1600', 720, 1600),
];

/// Every template is laid out on a canvas this many logical pixels wide per
/// phone, then rendered at `target.width / wallpaperDesignWidth` so text and
/// art keep the same proportions on every screen.
const wallpaperDesignWidth = 400.0;

/// How many phones a template spans side by side.
int wallpaperPhones(WallpaperTemplate template) =>
    template == WallpaperTemplate.pair ? 2 : 1;

/// The full canvas in physical pixels. A pair is two screens wide.
({int width, int height}) wallpaperCanvas(
  WallpaperTemplate template,
  WallpaperTarget target,
) => (width: target.width * wallpaperPhones(template), height: target.height);

/// The logical layout size of the canvas.
ui.Size wallpaperLogicalSize(
  WallpaperTemplate template,
  WallpaperTarget target,
) => ui.Size(
  wallpaperDesignWidth * wallpaperPhones(template),
  wallpaperDesignWidth * target.height / target.width,
);

double wallpaperPixelRatio(WallpaperTarget target) =>
    target.width / wallpaperDesignWidth;

/// The physical area of the pair canvas that one phone shows.
ui.Rect wallpaperHalf(WallpaperSide side, WallpaperTarget target) =>
    ui.Rect.fromLTWH(
      side == WallpaperSide.left ? 0 : target.width.toDouble(),
      0,
      target.width.toDouble(),
      target.height.toDouble(),
    );

/// Copies [area] of [source] into a new image of exactly [width] × [height]
/// pixels. Used to split a pair and to absorb rounding in `toImage`.
Future<ui.Image> cropWallpaper(
  ui.Image source,
  ui.Rect area, {
  required int width,
  required int height,
}) {
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  canvas.drawImageRect(
    source,
    area,
    ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    ui.Paint()..filterQuality = ui.FilterQuality.medium,
  );
  final picture = recorder.endRecording();
  return picture.toImage(width, height).whenComplete(picture.dispose);
}

/// One finished wallpaper per phone: one image, or the left and right
/// halves of a pair. The caller disposes [canvas]; the results are new.
Future<List<ui.Image>> wallpaperImages(
  WallpaperTemplate template,
  WallpaperTarget target,
  ui.Image canvas,
) async {
  final full = wallpaperCanvas(template, target);
  if (wallpaperPhones(template) == 1) {
    return [
      await cropWallpaper(
        canvas,
        ui.Rect.fromLTWH(
          0,
          0,
          canvas.width.toDouble(),
          canvas.height.toDouble(),
        ),
        width: full.width,
        height: full.height,
      ),
    ];
  }
  // Map the target halves onto the rendered canvas, which may be a pixel
  // larger than requested.
  final sx = canvas.width / full.width, sy = canvas.height / full.height;
  return [
    for (final side in WallpaperSide.values)
      await cropWallpaper(
        canvas,
        () {
          final half = wallpaperHalf(side, target);
          return ui.Rect.fromLTWH(
            half.left * sx,
            half.top * sy,
            half.width * sx,
            half.height * sy,
          );
        }(),
        width: target.width,
        height: target.height,
      ),
  ];
}

Future<Uint8List> wallpaperPng(ui.Image image) async {
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  if (data == null) throw const FormatException('The image could not be made.');
  return data.buffer.asUint8List();
}

/// Original bundled quotes. Keys are English; `vi_labels.dart` translates.
const wallpaperQuotes = [
  'You are my favourite place to be.',
  'Every day with you is a little adventure.',
  'Home is wherever we are together.',
  'Our little world, one day at a time.',
  'Still choosing you, every single day.',
  'Two hearts, one sky.',
];

const wallpaperQuoteLimit = 120;
const wallpaperCaptionLimit = 40;

/// Trims user text for a wallpaper and bounds its length.
String wallpaperText(String value, int limit) {
  final text = value.trim().replaceAll(RegExp(r'\s+'), ' ');
  return text.length <= limit ? text : text.substring(0, limit).trimRight();
}

/// Whether a stored media name is a still image a wallpaper can use.
bool wallpaperImageName(String name) =>
    RegExp(r'\.(jpe?g|png|webp|heic|heif|gif)$').hasMatch(name.toLowerCase());

/// The design last used, kept in device preferences so the generator opens
/// where the person left it. Nothing personal is stored here.
const wallpaperDesignKey = 'wallpaperDesign';

Json wallpaperDesign({
  required WallpaperTemplate template,
  required String palette,
  required int quote,
}) => {'template': template.name, 'palette': palette, 'quote': quote};

bool validWallpaperDesign(Object? value) {
  if (value is! Map) return false;
  final template = value['template'], palette = value['palette'];
  final quote = value['quote'];
  return template is String &&
      WallpaperTemplate.values.any((item) => item.name == template) &&
      palette is String &&
      palette.length <= 24 &&
      quote is int &&
      quote >= 0 &&
      quote < wallpaperQuotes.length;
}
