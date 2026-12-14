import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/services.dart' show rootBundle;
import 'package:material_ui/material_ui.dart';

import '../core/domain.dart';
import 'design.dart';
import 'wardrobe.dart';

/// Couple portraits drawn with the painted [Chibi] (V3 §12.7 avatar
/// unification). The retired vector portrait is gone: every surface
/// (Avatars page, keepsakes, stickers, prints, the widget picture) draws the
/// same wardrobe config with the same sprites.
const avatarPoses = [
  'Side by side',
  'Hugging',
  'Big hug',
  'Holding hands',
  'Kissing',
  'Sitting',
  'Sleeping',
  'Dancing',
  'Winter',
  'Anniversary',
];

/// How one pose stands the two chibis.
class _PoseStyle {
  const _PoseStyle({
    this.full = true,
    this.mood = ChibiMood.smile,
    this.partnerMood,
    this.pose = ChibiPose.none,
    this.gap = .78,
    this.tilt = 0,
    this.lift = 0,
    this.costume,
  });
  final bool full;
  final ChibiMood mood;
  final ChibiMood? partnerMood;
  final ChibiPose pose;

  /// Distance between the two centres, in chibi widths.
  final double gap;

  /// Lean toward each other, in radians (left leans right, right leans left).
  final double tilt;

  /// Vertical offset of the right chibi, in chibi heights (dancing bounce).
  final double lift;

  /// Costume both wear for this pose (only drawn costumes).
  final String? costume;
}

const _poseStyles = {
  'Side by side': _PoseStyle(),
  'Hugging': _PoseStyle(
    mood: ChibiMood.happy,
    pose: ChibiPose.heart,
    gap: .6,
    tilt: .09,
  ),
  // Open arms, overlapping (the widget plays it when tapped).
  'Big hug': _PoseStyle(
    mood: ChibiMood.happy,
    pose: ChibiPose.hug,
    gap: .5,
    tilt: .07,
  ),
  'Holding hands': _PoseStyle(mood: ChibiMood.happy, gap: .74),
  'Kissing': _PoseStyle(full: false, mood: ChibiMood.love, gap: .6, tilt: .16),
  'Sitting': _PoseStyle(gap: .76),
  'Sleeping': _PoseStyle(
    full: false,
    mood: ChibiMood.sleep,
    gap: .66,
    tilt: .42,
  ),
  'Dancing': _PoseStyle(
    mood: ChibiMood.happy,
    pose: ChibiPose.cheer,
    gap: .8,
    tilt: -.1,
    lift: -.04,
  ),
  'Winter': _PoseStyle(costume: 'winter'),
  'Anniversary': _PoseStyle(
    mood: ChibiMood.love,
    partnerMood: ChibiMood.happy,
    pose: ChibiPose.heart,
    gap: .72,
  ),
};

/// One chibi placed in a portrait: [center] of its box, [tilt] and whether
/// it is mirrored to face its partner.
class AvatarPlacement {
  const AvatarPlacement(this.chibi, this.center, this.tilt, this.mirror);
  final Chibi chibi;
  final Offset center;
  final double tilt;
  final bool mirror;

  Size get box =>
      Size(chibi.size, chibi.full ? chibi.size * 170 / 120 : chibi.size);
}

