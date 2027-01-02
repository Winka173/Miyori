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
    'puff': 'scene/cloud-4',
    'puff-2': 'scene/cloud-9',
    'coin': 'parts/coin',
    'sun': 'stickers/sticker-sun',
    'moon': 'stickers/sticker-moon',
    'snowflake': 'stickers/sticker-snowflake',
    'butterfly': 'stickers/sticker-butterfly',
    'petal': 'fx/petal-1',
    'petal-2': 'fx/petal-2',
    'leaf': 'fx/leaf-1',
    'drop': 'fx/drop',
    'firefly': 'fx/firefly',
    'can': 'fx/can',
    'kiss': 'fx/kiss',
    'plane': 'fx/plane',
    'rosette': 'fx/rosette',
    'streamer': 'fx/confetti-pink',
    'streamer-2': 'fx/confetti-mint',
    'streamer-3': 'fx/confetti-gold',
    'bow': 'fx/bow',
    'letter': 'treasure/letter',
    'seal': 'treasure/seal',
    'env-back': 'treasure/env-back',
    'env-pocket': 'treasure/env-pocket',
    'env-flap': 'treasure/env-flap',
    'gift-base': 'treasure/gift-base',
    'gift-lid': 'treasure/gift-lid',
    'coupon': 'parts/coupon-base',
    'coupon-2': 'parts/coupon-part',
  };

  /// Drawn large on the screen.
  static const _large = {
    'balloons', 'cloud', 'puff', 'puff-2', 'sun', 'moon', 'can', 'kiss',
    'plane', 'rosette', 'bow', 'letter', 'seal', 'env-back', 'env-pocket',
    'env-flap', 'gift-base', 'gift-lid', 'coupon', 'coupon-2', //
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
          getTargetSize: (w, h) => ui.TargetImageSize(
            height: min(h, _large.contains(key) ? 384 : 128),
          ),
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

    /// Multiplies the paper colour of a picture drawn in white.
    Color? tint,
  }) {
    final image = _images[name];
    if (image == null) return false;
    if (alpha <= 0 || size <= 0) return true;
    final paint = Paint()
      ..filterQuality = FilterQuality.medium
      ..color = Colors.black.withValues(alpha: alpha.clamp(0.0, 1.0));
    if (tint != null) {
      paint.colorFilter = ColorFilter.mode(tint, BlendMode.modulate);
    } else if (pale > 0) {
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
