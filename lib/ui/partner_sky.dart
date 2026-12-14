import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:timezone/timezone.dart' as tz;

import '../core/calendar.dart' show initializeCalendarZones;
import '../core/cloud_distance.dart' show SharedDistanceSample;
import 'keobong.dart';

/// Preference: show the weather where your partner is. Off by default:
/// it sends their rough shared location (0.1°, about 10 km) to Open-Meteo.
const partnerWeatherSetting = 'partnerWeather';

/// Weather drawn over a chibi.
enum SkyWeather { clear, cloudy, rain, snow, storm, fog }

SkyWeather skyFromCode(int code) => switch (code) {
  0 || 1 => SkyWeather.clear,
  2 || 3 => SkyWeather.cloudy,
  45 || 48 => SkyWeather.fog,
  >= 51 && <= 67 || >= 80 && <= 82 => SkyWeather.rain,
  >= 71 && <= 77 || 85 || 86 => SkyWeather.snow,
  >= 95 => SkyWeather.storm,
  _ => SkyWeather.cloudy,
};

/// Whether it is night (23:00-06:00) where the partner is, from the time
/// zone they shared with their distance; null when unknown.
bool? partnerNight(SharedDistanceSample? sample, {DateTime? now}) {
  if (sample == null || sample.zone.isEmpty) return null;
  try {
    initializeCalendarZones();
    final local = tz.TZDateTime.from(
      now ?? DateTime.now(),
      tz.getLocation(sample.zone),
    );
    return local.hour >= 23 || local.hour < 6;
  } catch (_) {
    return null;
  }
}

/// Current weather at the partner's rough location, asked at most once an
/// hour per place. Returns null on any failure.
class PartnerWeather {
  static final _cache = <String, (DateTime, SkyWeather)>{};
  static final _pending = <String, Future<SkyWeather?>>{};

  static SkyWeather? cached(SharedDistanceSample sample) =>
      _cache[_key(sample)]?.$2;

  static String _key(SharedDistanceSample s) =>
      '${s.lat.toStringAsFixed(1)},${s.lon.toStringAsFixed(1)}';

  static Future<SkyWeather?> of(SharedDistanceSample sample) {
    final key = _key(sample);
    final hit = _cache[key];
    if (hit != null &&
        DateTime.now().difference(hit.$1) < const Duration(hours: 1)) {
      return Future.value(hit.$2);
    }
    return _pending[key] ??= _fetch(key)
        .whenComplete(() => _pending.remove(key));
  }

  static Future<SkyWeather?> _fetch(String key) async {
    final parts = key.split(',');
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 8)
      ..userAgent = 'Miyori';
    try {
      final uri = Uri.https('api.open-meteo.com', '/v1/forecast', {
        'latitude': parts[0],
        'longitude': parts[1],
        'current': 'weather_code',
      });
      final request = await client.getUrl(uri);
      final response = await request.close().timeout(
        const Duration(seconds: 10),
      );
      if (response.statusCode != 200) return null;
      final body = await response
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(seconds: 10));
      final code = (jsonDecode(body) as Map)['current']?['weather_code'];
      if (code is! num) return null;
      final sky = skyFromCode(code.toInt());
      _cache[key] = (DateTime.now(), sky);
      return sky;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }
}

/// An umbrella with rain, falling snow, a storm or a little sun over a
/// chibi's head, drawn in code.
class WeatherProp extends StatefulWidget {
  const WeatherProp(this.weather, {super.key, this.size = 104});
  final SkyWeather weather;
  final double size;
  @override
  State<WeatherProp> createState() => _WeatherPropState();
}

class _WeatherPropState extends State<WeatherProp>
    with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2200),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (KeoBong.loops && !KeoBong.still(context)) {
      if (!_c.isAnimating) _c.repeat();
    } else {
      _c.stop();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: ExcludeSemantics(
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) => CustomPaint(
          size: Size(widget.size, widget.size),
          painter: _WeatherPainter(widget.weather, _c.value),
        ),
      ),
    ),
  );
}