/// Deterministic layout of a portrait of [config] (and [other], when given)
/// in a box of [size]. Shared by [AvatarArt] and [renderAvatarImage].
({List<AvatarPlacement> chibis, String pose}) avatarScene(
  Size size,
  Json config,
  Json? other,
  String pose,
) {
  final side = min(size.width, size.height);
  final center = size.center(Offset.zero);
  if (other == null) {
    final chibi = Chibi.of(config, size: side * .92);
    return (chibis: [AvatarPlacement(chibi, center, 0, false)], pose: pose);
  }
  final style = _poseStyles[pose] ?? _poseStyles['Side by side']!;
  Json dressed(Json value) =>
      style.costume == null ? value : {...value, 'costume': style.costume};
  // Full bodies are 170/120 as tall as wide; both must fit the box.
  final width = style.full
      ? min(size.height * .88 * 120 / 170, size.width / (1 + style.gap) * .98)
      : min(size.height * .82, size.width / (1 + style.gap) * .98);
  final height = style.full ? width * 170 / 120 : width;
  final offset = width * style.gap / 2;
  final baseline = center.dy + (style.full ? 0 : size.height * .04);
  final left = Chibi.of(
    dressed(config),
    mood: style.mood,
    pose: style.pose,
    full: style.full,
    size: width,
  );
  final right = Chibi.of(
    dressed(other),
    partner: true,
    mood: style.partnerMood ?? style.mood,
    pose: style.pose,
    full: style.full,
    size: width,
  );
  return (
    chibis: [
      AvatarPlacement(
        left,
        Offset(center.dx - offset, baseline),
        style.tilt,
        false,
      ),
      AvatarPlacement(
        right,
        Offset(center.dx + offset, baseline + style.lift * height),
        -style.tilt,
        true,
      ),
    ],
    pose: pose,
  );
}

/// A portrait of one person, or of the couple in one of [avatarPoses].
class AvatarArt extends StatelessWidget {
  const AvatarArt({
    super.key,
    required this.config,
    this.other,
    this.pose = 'Side by side',
  });
  final Json config;
  final Json? other;
  final String pose;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final size = Size(
        constraints.maxWidth.isFinite ? constraints.maxWidth : 220,
        constraints.maxHeight.isFinite ? constraints.maxHeight : 220,
      );
      final scene = avatarScene(size, config, other, pose);
      final paired = other != null;
      return SizedBox.fromSize(
        size: size,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            if (paired)
              Positioned.fill(
                child: CustomPaint(painter: _PoseDecor(scene, back: true)),
              ),
            for (final item in scene.chibis)
              Positioned(
                left: item.center.dx - item.box.width / 2,
                top: item.center.dy - item.box.height / 2,
                width: item.box.width,
                height: item.box.height,
                child: Transform.rotate(
                  angle: item.tilt,
                  child: item.mirror
                      ? Transform.flip(flipX: true, child: item.chibi)
                      : item.chibi,
                ),
              ),
            if (paired)
              Positioned.fill(
                child: IgnorePointer(
                  child: CustomPaint(painter: _PoseDecor(scene, back: false)),
                ),
              ),
          ],
        ),
      );
    },
  );
}

/// Props drawn behind ([back]) or in front of the chibis for a pose.
class _PoseDecor extends CustomPainter {
  _PoseDecor(this.scene, {required this.back});
  final ({List<AvatarPlacement> chibis, String pose}) scene;
  final bool back;

  @override
  void paint(Canvas c, Size s) => paintPoseDecor(c, s, scene, back: back);

  @override
  bool shouldRepaint(covariant _PoseDecor old) =>
      old.scene.pose != scene.pose || old.back != back;
}

