import 'dart:ui' as ui;

import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:material_ui/material_ui.dart';

import '../core/scrapbook.dart';
import 'design.dart';
import 'strings.dart';

/// Free-form crop of one scrapbook photo. Pops with the chosen
/// [ScrapCrop] ([ScrapCrop.full] when reset), or null when cancelled.
/// The original photo is never changed.
class ScrapCropPage extends StatefulWidget {
  const ScrapCropPage({super.key, required this.image, this.initial});

  /// The decoded photo; null or an error shows the error state.
  final Future<ui.Image?> image;
  final ScrapCrop? initial;

  @override
  State<ScrapCropPage> createState() => _ScrapCropPageState();
}

class _ScrapCropPageState extends State<ScrapCropPage> {
  late ScrapCrop crop = widget.initial ?? ScrapCrop.full;
  CropHandle? _handle;

  static const _step = .02;

  void _set(ScrapCrop next) => setState(() => crop = next);

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const LocalizedText('Crop photo'),
      actions: [
        TextButton(
          onPressed: crop.isFull ? null : () => _set(ScrapCrop.full),
          child: const LocalizedText('Reset'),
        ),
      ],
    ),
    body: SafeArea(
      child: FutureBuilder<ui.Image?>(
        future: widget.image,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(),
                  SizedBox(height: 12),
                  LocalizedText('Opening photo…'),
                ],
              ),
            );
          }
          final image = snapshot.data;
          if (snapshot.hasError || image == null) {
            return Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: Empty(
                  'This photo could not be opened',
                  'The original is unchanged. Try again later.',
                  Icons.broken_image_outlined,
                  localize: true,
                  action: OutlinedButton(
                    onPressed: () => Navigator.pop(context),
                    child: const LocalizedText('Close'),
                  ),
                ),
              ),
            );
          }
          return Column(
            children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Center(child: _cropArea(context, image)),
                ),
              ),
              _actions(context),
            ],
          );
        },
      ),
    ),
  );

  Widget _cropArea(BuildContext context, ui.Image image) {
    final percent =
        '${(crop.width * 100).round()}% × ${(crop.height * 100).round()}%';
    return AspectRatio(
      aspectRatio: image.width / image.height,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final view = constraints.biggest;
          return Semantics(
            label: context.miyoriLabel('Crop area'),
            value: percent,
            customSemanticsActions: {
              for (final (label, next) in [
                ('Move crop left', crop.drag(CropHandle.move, -_step, 0)),
                ('Move crop right', crop.drag(CropHandle.move, _step, 0)),
                ('Move crop up', crop.drag(CropHandle.move, 0, -_step)),
                ('Move crop down', crop.drag(CropHandle.move, 0, _step)),
                ('Make crop smaller', crop.resize(-_step)),
                ('Make crop larger', crop.resize(_step)),
              ])
                CustomSemanticsAction(label: context.miyoriLabel(label)): () =>
                    _set(next),
            },
            child: GestureDetector(
              key: const ValueKey('crop-area'),
              behavior: HitTestBehavior.opaque,
              // The handle is the one under the finger when it went down.
              dragStartBehavior: DragStartBehavior.down,
              onPanStart: (details) =>
                  _handle = cropHandleAt(crop, details.localPosition, view),
              onPanUpdate: (details) {
                final handle = _handle;
                if (handle == null) return;
                _set(
                  crop.drag(
                    handle,
                    details.delta.dx / view.width,
                    details.delta.dy / view.height,
                  ),
                );
              },
              onPanEnd: (_) => _handle = null,
              child: CustomPaint(
                foregroundPainter: _CropPainter(
                  crop,
                  Theme.of(context).colorScheme.primary,
                ),
                child: RawImage(image: image, fit: BoxFit.fill),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _actions(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          context.miyoriLabel(
            'Drag the corners or edges. Drag inside to move.',
          ),
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 8),
        OverflowBar(
          alignment: MainAxisAlignment.end,
          overflowAlignment: OverflowBarAlignment.end,
          spacing: 8,
          overflowSpacing: 8,
          children: [
            IconButton(
              tooltip: context.miyoriLabel('Make crop smaller'),
              onPressed: () => _set(crop.resize(-_step)),
              icon: const Icon(Icons.zoom_in_map),
            ),
            IconButton(
              tooltip: context.miyoriLabel('Make crop larger'),
              onPressed: crop.isFull ? null : () => _set(crop.resize(_step)),
              icon: const Icon(Icons.zoom_out_map),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const LocalizedText('Cancel'),
            ),
            FilledButton.icon(
              onPressed: () => Navigator.pop(context, crop),
              icon: const Icon(Icons.crop),
              label: const LocalizedText('Apply crop'),
            ),
          ],
        ),
      ],
    ),
  );
}

/// Dims the photo outside the crop, then draws its border, a rule-of-thirds
/// grid and handles at the corners and edges.
class _CropPainter extends CustomPainter {
  const _CropPainter(this.crop, this.accent);
  final ScrapCrop crop;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = crop.source(size);
    canvas.drawPath(
      Path.combine(
        PathOperation.difference,
        Path()..addRect(Offset.zero & size),
        Path()..addRect(rect),
      ),
      Paint()..color = const Color(0x99000000),
    );
    final thin = Paint()
      ..color = const Color(0x99ffffff)
      ..strokeWidth = 1;
    for (final third in [1 / 3, 2 / 3]) {
      final x = rect.left + rect.width * third;
      final y = rect.top + rect.height * third;
      canvas.drawLine(Offset(x, rect.top), Offset(x, rect.bottom), thin);
      canvas.drawLine(Offset(rect.left, y), Offset(rect.right, y), thin);
    }
    canvas.drawRect(
      rect,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
    final knob = Paint()..color = Colors.white;
    final ring = Paint()
      ..color = accent
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    for (final point in [
      rect.topLeft,
      rect.topCenter,
      rect.topRight,
      rect.centerRight,
      rect.bottomRight,
      rect.bottomCenter,
      rect.bottomLeft,
      rect.centerLeft,
    ]) {
      canvas.drawCircle(point, 7, knob);
      canvas.drawCircle(point, 7, ring);
    }
  }

  @override
  bool shouldRepaint(_CropPainter old) =>
      old.crop != crop || old.accent != accent;
}
