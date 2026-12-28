import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'keobong.dart';

/// Seconds each page of the welcome film plays before it rests.
const filmSeconds = <double>[6.4, 7.4, 7.6, 8.0, 5.2];

const _art = 'assets/illustrations/keobong/';

/// Every painting of the film with the height it is decoded at.
Map<String, int> _castList() => {
  'scene/hill': 361,
  for (var i = 1; i <= 9; i++) 'scene/cloud-$i': 220,
  for (final s in const [
    'heart',
    'blossom',
    'daisy',
    'sparkle',
    'star',
    'butterfly',
    'balloons',
    'mushroom',
    'clover',
    'rose',
    'leaf',
    'ladybug',
    'chick',
    'bow',
    'strawberry',
    'cherry',
    'cupcake',
    'lollipop',
    'loveletter',
    'bubbletea',
  ])
    'stickers/sticker-$s': 200,
  for (final s in const ['rainbow', 'sun', 'moon']) 'stickers/sticker-$s': 384,
  for (final w in const ['an', 'minh']) ...{
    for (final p in const ['stand-1', 'stand-2']) 'chibi-$w-$p': 640,
    for (final p in const ['heart-hands-1', 'heart-hands-2', 'wave-1'])
      'chibi-$w-default-$p': 640,
    for (final c in filmOutfits)
      for (final n in const [1, 2]) 'chibi-$w-$c-stand-$n': 560,
  },
  for (var i = 1; i <= 3; i++) ...{
    'chibi-an-default-blow-kiss-$i': 640,
    'chibi-minh-default-catch-heart-$i': 640,
    'duo/duo-boba-$i': 640,
  },
  for (final d in filmPhotos) 'duo/duo-$d-1': 420,
  'room/room': 900,
  'illus/private': 900,
  for (var i = 0; i < 6; i++) 'pet/pet-walk-$i': 260,
  for (final p in const ['sit', 'happy', 'purr'])
    for (final n in const [0, 1]) 'pet/pet-$p-$n': 260,
  for (final i in const [
    'question',
    'camera',
    'letter',
    'capsule',
    'journal',
    'calendar',
    'gift',
    'playlist',
    'thumbkiss',
    'passport',
  ])
    'icons/icon-$i': 256,
};

/// Free outfits the heart swirls round the couple.
const filmOutfits = ['sailor', 'yukata', 'poolfloat', 'onesie', 'hanbok'];

/// Paintings printed in the booth and hung in the room.
const filmPhotos = ['cheekkiss', 'highfive', 'piggyback', 'selfie', 'headpat'];

/// The decoded paintings of the film.
class FilmCast {
  final images = <String, ui.Image>{};
  bool _closed = false;

  /// Decodes everything, the first page first. [onReady] runs after the first
  /// page and again at the end. A missing picture is left out.
  Future<void> load(VoidCallback onReady) async {
    final all = _castList();
    bool first(String k) =>
        k.startsWith('scene/') ||
        k.startsWith('stickers/') ||
        k.contains('-stand-') && !filmOutfits.any(k.contains) ||
        k.contains('kiss') && k.startsWith('chibi') ||
        k.contains('catch') ||
        k.contains('default');
    Future<void> one(String key) async {
      try {
        final buffer = await rootBundle.loadBuffer('$_art$key.webp');
        final codec = await ui.instantiateImageCodecWithSize(
          buffer,
          getTargetSize: (w, h) =>
              ui.TargetImageSize(height: min(h, all[key]!)),
        );
        final frame = await codec.getNextFrame();
        codec.dispose();
        if (_closed) {
          frame.image.dispose();
        } else {
          images[key] = frame.image;
        }
      } catch (_) {}
    }

    await Future.wait([for (final k in all.keys.where(first)) one(k)]);
    if (_closed) return;
    onReady();
    // A few at a time, so the first page keeps its frames.
    final rest = [
      for (final k in all.keys)
        if (!first(k)) k,
    ];
    for (var i = 0; i < rest.length && !_closed; i += 8) {
      await Future.wait(rest.skip(i).take(8).map(one));
    }
    if (!_closed) onReady();
  }

  void dispose() {
    _closed = true;
    for (final image in images.values) {
      image.dispose();
    }
    images.clear();
  }
}

/// The light a page rests in; the panel under the picture picks it up.
Color filmGlow(int page) => const [
  Color(0xffffc4dc),
  Color(0xffffe98a),
  Color(0xffffb48f),
  Color(0xffffcfa6),
  Color(0xffe3b8ff),
][page];

/// The words painted on paper inside the film.
typedef FilmWords = ({String question, String answer});

class _Sky {
  const _Sky(this.top, this.mid, this.low, this.cloud, this.far, this.near);
  final Color top, mid, low, cloud, far, near;

  static _Sky lerp(_Sky a, _Sky b, double t) => _Sky(
    Color.lerp(a.top, b.top, t)!,
    Color.lerp(a.mid, b.mid, t)!,
    Color.lerp(a.low, b.low, t)!,
    Color.lerp(a.cloud, b.cloud, t)!,
    Color.lerp(a.far, b.far, t)!,
    Color.lerp(a.near, b.near, t)!,
  );
}

const _skies = [
  _Sky(
    Color(0xff4fbdf5),
    Color(0xffb4e6ff),
    Color(0xffffd3e4),
    Color(0xffffffff),
    Color(0xffa4ecdc),
    Color(0xffb9f0a8),
  ),
  _Sky(
    Color(0xff22bdb5),
    Color(0xff9fe9c9),
    Color(0xfffff0a0),
    Color(0xfffffbe6),
    Color(0xffc9f58d),
    Color(0xffffee7a),
  ),
  _Sky(
    Color(0xff7d3fc4),
    Color(0xffff6b96),
    Color(0xffffcb6e),
    Color(0xffffd8d0),
    Color(0xffe86bb0),
    Color(0xffff9d8a),
  ),
  _Sky(
    Color(0xff7d3fc4),
    Color(0xffff6b96),
    Color(0xffffcb6e),
    Color(0xffffd8d0),
    Color(0xffe86bb0),
    Color(0xffff9d8a),
  ),
  _Sky(
    Color(0xff26135f),
    Color(0xff7a3bc0),
    Color(0xffff8cc0),
    Color(0xffc9b2ff),
    Color(0xff8b62ea),
    Color(0xffc58bff),
  ),
];

double _seg(double t, double a, double b) => ((t - a) / (b - a)).clamp(0, 1);
double _out(double t, double a, double b) =>
    Curves.easeOutCubic.transform(_seg(t, a, b));
double _inOut(double t, double a, double b) =>
    Curves.easeInOutCubic.transform(_seg(t, a, b));
double _back(double t, double a, double b) =>
    Curves.easeOutBack.transform(_seg(t, a, b));

/// Rises, overshoots and settles; for things that land.
double _elastic(double t, double a, double b) {
  final x = _seg(t, a, b);
  if (x == 0 || x == 1) return x;
  return 1 - pow(2, -9 * x) * cos(x * 4.4 * pi);
}