void paintPoseDecor(
  Canvas c,
  Size s,
  ({List<AvatarPlacement> chibis, String pose}) scene, {
  required bool back,
}) {
  if (scene.chibis.length < 2) return;
  final pose = scene.pose;
  final scale = min(s.width, s.height);
  final center = s.center(Offset.zero);
  final left = scene.chibis.first, right = scene.chibis.last;
  final paint = Paint()..isAntiAlias = true;
  if (back) {
    if (pose == 'Sitting' || pose == 'Sleeping') {
      final bottom = left.center.dy + left.box.height / 2;
      final rect = pose == 'Sleeping'
          ? Rect.fromCenter(
              center: Offset(center.dx, bottom - left.box.height * .18),
              width: scale * .9,
              height: left.box.height * .5,
            )
          : Rect.fromLTRB(
              center.dx - scale * .44,
              bottom - left.box.height * .2,
              center.dx + scale * .44,
              bottom - left.box.height * .08,
            );
      c.drawRRect(
        RRect.fromRectAndRadius(rect, Radius.circular(scale * .08)),
        paint..color = lavender.withValues(alpha: .82),
      );
    }
    if (pose == 'Anniversary') {
      c.drawCircle(
        center,
        scale * .46,
        paint
          ..style = PaintingStyle.stroke
          ..strokeWidth = scale * .015
          ..color = apricot,
      );
    }
    return;
  }
  paint
    ..color = dusk
    ..style = PaintingStyle.stroke
    ..strokeWidth = scale * .022
    ..strokeCap = StrokeCap.round;
  if (pose == 'Holding hands' || pose == 'Dancing') {
    final y = left.center.dy + left.box.height * .14;
    c.drawPath(
      Path()
        ..moveTo(left.center.dx + left.box.width * .22, y)
        ..quadraticBezierTo(
          center.dx,
          y + left.box.height * .08,
          right.center.dx - right.box.width * .22,
          right.center.dy + right.box.height * .14,
        ),
      paint,
    );
  }
  if (pose == 'Winter' || pose == 'Dancing' || pose == 'Anniversary') {
    paint
      ..style = PaintingStyle.fill
      ..color = pose == 'Winter' ? Colors.white : dusk.withValues(alpha: .7);
    for (var i = 0; i < 10; i++) {
      final angle = i * pi / 5 + .3;
      c.drawCircle(
        center + Offset(cos(angle), sin(angle) * .9) * (scale * .45),
        scale * (.009 + (i % 3) * .004),
        paint,
      );
    }
  }
}

// ------------------------------------------------------------ image render

Future<ui.Image?> _asset(String name, int width) async {
  try {
    final data = await rootBundle.load(name);
    final codec = await ui.instantiateImageCodec(
      data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      targetWidth: width,
    );
    try {
      return (await codec.getNextFrame()).image;
    } finally {
      codec.dispose();
    }
  } catch (_) {
    return null;
  }
}

/// Decoded layers of one chibi frame, for drawing without widgets.
class _ChibiLayers {
  _ChibiLayers(this.chibi);
  final Chibi chibi;
  ui.Image? base, skin, outfit;
  final worn = <(Wear, ui.Image)>[];

  Iterable<ui.Image> get images => [
    ?base,
    ?skin,
    ?outfit,
    for (final w in worn) w.$2,
  ];

  int? _choice(String key, int length) =>
      (chibi.config[key] as num?)?.toInt().clamp(0, length - 1);

  int? get skinTone => _choice('skin', Chibi.skins.length);
  int? get outfitColour =>
      chibi.costume == null ? _choice('clothes', Chibi.outfits.length) : null;
  String get pattern =>
      chibi.costume == null ? patternOf(chibi.config) : 'none';
  bool get tintsOutfit =>
      outfitColour != null && outfitColour != (chibi.longHair ? 4 : 3);

  static Future<_ChibiLayers> load(Chibi chibi, int width) async {
    final layers = _ChibiLayers(chibi);
    final path = chibi.sprite;
    layers.base = await _asset('$path.webp', width);
    final tone = layers.skinTone;
    if (tone != null && tone != 2) {
      layers.skin = await _asset('$path-skin.webp', width);
    }
    if (layers.tintsOutfit || layers.pattern != 'none') {
      layers.outfit = await _asset('$path-outfit.webp', width);
    }
    if (ChibiAnchor.of(path) case final anchor?) {
      for (final slot in [WearSlot.neck, WearSlot.face, WearSlot.head]) {
        final wear = wearOf(chibi.config, slot);
        if (wear == null) continue;
        final scale = chibi.size / (chibi.full ? 600 : 512);
        final image = await _asset(
          wear.asset,
          (wear.k * anchor.w * scale).ceil().clamp(32, 512),
        );
        if (image != null) layers.worn.add((wear, image));
      }
    }
    return layers;
  }

