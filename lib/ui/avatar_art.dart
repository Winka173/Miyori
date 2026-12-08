import 'dart:math';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../core/domain.dart';
import 'design.dart';

const avatarParts = <String, List<String>>{
  'face': ['Round', 'Oval', 'Soft square', 'Petal'],
  'skin': ['Honey', 'Porcelain', 'Peach', 'Bronze', 'Umber', 'Deep'],
  'hair': ['Fringe', 'Round crop', 'Side wave', 'Top knot', 'Cloud', 'Bald'],
  'eyes': ['Bright', 'Sleepy', 'Wide', 'Wink'],
  'brows': ['Soft', 'Straight', 'High', 'None'],
  'mouth': ['Smile', 'Grin', 'Pout', 'Surprised'],
  'clothes': ['Orchid', 'Apricot', 'Sage', 'Denim', 'Evening'],
  'accessory': ['None', 'Studs', 'Scarf', 'Moon pin'],
  'headwear': ['None', 'Beanie', 'Crown', 'Flower'],
  'glasses': ['None', 'Round', 'Square', 'Sun shades'],
  'expression': ['Calm', 'Blush', 'Tears of joy', 'Sparkly'],
  'decoration': ['None', 'Stars', 'Leaves', 'Confetti'],
};
const avatarPoses = [
  'Side by side',
  'Hugging',
  'Holding hands',
  'Kissing',
  'Sitting',
  'Sleeping',
  'Dancing',
  'Winter',
  'Anniversary',
];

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
  Widget build(BuildContext context) => CustomPaint(
    painter: AvatarPainter(config, other, pose),
    size: Size.infinite,
  );
}

