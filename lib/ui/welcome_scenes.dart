import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'keobong.dart';

/// Seconds each page of the welcome film plays before it rests.
const filmSeconds = <double>[6.2, 5.9, 5.4, 6.3, 6.5, 5.2, 5.5, 3.8];

/// How much faster than written each page runs.
const filmPace = <double>[1.1, 1.12, 1.1, 1.12, 1.12, 1.1, 1.12, 1];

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
  for (final p in const [
    'an-morning',
    'an-tincan',
    'an-teddy',
    'minh-sleepy',
    'minh-tincan',
    'minh-letter',
  ])
    'chibi-$p': 640,
  for (final w in const ['an', 'minh']) ...{
    for (final p in const ['heart-hands-1', 'heart-hands-2', 'wave-1'])
      'chibi-$w-default-$p': 640,
    for (final p in const ['stand-1', 'stand-2']) 'chibi-$w-$p': 640,
    for (final c in filmOutfits)
      for (final n in const [1, 2]) 'chibi-$w-$c-stand-$n': 560,
  },
  for (var i = 1; i <= 3; i++) ...{
    'chibi-an-default-blow-kiss-$i': 640,
    'chibi-minh-default-catch-heart-$i': 640,
    'duo/duo-boba-$i': 640,
  },
  for (final (i, d) in filmPhotos.indexed) 'duo/duo-$d-1': i < 3 ? 850 : 420,
  for (var i = 1; i <= 2; i++) 'chibi-minh-heart-$i': 560,
  for (final d in const ['dance', 'umbrella']) 'duo/duo-$d-1': 420,
  'duo/duo-plane': 850,
  'duo/duo-fort': 700,
  'duo/duo-globe': 1000,
  'film/tree-young': 500,
  'film/tree-big': 830,
  'looks/violet': 520,
  for (final m in const ['missing', 'tired', 'loved']) 'moods/mood-$m': 200,
  for (final p in const [
    'calendar-base',
    'calendar-part',
    'coupon-base',
    'coupon-part',
    'doodle-base',
    'doodle-part',
  ])
    'parts/$p': 256,
  for (final p in const ['gift-base', 'gift-lid']) 'treasure/$p': 360,
  'room/room': 900,
  for (var i = 0; i < 6; i++) 'pet/pet-walk-$i': 260,
  for (final p in const ['sit-0', 'sit-1', 'happy-0']) 'pet/pet-$p': 260,
  'pet/pet-heart': 340,
  'pet/pet-box': 400,
  for (final i in const ['question', 'camera', 'playlist', 'voice'])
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
        k.startsWith('moods/') ||
        k.startsWith('chibi') && !filmOutfits.any(k.contains) ||
        k == 'looks/violet' ||
        k == 'duo/duo-selfie-1';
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

  /// The resting frame of a page as one picture: the next page hangs it on a
  /// wall, in a tree, in a globe.
  final _stills = <int, (Object, ui.Image)>{};
  final _old = <ui.Image>[];

  ui.Image still(int page, Object look, ui.Image Function() draw) {
    final kept = _stills[page];
    if (kept != null && kept.$1 == look) return kept.$2;
    // A frame on its way to the screen may still use the old one.
    if (kept != null) _old.add(kept.$2);
    final image = draw();
    _stills[page] = (look, image);
    return image;
  }

  /// Page [page] is about to be left as it stands now.
  void forget(int page) {
    if (_stills.remove(page) case (_, final image)) _old.add(image);
    while (_old.length > 8) {
      _old.removeAt(0).dispose();
    }
  }

  void dispose() {
    _closed = true;
    for (final (_, image) in _stills.values) {
      image.dispose();
    }
    for (final image in _old) {
      image.dispose();
    }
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
  Color(0xffffe39a),
  Color(0xffffb48f),
  Color(0xffffcfa6),
  Color(0xffffb3cf),
  Color(0xffd9b6ff),
  Color(0xffffc4dc),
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

/// Pink morning over the presents.
const _roseSky = _Sky(
  Color(0xffff7fae),
  Color(0xffffb7cf),
  Color(0xfffff2bd),
  Color(0xfffff3f7),
  Color(0xffd9a9f2),
  Color(0xffb6ec9a),
);

/// Golden day over the plans.
const _goldSky = _Sky(
  Color(0xffffa552),
  Color(0xffffd680),
  Color(0xfffff6cf),
  Color(0xfffffaf0),
  Color(0xff8fdfc6),
  Color(0xffd3ee74),
);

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
  late Size _size;

  static const _step = 620.0, _feet = -34.0;

  /// From one scene to the next where the picture may be very wide.
  double get _go => max(_step, _w + 80);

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
    _size = size;
    _w = size.width / s;
    _h = size.height / s;
    _head = -(_h - top / s);
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.translate(size.width / 2, size.height);
    canvas.scale(s);
    switch (page) {
      case 0:
        _wakeWorld(time);
        _wake(time);
      case 1:
        _outdoors(0, _inOut(time, .1, 1.6));
        _firstSun();
        _cans(time);
      case 2:
        _flyWorld(time);
        _fly(time);
      case 3:
        _booth(time);
      case 4:
        _room(time);
      case 5:
        _box(time);
      case 6:
        _grow(time);
      default:
        _globe(time);
    }
    canvas.restore();
  }

  /// Page [before] as it rested, drawn once.
  ui.Image _still(int before) =>
      cast.still(before, (_size, top, words, version), () {
        final recorder = ui.PictureRecorder();
        final sharp = min(2.0, 1500 / _size.longestSide);
        final canvas = Canvas(recorder)..scale(sharp);
        FilmPainter(
          cast: cast,
          page: before,
          time: filmSeconds[before],
          life: life,
          words: words,
          top: top,
          version: version,
        ).paint(canvas, _size);
        final picture = recorder.endRecording();
        final image = picture.toImageSync(
          (_size.width * sharp).ceil(),
          (_size.height * sharp).ceil(),
        );
        picture.dispose();
        return image;
      });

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
    double lean = 0,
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
      turn: lean,
      alpha: alpha,
    );
  }

  /// The heart of the film, always beating.
  void _heart(
    Offset at,
    double h, {
    double turn = 0,
    double alpha = 1,
    double sx = 1,
    double sy = 1,
  }) {
    final beat = pow(sin(life * 3.4).abs(), 6) * .07;
    _glow(at, h * 1.5, const Color(0xffffe1ec), .55 * alpha);
    _sticker(
      'heart',
      at,
      h,
      turn: turn,
      sx: sx * (1.0 + beat),
      sy: sy * (1.0 + beat),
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

  /// Pieces flung out from [at]. A burst near the end of a page must be over
  /// when the page rests, or its pieces hang still in the air.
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
  void _outdoors(double at, double mood, {double rainbow = 1}) {
    final i = min(mood.floor(), _skies.length - 2);
    final sky = _Sky.lerp(_skies[i], _skies[i + 1], mood - i);
    _paintSky(sky);
    final cam = at * _step;

    // The rainbow grows over the first page and stays behind it.
    _rainbow(Offset(-cam * .45, _head * .62), 290, rainbow);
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

  /// The country in one light, the camera at [cam].
  void _country(double cam, _Sky sky, {bool alive = true}) {
    _paintSky(sky);
    _clouds(cam, sky.cloud, const [
      (.05, .06, 'cloud-2', 34.0, .12),
      (.42, .30, 'cloud-6', 40.0, .12),
      (.78, .13, 'cloud-9', 52.0, .2),
      (.20, .40, 'cloud-5', 56.0, .2),
      (.93, .46, 'cloud-8', 62.0, .3),
    ]);
    if (alive) _balloons(cam);
    _hills(cam * .55 + 150, 170, 10, sky.far);
    _hills(cam, 176, 66, sky.near);
    _garden(cam, sky.near);
    if (alive) {
      _butterflies(cam);
      _petals(cam);
    }
  }

  /// Stars all over the upper sky.
  void _stars(double on) {
    for (var i = 0; i < 34; i++) {
      _sticker(
        i % 4 == 0 ? 'star' : 'sparkle',
        Offset((_hash(i, 71) - .5) * _w * 1.05, -_h + _hash(i, 73) * _h * .82),
        (7 + 12 * _hash(i, 77)) * on * (.72 + .28 * sin(life * 2.2 + i * 1.7)),
        turn: i * .5,
      );
    }
  }

  /// It is night right of [edge]; clouds hide where day and night meet.
  void _nightSide(double edge, double cam) {
    if (edge > _w * .75) return;
    const lean = 26.0;
    _c.save();
    _c.clipPath(
      Path()
        ..moveTo(edge + lean, -_h - 4)
        ..lineTo(_w, -_h - 4)
        ..lineTo(_w, 4)
        ..lineTo(edge - lean, 4)
        ..close(),
    );
    _country(cam, _skies[4], alive: false);
    _stars(1);
    _c.restore();
    if (edge < -_w * .75) return;
    for (var i = 0; i < 12; i++) {
      final down = i / 11;
      _img(
        'scene/cloud-${const [1, 5, 8, 9][i % 4]}',
        Offset(
          edge + lean * (1 - 2 * down) + sin(life * .8 + i * 2) * 5,
          -_h + down * (_h - 70),
        ),
        44 + 22 * _hash(i, 91),
        tint: Color.lerp(_goldSky.cloud, _skies[4].cloud, .3 + .4 * (i % 2)),
      );
    }
  }

  /// Small clouds that hide a change of clothes or place.
  void _cloudlets(Offset at, double t, double from, double h) {
    final x = _seg(t, from, from + .6);
    if (x <= 0 || x >= 1) return;
    for (var i = 0; i < 9; i++) {
      final a = i * 1.9, r = 14 + h * .42 * Curves.easeOut.transform(x);
      _img(
        'scene/cloud-${const [1, 5, 8, 9][i % 4]}',
        at + Offset(cos(a) * r, sin(a) * r * .9),
        h * .42 * sin(pow(x, .6) * pi),
        tint: Color.lerp(Colors.white, _backs[i % 5], .28),
      );
    }
  }

  // ---- 1: day wakes night ------------------------------------------------

  double get _tall => (206 * (_h / 520).clamp(1.0, 1.2)).toDouble();

  /// How tall the two stand when something happens above them.
  double get _low => min(_tall, (-_head - 34) * .46);

  /// The free sky above their heads.
  double get _roof => _head + 12;
  double get _floor => _feet - _low - 6;
  double get _apart => min(_w * .34, 190);

  /// Where the painting of a figure at [x] shows the point [u], [v].
  Offset _on(double x, double h, double u, double v, {bool flip = false}) =>
      Offset(
        x + (flip ? .5 - u : u - .5) * h * 600 / 850,
        _feet + (v - .976) * h,
      );

  static const _catches = 3.2;

  /// Night right of the seam. The heart brings the day over to it.
  double _seam(double t) {
    final push = _seg(t, 2.4, 2.95);
    return sin(push * pi * 4) * 9 * (1 - push) +
        (_w * .5 + 120) * _inOut(t, _catches + .1, 4.4);
  }

  void _wakeWorld(double t) {
    _outdoors(0, 0, rainbow: _inOut(t, 3.5, 4.8));
    _firstSun();
    final edge = _seam(t);
    if (edge < _w * .5 + 110) {
      _nightSide(edge, 300);
      _sticker(
        'moon',
        Offset(edge + _w * .32, _roof + 34),
        66,
        turn: sin(life * .5) * .08,
      );
    }
  }

  void _firstSun({double gone = 0}) => _sticker(
    'sun',
    Offset(-_w * .32 - gone * 130, _roof + 34 - gone * 60),
    78,
    turn: sin(life * .6) * .12,
  );

  void _wake(double t, {double tidy = 0, bool cast = true, bool heart = true}) {
    final h = _low, an = -_apart, minh = _apart;
    const dressed = .95, leaves = 1.8, knocks = 2.4, rings = 4.5;
    final caught = t >= _catches;
    if (cast) {
      _figure(
        switch (t) {
          < dressed + .16 => 'chibi-an-morning',
          < 1.45 => 'chibi-an-default-blow-kiss-1',
          < 1.65 => 'chibi-an-default-blow-kiss-2',
          < 2.1 => 'chibi-an-default-blow-kiss-3',
          < _catches + .4 => 'chibi-an-default-wave-1',
          _ => 'chibi-an-default-heart-hands-${life % 3 < .3 ? 2 : 1}',
        },
        an,
        h,
        boop: _seg(t, 1.45, 1.7) + _seg(t, _catches + .4, _catches + .7),
      );
      _cloudlets(Offset(an, _feet - h * .4), t, dressed, h);
      _figure(
        !caught
            ? 'chibi-minh-sleepy'
            : t < _catches + .2
            ? 'chibi-minh-default-catch-heart-1'
            : t < _catches + .5
            ? 'chibi-minh-default-catch-heart-2'
            : t < 4.7
            ? 'chibi-minh-default-catch-heart-3'
            : 'chibi-minh-heart-${life % 3.9 < .16 ? 2 : 1}',
        minh,
        h,
        flip: caught && t < 4.7,
        boop: _seg(t, _catches + .2, _catches + .5) + _seg(t, 4.7, 5),
        seed: 1,
        // Asleep she sways a little.
        lean: caught ? 0 : sin(life * 1.1) * .025,
      );
      _cloudlets(Offset(minh, _feet - h * .4), t, _catches - .16, h);
    }

    // How each of them feels, above their heads.
    final face = min(62.0, (_floor - _roof) * .36);
    void mood(double x, String before, double from, double change) {
      final pop = _elastic(t, from, from + .7) * (1 - _seg(tidy, 0, .5));
      if (pop <= 0) return;
      final turn = _seg(t, change, change + .3);
      _img(
        'moods/mood-${turn < .5 ? before : 'loved'}',
        Offset(x, _feet - h - face * .62 - sin(life * 1.7 + x) * 2.5),
        face,
        sx: pop * max(.04, (1 - 2 * turn).abs()),
        sy: pop,
      );
    }

    mood(an, 'missing', .25, _catches + .4);
    mood(minh, 'tired', .45, _catches + .2);

    // Onto her home screen, where she can always see it.
    final rise = _back(t, rings, rings + .55) * (1 - _seg(tidy, .1, .75));
    if (rise > 0) _phone(t, rings, rise);

    final hand = _on(an, h, .829, .486);
    final wall = Offset(-16, hand.dy - 78);
    final arms = _on(minh, h, .798, .397, flip: true);
    Offset out(double at) => _spline([
      hand,
      Offset(an + 26, hand.dy - 96),
      Offset(-_apart * .42, wall.dy - 34),
      wall,
    ], _inOut(at, leaves, knocks));
    Offset over(double at) => _spline([
      wall,
      wall + const Offset(34, -16),
      Offset(minh * .62, min(arms.dy - 84, wall.dy - 50)),
      arms,
    ], _inOut(at, knocks + .2, _catches));
    _trail(out, leaves, knocks, t);
    _trail(over, knocks + .25, _catches, t);
    // It knocks on the clouds, squeezes, and is through.
    _burst(
      wall + const Offset(12, 0),
      knocks,
      t,
      count: 16,
      radius: 90,
      size: 22,
      of: const ['sparkle', 'star', 'heart'],
    );
    if (heart && t >= leaves) {
      if (t < _catches) {
        final early = t < knocks + .2;
        final squeeze = sin(_seg(t, knocks - .04, knocks + .32) * pi);
        final p = early ? out(t) : over(t);
        _heart(
          p,
          22 + 26 * _seg(t, leaves, knocks),
          sx: 1 - .34 * squeeze,
          sy: 1 + .26 * squeeze,
          turn: early ? 0 : sin(t * 9) * .2,
        );
      } else if (t > 4.6) {
        final x = _inOut(t, 4.6, 5.3);
        final at = Offset.lerp(_on(minh, h, .5, .56), _farHeart, x)!;
        _heart(at - Offset(0, sin(x * pi) * 40), 30 + 16 * x);
      }
    }
    _burst(
      _on(minh, h, .5, .5),
      _catches + .2,
      t,
      count: 20,
      radius: 130,
      length: 1.3,
    );
  }

  double get _phoneTall => min((-_head - 34) * .5, 226.0);
  Offset get _farHeart => Offset(0, -26 - _phoneTall - 12);

  /// A phone comes up between them, [rise] 0 to 1; its widgets land one by one.
  void _phone(double t, double rings, double rise) {
    final tall = _phoneTall, wide = tall * .53;
    _c.save();
    _c.translate(0, -26 + (1 - rise) * (tall + 60));
    _c.rotate(sin(life * 1.1) * .012);
    final body = Rect.fromLTWH(-wide / 2, -tall, wide, tall);
    _paper(body, 18, color: const Color(0xfffff6fa), line: 3, shade: .3);
    final screen = body.deflate(6);
    _c.save();
    _c.clipRRect(RRect.fromRectAndRadius(screen, const Radius.circular(13)));
    _img('looks/violet', screen.center, max(tall, wide * 1.3));
    _c.restore();
    void widget(Rect r, double from, void Function(Rect r) inside) {
      final x = _back(t, from, from + .4);
      if (x <= 0) return;
      _c.save();
      _c.translate(r.center.dx, r.center.dy);
      _c.scale(x);
      _c.translate(-r.center.dx, -r.center.dy);
      _paper(r, 11, line: 0, shade: .22);
      inside(r.deflate(4));
      _c.restore();
    }

    final m = wide * .11, gap = wide * .05;
    final left = body.left + m, top = body.top + tall * .1;
    final full = wide - 2 * m, half = (full - gap) / 2;
    final photo = Rect.fromLTWH(left, top, full, tall * .4);
    widget(photo, rings + .4, (r) => _photo(1, r, 'selfie'));
    final low = photo.bottom + gap;
    widget(
      Rect.fromLTWH(left, low, half, half),
      rings + .55,
      (r) => _img('moods/mood-loved', r.center, r.height * .92),
    );
    widget(
      Rect.fromLTWH(left + half + gap, low, half, half),
      rings + .7,
      (r) => _heart(r.center, r.height * .72),
    );
    _c.restore();
  }

  // ---- 2: two tin cans and one question ----------------------------------

  /// A short picture (small phone, large text, phone on its side) keeps the
  /// question clear of their heads by drawing everything closer.
  bool get _tight => -_head < 480;
  Offset get _bubble => Offset(0, _head + (_tight ? 44 : 92));

  TextPainter get _asked => _text(words.question, 17, min(_w - 90, 290));

  Rect get _questionCard {
    final q = _asked;
    return Rect.fromCenter(
      center: Offset(0, _bubble.dy + (_tight ? 46 : 72) + q.height / 2),
      width: q.width + 34,
      height: q.height + 24,
    );
  }

  void _questionPaper(Rect rect, {double grow = 1, double turn = 0}) {
    if (grow <= 0) return;
    final q = _asked;
    _c.save();
    _c.translate(rect.center.dx, rect.top);
    _c.rotate(turn);
    _c.scale(grow);
    final own = Rect.fromLTWH(-rect.width / 2, 0, rect.width, rect.height);
    _paper(own, 20, color: const Color(0xfffffdf4));
    q.paint(_c, own.center - Offset(q.width / 2, q.height / 2));
    _c.restore();
  }

  void _bubbleAt(double t, double from) {
    final pop = _elastic(t, from, from + .75);
    if (t < from) return;
    _glow(_bubble, 120, Colors.white, .5 * min(1, pop));
    _img(
      'icons/icon-question',
      _bubble + Offset(0, sin(life * 1.4) * 3),
      _tight ? 76 : 112,
      sx: pop,
      sy: pop,
      turn: sin(life * .9) * .03,
    );
  }

  void _cans(double t, {bool heart = true}) {
    final h = _low, an = -_apart, minh = _apart;
    const calls = .62, tied = 1.55, asks = 1.7, whisper = 2.5;
    const opens = 3.75, meets = 4.6;
    final together = t >= meets + .14;
    final mouth = _on(an, h, .872, .495), ear = _on(minh, h, .075, .393);

    if (t < 1) _wake(filmSeconds[0], tidy: t, cast: false, heart: false);

    // The heart ties the string from her can to his; the string hums while
    // they talk.
    final line = _inOut(t, .95, tied);
    Offset thread(double u) {
      final hum =
          sin(u * pi * 5 + t * 30) *
          3.4 *
          sin(_seg(t, whisper - .1, opens) * pi) *
          sin(u * pi);
      return Offset.lerp(mouth, ear, u)! +
          Offset(0, 15 * sin(u * pi) * (1 + .1 * sin(life * 1.3)) + hum);
    }

    if (line > 0 && !together) {
      final string = Path();
      for (var i = 0; i <= 30; i++) {
        final p = thread(1 - line * i / 30);
        i == 0 ? string.moveTo(p.dx, p.dy) : string.lineTo(p.dx, p.dy);
      }
      for (final (width, ink) in const [
        (4.6, KeoBong.line),
        (2.0, Color(0xfffff3d6)),
      ]) {
        _c.drawPath(
          string,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeWidth = width
            ..color = ink,
        );
      }
    }
    if (!together) {
      _figure(
        t < calls ? 'chibi-an-default-heart-hands-1' : 'chibi-an-tincan',
        an,
        h,
        boop: _seg(t, calls, calls + .3) + _seg(t, whisper, whisper + .3),
        lean: t < calls ? 0 : sin(life * 1.9) * .014,
      );
      _figure(
        t < calls ? 'chibi-minh-heart-1' : 'chibi-minh-tincan',
        minh,
        h,
        boop: _seg(t, calls, calls + .3) + _seg(t, whisper + .3, whisper + .6),
        seed: 1,
        lean: t < calls ? 0 : sin(life * 1.6 + 1) * .014,
      );
      _burst(mouth, calls, t, count: 8, radius: 54, size: 16);
      _burst(ear, calls, t, count: 8, radius: 54, size: 16);
    }

    // The question stays readable: whatever flies or falls goes behind it.
    void question() {
      _questionPaper(_questionCard, grow: _back(t, asks + .25, asks + .7));
      _bubbleAt(t, asks);
    }

    if (!together) question();
    _burst(_bubble, asks, t, count: 12, radius: 110);

    // Each whispers an answer: sealed, along the string, opened together.
    if (t > whisper && !together) {
      final run = _inOut(t, whisper, whisper + .75);
      final lift = _back(t, whisper + .75, whisper + 1.15);
      final open = _seg(t, opens, opens + .4);
      final meet = Curves.easeInCubic.transform(_seg(t, opens + .5, meets));
      for (final side in const [-1.0, 1.0]) {
        final u = side < 0 ? run * .36 : 1 - run * .36;
        final wait = t < opens
            ? sin((t - whisper) * 9) * .05 * _seg(t, opens - .4, opens)
            : 0.0;
        final up = Offset(
          side * (56 - 26 * meet),
          _tight ? _feet - h * .32 : _feet - h * .92,
        );
        final at = Offset.lerp(thread(u), up, lift)!;
        _c.save();
        _c.translate(at.dx, at.dy + sin(life * 2 + side) * 2);
        _c.rotate(side * .07 * (1 - meet) + wait);
        final size = .42 + .5 * lift;
        _c.scale(
          size *
              (open < .5 ? _seg(t, whisper, whisper + .2) : 1) *
              max(.02, (1 - 2 * open).abs()),
          size,
        );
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
    }
    // The same answer: it is there at once, one cup for two.
    if (together) {
      _boba(t - meets - .14);
    }
    _cloudlets(Offset(0, _feet - h * .5), t, meets - .02, h * 1.1);
    _burst(
      Offset(0, _feet - h - 10),
      meets,
      t,
      count: 20,
      radius: 150,
      length: filmSeconds[1] - meets,
      size: 34,
      of: const ['bubbletea', 'heart', 'strawberry', 'star', 'cherry'],
    );
    if (together) {
      for (var i = 0; i < 14; i++) {
        final fall = (t - meets - _hash(i, 61) * .4) / .9;
        if (fall <= 0 || fall >= 1) continue;
        _sticker(
          const ['bubbletea', 'cherry', 'cupcake', 'strawberry'][i % 4],
          Offset(
            (_hash(i, 63) - .5) * _w,
            _head - 40 + (_h + 90) * fall * fall,
          ),
          26 + 14 * _hash(i, 65),
          turn: (fall * 3 + i) * (i.isEven ? 1 : -1),
        );
      }
      question();
    }

    if (!heart || t >= asks) return;
    // Off the phone, into her can, along the string, up to the question.
    Offset path(double at) {
      if (at < .95) {
        return _spline([
          _farHeart,
          Offset(_w * .1, _farHeart.dy - 50),
          Offset(minh * .7, ear.dy - 70),
          ear,
        ], _inOut(at, 0, .95));
      }
      if (at < tied) return thread(1 - _inOut(at, .95, tied));
      return Offset.lerp(mouth, _bubble, _inOut(at, tied, asks))!;
    }

    _trail(path, 0, tied, t);
    _heart(path(t), 46 - 16 * _seg(t, .5, .95), turn: sin(t * 7) * .16);
  }

  void _boba(double t) {
    final sip = [1, 1, 2, 3][(life * 1.2).floor() % 4];
    _figure(
      'duo/duo-boba-$sip',
      0,
      _low * 1.06,
      grow: .94 + .06 * _back(t, 0, .4),
      feet: .985,
    );
  }

  // ---- 3: the question folds into a plane --------------------------------

  double get _planeSize => min(min(-_head * .6, 310.0), _w * .78);
  Offset get _planeAt => Offset(_planeSize * .04, _head + 8 + _planeSize * .47);

  /// Where the string that trails behind the plane runs, 0 at its tail.
  Offset _tail(double u) {
    final s = _planeSize, p = _planeAt;
    final low = (p.dy + s * .42 + -18) * .5 - 26;
    return _spline([
          p + Offset(-s * .40, s * .24),
          Offset(-_w * .47, p.dy + s * .42),
          Offset(-_w * .36, low - 6),
          Offset(-_w * .02, low + 6),
          Offset(_w * .3, low - 8),
          Offset(_w * .62, low + 4),
        ], u) +
        Offset(0, sin(life * 2.2 - u * 7) * 4);
  }

  double get _flag => ((-_tail(.55).dy - 10) * .82)
      .clamp(44.0, min(112.0, _w * .27))
      .toDouble();

  static const _picks = 3.55;

  /// What hangs on the string: an idea, the calendar, an idea.
  static const _flags = [(.42, 1.55), (.61, 1.8), (.80, 2.05)];

  Offset get _calendarAt => _tail(_flags[1].$1) + Offset(0, _flag * .56);

  void _flyWorld(double t) {
    final go = _inOut(t, .35, 2.2);
    final cam = 1500 * _out(t, .4, filmSeconds[2]);
    _paintSky(_Sky.lerp(_skies[1], _goldSky, go));
    _rainbow(Offset(-cam * .4, _head * .62 + go * 60), 290, 1);
    _firstSun(gone: go);
    final cloud = Color.lerp(_skies[1].cloud, _goldSky.cloud, go)!;
    _clouds(cam, cloud, const [
      (.05, .06, 'cloud-2', 34.0, .25),
      (.42, .30, 'cloud-6', 44.0, .3),
      (.20, .56, 'cloud-5', 60.0, .5),
      (.58, .01, 'cloud-1', 74.0, .6),
      (.86, .74, 'cloud-8', 78.0, .8),
      (.36, .92, 'cloud-3', 92.0, 1.0),
      (.70, 1.06, 'cloud-9', 110.0, 1.2),
    ]);
    if (go < 1) {
      _c.save();
      _c.translate(0, go * 260);
      _hills(
        cam * .2 + 150,
        170,
        10,
        Color.lerp(_skies[1].far, _goldSky.far, go)!,
      );
      final near = Color.lerp(_skies[1].near, _goldSky.near, go)!;
      _hills(cam * .4, 176, 66, near);
      _garden(cam * .4, near);
      _c.restore();
    }
    _petals(cam * .6);
  }

  void _fly(double t, {bool heart = true, double into = 0}) {
    const folds = .55;
    final h = _low, s = _planeSize;
    final chest = Offset(0, _feet - h * .55);
    if (t < folds + .1) {
      // The card floats down to them, folding as it falls.
      if (t < folds) _boba(9);
      final x = Curves.easeIn.transform(_seg(t, .05, folds));
      final card = _questionCard;
      _bubbleAt(9, 0);
      _questionPaper(
        card.shift(Offset.lerp(Offset.zero, chest - card.topCenter, x)!),
        grow: 1 - .72 * x,
        turn: sin(x * pi * 2) * .3 + x * -.5,
      );
    } else if (t < 1.1) {
      final x = _seg(t, folds, 1.0);
      _img('icons/icon-question', _bubble, 112 * (1 - x), alpha: 1 - x);
    }

    // The lens takes everything in at the end ([into] 0 to 1).
    final lens = Offset(0, _head + 92);
    final pull = Curves.easeInCubic.transform(into);

    final fly = _back(t, folds + .05, folds + 1.35);
    if (t > folds) {
      // The string and what hangs from it.
      final out = _out(t, 1.0, 2.0);
      if (out > 0 && into < 1) {
        final string = Path();
        for (var i = 0; i <= 44; i++) {
          final p = Offset.lerp(_tail(out * i / 44), lens, pull)!;
          i == 0 ? string.moveTo(p.dx, p.dy) : string.lineTo(p.dx, p.dy);
        }
        for (final (width, ink) in const [
          (4.6, KeoBong.line),
          (2.0, Color(0xfffff3d6)),
        ]) {
          _c.drawPath(
            string,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeCap = StrokeCap.round
              ..strokeWidth = width
              ..color = ink,
          );
        }
      }
      for (final (i, (u, from)) in _flags.indexed) {
        final x = _back(t, from, from + .7);
        if (t < from) continue;
        final p = _tail(1.25 + (u - 1.25) * x);
        final swing = sin(life * 2.1 - u * 7) * .07 + (1 - x) * .5;
        final size = _flag;
        _c.save();
        final at = Offset.lerp(p, lens, pull)!;
        _c.translate(at.dx, at.dy);
        _c.rotate(swing + pull * 4);
        _c.scale(1 - pull);
        if (i == 1) {
          final hit = sin(_seg(t, _picks, _picks + .3) * pi);
          _img(
            'parts/calendar-base',
            Offset(0, size * .56),
            size * 1.24,
            sx: 1 + hit * .08,
            sy: 1 - hit * .1,
          );
          if (t >= _picks) {
            final slap = Curves.easeInCubic.transform(
              _seg(t, _picks - .02, _picks + .16),
            );
            _img(
              'parts/calendar-part',
              Offset(0, size * .56),
              size * 1.24 * (1.5 - .5 * slap),
              alpha: slap,
            );
          }
        } else {
          _print(
            i,
            Offset(0, size * .56),
            size * .88,
            0,
            1,
            i == 0 ? 'dance' : 'umbrella',
          );
        }
        // A peg holds it.
        _sticker('heart', const Offset(0, -1), 15);
        _c.restore();
      }

      // Up they go: a dip to the left, then into the wind.
      final way = _spline([
        chest,
        Offset(-_w * .16, _feet - h * .9),
        Offset(-_w * .1, _planeAt.dy + s * .24),
        _planeAt,
      ], _inOut(t, folds, folds + 1.35));
      final bob = Offset(sin(life * .9) * 5, sin(life * 1.6) * 7);
      final at = into == 0
          ? way + bob * _seg(t, 1.6, 2.4)
          : _spline([
              way + bob,
              way + Offset(_w * .16, s * .3),
              lens + Offset(_w * .3, 120),
              lens,
            ], Curves.easeIn.transform(into));
      final scale = (.22 + .78 * fly) * (1 - .94 * pull);
      _glow(at, s * .62 * scale, Colors.white, .45);
      _img(
        'duo/duo-plane',
        at,
        s,
        sx: scale,
        sy: scale * (1 + .012 * sin(life * 2.4)),
        turn:
            (1 - fly) * -.35 +
            sin(life * 1.3) * .025 +
            sin(_seg(t, 1.6, 2.6) * pi) * -.1 +
            pull * 5,
      );
      _cloudlets(chest, t, folds - .12, h * 1.15);
      _burst(chest, folds, t, count: 14, radius: 130);
    }
    _burst(_calendarAt, _picks + .1, t, count: 18, radius: _flag * 1.3);

    if (!heart) return;
    final nose = _planeAt + Offset(s * .43, -s * .06);
    if (t < _picks) {
      // It leads the way, then hops down on the day they chose.
      final x = _inOut(t, 2.75, _picks);
      final ahead = Offset.lerp(
        _bubble,
        Offset(min(nose.dx, _w / 2 - 24), nose.dy + sin(life * 2) * 6),
        _inOut(t, folds, folds + 1.1),
      )!;
      final at = Offset.lerp(ahead, _calendarAt, x)!;
      _heart(
        at - Offset(0, sin(x * pi) * 60),
        40 + 22 * sin(x * pi) - 8 * x,
        turn: sin(t * 6) * .16,
        alpha: _seg(t, folds - .1, folds + .15),
      );
    }
  }

  // ---- 4: into the lens, onto the strip ----------------------------------

  static const _backs = [
    Color(0xffffd34f),
    Color(0xff6fd6ef),
    Color(0xffff8fb4),
    Color(0xffb79bff),
    Color(0xff8be0a4),
  ];

  /// The first flash takes them in, two more turn the picture, and with the
  /// last one the picture is only a photo.
  static const _flashes = [.85, 1.7, 2.55, 3.4];
  static const _backOut = 3.45, _hangs = 4.4, _sealed = 5.75;

  double get _boothScale => ((-_head - 162) / 310).clamp(.6, 1.2).toDouble();

  void _photo(
    int i,
    Rect rect, [
    String? duo,
    double punch = 1,
    VoidCallback? behind,
  ]) {
    _c.save();
    _c.clipRRect(
      RRect.fromRectAndRadius(rect, Radius.circular(rect.width > 200 ? 0 : 6)),
    );
    _c.drawRect(rect, Paint()..color = _backs[i % _backs.length]);
    _glow(rect.center, rect.width * .7, Colors.white, .5);
    behind?.call();
    final k = 'duo/duo-${duo ?? filmPhotos[i % filmPhotos.length]}-1';
    final h = min(rect.height * 1.45, rect.width * 1.25);
    _img(
      k,
      Offset(rect.center.dx, rect.bottom - min(h * .92, rect.height * .95)),
      h,
      anchor: const Offset(.5, 0),
      sx: punch,
      sy: punch,
    );
    _c.restore();
  }

  void _print(
    int i,
    Offset at,
    double size,
    double turn,
    double grow, [
    String? duo,
  ]) {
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
      duo,
    );
    _c.restore();
  }

  void _booth(double t, {bool heart = true}) {
    final k = _boothScale;
    final camera = Offset(0, _head + 92);
    if (t < _flashes[0]) {
      _flyWorld(filmSeconds[2]);
      _fly(filmSeconds[2], heart: false, into: _seg(t, .05, .82));
      _cameraAt(
        camera - Offset(0, 240 * (1 - _back(t, 0, .5))),
        k,
        sin(_seg(t, .7, .85) * pi),
      );
      _white(t);
      return;
    }
    if (t >= _backOut) {
      _outdoors(2, 2);
      _strip(t, heart: heart);
    }
    // The picture they stand in: first it is everything.
    final out = _inOut(t, _backOut, _hangs);
    if (out < 1) {
      final shot = min(2, _flashes.where((f) => t >= f).length - 1);
      final since = t - _flashes[shot];
      final cell = _cell(2).shift(Offset.zero);
      final slot = camera + Offset(0, 40 * k);
      final to = Rect.fromLTWH(
        slot.dx + cell.left * k,
        slot.dy + cell.top * k,
        cell.width * k,
        cell.height * k,
      );
      final rect = Rect.lerp(_all, to, out)!;
      final turn = sin(out * pi) * -.12;
      _c.save();
      _c.translate(rect.center.dx, rect.center.dy);
      _c.rotate(turn);
      _c.translate(-rect.center.dx, -rect.center.dy);
      if (out > 0) _paper(rect.inflate(8 * k), 8, line: 2, shade: .3);
      _photo(
        shot,
        rect,
        null,
        1 +
            .07 * (1 - Curves.easeOutCubic.transform(_seg(since, 0, .5))) +
            .006 * sin(life * 1.8) * (1 - out),
        () {
          // Paper hearts and stars of the booth fly past behind them.
          for (var i = 0; i < 18 && out < 1; i++) {
            final x = (since * .5 + _hash(i, 101 + shot)) % 1;
            _sticker(
              const ['heart', 'star', 'blossom', 'bow', 'daisy'][(i + shot) %
                  5],
              Offset(
                (_hash(i, 103 + shot) - .5) * _w,
                _head - 40 + (_h + 80) * x,
              ),
              20 + 22 * _hash(i, 105),
              turn: (x * 3 + i) * (i.isEven ? 1 : -1),
              alpha: 1 - out,
            );
          }
        },
      );
      _c.restore();
    }
    _white(t);
  }

  void _white(double t) {
    for (final f in _flashes) {
      final x = t < f ? _seg(t, f - .1, f) : 1 - _seg(t, f, f + .36);
      if (x <= 0) continue;
      _c.drawRect(
        _all,
        Paint()..color = Colors.white.withValues(alpha: x * .96),
      );
    }
  }

  void _cameraAt(Offset at, double k, double press) {
    if (k <= 0) return;
    _img(
      'icons/icon-camera',
      at,
      132 * k,
      sx: 1 + press * .1,
      sy: 1 - press * .12,
      turn: sin(life * 1.1) * .02,
    );
  }

  static const _cellTall = 84.0, _cellGap = 8.0, _stripWide = 104.0;
  static const _stripTall = _cellTall * 3 + _cellGap * 4 + 26;

  /// The first photo taken comes out first, so it is the lowest.
  Rect _cell(int i) => Rect.fromLTWH(
    -_stripWide / 2 + _cellGap,
    _cellGap + (2 - i) * (_cellTall + _cellGap),
    _stripWide - _cellGap * 2,
    _cellTall,
  );

  void _strip(double t, {bool heart = true}) {
    final k = _boothScale, h = _tall * .98;
    final side = min(_w / 2 - h * .3, 176.0);
    final camera = Offset(0, _head + 92);
    _figure(
      'chibi-an-default-heart-hands-${life % 3.4 < .3 ? 2 : 1}',
      -side,
      h,
      boop: _seg(t, _sealed, _sealed + .3),
    );
    _figure(
      t < _sealed
          ? 'chibi-minh-default-wave-1'
          : 'chibi-minh-default-heart-hands-1',
      side,
      h,
      boop: _seg(t, _sealed, _sealed + .3),
      seed: 1,
    );
    final free = _seg(t, _hangs, _hangs + 2);
    final swing =
        sin(free * 12) * .1 * pow(1 - free, 1.6) + sin(life * .9) * .012;
    final slot = camera + Offset(0, 40 * k);
    _c.save();
    _c.translate(slot.dx, slot.dy);
    _c.rotate(t < _hangs ? 0 : swing.toDouble());
    _c.scale(k);
    _paper(
      const Rect.fromLTWH(-_stripWide / 2, 0, _stripWide, _stripTall),
      8,
      shade: .3,
    );
    for (var i = 0; i < 3; i++) {
      if (i < 2 || t >= _hangs) _photo(i, _cell(i));
    }
    // Stickers are slapped on, one after another.
    const slaps = [
      ('bow', Offset(-46, 22), 40.0, -.3, 4.5),
      ('strawberry', Offset(48, 92), 36.0, .3, 4.68),
      ('star', Offset(-50, 142), 34.0, -.2, 4.86),
      ('daisy', Offset(50, 194), 36.0, .2, 5.04),
      ('cherry', Offset(-46, 246), 36.0, -.1, 5.22),
    ];
    for (final (name, at, size, lean, from) in slaps) {
      final x = _seg(t, from, from + .26);
      if (x == 0) continue;
      _sticker(
        name,
        at,
        size * (1 + 1.1 * (1 - Curves.easeInCubic.transform(x))),
        turn: lean + (1 - x) * .8,
        alpha: min(1, x * 3),
      );
    }
    const lock = Offset(0, _cellTall * 3 + _cellGap * 4 + 4);
    if (t >= _sealed) _heart(lock, 46, turn: -.08);
    _c.restore();
    _cameraAt(camera, k, 0);
    final end = slot + lock * k;
    _burst(
      end,
      _sealed,
      t,
      count: 16,
      radius: 120,
      length: filmSeconds[3] - _sealed,
    );
    if (heart && t < _sealed) {
      final from = camera + Offset(30 * k, -62 * k);
      Offset path(double at) => _spline([
        from,
        Offset(150, camera.dy - 10),
        Offset(168, camera.dy + 170),
        Offset(84, end.dy + 10),
        Offset(-60, end.dy - 70),
        end,
      ], _inOut(at, _hangs - .1, _sealed));
      _trail(path, _hangs, _sealed, t);
      _heart(path(t), 32 + 44 * sin(_seg(t, 5.2, _sealed) * pi));
    }
  }

  // ---- 5: the strip hangs on their wall ----------------------------------

  double get _roomScale => max(_h / 900, _w / 1200);
  Offset _place(double x, double y) =>
      Offset((x - 600) * _roomScale, (y - 900) * _roomScale);

  static const _frames = [
    Rect.fromLTWH(455, 91, 166, 70),
    Rect.fromLTWH(457, 228, 61, 90),
    Rect.fromLTWH(599, 235, 194, 78),
    Rect.fromLTWH(707, 78, 81, 81),
    Rect.fromLTWH(881, 106, 137, 192),
  ];

  Rect _frame(int i) => Rect.fromPoints(
    _place(_frames[i].left, _frames[i].top),
    _place(_frames[i].right, _frames[i].bottom),
  );

  /// The page before, as a picture filling [rect]; [whole] still shows all of
  /// it, past the edges of [rect].
  void _before(int before, Rect rect, {double whole = 0, double round = 0}) {
    final image = _still(before);
    final k = max(rect.width / _w, rect.height / _h);
    final all = Rect.fromCenter(
      center: rect.center,
      width: _w * k,
      height: _h * k,
    );
    _c.save();
    _c.clipRRect(
      RRect.fromRectAndRadius(
        Rect.lerp(rect, all, whole)!,
        Radius.circular(round),
      ),
    );
    _c.drawImageRect(
      image,
      Offset.zero & Size(image.width.toDouble(), image.height.toDouble()),
      all,
      Paint()..filterQuality = FilterQuality.medium,
    );
    _c.restore();
  }

  void _room(double t) {
    const wide = 1.5;
    final e = _inOut(t, 0, wide);
    if (e >= 1) return _inside(t);
    // The camera steps back from the frame the strip hangs in.
    final frame = _frame(1);
    final k = max(frame.width / _w, frame.height / _h);
    final zoom = exp(-log(k) * (1 - e));
    final from = 1 / k;
    final fixed = (frame.center * from - Offset(0, -_h / 2)) / (from - 1);
    _c.save();
    _c.translate(fixed.dx, fixed.dy);
    _c.scale(zoom);
    _c.translate(-fixed.dx, -fixed.dy);
    _inside(t, whole: 1 - _seg(e, 0, .5));
    _c.restore();
  }

  /// When each outfit of [filmOutfits] arrives.
  static const _changes = [2.15, 2.75, 3.35, 3.95, 4.55];
  static const _steals = 5.45;

  double get _roomTall => (_h * .47).clamp(150.0, 300.0).toDouble();
  double get _roomFloor => _place(0, 800).dy;
  double get _roomApart => min(_roomTall * .34, _w * .22);
  double get _catTall => _roomTall * .5;
  Offset get _catSeat => Offset(
    min(_w * .36, _roomApart + _roomTall * .5),
    min(_roomFloor + 26, -46),
  );

  /// Where the cat stops, proud of its catch.
  Offset get _catEnd => Offset(_roomApart * .62, -16);

  void _inside(double t, {double whole = 0, bool cast = true}) {
    _img(
      'room/room',
      Offset.zero,
      900 * _roomScale,
      anchor: const Offset(.5, 1),
    );
    _before(3, _frame(1), whole: whole);
    // More of their photos hang beside it.
    for (final i in const [0, 2, 3, 4]) {
      _photo(i, _frame(i));
    }
    if (!cast) return;

    final h = _roomTall, y = _roomFloor, apart = _roomApart;
    final centre = Offset(0, y - h * .45);
    final n = _changes.where((c) => t >= c).length;

    // The heart circles them, behind and in front, and every pass dresses
    // them anew.
    const start = 1.55, end = 4.95;
    final cat = _catSeat;
    Offset orbit(double at) {
      final a = (at - start) / .6 * 2 * pi - pi / 2;
      final settle = _seg(at, start, start + .5);
      return centre +
          Offset(
            cos(a) * (apart + h * .38) * settle,
            sin(a) * h * .15 - h * .2 + h * .34 * ((at * .8) % 1.6 - .8).abs(),
          );
    }

    Offset path(double at) => at < end
        ? orbit(at)
        : _spline([
            orbit(end),
            Offset(cat.dx - 40, cat.dy - h * .8),
            cat - Offset(_catTall * .3, _catTall * .62),
          ], _inOut(at, end, _steals));

    final behind = t < end && sin((t - start) / .6 * 2 * pi - pi / 2) < 0;
    void comet() {
      if (t < 1.1 || t >= _steals) return;
      _trail(path, start, _steals, t);
      _heart(
        t < start
            ? Offset.lerp(_frame(1).center, orbit(start), _out(t, 1.1, start))!
            : path(t),
        t < start ? 44.0 * _back(t, 1.1, start) : 40.0,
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
      final x = _seg(t, _changes[c] - .16, _changes[c] + .4);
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
      for (final side in [-apart, apart]) {
        _burst(
          Offset(side, y - h * .4),
          _changes[c],
          t,
          count: 9,
          radius: 92,
          length: .6,
        );
      }
    }

    // The cat pads in, watches, and makes off with the heart.
    final size = _catTall;
    const comes = 2.0, sits = 4.4;
    if (t > comes && t < _steals) {
      final walk = _seg(t, comes, sits);
      final reach = sin(_seg(t, _steals - .3, _steals) * pi / 2);
      _img(
        walk < 1
            ? 'pet/pet-walk-${(t * 9).floor() % 6}'
            : t < _steals - .25
            ? 'pet/pet-sit-${(life + 1) % 3.7 < .16 ? 1 : 0}'
            : 'pet/pet-happy-0',
        Offset(
          ui.lerpDouble(_w / 2 + size, cat.dx, walk)!,
          cat.dy - reach * size * .16,
        ),
        size,
        anchor: const Offset(.5, .975),
      );
    } else if (t >= _steals) {
      _thief(
        Offset.lerp(cat, _catEnd, _inOut(t, _steals + .1, 6.2))!,
        t < 6.2 ? sin((t - _steals) * 13).abs() * 7 : 0,
      );
    }
    _burst(
      cat - Offset(size * .3, size * .62),
      _steals,
      t,
      count: 12,
      radius: 80,
    );
    if (!behind) comet();
  }

  void _thief(Offset at, double hop, {double grow = 1, double turn = 0}) {
    final beat = sin(life * 3);
    _img(
      'pet/pet-heart',
      at - Offset(0, hop),
      _catTall * 1.12,
      anchor: const Offset(.5, .975),
      sx: grow,
      sy: grow * (1 + .012 * beat),
      turn: turn + .015 * beat,
    );
  }

  // ---- 6: the cat is the present -----------------------------------------

  static const _shut = 1.1, _bursts = 2.1;
  double get _boxTall => min(_roomTall * .78, 190.0);
  Offset get _boxAt => const Offset(0, -12);

  void _box(double t) {
    final h = _roomTall, y = _roomFloor, apart = _roomApart, size = _boxTall;
    final open = t >= _bursts;
    _inside(filmSeconds[4], cast: false);
    // The light goes to the box.
    _c.drawRect(
      _all,
      Paint()
        ..color = const Color(0xff3a1c5e).withValues(
          alpha: .34 * _inOut(t, .7, 1.4) * (1 - .62 * _seg(t, _bursts, 2.5)),
        ),
    );
    _glow(
      _boxAt - Offset(0, size * .7),
      size * (1.3 + .9 * _out(t, _bursts, _bursts + .5)),
      const Color(0xfffff3b0),
      .85 * _seg(t, _shut, _bursts),
    );
    final last = filmOutfits.last;
    final lean = sin(_seg(t, _shut, _bursts) * pi) * .05;
    _figure(
      t < _bursts + .28 ? 'chibi-an-$last-stand-1' : 'chibi-an-teddy',
      -apart * (1 + .24 * _inOut(t, .3, 1)),
      h,
      y: y,
      lean: lean + (t > _bursts + .5 ? sin(life * 1.7) * .02 : 0),
      boop: _seg(t, _bursts, _bursts + .3) + _seg(t, 2.7, 3),
    );
    _figure(
      t < _bursts + .4 ? 'chibi-minh-$last-stand-1' : 'chibi-minh-letter',
      apart * (1 + .24 * _inOut(t, .3, 1)),
      h,
      y: y,
      lean: -lean,
      boop: _seg(t, _bursts, _bursts + .3) + _seg(t, 2.9, 3.2),
      seed: 1,
    );
    _cloudlets(Offset(-apart * 1.24, y - h * .4), t, _bursts + .12, h);
    _cloudlets(Offset(apart * 1.24, y - h * .4), t, _bursts + .24, h);

    // Down comes a box; in goes the cat, heart and all.
    final drop = _seg(t, .1, .5);
    final bounce = drop < 1
        ? (1 - Curves.easeIn.transform(drop)) * (_h + size)
        : 0.0;
    final land =
        sin(_seg(t, .5, .75) * pi) + .7 * sin(_seg(t, _shut, _shut + .2) * pi);
    final rattle = t > _shut + .15 && !open
        ? sin(t * 42) * .06 * _seg(t, _shut + .15, _bursts)
        : 0.0;
    void part(String name, {Offset by = Offset.zero, double turn = 0}) => _img(
      'treasure/$name',
      _boxAt + by - Offset(0, bounce),
      size,
      anchor: const Offset(.5, .955),
      turn: turn + rattle,
      sx: 1 + land * .07,
      sy: 1 - land * .1,
    );
    if (!open) {
      final jump = _seg(t, .55, _shut);
      if (jump < 1) {
        final rim = _boxAt - Offset(0, size * .52);
        final at = Offset.lerp(_catEnd, rim, _inOut(jump, 0, 1))!;
        final inside = jump > .72;
        if (inside) {
          _c.save();
          _c.clipRect(Rect.fromLTRB(-_w, -_h, _w, _boxAt.dy - size * .5));
        } else {
          part('gift-base');
        }
        _thief(
          at - Offset(0, sin(jump * pi) * size * .55 - (inside ? 0 : 0)),
          0,
          grow: 1 - .4 * jump,
          turn: sin(jump * pi) * .3,
        );
        if (inside) {
          _c.restore();
          part('gift-base');
        }
      } else {
        part('gift-base');
      }
      if (t > .85) {
        final x = Curves.easeInCubic.transform(_seg(t, .85, _shut));
        part(
          'gift-lid',
          by: Offset(90 * (1 - x), -210 * (1 - x)),
          turn: .9 * (1 - x),
        );
      }
    } else {
      final pop = _elastic(t, _bursts, _bursts + .8);
      _img(
        'pet/pet-box',
        _boxAt,
        size * 1.2,
        anchor: const Offset(.5, .975),
        sx: .8 + .2 * pop,
        sy: (.62 + .38 * pop) * (1 + .012 * sin(life * 2.2)),
        turn: sin(life * 1.4) * .015,
      );
      // The lid is off for good.
      final off = _seg(t, _bursts, _bursts + .9);
      if (off < 1) {
        _img(
          'treasure/gift-lid',
          _boxAt + Offset(150 * off, -size * .3 - 330 * off + 560 * off * off),
          size,
          anchor: const Offset(.5, .6),
          turn: off * 5,
          alpha: 1 - _seg(off, .8, 1),
        );
      }
    }

    // Everything else in it flies up over their heads.
    const more = [
      ('parts/coupon-base', 'parts/coupon-part'),
      ('parts/doodle-base', 'parts/doodle-part'),
      ('icons/icon-voice', ''),
      ('icons/icon-playlist', ''),
    ];
    final roof = _roof + 22, free = y - h - roof;
    final d = min(min(_w * .24, 104.0), max(54.0, free * .7));
    for (var i = 0; i < more.length; i++) {
      final from = _bursts + .3 + i * .28;
      final x = _back(t, from, from + .75);
      if (t < from) continue;
      final u = (i - 1.5) / 1.5;
      final slot = Offset(
        u * min(_w / 2 - d * .56, 250),
        roof + d * .45 + u.abs() * min(d * .5, free * .3),
      );
      final at = Offset.lerp(_boxAt - Offset(0, size * .6), slot, x)!;
      final play = _seg(t, from + .5, from + 1.4);
      _glow(at, d * .9 * x, const Color(0xfffff3b0), .7);
      final (base, part) = more[i];
      final turn = sin(life * 1.3 + i) * .07 + (1 - x) * 3;
      _img(base, at + Offset(0, sin(life * 1.6 + i) * 3), d * x, turn: turn);
      if (part.isNotEmpty) {
        _img(
          part,
          at +
              Offset(0, sin(life * 1.6 + i) * 3) +
              (i == 0
                      ? Offset(.12 * play, .05 * play)
                      : Offset(.05 * sin(play * 18), .04 * sin(play * 11))) *
                  d,
          d * x,
          turn: turn + (i == 0 ? .3 * play : 0),
        );
      } else {
        for (var n = 0; n < 3; n++) {
          final z = (life * .5 + n / 3) % 1;
          if (t < from + .6) break;
          _sticker(
            i == 2 ? 'heart' : 'star',
            at + Offset((n - 1) * d * .3, -d * (.3 + .4 * z)),
            d * .2 * sin(z * pi),
          );
        }
      }
      _burst(slot, from + .5, t, count: 7, radius: 46, length: .6, size: 15);
    }
    _burst(
      _boxAt - Offset(0, size * .6),
      _bursts,
      t,
      count: 26,
      radius: 210,
      length: 1.3,
      size: 32,
    );
    if (t > _bursts) {
      for (var i = 0; i < 18; i++) {
        final x = (t - _bursts - .4 - _hash(i, 61) * .8) / 1.8;
        if (x <= 0 || x >= 1) continue;
        _sticker(
          const ['blossom', 'heart', 'star', 'bow'][i % 4],
          Offset((_hash(i, 63) - .5) * _w, _head - 30 + (_h + 60) * x),
          15 + 12 * _hash(i, 65),
          turn: (x * 4 + i) * (i.isEven ? 1 : -1),
        );
      }
    }
  }

  // ---- 7: all of it hangs in their tree ----------------------------------

  double get _treeTall => min((-_head - 88) * .7, _w * .7 / 723 * 830);
  double get _outline => min(_treeTall * .57, _w * .46);
  Offset get _crown => Offset(0, -88 - _treeTall * .71);

  /// Point [u] (0-1) of a heart outline round the crown, from its notch.
  Offset _round(double u) {
    final a = u * 2 * pi;
    final r = _outline / 16.5;
    return _crown +
        Offset(
          16 * sin(a) * sin(a) * sin(a) * r,
          -(13 * cos(a) - 5 * cos(2 * a) - 2 * cos(3 * a) - cos(4 * a)) * r,
        );
  }

  Offset get _growHeart => _round(0);
  double get _fortTall => min(_low * 1.2, _treeTall * .56);

  void _grow(double t, {bool heart = true}) {
    final tall = _treeTall;
    const reads = .95, plants = 1.5, blooms = 2.2, lights = 3.6, whole = 4.9;
    const root = Offset(0, -84);
    _country(3 * _go, _skies[4]);
    _stars(1);

    // A heart of stars lights up round the crown.
    const points = 22;
    final lit = _inOut(t, lights, whole);
    if (lit > 0) {
      _glow(_crown, _outline * 1.5, const Color(0xffffb7e0), .5 * lit);
      final line = Path();
      for (var i = 0; i <= 80; i++) {
        final u = i / 80;
        if (u > lit) break;
        final p = _round(u);
        i == 0 ? line.moveTo(p.dx, p.dy) : line.lineTo(p.dx, p.dy);
      }
      _c.drawPath(
        line,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5
          ..strokeCap = StrokeCap.round
          ..color = const Color(0xccfff3c4),
      );
    }

    // The tree comes up out of the light of their album.
    final young = t < blooms;
    final sprout = _elastic(t, plants, plants + .7);
    final bloom = _elastic(t, blooms, blooms + .8);
    if (sprout > 0) {
      _img(
        young ? 'film/tree-young' : 'film/tree-big',
        root,
        young ? tall * .62 : tall * (.62 + .38 * bloom),
        anchor: const Offset(.5, .985),
        sx: young ? sprout : 1,
        sy: young ? sprout : 1 + .006 * sin(life * 1.3),
        turn: sin(life * .9) * .008,
      );
    }
    _burst(root - Offset(0, tall * .3), plants, t, count: 14, radius: 100);
    _burst(
      _crown,
      blooms,
      t,
      count: 26,
      radius: tall * .5,
      length: 1.3,
      size: 30,
      of: const ['blossom', 'heart', 'leaf', 'sparkle'],
    );

    final h = _fortTall;
    final album = Offset(0, -26 - h * .42);
    // Their photos rise from the album and hang in it.
    const hangs = [
      (1, Offset(.26, -.62), .1, 2.55, 'umbrella'),
      (4, Offset(0, -.55), .03, 2.8, 'boba'),
    ];
    final print = tall * .24;
    for (final (i, at, lean, from, scene) in hangs) {
      final x = _back(t, from, from + .6);
      if (t < from) continue;
      _print(
        i,
        Offset.lerp(album, root + at * tall, x)!,
        print,
        lean + sin(life * 1.3 + i) * .04 + (1 - x) * 3,
        min(1, .2 + .8 * x),
        scene,
      );
    }
    // The evening just gone is the first of them.
    final far = _inOut(t, 0, 1.35);
    final spot = root + Offset(-.26, -.64) * tall;
    final mine = Rect.fromCenter(
      center: spot - Offset(0, print * .06),
      width: print - 12,
      height: print - 14,
    );
    final all = Rect.fromLTRB(-_w / 2, -_h, _w / 2, 0);
    final rect = Rect.lerp(all, mine, far)!;
    _c.save();
    _c.translate(rect.center.dx, rect.center.dy);
    _c.rotate(
      -.1 * far - sin(far * pi) * .22 + sin(life * 1.3) * .04 * _seg(t, 1.3, 2),
    );
    _c.translate(-rect.center.dx, -rect.center.dy);
    if (far > 0) {
      final edge = ui.lerpDouble(14, 6, far)!;
      _paper(
        Rect.fromLTRB(
          rect.left - edge,
          rect.top - edge,
          rect.right + edge,
          rect.bottom + edge + print * .14 * (1 + 2 * (1 - far)),
        ),
        6,
        line: 2,
        shade: .3,
      );
    }
    _before(5, rect);
    _c.restore();

    for (var i = 0; i < points; i++) {
      final u = i / points;
      final on = _back(
        t,
        lights + (whole - lights) * u,
        lights + (whole - lights) * u + .35,
      );
      if (lit < u || on <= 0) continue;
      _sticker(
        i.isEven ? 'star' : 'sparkle',
        _round(u),
        (i.isEven ? 21 : 15) * on * (.85 + .15 * sin(life * 2.4 + i)),
        turn: i * .4,
      );
    }

    // They read under a blanket; the pages light them.
    if (t > reads) {
      final up = _elastic(t, reads, reads + .8);
      _glow(
        Offset(0, -26 - h * .5),
        h * (.95 + .04 * sin(life * 2.6)),
        const Color(0xffffe9a8),
        .75 * min(1, up),
      );
      _figure(
        'duo/duo-fort',
        0,
        h,
        y: -20,
        feet: .985,
        grow: .7 + .3 * up,
        boop: _seg(t, blooms, blooms + .3),
      );
      _cloudlets(Offset(0, -26 - h * .4), t, reads - .1, h);
      // Light climbs from the pages.
      for (var i = 0; i < 7; i++) {
        final x = (life * .34 + i / 7) % 1;
        _sticker(
          i.isEven ? 'sparkle' : 'heart',
          album + Offset(sin(i * 2.4 + x * 4) * h * .26, -x * h * .8),
          13 * sin(x * pi) * min(1, up),
          turn: x * 2,
        );
      }
    }

    if (!heart) return;
    if (t < lights) {
      if (t < 1.5) return;
      Offset path(double at) => _spline([
        album,
        Offset(_w * .3, -tall * .35),
        Offset(-_w * .32, -tall * .5),
        Offset(_w * .2, -tall * .95),
        _growHeart,
      ], _inOut(at, 1.5, lights));
      _trail(path, 1.5, lights, t);
      _heart(path(t), 44 * _out(t, 1.5, 1.9), turn: sin(t * 6) * .16);
    } else {
      Offset path(double at) => _round(_inOut(at, lights, whole));
      if (t < whole) _trail(path, lights, whole, t);
      _heart(path(t), 46);
    }
    _burst(
      _growHeart,
      whole,
      t,
      count: 18,
      radius: 110,
      length: filmSeconds[6] - whole,
    );
  }

  // ---- 8: and they hold it in their hands --------------------------------

  double get _globeTall => min(min(-_head + 2, _w * 1.14), 540.0);

  /// The middle of the glass, and its radius.
  Offset get _glass => Offset(-_globeTall * .0055, -8 - _globeTall * .3435);
  double get _glassRadius => _globeTall * .2285;

  void _globe(double t) {
    final g = _globeTall, r = _glassRadius, to = _glass;
    const back = 1.7, lands = 2.35;
    _country(0, _roseSky);
    final e = _inOut(t, 0, back);
    final wide = sqrt(_w * _w + _h * _h) / 2 + 4;
    final from = wide / r;
    final zoom = exp(log(from) * (1 - e));
    final fixed = (to * from - Offset(0, -_h / 2)) / (from - 1);
    _glow(to, r * 2.1, const Color(0xfffff4c9), .8 * e);
    _c.save();
    _c.translate(fixed.dx, fixed.dy);
    _c.scale(zoom);
    _c.translate(-fixed.dx, -fixed.dy);
    // Their night, all of it, fits inside the glass.
    _c.save();
    _c.clipPath(Path()..addOval(Rect.fromCircle(center: to, radius: r + 1)));
    final night = _still(6);
    // It stands still while the glass closes round it, then goes with it.
    final fits = 2 * r / min(_w, _h);
    final k = min(1 / zoom, fits);
    final screen = fixed + (Offset(0, -_h / 2) - fixed) / zoom;
    final rest = to + Offset(0, (18 + .94 * r / fits - _h / 2) * fits);
    final middle = Offset.lerp(screen, rest, _inOut(e, .45, 1))!;
    _c.drawRect(
      Rect.fromCircle(center: to, radius: r + 2),
      Paint()
        ..shader = ui.Gradient.linear(
          to - Offset(0, r),
          to + Offset(0, r),
          [_skies[4].top, _skies[4].mid, _skies[4].far],
          const [0, .6, 1],
        ),
    );
    _c.drawImageRect(
      night,
      Offset.zero & Size(night.width.toDouble(), night.height.toDouble()),
      Rect.fromCenter(center: middle, width: _w * k, height: _h * k),
      Paint()..filterQuality = FilterQuality.medium,
    );
    // It snows petals in there.
    for (var i = 0; i < 12; i++) {
      final x = (life * (.1 + .05 * _hash(i, 41)) + _hash(i, 43)) % 1;
      _sticker(
        i.isEven ? 'blossom' : 'heart',
        to +
            Offset(
              (_hash(i, 45) - .5) * r * 1.7 + sin(life + i) * 6,
              -r + 2 * r * x,
            ),
        r * (.07 + .05 * _hash(i, 47)) * e,
        turn: life + i,
      );
    }
    _c.restore();
    final land = sin(_seg(t, lands, lands + .35) * pi);
    _img(
      'duo/duo-globe',
      const Offset(0, -8),
      g,
      anchor: const Offset(.5, .99),
      sx: 1 + land * .02,
      sy: 1 - land * .02,
    );
    _c.restore();

    // The heart comes home.
    final home = Offset(-g * .004, -8 - g * .083);
    if (t > .5) {
      Offset path(double at) => _spline([
        to - Offset(0, r * .4),
        Offset(_w * .34, to.dy - r * .3),
        Offset(_w * .1, _head + 24),
        Offset(-_w * .38, to.dy - r * .2),
        Offset(-_w * .22, home.dy + 6),
        home,
      ], _inOut(at, .7, lands));
      _trail(path, .8, lands, t);
      final x = _seg(t, 1.9, lands);
      _heart(
        path(t),
        ui.lerpDouble(44, g * .1, x)! *
            (1 + .4 * sin(x * pi)) *
            _out(t, .5, .9),
        turn: (1 - _seg(t, 0, lands)) * sin(t * 6) * .3,
      );
    }
    _burst(home, lands, t, count: 26, radius: g * .6, length: 1.5, size: 30);
    // Hearts keep rising round them.
    if (t > lands + .2) {
      for (var i = 0; i < 6; i++) {
        final x = (life * .16 + i / 6) % 1;
        final side = i.isEven ? 1 : -1;
        _sticker(
          'heart',
          Offset(
            side * (min(_w * .4, g * .46) + sin(x * 5 + i) * 10),
            -40 - x * (-_head - 40),
          ),
          17 * sin(x * pi),
        );
      }
    }
  }
}

/// Where the glass of the last page is in a picture of [size] whose free part
/// starts at [top]: its middle and its radius, in pixels.
(Offset, double) filmGlass(Size size, double top) {
  final s = min(size.width / 390, size.height / 470);
  final g = min(min((size.height - top) / s + 2, size.width / s * 1.14), 540.0);
  return (
    Offset(size.width / 2 - g * .0055 * s, size.height - (8 + g * .3435) * s),
    g * .2285 * s,
  );
}
