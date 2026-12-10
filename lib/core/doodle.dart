import 'domain.dart';
import 'print_layers.dart';
import 'storage.dart';

/// Love Doodle limits. Older doodles have only `paper` and `strokes`; newer
/// ones may add a background `photo` (an app-private media reference, also
/// listed in `media`) and text or sticker `layers` drawn above the strokes.
const maxDoodleStrokeCount = 72, maxDoodleStrokeLength = 280;
const maxDoodleLayers = 12;
const doodlePaperCount = 4;

final _mediaName = RegExp(
  r'^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}\.[a-z0-9]{1,8}$',
);

/// Checks the drawing part of a doodle journal entry. [media] is the
/// entry's attachment list: the rendered drawing, plus the photo if any.
bool validDoodle(Json data, List<String> media) {
  final paper = data['paper'], strokes = data['strokes'];
  final layers = data['layers'], photo = data['photo'];
  if (paper is! int ||
      paper < 0 ||
      paper >= doodlePaperCount ||
      strokes is! List ||
      strokes.length > maxDoodleStrokeCount ||
      layers != null &&
          (layers is! List ||
              layers.length > maxDoodleLayers ||
              layers.any((layer) => !validPrintTextLayer(layer))) ||
      photo != null &&
          (photo is! String ||
              !_mediaName.hasMatch(photo) ||
              isVideo(photo) ||
              !media.contains(photo)) ||
      media.length != (photo == null ? 1 : 2) ||
      strokes.isEmpty && (layers is! List || layers.isEmpty)) {
    return false;
  }
  for (final stroke in strokes) {
    if (stroke is! Map) return false;
    final width = stroke['width'],
        color = stroke['color'],
        points = stroke['points'];
    if (width is! num ||
        !width.isFinite ||
        width <= 0 ||
        width > .12 ||
        color != null && (color is! int || color < 0 || color > 0xffffffff) ||
        points is! List ||
        points.isEmpty ||
        points.length > maxDoodleStrokeLength ||
        points.any(
          (point) =>
              point is! List ||
              point.length != 2 ||
              point.any(
                (axis) =>
                    axis is! num || !axis.isFinite || axis < 0 || axis > 1,
              ),
        )) {
      return false;
    }
  }
  return true;
}
