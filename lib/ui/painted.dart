import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// The small painted things the effects throw about: hearts, sparkles,
/// petals, coins. Read once at start-up and kept small; a painter asks
/// [draw] and falls back to its own shape while a picture is not there yet.
abstract final class Painted {
  static const _art = 'assets/illustrations/keobong/';
  static const _all = {
    'heart': 'stickers/sticker-heart',
    'sparkle': 'stickers/sticker-sparkle',
    'star': 'stickers/sticker-star',
    'blossom': 'stickers/sticker-blossom',
    'daisy': 'stickers/sticker-daisy',
    'balloons': 'stickers/sticker-balloons',
    'cloud': 'scene/cloud-1',
    'coin': 'parts/coin',
  };

  /// What a burst of confetti is made of.
  static const party = ['heart', 'blossom', 'star', 'daisy', 'sparkle'];

  static final _images = <String, ui.Image>{};
  static Future<void>? _reading;

  static bool get ready => _images.length == _all.length;

  static Future<void> warm() => _reading ??= _read();

  static Future<void> _read() async {
    for (final MapEntry(:key, :value) in _all.entries) {
      try {
        final buffer = await rootBundle.loadBuffer('$_art$value.webp');
        final codec = await ui.instantiateImageCodecWithSize(
          buffer,
          getTargetSize: (w, h) =>
              ui.TargetImageSize(height: min(h, key == 'balloons' ? 256 : 128)),
        );
        _images[key] = (await codec.getNextFrame()).image;
        codec.dispose();
      } catch (_) {
        // Left out: the painters draw their own shape instead.
      }
    }
  }

  /// Draws [name] around [at], [size] wide. False when it is not read yet.
  static bool draw(
    Canvas canvas,
    String name,
    Offset at,
    double size, {
    double alpha = 1,
    double angle = 0,

    /// Washes the picture toward white (0 none, 1 white), for paler ones.
    double pale = 0,
  }) {
    final image = _images[name];
    if (image == null) return false;
    if (alpha <= 0 || size <= 0) return true;
    final paint = Paint()
      ..filterQuality = FilterQuality.medium
      ..color = Colors.black.withValues(alpha: alpha.clamp(0.0, 1.0));
    if (pale > 0) {
      paint.colorFilter = ColorFilter.mode(
        Colors.white.withValues(alpha: pale),
        BlendMode.srcATop,
      );
    }
    canvas
      ..save()
      ..translate(at.dx, at.dy)
      ..rotate(angle)
      ..drawImageRect(
        image,
        Offset.zero & Size(image.width.toDouble(), image.height.toDouble()),
        Rect.fromCenter(
          center: Offset.zero,
          width: size,
          height: size * image.height / image.width,
        ),
        paint,
      )
      ..restore();
    return true;
  }
}
