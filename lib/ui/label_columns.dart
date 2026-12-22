import 'package:material_ui/material_ui.dart';

import 'strings.dart';

/// The first of [options] (most columns first) whose tiles hold every one of
/// [labels] at its full size in two lines, without a break inside a word.
/// Tiles make room for the words; the words never shrink to fit the tiles.
int labelColumns(
  BuildContext context, {
  required Iterable<String> labels,
  required TextStyle? style,
  required double width,
  required double gap,
  required List<int> options,
}) {
  final painter = TextPainter(
    textDirection: TextDirection.ltr,
    textScaler: MediaQuery.textScalerOf(context),
    maxLines: 2,
  );
  final merged = DefaultTextStyle.of(context).style.merge(style);
  bool fits(double tile) => labels.every((label) {
    final text = context.miyoriLabel(label);
    painter.text = TextSpan(text: text, style: merged);
    // Unbounded first: once a word is broken, only its pieces are measured.
    painter.layout();
    if (painter.minIntrinsicWidth > tile) return false;
    painter.layout(maxWidth: tile);
    return !painter.didExceedMaxLines;
  });
  final columns = options.firstWhere(
    (count) => fits((width - gap * (count - 1)) / count),
    orElse: () => options.last,
  );
  painter.dispose();
  return columns;
}
