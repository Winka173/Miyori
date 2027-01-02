import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import '../core/cloud_avatar.dart' show myAvatar, partnerAvatar;
import '../core/domain.dart';
import '../core/model.dart' show World;
import 'avatar_art.dart' show AvatarArt, renderAvatarImage;
import 'design.dart';
import 'desk.dart';
import 'haptics.dart';
import 'strings.dart';

/// Poses the two chibis cycle through in the viewfinder (tap to change).
const cameraChibiPoses = ['Big hug', 'Side by side', 'Dancing', 'Kissing'];

/// Where the couple stands in the viewfinder, in 0…1 of the preview box,
/// and which pose they strike.
class CameraChibiPlacement {
  const CameraChibiPlacement({
    this.center = const Offset(.72, .78),
    this.width = .42,
    this.pose = 'Big hug',
  });
  final Offset center;
  final double width;
  final String pose;

  /// A print's frame keeps the middle of a tall photo: this share of its
  /// height, for a photo [aspect] wide to one high (the widest frame is
  /// about 1.17 wide to one high).
  static double printed(double aspect) => min(1, aspect / 1.17);

  /// Standing on the lower edge of what a print shows.
  factory CameraChibiPlacement.forPrint(double aspect) {
    const plain = CameraChibiPlacement();
    final half = plain.width * aspect / 2;
    return plain.copyWith(
      center: Offset(
        plain.center.dx,
        min(plain.center.dy, .5 + printed(aspect) / 2 - half - .012),
      ),
    );
  }

  CameraChibiPlacement copyWith({
    Offset? center,
    double? width,
    String? pose,
  }) => CameraChibiPlacement(
    center: center ?? this.center,
    width: width ?? this.width,
    pose: pose ?? this.pose,
  );

  /// The square the couple fills in a box of [size].
  Rect rectIn(Size size) {
    final side = width * size.width;
    return Rect.fromCenter(
      center: Offset(center.dx * size.width, center.dy * size.height),
      width: side,
      height: side,
    );
  }
}

/// The two chibis over the camera preview: drag to move, pinch to resize,
/// tap to change pose.
class CameraChibis extends StatefulWidget {
  const CameraChibis({
    super.key,
    required this.placement,
    required this.onChanged,
  });
  final CameraChibiPlacement placement;
  final ValueChanged<CameraChibiPlacement> onChanged;
  @override
  State<CameraChibis> createState() => _CameraChibisState();
}

class _CameraChibisState extends State<CameraChibis> {
  double _startWidth = .42;

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    return LayoutBuilder(
      builder: (context, box) {
        final size = box.biggest;
        final p = widget.placement;
        final rect = p.rectIn(size);
        return Stack(
          children: [
            Positioned.fromRect(
              rect: rect,
              child: Semantics(
                button: true,
                label: context.miyoriLabel('Change the chibis’ pose'),
                child: WheelPinch(
                  onScaleStart: (_) => _startWidth = p.width,
                  onScaleUpdate: (d) {
                    final c =
                        p.center +
                        Offset(
                          d.focalPointDelta.dx / size.width,
                          d.focalPointDelta.dy / size.height,
                        );
                    widget.onChanged(
                      p.copyWith(
                        center: Offset(c.dx.clamp(0, 1), c.dy.clamp(0, 1)),
                        width: (_startWidth * d.scale).clamp(.18, .9),
                      ),
                    );
                  },
                  child: GestureDetector(
                    onTap: () {
                      MiyoriFeedback.selection(context);
                      final next =
                          (cameraChibiPoses.indexOf(p.pose) + 1) %
                          cameraChibiPoses.length;
                      widget.onChanged(
                        p.copyWith(pose: cameraChibiPoses[next]),
                      );
                    },
                    onScaleStart: (_) => _startWidth = p.width,
                    onScaleUpdate: (d) {
                      final c =
                          p.center +
                          Offset(
                            d.focalPointDelta.dx / size.width,
                            d.focalPointDelta.dy / size.height,
                          );
                      widget.onChanged(
                        p.copyWith(
                          center: Offset(c.dx.clamp(0, 1), c.dy.clamp(0, 1)),
                          width: (_startWidth * d.scale).clamp(.18, .9),
                        ),
                      );
                    },
                    child: AvatarArt(
                      config: myAvatar(world) ?? const {},
                      other: partnerAvatar(world),
                      pose: p.pose,
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Draws the couple onto the photo at [file] where they stood in the
/// viewfinder and returns a new PNG file (the original is left alone).
/// [mirrored]: the preview was mirrored but the photo is not.
Future<File> stampChibis(
  File file,
  World world,
  CameraChibiPlacement placement, {
  bool mirrored = false,
}) async {
  final codec = await ui.instantiateImageCodec(
    await file.readAsBytes(),
    targetWidth: 2048,
    allowUpscaling: false,
  );
  final photo = (await codec.getNextFrame()).image;
  codec.dispose();
  final couple = await renderAvatarImage(
    Json.from(myAvatar(world) ?? const {}),
    partnerAvatar(world),
    placement.pose,
    size: 768,
  );
  try {
    final size = Size(photo.width.toDouble(), photo.height.toDouble());
    var rect = placement.rectIn(size);
    if (mirrored) {
      rect = Rect.fromLTWH(
        size.width - rect.right,
        rect.top,
        rect.width,
        rect.height,
      );
    }
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)..drawImage(photo, Offset.zero, Paint());
    canvas.drawImageRect(
      couple,
      Rect.fromLTWH(0, 0, couple.width.toDouble(), couple.height.toDouble()),
      rect,
      Paint()..filterQuality = FilterQuality.high,
    );
    final picture = recorder.endRecording();
    final image = await picture.toImage(photo.width, photo.height);
    picture.dispose();
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) {
        throw const FormatException('Could not add the chibis.');
      }
      final dir = await getTemporaryDirectory();
      final out = File(
        '${dir.path}/miyori-chibis-${DateTime.now().microsecondsSinceEpoch}.png',
      );
      await out.writeAsBytes(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
        flush: true,
      );
      return out;
    } finally {
      image.dispose();
    }
  } finally {
    photo.dispose();
    couple.dispose();
  }
}