  void paint(Canvas c, Size box) {
    final image = base;
    if (image == null) return;
    final dst = Offset.zero & box;
    void draw(ui.Image img, Rect to, [Paint? style]) => c.drawImageRect(
      img,
      Offset.zero & Size(img.width.toDouble(), img.height.toDouble()),
      to,
      (style ?? Paint())..filterQuality = FilterQuality.medium,
    );
    Paint tint(Color color) =>
        Paint()..colorFilter = ColorFilter.mode(color, BlendMode.modulate);

    c.save();
    if (!chibi.full && worn.isNotEmpty) {
      c.clipRect(
        Rect.fromLTRB(-box.width, -box.height, box.width * 2, box.height),
      );
    }
    draw(image, dst);
    final tone = skinTone;
    if (skin != null && tone != null) draw(skin!, dst, tint(Chibi.skins[tone]));
    final colour = outfitColour;
    if (outfit != null && tintsOutfit && colour != null) {
      draw(outfit!, dst, tint(Chibi.outfits[colour]));
    }
    final scale = box.width / (chibi.full ? 600 : 512);
    final anchor = ChibiAnchor.of(chibi.sprite);
    if (outfit != null && pattern != 'none') {
      final tile = (anchor?.w ?? 190) * .26 * scale;
      final ratio = tile / 48;
      c.saveLayer(dst, Paint());
      draw(outfit!, dst);
      c.drawRect(
        dst,
        Paint()
          ..blendMode = BlendMode.modulate
          ..shader = ImageShader(
            patternTile(pattern, patternInkOf(chibi.config)),
            TileMode.repeated,
            TileMode.repeated,
            Matrix4.diagonal3Values(ratio, ratio, 1).storage,
            filterQuality: FilterQuality.medium,
          ),
      );
      c.restore();
    }
    if (anchor != null) {
      for (final (wear, picture) in worn) {
        final w = wear.k * anchor.w;
        final h = w / wear.aspect;
        final y =
            switch (wear.ref) {
              WearRef.top => anchor.top,
              WearRef.face => anchor.y,
              WearRef.chin => anchor.chin,
            } +
            wear.dy * anchor.h;
        final left = anchor.x - w / 2, top = y - wear.ay * h;
        final angle = wear.slot == WearSlot.neck ? 0.0 : anchor.angle;
        c.save();
        c.translate(anchor.x * scale, anchor.y * scale);
        c.rotate(angle);
        c.translate(-anchor.x * scale, -anchor.y * scale);
        draw(
          picture,
          Rect.fromLTWH(left * scale, top * scale, w * scale, h * scale),
        );
        c.restore();
      }
    }
    c.restore();
  }
}

/// Renders the same portrait as [AvatarArt] into a square image (stickers,
/// prints and the home screen widget picture). [theirs] draws the couple.
Future<ui.Image> renderAvatarImage(
  Json mine,
  Json? theirs,
  String pose, {
  int size = 512,
}) async {
  final frame = Size.square(size.toDouble());
  final scene = avatarScene(frame, mine, theirs, pose);
  final layers = [
    for (final item in scene.chibis)
      await _ChibiLayers.load(
        item.chibi,
        item.chibi.size.ceil().clamp(48, 600),
      ),
  ];
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  try {
    paintPoseDecor(canvas, frame, scene, back: true);
    for (final (index, item) in scene.chibis.indexed) {
      canvas.save();
      canvas.translate(item.center.dx, item.center.dy);
      canvas.rotate(item.tilt);
      if (item.mirror) canvas.scale(-1, 1);
      canvas.translate(-item.box.width / 2, -item.box.height / 2);
      layers[index].paint(canvas, item.box);
      canvas.restore();
    }
    paintPoseDecor(canvas, frame, scene, back: false);
    final picture = recorder.endRecording();
    try {
      return await picture.toImage(size, size);
    } finally {
      picture.dispose();
    }
  } finally {
    for (final layer in layers) {
      for (final image in layer.images) {
        image.dispose();
      }
    }
  }
}