double _hash(int i, [int salt = 0]) {
  final v = sin(i * 127.1 + salt * 311.7) * 43758.5453;
  return v - v.floorToDouble();
}

/// Smooth curve through [p] at [t] (0-1).
Offset _spline(List<Offset> p, double t) {
  final n = p.length - 1;
  final x = t.clamp(0.0, 1.0) * n;
  final i = min(x.floor(), n - 1);
  final f = x - i;
  final a = p[max(0, i - 1)], b = p[i], c = p[i + 1], d = p[min(n, i + 2)];
  double q(double a, double b, double c, double d) =>
      .5 *
      (2 * b +
          (c - a) * f +
          (2 * a - 5 * b + 4 * c - d) * f * f +
          (3 * b - a - 3 * c + d) * f * f * f);
  return Offset(q(a.dx, b.dx, c.dx, d.dx), q(a.dy, b.dy, c.dy, d.dy));
}

/// Paints page [page] at [time] seconds. [life] is the clock of the quiet
/// loops (breath, blink, petals). The origin is the middle of the bottom edge,
/// y goes up as it gets smaller, 390 units fill a phone's width.
class FilmPainter extends CustomPainter {
  FilmPainter({
    required this.cast,
    required this.page,
    required this.time,
    required this.life,
    required this.words,
    required this.top,
    this.version = 0,
  });
  final FilmCast cast;
  final int page, version;
  final double time, life, top;
  final FilmWords words;

  late Canvas _c;
  late double _w, _h, _head;

  static const _step = 620.0, _feet = -34.0;

