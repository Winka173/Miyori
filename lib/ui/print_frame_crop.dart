import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../core/composition.dart';
import 'design.dart';
import 'desk.dart';
import 'strings.dart';

class PrintFrameCrop extends StatefulWidget {
  const PrintFrameCrop({
    super.key,
    required this.file,
    required this.frameSize,
    required this.initial,
    required this.mirrored,
  });

  final File file;
  final Size frameSize;
  final PrintFrameEdit initial;
  final bool mirrored;

  @override
  State<PrintFrameCrop> createState() => _PrintFrameCropState();
}

class _PrintFrameCropState extends State<PrintFrameCrop> {
  late PrintFrameEdit edit = widget.initial;
  PrintFrameEdit? origin;
  Offset? focal;
  ui.Image? frame;
  bool missing = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final bytes = await widget.file.readAsBytes();
      final codec = await ui.instantiateImageCodec(
        bytes,
        targetWidth: 900,
        allowUpscaling: false,
      );
      final ui.Image image;
      try {
        image = (await codec.getNextFrame()).image;
      } finally {
        codec.dispose();
      }
      if (!mounted) {
        image.dispose();
        return;
      }
      setState(() => frame = image);
    } catch (_) {
      if (mounted) setState(() => missing = true);
    }
  }

  @override
  void dispose() {
    frame?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const LocalizedText('Frame crop'),
    scrollable: true,
    content: SizedBox(
      width: 440,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            height: min(MediaQuery.sizeOf(context).height * .42, 320),
            child: frame == null
                ? Center(
                    child: missing
                        ? const LocalizedText(
                            'The source frame is unavailable.',
                          )
                        : AspectRatio(
                            aspectRatio: widget.frameSize.aspectRatio,
                            child: const Skeleton(radius: 12),
                          ),
                  )
                : Center(
                    child: AspectRatio(
                      aspectRatio: widget.frameSize.aspectRatio,
                      child: LayoutBuilder(
                        builder: (context, bounds) => WheelPinch(
                          onScaleStart: (details) {
                            origin = edit;
                            focal = details.localFocalPoint;
                          },
                          onScaleUpdate: (details) {
                            final first = origin;
                            final anchor = focal;
                            if (first == null || anchor == null) return;
                            final delta = details.localFocalPoint - anchor;
                            final reflected = first.flip != widget.mirrored
                                ? -1
                                : 1;
                            setState(
                              () => edit = first.copyWith(
                                zoom: (first.zoom * details.scale).clamp(1, 3),
                                turns:
                                    (first.turns +
                                        (details.rotation / (pi / 2)).round()) %
                                    4,
                                x:
                                    (first.x -
                                            reflected *
                                                2 *
                                                delta.dx /
                                                bounds.maxWidth)
                                        .clamp(-1, 1),
                                y: (first.y - 2 * delta.dy / bounds.maxHeight)
                                    .clamp(-1, 1),
                              ),
                            );
                          },
                          onScaleEnd: (_) {
                            origin = null;
                            focal = null;
                          },
                          child: GestureDetector(
                            key: const ValueKey('frame-crop-gesture'),
                            behavior: HitTestBehavior.opaque,
                            onScaleStart: (details) {
                              origin = edit;
                              focal = details.localFocalPoint;
                            },
                            onScaleUpdate: (details) {
                              final first = origin;
                              final anchor = focal;
                              if (first == null || anchor == null) return;
                              final delta = details.localFocalPoint - anchor;
                              final reflected = first.flip != widget.mirrored
                                  ? -1
                                  : 1;
                              setState(
                                () => edit = first.copyWith(
                                  zoom: (first.zoom * details.scale).clamp(
                                    1,
                                    3,
                                  ),
                                  turns:
                                      (first.turns +
                                          (details.rotation / (pi / 2))
                                              .round()) %
                                      4,
                                  x:
                                      (first.x -
                                              reflected *
                                                  2 *
                                                  delta.dx /
                                                  bounds.maxWidth)
                                          .clamp(-1, 1),
                                  y: (first.y - 2 * delta.dy / bounds.maxHeight)
                                      .clamp(-1, 1),
                                ),
                              );
                            },
                            onScaleEnd: (_) {
                              origin = null;
                              focal = null;
                            },
                            child: CustomPaint(
                              painter: _FrameCropPainter(
                                frame!,
                                edit,
                                widget.mirrored,
                              ),
                              child: const SizedBox.expand(),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
          ),
          if (frame != null) ...[
            const SizedBox(height: 12),
            const LocalizedText('Drag to move. Pinch to zoom or turn.'),
            Slider(
              value: edit.zoom,
              min: 1,
              max: 3,
              semanticFormatterCallback: (value) => MiyoriStrings.of(context)
                  .percent(context.miyoriLabel('Zoom'), (value * 100).round()),
              onChanged: (value) =>
                  setState(() => edit = edit.copyWith(zoom: value)),
            ),
          ],
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const LocalizedText('Cancel'),
      ),
      FilledButton(
        onPressed: frame == null ? null : () => Navigator.pop(context, edit),
        child: const LocalizedText('Apply crop'),
      ),
    ],
  );
}

class _FrameCropPainter extends CustomPainter {
  const _FrameCropPainter(this.image, this.edit, this.mirrored);
  final ui.Image image;
  final PrintFrameEdit edit;
  final bool mirrored;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(rect, Paint()..color = Colors.black);
    canvas.save();
    canvas.clipRect(rect);
    if (mirrored) {
      canvas.translate(size.width, 0);
      canvas.scale(-1, 1);
    }
    paintPrintFrame(
      canvas,
      image,
      rect,
      edit,
      Paint()..filterQuality = FilterQuality.medium,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_FrameCropPainter old) =>
      old.image != image || old.edit != edit || old.mirrored != mirrored;
}