class _WeatherPainter extends CustomPainter {
  const _WeatherPainter(this.weather, this.t);
  final SkyWeather weather;
  final double t;
  static const _ink = Color(0xff5e3340);

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    switch (weather) {
      case SkyWeather.rain || SkyWeather.storm:
        _umbrella(canvas, w);
        final drop = Paint()
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 2;
        for (var i = 0; i < 9; i++) {
          final x = w * (.05 + .1 * i);
          // Drops fall beside the umbrella, not through it.
          if (x > w * .18 && x < w * .82) continue;
          final p = (t * 1.6 + i * .37) % 1;
          drop.color = const Color(0xff8fc8f0).withValues(alpha: 1 - p * .6);
          canvas.drawLine(
            Offset(x, w * (.05 + .9 * p)),
            Offset(x - 1.5, w * (.05 + .9 * p) + 6),
            drop,
          );
        }
        if (weather == SkyWeather.storm && t > .55 && t < .62) {
          canvas.drawPath(
            Path()
              ..moveTo(w * .9, 0)
              ..lineTo(w * .8, w * .2)
              ..lineTo(w * .88, w * .2)
              ..lineTo(w * .78, w * .42),
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 3
              ..color = const Color(0xffffc93c),
          );
        }
      case SkyWeather.snow:
        final flake = Paint()..color = Colors.white;
        final edge = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = _ink.withValues(alpha: .35);
        for (var i = 0; i < 10; i++) {
          final p = (t + i * .29) % 1;
          final c = Offset(
            w * (.08 + .09 * i) + 5 * sin((t + i) * 2 * pi),
            w * (.0 + .95 * p),
          );
          canvas
            ..drawCircle(c, 2.6, flake)
            ..drawCircle(c, 2.6, edge);
        }
      case SkyWeather.clear:
        final c = Offset(w * .86, w * .1);
        final ray = Paint()
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 2.2
          ..color = const Color(0xffffb84d);
        for (var i = 0; i < 8; i++) {
          final a = i * pi / 4 + t * 2 * pi * .25;
          canvas.drawLine(
            c + Offset(cos(a), sin(a)) * 9,
            c + Offset(cos(a), sin(a)) * 13,
            ray,
          );
        }
        canvas
          ..drawCircle(c, 7, Paint()..color = const Color(0xffffd36b))
          ..drawCircle(
            c,
            7,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.6
              ..color = _ink,
          );
      case SkyWeather.cloudy || SkyWeather.fog:
        final x = w * (.62 + .08 * sin(t * 2 * pi));
        final puff = Paint()
          ..color = Colors.white.withValues(
            alpha: weather == SkyWeather.fog ? .7 : .95,
          );
        final edge = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..color = _ink.withValues(alpha: .6);
        for (final (dx, r) in [(0.0, 7.0), (8.0, 9.0), (17.0, 6.5)]) {
          canvas
            ..drawCircle(Offset(x + dx, w * .1), r, puff)
            ..drawCircle(Offset(x + dx, w * .1), r, edge);
        }
    }
  }

  void _umbrella(Canvas canvas, double w) {
    final top = w * .02;
    final canopy = Path()
      ..moveTo(w * .14, top + w * .26)
      ..quadraticBezierTo(w * .5, top - w * .14, w * .86, top + w * .26)
      ..quadraticBezierTo(w * .77, top + w * .2, w * .68, top + w * .26)
      ..quadraticBezierTo(w * .59, top + w * .2, w * .5, top + w * .26)
      ..quadraticBezierTo(w * .41, top + w * .2, w * .32, top + w * .26)
      ..quadraticBezierTo(w * .23, top + w * .2, w * .14, top + w * .26)
      ..close();
    canvas
      ..drawLine(
        Offset(w * .5, top + w * .05),
        Offset(w * .5, top + w * .42),
        Paint()
          ..strokeWidth = 2.6
          ..color = _ink,
      )
      ..drawPath(canopy, Paint()..color = const Color(0xffff8fb0))
      ..drawPath(
        canopy,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2
          ..strokeJoin = StrokeJoin.round
          ..color = _ink,
      );
  }

  @override
  bool shouldRepaint(_WeatherPainter old) =>
      old.t != t || old.weather != weather;
}
