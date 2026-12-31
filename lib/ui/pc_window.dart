import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

/// Whether the first run is seen in a window on a PC.
bool get atPc => defaultTargetPlatform == TargetPlatform.windows;

/// How much larger words and controls are drawn in a large PC window, so that
/// a full-screen window is not a small page in the middle of nothing. 1 on
/// every other device.
double pcGrow(Size window) =>
    atPc ? min(window.width / 1280, window.height / 720).clamp(1.0, 1.6) : 1;

/// Lays [child] out as in a window of the size it was drawn for and shows it
/// as large as the real one.
class PcGrown extends StatelessWidget {
  const PcGrown({super.key, this.window, required this.child});

  /// The whole window, when this is only a part of it.
  final Size? window;
  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final grow = pcGrow(window ?? box.biggest);
      if (!atPc) return child;
      final media = MediaQuery.of(context), size = box.biggest / grow;
      return FittedBox(
        fit: BoxFit.fill,
        child: SizedBox.fromSize(
          size: size,
          child: MediaQuery(
            data: media.copyWith(
              size: size,
              devicePixelRatio: media.devicePixelRatio * grow,
            ),
            child: child,
          ),
        ),
      );
    },
  );
}