class AvatarPainter extends CustomPainter {
  AvatarPainter(this.config, this.other, this.pose);
  final Json config;
  final Json? other;
  final String pose;
  @override
  void paint(Canvas c, Size s) {
    final scale = min(s.width, s.height);
    if (other == null) {
      draw(c, s.center(Offset.zero), scale, config, false);
      return;
    }

    final center = s.center(Offset.zero);
    final (gap, leftY, rightY, leftTilt, rightTilt) = switch (pose) {
      'Hugging' => (.145, .03, .05, .12, -.10),
      'Holding hands' => (.24, .02, .02, 0.0, 0.0),
      'Kissing' => (.13, .03, .025, .21, -.20),
      'Sitting' => (.20, .10, .10, -.04, .04),
      'Sleeping' => (.17, .12, .14, .58, -.56),
      'Dancing' => (.22, .095, -.065, -.20, .15),
      _ => (.22, 0.0, .04, 0.0, 0.0),
    };
    final paint = Paint()..color = lavender;
    if (pose == 'Sleeping' || pose == 'Sitting') {
      c.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center:
                center + Offset(0, scale * (pose == 'Sleeping' ? .18 : .33)),
            width: scale * .90,
            height: scale * (pose == 'Sleeping' ? .53 : .16),
          ),
          Radius.circular(scale * .13),
        ),
        paint..color = lavender.withValues(alpha: .82),
      );
    }
    final left = Offset(-gap, leftY) * scale + center;
    final right = Offset(gap, rightY) * scale + center;
    Json expression(Json options) => switch (pose) {
      'Sleeping' => {...options, 'eyes': 1, 'mouth': 2},
      'Kissing' => {...options, 'eyes': 1, 'mouth': 2, 'expression': 1},
      'Winter' => {...options, 'headwear': 1, 'accessory': 2},
      'Anniversary' => {...options, 'decoration': 1},
      _ => options,
    };
    draw(c, left, scale * .63, expression(config), false, tilt: leftTilt);
    draw(c, right, scale * .63, expression(other!), true, tilt: rightTilt);
    paint
      ..color = apricot
      ..style = PaintingStyle.stroke
      ..strokeWidth = scale * .044
      ..strokeCap = StrokeCap.round;
    switch (pose) {
      case 'Hugging':
        c.drawArc(
          Rect.fromCenter(
            center: center + Offset(0, scale * .12),
            width: scale * .45,
            height: scale * .24,
          ),
          .2,
          2.65,
          false,
          paint,
        );
        break;
      case 'Holding hands':
      case 'Dancing':
        c.drawPath(
          Path()
            ..moveTo(left.dx + scale * .10, left.dy + scale * .15)
            ..quadraticBezierTo(
              center.dx,
              center.dy + scale * .21,
              right.dx - scale * .10,
              right.dy + scale * .15,
            ),
          paint,
        );
        break;
      case 'Anniversary':
        c.drawCircle(center, scale * .44, paint..strokeWidth = scale * .015);
        break;
    }
    if (pose == 'Winter' || pose == 'Dancing' || pose == 'Anniversary') {
      paint
        ..style = PaintingStyle.fill
        ..color = pose == 'Winter' ? paper : dusk;
      for (var i = 0; i < 8; i++) {
        final angle = i * pi / 4;
        c.drawCircle(
          center + Offset(cos(angle), sin(angle)) * (scale * .44),
          scale * .012,
          paint,
        );
      }
    }
  }

  void draw(
    Canvas c,
    Offset center,
    double size,
    Json options,
    bool mirror, {
    double tilt = 0,
  }) {
    int value(String key) =>
        (options[key] as int? ?? 0).clamp(0, avatarParts[key]!.length - 1);
    final skins = [
      apricot,
      const Color(0xffffe2cf),
      const Color(0xffecae91),
      const Color(0xffca916d),
      const Color(0xff9c624b),
      const Color(0xff754535),
    ];
    final clothes = [lavender, apricot, mint, const Color(0xff8ca9d0), dusk];
    final skin = skins[value('skin')], coat = clothes[value('clothes')];
    c.save();
    c.translate(center.dx, center.dy);
    c.rotate(tilt);
    c.scale(mirror ? -size : size, size);
    final p = Paint()..color = coat;
    c.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(-.31, .06, .62, .35),
        const Radius.circular(.14),
      ),
      p,
    );
    p.color = skin;
    final faceWidth = [.47, .39, .50, .43][value('face')];
    c.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: const Offset(0, -.11),
          width: faceWidth,
          height: .49,
        ),
        Radius.circular(value('face') == 2 ? .13 : .25),
      ),
      p,
    );
    for (final side in [-1, 1]) {
      c.drawCircle(Offset(side * faceWidth * .48, -.083), .054, p);
    }
    final hair = value('hair');
    p.color = ink;
    if (hair != 5) {
      final fringe = [.09, .015, .13, .03, .10][hair];
      c.drawPath(
        Path()
          ..moveTo(-faceWidth * .54, -.10)
          ..quadraticBezierTo(-.32, -.40, .03, -.38)
          ..quadraticBezierTo(.29, -.38, .25, -.14)
          ..quadraticBezierTo(.06, -.34, -fringe, -.20)
          ..quadraticBezierTo(-.19, -.14, -faceWidth * .54, -.10),
        p,
      );
      if (hair == 3) c.drawCircle(const Offset(.05, -.41), .084, p);
      if (hair == 4) {
        for (var i = 0; i < 5; i++) {
          c.drawCircle(
            Offset(-.19 + i * .093, -.30 - .056 * sin(i * pi / 4)),
            .086,
            p,
          );
        }
      }
    }
    final headwear = value('headwear');
    if (headwear == 1) {
      c.drawRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(-.24, -.40, .48, .14),
          const Radius.circular(.08),
        ),
        p..color = coat,
      );
    } else if (headwear == 2) {
      c.drawPath(
        Path()
          ..moveTo(-.18, -.33)
          ..lineTo(-.20, -.46)
          ..lineTo(-.08, -.39)
          ..lineTo(0, -.50)
          ..lineTo(.10, -.40)
          ..lineTo(.20, -.46)
          ..lineTo(.18, -.33)
          ..close(),
        p..color = const Color(0xffffba62),
      );
    } else if (headwear == 3) {
      for (var i = 0; i < 6; i++) {
        c.drawCircle(
          Offset(.17 + cos(i * pi / 3) * .043, -.31 + sin(i * pi / 3) * .043),
          .035,
          p..color = lavender,
        );
      }
      c.drawCircle(const Offset(.17, -.31), .022, p..color = apricot);
    }
    for (final side in [-1, 1]) {
      final x = side * .091, eyes = value('eyes');
      p
        ..color = ink
        ..strokeWidth = .015
        ..strokeCap = StrokeCap.round;
      if (eyes == 1 || eyes == 3 && side == 1) {
        c.drawLine(Offset(x - .031, -.094), Offset(x + .031, -.089), p);
      } else {
        c.drawOval(
          Rect.fromCenter(
            center: Offset(x, -.094),
            width: .044,
            height: eyes == 2 ? .073 : .054,
          ),
          p,
        );
      }
      if (value('brows') != 3) {
        c.drawLine(
          Offset(x - .025, -.16 - value('brows') * .01),
          Offset(x + .027, -.165),
          p,
        );
      }
      if (value('expression') != 0) {
        p.color = const Color(0xffe5808a).withValues(alpha: .70);
        c.drawOval(
          Rect.fromCenter(
            center: Offset(side * .153, -.024),
            width: .081,
            height: .033,
          ),
          p,
        );
        if (value('expression') == 2) {
          c.drawCircle(
            Offset(side * .145, -.062),
            .023,
            p..color = const Color(0xff85b6e9),
          );
        }
      }
      if (value('accessory') == 1) {
        c.drawCircle(
          Offset(side * .23, -.035),
          .019,
          p..color = const Color(0xfff8de83),
        );
      }
      final glasses = value('glasses');
      if (glasses > 0) {
        p
          ..color = dusk
          ..style = glasses == 3 ? PaintingStyle.fill : PaintingStyle.stroke
          ..strokeWidth = .014;
        final lens = Rect.fromCenter(
          center: Offset(x, -.092),
          width: .126,
          height: .10,
        );
        if (glasses == 2) {
          c.drawRRect(
            RRect.fromRectAndRadius(lens, const Radius.circular(.021)),
            p,
          );
        } else {
          c.drawOval(lens, p);
        }
        p.style = PaintingStyle.fill;
      }
    }
    p
      ..color = ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = .016;
    if (value('mouth') >= 2) {
      c.drawOval(
        Rect.fromCenter(
          center: const Offset(0, .001),
          width: .056,
          height: value('mouth') == 3 ? .06 : .023,
        ),
        p,
      );
    } else {
      c.drawArc(const Rect.fromLTWH(-.055, -.044, .11, .079), 0, pi, false, p);
      if (value('mouth') == 1) {
        c.drawLine(const Offset(-.05, -.003), const Offset(.05, -.003), p);
      }
    }
    p.style = PaintingStyle.fill;
    if (value('accessory') >= 2) {
      c.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(-.19, .14, value('accessory') == 2 ? .38 : .085, .06),
          const Radius.circular(.028),
        ),
        p..color = dusk,
      );
    }
    if (value('decoration') != 0) {
      for (var i = 0; i < 10; i++) {
        c.drawCircle(
          Offset(sin(i * 2) * .40, cos(i * 1.8) * .39),
          .01 + (i % 3) * .008,
          p..color = [apricot, mint, lavender][(value('decoration') + i) % 3],
        );
      }
    }
    c.restore();
  }

  @override
  bool shouldRepaint(covariant AvatarPainter oldDelegate) => true;
}

Future<ui.Image> renderAvatarImage(
  Json mine,
  Json theirs,
  String pose, {
  int size = 512,
}) async {
  final recorder = ui.PictureRecorder();
  final frame = Size.square(size.toDouble());
  AvatarPainter(mine, theirs, pose).paint(Canvas(recorder), frame);
  final picture = recorder.endRecording();
  try {
    return await picture.toImage(size, size);
  } finally {
    picture.dispose();
  }
}