  @override
  bool shouldRepaint(FilmPainter old) =>
      old.page != page ||
      old.time != time ||
      old.life != life ||
      old.version != version ||
      old.words != words ||
      old.top != top;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final s = min(size.width / 390, size.height / 470);
    _c = canvas;
    _w = size.width / s;
    _h = size.height / s;
    _head = -(_h - top / s);
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.translate(size.width / 2, size.height);
    canvas.scale(s);
    switch (page) {
      case 0:
        _outdoors(0, 0);
        _ping(time, 0);
      case 1:
        final pan = _inOut(time, 0, 1.25);
        _outdoors(pan, pan);
        _ping(filmSeconds[0], -pan * _step, heart: false);
        _question(time, (1 - pan) * _step);
      case 2:
        final pan = _inOut(time, 0, 1.25);
        _outdoors(1 + pan, 1 + pan);
        _question(filmSeconds[1], -pan * _step, heart: false);
        _booth(time, (1 - pan) * _step);
      case 3:
        if (time < .85) {
          _outdoors(2, 2);
          _booth(filmSeconds[2], 0, heart: false);
        }
        _room(time);
      default:
        _globe(time);
    }
    canvas.restore();
  }

  // ---- brushes -----------------------------------------------------------

  Rect get _all => Rect.fromLTRB(-_w / 2 - 2, -_h - 2, _w / 2 + 2, 2);

  /// Draws a painting [h] units tall. [at] is the point of the picture named
  /// by [anchor] (0-1 of its box; the middle by default).
  void _img(
    String key,
    Offset at,
    double h, {
    Offset anchor = const Offset(.5, .5),
    double turn = 0,
    double sx = 1,
    double sy = 1,
    double alpha = 1,
    Color? tint,
    ColorFilter? light,
  }) {
    final image = cast.images[key];
    if (image == null || alpha <= 0 || h <= 0) return;
    final w = h * image.width / image.height;
    final reach = max(w * sx.abs(), h * sy.abs()) * 1.1;
    if (at.dx - reach > _w / 2 || at.dx + reach < -_w / 2) return;
    final paint = Paint()
      ..filterQuality = FilterQuality.medium
      ..color = Color.fromRGBO(0, 0, 0, alpha.clamp(0, 1).toDouble());
    if (tint != null) {
      paint.colorFilter = ColorFilter.mode(tint, BlendMode.modulate);
    }
    if (light != null) paint.colorFilter = light;
    _c.save();
    _c.translate(at.dx, at.dy);
    if (turn != 0) _c.rotate(turn);
    if (sx != 1 || sy != 1) _c.scale(sx, sy);
    _c.drawImageRect(
      image,
      Offset.zero & Size(image.width.toDouble(), image.height.toDouble()),
      Rect.fromLTWH(-w * anchor.dx, -h * anchor.dy, w, h),
      paint,
    );
    _c.restore();
  }

  void _sticker(
    String name,
    Offset at,
    double h, {
    double turn = 0,
    double sx = 1,
    double sy = 1,
    double alpha = 1,
    Color? tint,
  }) => _img(
    'stickers/sticker-$name',
    at,
    h,
    turn: turn,
    sx: sx,
    sy: sy,
    alpha: alpha,
    tint: tint,
  );

  void _glow(Offset at, double r, Color color, double alpha) {
    if (alpha <= 0 || r <= 0) return;
    _c.drawCircle(
      at,
      r,
      Paint()
        ..shader = ui.Gradient.radial(at, r, [
          color.withValues(alpha: alpha),
          color.withValues(alpha: 0),
        ]),
    );
  }

  /// A figure standing at [x]. It never travels: it breathes, blinks and
  /// changes paintings. [boop] is the 0-1 soft press when something lands.
  void _figure(
    String key,
    double x,
    double h, {
    double y = _feet,
    bool flip = false,
    double boop = 0,
    double alpha = 1,
    double grow = 1,
    int seed = 0,
    double feet = .976,
  }) {
    if (key.endsWith('stand-1') && (life + seed * 2.3 + 1) % 4.9 < .13) {
      key = '${key.substring(0, key.length - 1)}2';
    }
    final breath = .006 * (1 - cos(2 * pi * (life + seed * .9) / 3.6));
    final press = sin(boop.clamp(0, 1) * pi);
    _img(
      key,
      Offset(x, y),
      h,
      anchor: Offset(.5, feet),
      sx: (flip ? -1 : 1) * grow * (1 + press * .035),
      sy: grow * (1 + breath - press * .04),
      alpha: alpha,
    );
  }

  /// The heart of the film, always beating.
  void _heart(Offset at, double h, {double turn = 0, double alpha = 1}) {
    final beat = pow(sin(life * 3.4).abs(), 6) * .07;
    _glow(at, h * 1.5, const Color(0xffffe1ec), .55 * alpha);
    _sticker(
      'heart',
      at,
      h,
      turn: turn,
      sx: 1.0 + beat,
      sy: 1.0 + beat,
      alpha: alpha,
    );
  }

  static const _dust = [
    'heart',
    'blossom',
    'sparkle',
    'daisy',
    'star',
    'heart',
    'butterfly',
    'blossom',
  ];

  /// What the heart leaves behind along [path] (a function of film time).
  void _trail(Offset Function(double) path, double from, double to, double t) {
    const every = .085, lives = 1.15;
    for (var i = 0; from + i * every < to; i++) {
      final born = from + i * every;
      final age = (t - born) / lives;
      if (age <= 0 || age >= 1) continue;
      final p = path(born);
      final side = _hash(i, 3) - .5;
      _sticker(
        _dust[i % _dust.length],
        p + Offset(side * 46 * age + side * 12, 34 * age * age + side * 10),
        (12 + 13 * _hash(i, 5)) * (1 - age * age) * min(1, age * 8),
        turn: side * 5 * age,
      );
    }
  }

  void _burst(
    Offset at,
    double from,
    double t, {
    int count = 14,
    double radius = 90,
    double length = 1.0,
    double size = 24,
    List<String> of = _dust,
  }) {
    final x = (t - from) / length;
    if (x <= 0 || x >= 1) return;
    final reach = Curves.easeOutCubic.transform(x) * radius;
    for (var i = 0; i < count; i++) {
      final a = 2 * pi * (i + _hash(i, 9) * .6) / count;
      final r = reach * (.62 + .5 * _hash(i, 11));
      _sticker(
        of[i % of.length],
        at + Offset(cos(a) * r, sin(a) * r * .9 + 46 * x * x),
        size * (.7 + .6 * _hash(i, 13)) * (1 - pow(x, 3)) * min(1, x * 9),
        turn: (a + x * 3) * .4,
      );
    }
  }

  final _texts = <String, TextPainter>{};

  TextPainter _text(String text, double size, double width) =>
      _texts.putIfAbsent('$size$width$text', () {
        for (var s = size; ; s -= .5) {
          final painter = TextPainter(
            text: TextSpan(
              text: text,
              style: TextStyle(
                fontFamily: KeoBong.display,
                fontWeight: FontWeight.w700,
                fontSize: s,
                height: 1.12,
                color: KeoBong.line,
              ),
            ),
            textAlign: TextAlign.center,
            textDirection: TextDirection.ltr,
            maxLines: 3,
          )..layout(maxWidth: width);
          if (!painter.didExceedMaxLines || s < 9) return painter;
        }
      });

  void _paper(
    Rect rect,
    double radius, {
    Color color = Colors.white,
    double line = 2.4,
    double shade = .16,
  }) {
    final shape = RRect.fromRectAndRadius(rect, Radius.circular(radius));
    _c.drawRRect(
      shape.shift(const Offset(0, 5)),
      Paint()
        ..color = KeoBong.line.withValues(alpha: shade)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
    );
    _c.drawRRect(shape, Paint()..color = color);
    if (line > 0) {
      _c.drawRRect(
        shape,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = line
          ..color = KeoBong.line,
      );
    }
  }

  // ---- the world ---------------------------------------------------------

  /// The painted country outside. [at] is the camera in pages, [mood] picks
  /// the light.
  void _outdoors(double at, double mood) {
    final i = min(mood.floor(), _skies.length - 2);
    final sky = _Sky.lerp(_skies[i], _skies[i + 1], mood - i);
    _paintSky(sky);
    final cam = at * _step;

    // The rainbow grows over the first page and stays behind it.
    _rainbow(
      Offset(-cam * .45, _head * .62),
      290,
      page == 0 ? _inOut(time, 2.3, 4.2) : 1,
    );
    // The sun of the second page, low and wide on the third.
    _sticker(
      'sun',
      Offset(
        (_w * .34 + (1 - at) * 250) * (at > 1 ? 2 - at : 1),
        ui.lerpDouble(_head + 44, -196, max(0, at - 1).toDouble())!,
      ),
      84 + 130 * max(0, at - 1).toDouble(),
      turn: sin(life * .6) * .12,
    );

    _clouds(cam, sky.cloud, const [
      (.05, .06, 'cloud-2', 34.0, .12),
      (.42, .30, 'cloud-6', 40.0, .12),
      (.78, .13, 'cloud-9', 52.0, .2),
      (.20, .40, 'cloud-5', 56.0, .2),
      (.58, .01, 'cloud-1', 74.0, .3),
      (.93, .46, 'cloud-8', 62.0, .3),
    ]);
    _balloons(cam);

    _hills(cam * .55 + 150, 170, 10, sky.far);
    _hills(cam, 176, 66, sky.near);
    _garden(cam, sky.near);
    _butterflies(cam);
    _petals(cam);
  }

  /// A rainbow drawn from left to right behind a run of sparkles.
  void _rainbow(Offset at, double h, double grown) {
    if (grown <= 0 || at.dx < -_w) return;
    final foot = at + Offset(0, h * .22);
    _c.save();
    if (grown < 1) {
      _c.clipPath(
        Path()
          ..moveTo(foot.dx, foot.dy)
          ..arcTo(
            Rect.fromCircle(center: foot, radius: h),
            pi - .4,
            (pi + .8) * grown,
            false,
          )
          ..close(),
      );
    }
    _sticker('rainbow', at, h);
    _c.restore();
    if (grown < 1) {
      final a = pi - .4 + (pi + .8) * grown;
      for (var i = 0; i < 9; i++) {
        final r = h * (.2 + .032 * i);
        _sticker(
          i.isEven ? 'sparkle' : 'star',
          foot +
              Offset(cos(a) * r, sin(a) * r) +
              Offset(sin(life * 9 + i * 2) * 5, cos(life * 8 + i) * 5),
          13.0 + 10 * _hash(i, 81),
          turn: life * 2 + i,
        );
      }
    }
  }

  void _paintSky(_Sky sky) => _c.drawRect(
    _all,
    Paint()
      ..shader = ui.Gradient.linear(
        Offset(0, -_h),
        const Offset(0, -80),
        [sky.top, sky.mid, sky.low],
        const [0, .55, 1],
      ),
  );

  /// Each cloud: where it starts (0-1 across), how far down the open sky it
  /// hangs, its painting, height and depth.
  void _clouds(
    double cam,
    Color tint,
    List<(double, double, String, double, double)> set,
  ) {
    final span = _w + 150;
    for (final (at, down, name, h, depth) in set) {
      final x = (at * span - cam * depth + life * (3 + 16 * depth)) % span;
      _img(
        'scene/$name',
        Offset(
          x - span / 2,
          _head + 30 + down * (_h * .72) + sin(life * .7 + at * 9) * 3,
        ),
        h,
        tint: tint,
      );
    }
  }

  void _balloons(double cam) {
    final wide = _w + 120, tall = _h + 160;
    for (var i = 0; i < 3; i++) {
      final y = (.34 + i * .31) * tall + life * (16 + 5 * i);
      final x = (.12 + i * .37) * wide - cam * (.5 + i * .1);
      _sticker(
        'balloons',
        Offset(x % wide - wide / 2 + sin(life + i) * 8, 60 - y % tall),
        58 + i * 10,
        turn: sin(life * 1.1 + i) * .08,
      );
    }
  }

  /// Repaints a green hill in the light of [c]: its shading keeps the
  /// drawing, a little of its own colour stays for the flowers.
  static ColorFilter _lit(Color c) {
    const own = .3, lum = [.26, .62, .12], gain = 1.24 * (1 - own);
    List<double> row(int channel, double value) => [
      for (var i = 0; i < 3; i++)
        lum[i] * value * gain + (i == channel ? own : 0),
      0,
      0,
    ];
    return ColorFilter.matrix([
      ...row(0, c.r),
      ...row(1, c.g),
      ...row(2, c.b),
      0, 0, 0, 1, 0, //
    ]);
  }

  /// Hill after hill, every other one mirrored so the drawn lines meet.
  void _hills(double cam, double h, double sink, Color tint) {
    final image = cast.images['scene/hill'];
    if (image == null) return;
    final gap = h * image.width / image.height - .5;
    final first = ((cam - _w / 2) / gap).floor() - 1;
    final last = ((cam + _w / 2) / gap).ceil() + 1;
    final light = _lit(tint);
    for (var i = first; i <= last; i++) {
      _img(
        'scene/hill',
        Offset(i * gap - cam, sink),
        h,
        anchor: const Offset(.5, 1),
        sx: i.isEven ? 1 : -1,
        light: light,
      );
    }
  }

  static const _plants = [
    'daisy',
    'rose',
    'mushroom',
    'clover',
    'blossom',
    'daisy',
    'lollipop',
    'rose',
  ];

  /// Flowers along the front edge; they sway from the root.
  void _garden(double cam, Color tint) {
    const gap = 47.0;
    final first = ((cam * 1.12 - _w / 2) / gap).floor() - 1;
    final last = ((cam * 1.12 + _w / 2) / gap).ceil() + 1;
    for (var i = first; i <= last; i++) {
      final n = i.abs();
      _img(
        'stickers/sticker-${_plants[n % _plants.length]}',
        Offset(i * gap - cam * 1.12 + _hash(n, 31) * 18, 2 + _hash(n, 33) * 8),
        26 + 16 * _hash(n, 35),
        anchor: const Offset(.5, .96),
        turn: sin(life * 1.3 + i * .8) * .09,
        tint: Color.lerp(Colors.white, tint, .35),
      );
    }
  }

  void _butterflies(double cam) {
    for (var i = 0; i < 3; i++) {
      final a = life * (.6 + i * .13) + i * 2.1;
      _sticker(
        'butterfly',
        Offset(
          sin(a) * _w * .4 + (i - 1) * 40,
          _head * .42 + cos(a * 1.7) * 52 - i * 20,
        ),
        17.0 + i * 4,
        sx: .35 + .65 * cos(life * 13 + i).abs(),
        turn: cos(a) * .3,
      );
    }
  }

  void _petals(double cam, {List<String> of = const ['blossom', 'leaf']}) {
    for (var i = 0; i < 16; i++) {
      final speed = 20 + 18 * _hash(i, 41);
      final span = _h + 60, wide = _w + 80;
      final y = (_hash(i, 43) * span + life * speed) % span;
      final x =
          (_hash(i, 45) * wide + sin(life * .8 + i) * 22 - cam * 1.2) % wide;
      _sticker(
        i % 5 == 0 ? of.last : of.first,
        Offset(x - wide / 2, y - _h - 30),
        11 + 10 * _hash(i, 47),
        turn: life * (_hash(i, 49) - .5) * 3 + i,
        alpha: .92,
      );
    }
  }

  // ---- 1: a heart crosses the sky ---------------------------------------

  double get _tall => (206 * (_h / 520).clamp(1.0, 1.2)).toDouble();
  double get _apart => min(_w * .3, 150);

  /// Where the painting of a figure at [x] shows the point [u], [v].
  Offset _on(double x, double h, double u, double v, {bool flip = false}) =>
      Offset(
        x + (flip ? .5 - u : u - .5) * h * 600 / 850,
        _feet + (v - .976) * h,
      );

  void _ping(double t, double dx, {bool heart = true}) {
    final h = _tall, an = dx - _apart, minh = dx + _apart;
    const leaves = 1.25, lands = 4.05;
    final hand = _on(an, h, .829, .486);
    final arms = _on(minh, h, .798, .397, flip: true);
    final roof = _head + 74;
    final route = [
      hand,
      Offset(an + 34, hand.dy - 96),
      Offset(dx - 20, roof + 26),
      Offset(dx + 74, roof + 64),
      Offset(dx + 12, roof + 112),
      Offset(dx - 46, roof + 60),
      Offset(dx + 20, roof),
      Offset(minh - 6, roof + 84),
      arms,
    ];
    Offset path(double at) =>
        _spline(route, Curves.easeInOutSine.transform(_seg(at, leaves, lands)));

    _figure(
      switch (t) {
        < .35 => 'chibi-an-stand-1',
        < .8 => 'chibi-an-default-blow-kiss-1',
        < 1.05 => 'chibi-an-default-blow-kiss-2',
        < leaves => 'chibi-an-default-blow-kiss-3',
        < 4.6 => 'chibi-an-default-wave-1',
        _ => 'chibi-an-default-heart-hands-${life % 3 < .3 ? 2 : 1}',
      },
      an,
      h,
      boop: _seg(t, .78, 1.05) + _seg(t, 4.6, 4.85),
    );
    final caught = t >= lands;
    _figure(
      !caught
          ? t < 2.9
                ? 'chibi-minh-stand-1'
                : 'chibi-minh-default-wave-1'
          : t < 4.22
          ? 'chibi-minh-default-catch-heart-1'
          : t < 4.5
          ? 'chibi-minh-default-catch-heart-2'
          : 'chibi-minh-default-catch-heart-3',
      minh,
      h,
      flip: caught,
      boop: caught ? _seg(t, 4.22, 4.55) : 0,
      seed: 1,
    );
    if (heart && t >= leaves - .02) {
      _trail(path, leaves, lands, t);
      if (!caught) {
        final p = path(t), q = path(t - .04);
        final far = sin(_seg(t, leaves, lands) * pi);
        _heart(
          p,
          22 + 48 * far,
          turn: ((p.dx - q.dx) * .05).clamp(-.5, .5).toDouble(),
        );
      }
    }
    final hug = _on(minh, h, .692, .559, flip: true);
    _burst(hug, 4.45, t, count: 18, radius: 120, length: 1.3);
    // A few hearts keep rising from the hug.
    for (var i = 0; i < 4; i++) {
      final x = ((t - 4.9) * .4 + life * .22 + i / 4) % 1;
      if (t < 4.9) break;
      _sticker(
        'heart',
        hug + Offset(sin(x * 5 + i) * 16 - 6, -34 - x * 120),
        15 * sin(x * pi),
      );
    }
  }

  // ---- 2: the question both answer --------------------------------------

  /// A short picture (small phone, large text, phone on its side) keeps the
  /// question clear of their heads by drawing everything closer.
  bool get _tight => -_head < 480;
  Offset get _bubble => Offset(0, _head + (_tight ? 62 : 100));

  void _question(double t, double dx, {bool heart = true}) {
    final h = _tight ? min(_tall, (-_head - 206) / 1.06) : _tall;
    final an = dx - _apart, minh = dx + _apart;
    const pops = 1.15, opens = 4.35, meets = 5.15;
    final b = _bubble + Offset(dx, 0);

    // Cards carry the question under the bubble.
    final card = _back(t, 1.45, 1.95);
    if (card > 0) {
      final q = _text(words.question, 17, min(_w - 90, 290));
      final rect = Rect.fromCenter(
        center: b + Offset(0, (_tight ? 60 : 74) + q.height / 2),
        width: q.width + 34,
        height: q.height + 24,
      );
      _c.save();
      _c.translate(rect.center.dx, rect.top);
      _c.scale(card);
      _c.translate(-rect.center.dx, -rect.top);
      _paper(rect, 20, color: const Color(0xfffffdf4));
      q.paint(_c, rect.center - Offset(q.width / 2, q.height / 2));
      _c.restore();
    }
    final pop = _elastic(t, pops, 1.9);
    if (t >= pops) {
      _glow(b, 120, Colors.white, .55 * min(1, pop));
      _img(
        'icons/icon-question',
        b + Offset(0, sin(life * 1.4) * 3),
        _tight ? 94 : 118,
        sx: pop,
        sy: pop,
        turn: sin(life * .9) * .03,
      );
    }
    _burst(b, pops, t, count: 12, radius: 110);

    final together = t >= meets + .12;
    if (!together) {
      _figure(
        t > 2.35 && t < 2.6 ? 'chibi-an-stand-2' : 'chibi-an-stand-1',
        an,
        h,
        boop: _seg(t, 2.6, 2.9),
      );
      _figure(
        t > 2.95 && t < 3.2 ? 'chibi-minh-stand-2' : 'chibi-minh-stand-1',
        minh,
        h,
        boop: _seg(t, 3.2, 3.5),
        seed: 1,
      );
    } else {
      final sip = [1, 1, 2, 3][(life * 1.2).floor() % 4];
      _figure(
        'duo/duo-boba-$sip',
        dx,
        h * 1.06,
        grow: .94 + .06 * _back(t, meets + .12, meets + .5),
        feet: .985,
      );
    }

    // Two sealed letters, opened at the same moment, saying the same thing.
    void letter(double x, double from, double lean) {
      if (t < from || together) return;
      final rise = _back(t, from, from + .5);
      final open = _seg(t, opens, opens + .4);
      final meet = Curves.easeInCubic.transform(_seg(t, opens + .5, meets));
      final wait = t < opens
          ? sin((t - from) * 9) * .05 * _seg(t, opens - .5, opens)
          : 0.0;
      final start = Offset(x, _tight ? _feet - h * .3 : _feet - h - 18);
      final from0 = Offset(x, _feet - h * .55);
      final up = Offset.lerp(from0, start, rise)!;
      final at = Offset.lerp(up, Offset(dx + lean * 32, start.dy - 8), meet)!;
      _c.save();
      _c.translate(at.dx, at.dy + sin(life * 2 + lean) * 2);
      _c.rotate(lean * .07 * (1 - meet) + wait);
      _c.scale(rise * max(.02, (1 - 2 * open).abs()), rise);
      if (open < .5) {
        _sticker('loveletter', Offset.zero, 74);
      } else {
        final a = _text(words.answer, 17, 96);
        final rect = Rect.fromCenter(
          center: Offset.zero,
          width: max(92, a.width + 26),
          height: 50,
        );
        _paper(rect, 14, color: const Color(0xffffe8f0));
        a.paint(_c, -Offset(a.width / 2, a.height / 2));
      }
      _c.restore();
    }

    letter(an, 2.6, -1);
    letter(minh, 3.2, 1);
    final clink = Offset(dx, _feet - h - 26);
    _burst(
      clink,
      meets,
      t,
      count: 20,
      radius: 150,
      length: 1.5,
      size: 34,
      of: const ['bubbletea', 'heart', 'strawberry', 'star', 'cherry'],
    );
    // Treats rain while they share the cup.
    if (t > meets) {
      for (var i = 0; i < 14; i++) {
        final fall = (t - meets - _hash(i, 61) * .9) / 1.5;
        if (fall <= 0 || fall >= 1) continue;
        _sticker(
          const ['bubbletea', 'cherry', 'cupcake', 'strawberry'][i % 4],
          Offset(
            dx + (_hash(i, 63) - .5) * _w,
            _head - 40 + (_h + 90) * fall * fall,
          ),
          26 + 14 * _hash(i, 65),
          turn: (fall * 3 + i) * (i.isEven ? 1 : -1),
        );
      }
    }
    if (heart && t < pops) {
      final from = _on(_apart, _tall, .692, .559, flip: true);
      final route = [
        from - Offset(_inOut(t, 0, 1.25) * 120, 0),
        Offset(40, from.dy - 130),
        Offset(-70, _bubble.dy + 70),
        _bubble + const Offset(0, -4),
      ];
      Offset path(double at) => _spline(route, _inOut(at, 0, pops));
      _trail(path, 0, pops, t);
      _heart(path(t), 30 + 34 * _out(t, 0, .6), turn: sin(t * 6) * .2);
    }
  }

  // ---- 3: the photo booth ------------------------------------------------

  static const _backs = [
    Color(0xffffd34f),
    Color(0xff6fd6ef),
    Color(0xffff8fb4),
    Color(0xffb79bff),
    Color(0xff8be0a4),
  ];

  static const _flashes = [1.5, 2.35, 3.2];

  double get _boothScale => ((-_head - 162) / 310).clamp(.6, 1.2).toDouble();

  void _photo(int i, Rect rect) {
    _c.save();
    _c.clipRRect(RRect.fromRectAndRadius(rect, const Radius.circular(6)));
    _c.drawRect(rect, Paint()..color = _backs[i % _backs.length]);
    _glow(rect.center, rect.width * .7, Colors.white, .5);
    final k = 'duo/duo-${filmPhotos[i % filmPhotos.length]}-1';
    final h = min(rect.height * 1.45, rect.width * 1.25);
    _img(
      k,
      Offset(rect.center.dx, rect.bottom - min(h * .72, rect.height * .95)),
      h,
      anchor: const Offset(.5, 0),
    );
    _c.restore();
  }

  void _print(int i, Offset at, double size, double turn, double grow) {
    if (grow <= 0) return;
    _c.save();
    _c.translate(at.dx, at.dy);
    _c.rotate(turn);
    _c.scale(grow);
    _paper(
      Rect.fromCenter(center: Offset.zero, width: size, height: size * 1.16),
      6,
      line: 2,
    );
    _photo(
      i,
      Rect.fromLTWH(-size / 2 + 6, -size * .58 + 6, size - 12, size - 14),
    );
    _c.restore();
  }

  void _booth(double t, double dx, {bool heart = true}) {
    final k = _boothScale, h = _tall * .98;
    final side = min(_w / 2 - h * .3, 176.0);
    final an = dx - side, minh = dx + side;
    final camera = Offset(dx, _head + 92);
    final shot = _flashes.where((f) => t >= f).length;

    _figure(
      switch (shot) {
        0 => 'chibi-an-stand-1',
        1 => 'chibi-an-default-wave-1',
        2 => 'chibi-an-default-blow-kiss-1',
        _ => 'chibi-an-default-heart-hands-${life % 3.4 < .3 ? 2 : 1}',
      },
      an,
      h,
      boop: _flashes.fold(0.0, (a, f) => a + _seg(t, f, f + .25)) % 1,
    );
    _figure(
      switch (shot) {
        0 => 'chibi-minh-stand-1',
        1 => 'chibi-minh-default-heart-hands-1',
        2 => 'chibi-minh-default-wave-1',
        _ => 'chibi-minh-default-heart-hands-${life % 4.1 < .3 ? 2 : 1}',
      },
      minh,
      h,
      boop: _flashes.fold(0.0, (a, f) => a + _seg(t, f, f + .25)) % 1,
      seed: 1,
    );

    // Two loose prints spin out to the sides.
    final loose = [
      (3, Offset(dx - min(_w * .34, 170), _head + 122), -.16, 4.3),
      (4, Offset(dx + min(_w * .34, 170), _head + 134), .14, 4.55),
    ];
    for (final (i, at, lean, from) in loose) {
      final x = _back(t, from, from + .65);
      _print(
        i,
        Offset.lerp(camera, at, x)! + Offset(0, sin(life * 1.2 + i) * 3),
        84,
        lean + (1 - x) * 4 * lean.sign,
        _seg(t, from, from + .3),
      );
    }

    // The strip rolls out of the camera one photo at a time, then swings.
    const width = 104.0, cell = 84.0, gap = 8.0;
    const full = cell * 3 + gap * 4 + 26;
    var out = 0.0;
    for (var i = 0; i < 3; i++) {
      out += _back(t, _flashes[i] + .16, _flashes[i] + .66);
    }
    final free = _seg(t, 4.05, 6.6);
    final swing = free == 0
        ? 0.0
        : sin(free * 15) * .16 * pow(1 - free, 1.6) + sin(life * .9) * .012;
    final slot = camera + Offset(0, 40 * k);
    _c.save();
    _c.translate(slot.dx, slot.dy);
    _c.rotate(swing.toDouble());
    _c.scale(k);
    if (out > 0) {
      final shown = 8 + (full - 8) * (out / 3);
      _c.save();
      _c.clipRect(Rect.fromLTRB(-90, 0, 90, full + 60));
      _c.translate(0, shown - full);
      final strip = Rect.fromLTWH(-width / 2, 0, width, full);
      _paper(strip, 8, shade: .3);
      for (var i = 0; i < 3; i++) {
        // The first photo taken comes out first, so it is the lowest.
        final cellRect = Rect.fromLTWH(
          -width / 2 + gap,
          gap + (2 - i) * (cell + gap),
          width - gap * 2,
          cell,
        );
        _photo(i, cellRect);
        final develop = 1 - _seg(t, _flashes[i] + .3, _flashes[i] + 1.1);
        if (develop > 0) {
          _c.drawRRect(
            RRect.fromRectAndRadius(cellRect, const Radius.circular(6)),
            Paint()..color = Colors.white.withValues(alpha: develop),
          );
        }
      }
      _c.restore();
      // Stickers are slapped on, one after another.
      const slaps = [
        ('bow', Offset(-46, 22), 40.0, -.3, 4.75),
        ('strawberry', Offset(48, 92), 36.0, .3, 5.0),
        ('star', Offset(-50, 142), 34.0, -.2, 5.25),
        ('daisy', Offset(50, 194), 36.0, .2, 5.5),
        ('cherry', Offset(-46, 246), 36.0, -.1, 5.75),
      ];
      for (final (name, at, size, lean, from) in slaps) {
        final x = _seg(t, from, from + .3);
        if (x == 0) continue;
        _sticker(
          name,
          at,
          size * (1 + 1.1 * (1 - Curves.easeInCubic.transform(x))),
          turn: lean + (1 - x) * .8,
          alpha: min(1, x * 3),
        );
        _burst(
          at,
          from + .26,
          t,
          count: 6,
          radius: 34,
          length: .5,
          size: 13,
          of: const ['sparkle', 'star'],
        );
      }
      if (t >= 6.45 && heart) _seal();
    }
    _c.restore();
    _burst(
      slot + Offset(0, (full - 22) * k),
      6.45,
      t,
      count: 16,
      radius: 120,
      length: 1.0,
    );

    // The camera itself, squeezed by every shot.
    final press = _flashes.fold(
      0.0,
      (a, f) => a + sin(_seg(t, f - .1, f + .3) * pi),
    );
    _img(
      'icons/icon-camera',
      camera,
      132 * k,
      sx: 1 + press * .08,
      sy: 1 - press * .1,
      turn: sin(life * 1.1) * .02,
    );
    if (heart) {
      if (t < 1.4) {
        // From the bubble, round the sky and onto the shutter.
        final route = [
          _bubble - Offset(_inOut(t, 0, 1.25) * 60, 0),
          const Offset(-120, 0) + Offset(0, _bubble.dy + 96),
          Offset(-30, camera.dy + 130),
          Offset(96, camera.dy + 30),
          camera + Offset(30 * k, -62 * k),
        ];
        Offset path(double at) => _spline(route, _inOut(at, 0, 1.4));
        _trail(path, 0, 1.4, t);
        final x = _seg(t, 1.2, 1.4);
        _heart(path(t), 58 - 26 * x);
      } else if (t < 4.4) {
        // It stays on the shutter and presses it for every photo.
        _heart(camera + Offset(30 * k, (-62 + press * 9) * k), 32);
      } else if (t < 6.45) {
        final end =
            slot +
            Offset(-sin(swing) * (full - 22) * k, cos(swing) * (full - 22) * k);
        final route = [
          camera + Offset(30 * k, -62 * k),
          Offset(150, camera.dy - 10),
          Offset(168, camera.dy + 170),
          Offset(84, end.dy + 10),
          Offset(-60, end.dy - 70),
          end,
        ];
        Offset path(double at) => _spline(route, _inOut(at, 4.4, 6.45));
        _trail(path, 4.4, 6.45, t);
        final near = _seg(t, 5.9, 6.45);
        _heart(path(t), 32 + 44 * sin(near * pi) + 14 * near);
      }
    }
    // Flash.
    for (final f in _flashes) {
      final x = _seg(t, f, f + .34);
      if (x > 0 && x < 1) {
        _glow(camera, 420, Colors.white, 1 - x);
        _c.drawRect(
          _all,
          Paint()..color = Colors.white.withValues(alpha: .72 * (1 - x)),
        );
      }
      _burst(
        camera,
        f,
        t,
        count: 10,
        radius: 130,
        length: .7,
        of: const ['sparkle', 'star'],
      );
    }
  }

  /// The heart as the seal of the strip, in the strip's own units.
  void _seal() => _heart(const Offset(0, 84.0 * 3 + 8 * 4 + 4), 46, turn: -.08);

  Offset get _sealAt =>
      Offset(0, _head + 92) +
      Offset(0, (40 + 84.0 * 3 + 8 * 4 + 4) * _boothScale);

  // ---- 4: the room -------------------------------------------------------

  /// A heart outline, [r] units from its middle to its tip.
  Path _heartPath(Offset c, double r) {
    Path half(double s) => Path()
      ..moveTo(c.dx, c.dy - r * .42)
      ..cubicTo(
        c.dx + s * r * .18,
        c.dy - r * 1.02,
        c.dx + s * r * 1.16,
        c.dy - r * .98,
        c.dx + s * r * 1.12,
        c.dy - r * .2,
      )
      ..cubicTo(
        c.dx + s * r * 1.08,
        c.dy + r * .35,
        c.dx + s * r * .4,
        c.dy + r * .62,
        c.dx,
        c.dy + r,
      )
      ..close();
    return Path.combine(PathOperation.union, half(-1), half(1));
  }

  static const _pink = Color(0xfff9779a);

  /// When each outfit of [filmOutfits] arrives.
  static const _changes = [2.35, 3.2, 4.05, 4.9, 5.75];

  void _room(double t) {
    final middle = Offset(0, -_h * .5);
    final far = sqrt(_w * _w + _h * _h);
    if (t < .85) {
      // The heart comes at the viewer until there is only pink.
      final x = Curves.easeInCubic.transform(_seg(t, 0, .8));
      final at = Offset.lerp(_sealAt, middle, _inOut(t, 0, .7))!;
      _c.drawPath(
        _heartPath(at, 20 + far * 1.5 * pow(x, 2.2)),
        Paint()..color = _pink.withValues(alpha: _seg(x, .1, .35)),
      );
      final size = 46 + 330 * x;
      _sticker('heart', at, size, alpha: 1 - _seg(x, .35, .8));
      if (x >= 1) _c.drawRect(_all, Paint()..color = _pink);
      return;
    }
    // Then a heart-shaped window opens on the room.
    final open = _inOut(t, .85, 1.75);
    if (open < 1) {
      _c.drawRect(_all, Paint()..color = _pink);
      _c.save();
      _c.clipPath(_heartPath(middle, 4 + far * 1.5 * open));
    }
    _inside(t);
    if (open < 1) {
      _c.restore();
      _burst(middle, .95, t, count: 22, radius: 230, length: 1.2, size: 34);
    }
  }

  void _inside(double t, {bool heart = true}) {
    final scale = max(_h / 900, _w / 1200);
    Offset place(double x, double y) =>
        Offset((x - 600) * scale, (y - 900) * scale);
    _img('room/room', Offset.zero, 900 * scale, anchor: const Offset(.5, 1));

    // The booth's photos fly into the frames on the wall.
    const frames = [
      Rect.fromLTWH(455, 91, 166, 70),
      Rect.fromLTWH(457, 228, 61, 90),
      Rect.fromLTWH(599, 235, 194, 78),
      Rect.fromLTWH(707, 78, 81, 81),
      Rect.fromLTWH(881, 106, 137, 192),
    ];
    for (var i = 0; i < frames.length; i++) {
      final from = 1.45 + i * .22;
      final x = _back(t, from, from + .6);
      if (t < from) continue;
      final f = frames[i];
      final rect = Rect.fromPoints(
        place(f.left, f.top),
        place(f.right, f.bottom),
      );
      final at = Offset.lerp(Offset(0, 80), rect.center, x)!;
      _c.save();
      _c.translate(at.dx, at.dy);
      _c.rotate((1 - x) * (i.isEven ? 2.4 : -2.4));
      _c.scale(1 + 1.4 * (1 - x));
      _c.translate(-rect.center.dx, -rect.center.dy);
      _photo(i, rect);
      _c.restore();
    }

    final h = (_h * .47).clamp(200.0, 300.0).toDouble();
    final y = place(0, 800).dy;
    final apart = min(h * .34, _w * .22);
    final centre = Offset(0, y - h * .45);
    final n = _changes.where((c) => t >= c).length;

    // The heart circles them, behind and in front, and every pass dresses
    // them anew.
    const start = 1.7, end = 6.15;
    Offset orbit(double at) {
      final a = (at - start) / .85 * 2 * pi - pi / 2;
      final settle = _seg(at, start, start + .5);
      return centre +
          Offset(
            cos(a) * (apart + h * .38) * settle,
            sin(a) * h * .15 - h * .2 + h * .34 * ((at * .8) % 1.6 - .8).abs(),
          );
    }

    final cat = Offset(min(_w * .36, apart + h * .5), min(y + 26, -46));
    final rest = Offset(0, y - h - 30);
    Offset path(double at) {
      if (at < end) return orbit(at);
      if (at < 6.8) {
        return _spline([
          orbit(end),
          Offset(cat.dx - 30, cat.dy - h * .75),
          cat - Offset(6, h * .3),
        ], _inOut(at, end, 6.8));
      }
      return _spline([
        cat - Offset(6, h * .3),
        Offset(cat.dx - 20, cat.dy - h * .8),
        rest,
      ], _inOut(at, 6.8, 7.7));
    }

    final behind = t < end && sin((t - start) / .85 * 2 * pi - pi / 2) < 0;
    void comet() {
      if (!heart || t < 1.2) return;
      _trail(path, start, 7.7, t);
      final size = t < start ? 60.0 * _back(t, 1.2, start) : 40.0;
      _heart(
        t < start ? orbit(start) : path(t),
        t > 6.8 ? 40 + 16 * _seg(t, 6.8, 7.7) : size,
        turn: t < end ? sin(t * 7) * .25 : 0,
      );
    }

    if (behind) comet();
    final outfit = n == 0 ? '' : '${filmOutfits[n - 1]}-';
    final press = n == 0 ? 0.0 : _seg(t, _changes[n - 1], _changes[n - 1] + .3);
    _figure('chibi-an-${outfit}stand-1', -apart, h, y: y, boop: press);
    _figure(
      'chibi-minh-${outfit}stand-1',
      apart,
      h,
      y: y,
      boop: press,
      seed: 1,
    );
    // Painted clouds puff up to hide each change.
    for (var c = 0; c < _changes.length; c++) {
      final x = _seg(t, _changes[c] - .16, _changes[c] + .42);
      if (x <= 0 || x >= 1) continue;
      for (var i = 0; i < 8; i++) {
        final side = i.isEven ? -apart : apart;
        final a = i * 1.9;
        final r = 12 + 62 * Curves.easeOut.transform(x);
        _img(
          'scene/cloud-${const [1, 5, 8, 9][i % 4]}',
          Offset(side + cos(a) * r, y - h * .3 + sin(a) * r * 1.1),
          h * .34 * sin(pow(x, .6) * pi),
          tint: Color.lerp(Colors.white, _backs[(c + i) % 5], .28),
        );
      }
      _burst(
        Offset(-apart, y - h * .4),
        _changes[c],
        t,
        count: 9,
        radius: 92,
        length: .7,
      );
      _burst(
        Offset(apart, y - h * .4),
        _changes[c],
        t,
        count: 9,
        radius: 92,
        length: .7,
      );
    }

    // The cat pads in after the heart and gets a nudge of its own.
    if (t > 2.2) {
      final walk = _seg(t, 2.2, 5.2);
      final size = h * .5;
      if (walk < 1) {
        _img(
          'pet/pet-walk-${(t * 9).floor() % 6}',
          Offset(ui.lerpDouble(_w / 2 + size, cat.dx, walk)!, cat.dy),
          size,
          anchor: const Offset(.5, .975),
        );
      } else {
        final beat = (life * 1.6).floor() % 2;
        _img(
          t < 6.75
              ? 'pet/pet-sit-${(life + 1) % 3.7 < .16 ? 1 : 0}'
              : t < 7.5
              ? 'pet/pet-happy-${(t * 6).floor() % 2}'
              : 'pet/pet-purr-$beat',
          cat,
          size,
          anchor: const Offset(.5, .975),
        );
      }
      _burst(cat - Offset(0, size * .5), 6.8, t, count: 10, radius: 70);
    }
    if (!behind) comet();
  }

  // ---- 5: the globe ------------------------------------------------------

  static const _planets = [
    'letter',
    'capsule',
    'journal',
    'calendar',
    'gift',
    'playlist',
    'thumbkiss',
    'passport',
  ];

  void _globe(double t) {
    const night = 4;
    _paintSky(_skies[night]);
    // Stars twinkle in from the middle outwards.
    for (var i = 0; i < 34; i++) {
      final p = Offset(
        (_hash(i, 71) - .5) * _w * 1.05,
        -_h + _hash(i, 73) * _h * .82,
      );
      final on = _seg(t, .5 + _hash(i, 75) * 1.4, 1.3 + _hash(i, 75) * 1.4);
      _sticker(
        i % 4 == 0 ? 'star' : 'sparkle',
        p,
        (7 + 12 * _hash(i, 77)) *
            on *
            (.72 + .28 * sin(life * 2.2 + t * 2 + i * 1.7)),
        turn: i * .5,
      );
    }
    final rise = _out(t, .4, 2.0);
    _sticker(
      'moon',
      Offset(_w * .33, _head + 40 + (1 - rise) * 160),
      76,
      alpha: rise,
      turn: sin(life * .5) * .06,
    );
    _clouds(0, _skies[night].cloud, const [
      (.1, .08, 'cloud-2', 36.0, .1),
      (.9, .30, 'cloud-6', 40.0, .16),
      (.45, .02, 'cloud-1', 50.0, .2),
    ]);
    _balloons(0);
    _hills(150, 140, 26, _skies[night].far);
    _hills(330, 130, 66, _skies[night].near);
    _garden(210, _skies[night].near);

    final g = min(-_head - 90, 316.0).clamp(220.0, 316.0).toDouble();
    const base = -46.0;
    final wide = g * 827 / 900;
    final centre = Offset(0, base - g / 2);
    final inner = centre + Offset(0, -g * .085);
    final radius = wide * .455;
    final made = _seg(t, 1.0, 1.4);

    // Everything else the two of them get, going round their world.
    void planets({required bool front}) {
      for (var i = 0; i < _planets.length; i++) {
        final x = _back(t, 2.5 + i * .13, 3.1 + i * .13);
        if (x <= 0) continue;
        final a = i / _planets.length * 2 * pi + life * .16 + t * .12;
        if ((sin(a) > 0) != front) continue;
        final deep = .5 + .5 * sin(a);
        _img(
          'icons/icon-${_planets[i]}',
          inner +
              Offset(
                cos(a) * min(wide * .68, _w / 2 - 30) * x,
                sin(a) * g * .3 * x - g * .06 + g * .1 * deep,
              ),
          (30 + 20 * deep) * x,
          turn: sin(life + i) * .12,
          alpha: front ? 1 : .86,
        );
      }
    }

    planets(front: false);
    _glow(inner, g * .78, const Color(0xffffe6f2), .5 * made);
    final land = sin(_seg(t, 2.1, 2.45) * pi);
    _img(
      'illus/private',
      const Offset(0, base),
      g,
      anchor: const Offset(.5, 1),
      alpha: made,
      sx: 1 + land * .03,
      sy: 1 + .004 * sin(life * 1.7) - land * .035,
    );
    if (made < 1) {
      // The room shrinks until it fits inside the glass.
      final far = sqrt(_w * _w + _h * _h) * .55;
      final close = _inOut(t, 0, .4), shrink = _inOut(t, .3, 1.2);
      final z = ui.lerpDouble(1, radius * 2 / _h, shrink)!;
      final r = ui.lerpDouble(far, _h * .5, close)! * z;
      final to = Offset.lerp(Offset(0, -_h / 2), inner, shrink)!;
      _c.saveLayer(_all, Paint()..color = Color.fromRGBO(0, 0, 0, 1 - made));
      _c.clipPath(Path()..addOval(Rect.fromCircle(center: to, radius: r)));
      _c.translate(to.dx, to.dy);
      _c.scale(z);
      _c.translate(0, _h / 2);
      _inside(filmSeconds[3], heart: false);
      _c.restore();
    }
    // Petals drift inside and around the glass like snow.
    _petals(0, of: const ['blossom', 'heart']);
    planets(front: true);

    // The heart comes home: it is the lock.
    final lock = Offset(0, base - g * .108);
    const lands = 2.15;
    if (t < 2.7) {
      final h = (_h * .47).clamp(200.0, 300.0).toDouble();
      final from = Offset(0, (800 - 900) * max(_h / 900, _w / 1200) - h - 30);
      final route = [
        from,
        Offset(_w * .3, _head + 90),
        Offset(_w * .1, _head + 60),
        Offset(-_w * .36, centre.dy - 20),
        Offset(-_w * .2, lock.dy + 6),
        lock,
      ];
      Offset path(double at) => _spline(route, _inOut(at, 0, lands));
      _trail(path, .1, lands, t);
      final x = _seg(t, 1.7, lands);
      _heart(
        path(t),
        ui.lerpDouble(56, g * .15, x)! * (1 + .5 * sin(x * pi)),
        turn: (1 - _seg(t, 0, lands)) * sin(t * 6) * .3,
        alpha: 1 - _seg(t, 2.3, 2.7),
      );
    }
    _burst(lock, lands, t, count: 26, radius: g * .72, length: 1.6, size: 30);
  }
}
