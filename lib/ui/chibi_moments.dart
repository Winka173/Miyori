import 'dart:math';

import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:material_ui/material_ui.dart';

import '../core/cloud_avatar.dart' show myAvatar, partnerAvatar;
import '../core/domain.dart';
import 'design.dart';
import 'haptics.dart';
import 'strings.dart';

/// Pull down to refresh with the balloons as a progress indicator.
class BalloonRefresh extends StatefulWidget {
  const BalloonRefresh({
    super.key,
    required this.onRefresh,
    required this.child,
  });
  final Future<void> Function() onRefresh;
  final Widget child;
  @override
  State<BalloonRefresh> createState() => _BalloonRefreshState();
}

class _BalloonRefreshState extends State<BalloonRefresh> {
  static const _line = 96.0;
  double _pull = 0;
  bool _busy = false;

  void _set(double pull) {
    final next = pull.clamp(0.0, _line * 1.6);
    if (next == _pull) return;
    if (_pull < _line && next >= _line) MiyoriFeedback.selection(context);
    setState(() => _pull = next);
  }

  bool _onScroll(ScrollNotification n) {
    if (n.depth != 0 || _busy) return false;
    if (n is OverscrollNotification &&
        n.dragDetails != null &&
        n.overscroll < 0) {
      _set(_pull - n.overscroll * .55);
    } else if (n is ScrollUpdateNotification) {
      if (n.metrics.pixels < 0 && n.dragDetails != null) {
        _set(-n.metrics.pixels);
      } else if (_pull > 0 && n.dragDetails != null && n.metrics.pixels > 0) {
        _set(0);
      }
    } else if (n is ScrollEndNotification ||
        (n is UserScrollNotification && n.direction == ScrollDirection.idle)) {
      _release();
    }
    return false;
  }

  Future<void> _release() async {
    if (_pull <= 0 || _busy) return;
    if (_pull < _line) {
      _set(0);
      return;
    }
    setState(() => _busy = true);
    MiyoriFeedback.light(context);
    try {
      await widget.onRefresh();
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _pull = 0;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final still = KeoBong.still(context);
    return Stack(
      children: [
        NotificationListener<ScrollNotification>(
          onNotification: _onScroll,
          child: widget.child,
        ),
        if (_pull > 0 || _busy)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: IgnorePointer(
              child: Semantics(
                liveRegion: _busy,
                label: _busy ? context.miyoriLabel('Syncing') : null,
                child: Opacity(
                  opacity: still || _busy ? 1 : (_pull / _line).clamp(0.0, 1.0),
                  child: Image.asset(
                    'assets/illustrations/keobong/stickers/sticker-balloons.webp',
                    width: 70,
                    height: 70,
                    excludeFromSemantics: true,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Both partners answered.
class AnsweredTogether extends StatelessWidget {
  const AnsweredTogether({super.key});
  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    return ChibiCouple(
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (final partner in [false, true])
            LivelyChibi(
              Chibi.of(
                partner ? partnerAvatar(world) : myAvatar(world),
                partner: partner,
                mood: ChibiMood.happy,
                size: 84,
              ),
            ),
        ],
      ),
    );
  }
}

/// Today's question shows a smile until each person answers.
class AnswerPair extends StatelessWidget {
  const AnswerPair({super.key, required this.mine, required this.partner});
  final bool mine, partner;
  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    Widget side(String name, Json? avatar, bool done, {bool other = false}) =>
        Expanded(
          child: Column(
            children: [
              LivelyChibi(
                Chibi.of(
                  avatar,
                  partner: other,
                  mood: done ? ChibiMood.happy : ChibiMood.smile,
                  size: 76,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w900),
              ),
              LocalizedText(
                done ? 'Answered' : 'Not yet',
                style: TextStyle(
                  fontSize: 12.5,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        );
    return Semantics(
      container: true,
      child: ChibiCouple(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            side(world.myName, myAvatar(world), mine),
            side(world.partnerName, partnerAvatar(world), partner, other: true),
          ],
        ),
      ),
    );
  }
}

/// A small grey cloud that bobs over a sulking chibi's head.
class SulkCloud extends StatelessWidget {
  const SulkCloud({super.key, this.size = 40});
  final double size;
  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: AmbientPulse(
      every: const Duration(milliseconds: 1800),
      length: const Duration(milliseconds: 1800),
      child: ColorFiltered(
        colorFilter: const ColorFilter.mode(
          Color(0xffb4b8c8),
          BlendMode.modulate,
        ),
        child: Image.asset(
          'assets/illustrations/keobong/stickers/sticker-cloud.webp',
          width: size,
          height: size,
        ),
      ),
      builder: (context, t, child) => Transform.translate(
        offset: Offset(0, -3 * sin(pi * t)),
        child: child,
      ),
    ),
  );
}

/// Three little puffs of air out of a sulking chibi's cheek ("hmph"),
/// every couple of seconds.
class Huff extends StatelessWidget {
  const Huff({super.key, required this.toRight});
  final bool toRight;
  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: AmbientPulse(
      every: const Duration(milliseconds: 2600),
      length: const Duration(milliseconds: 900),
      jitter: 600,
      child: const SizedBox(width: 34, height: 18),
      builder: (context, t, child) => CustomPaint(
        size: const Size(34, 18),
        painter: _HuffPainter(t, toRight),
      ),
    ),
  );
}

class _HuffPainter extends CustomPainter {
  const _HuffPainter(this.t, this.toRight);
  final double t;
  final bool toRight;
  @override
  void paint(Canvas canvas, Size size) {
    if (t <= 0 || t >= 1) return;
    final fill = Paint()..color = Colors.white.withValues(alpha: 1 - t);
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..color = const Color(0xff5e3340).withValues(alpha: .6 * (1 - t));
    for (var i = 0; i < 3; i++) {
      final p = (t - i * .12).clamp(0.0, 1.0);
      if (p <= 0) continue;
      final dx = 4 + p * 26;
      final x = toRight ? dx : size.width - dx;
      final y = size.height / 2 + (i - 1) * 5 * p;
      final r = 2.5 + 3 * p;
      canvas
        ..drawCircle(Offset(x, y), r, fill)
        ..drawCircle(Offset(x, y), r, line);
    }
  }

  @override
  bool shouldRepaint(_HuffPainter old) => old.t != t;
}

/// Tết (Lunar New Year) first days, 2027-2030.
const _tet = [(2027, 2, 6), (2028, 1, 26), (2029, 2, 13), (2030, 2, 3)];

/// The accessory id a chibi wears today on its own, or null: a night cap
/// while asleep, a party hat on your anniversary, a santa hat at Christmas,
/// a witch hat at Halloween, a marigold at Tết. Only used where the person
/// has not chosen a hat themselves.
String? hatForToday(
  DateTime now, {
  bool asleep = false,
  bool anniversary = false,
}) {
  if (asleep) return 'nightcap';
  if (anniversary) return 'party';
  final day = DateTime(now.year, now.month, now.day);
  if (now.month == 12 && now.day >= 20 && now.day <= 26) return 'santa';
  if (now.month == 10 && now.day >= 25) return 'witch';
  for (final (y, m, d) in _tet) {
    final first = DateTime(y, m, d);
    if (!day.isBefore(first) && day.difference(first).inDays < 3) {
      return 'marigold';
    }
  }
  return null;
}

/// [avatar] dressed for today ([hatForToday]) when its hat slot is empty and
/// no costume is worn.
Json? dressForToday(
  Json? avatar,
  DateTime now, {
  bool asleep = false,
  bool anniversary = false,
}) {
  final hat = hatForToday(now, asleep: asleep, anniversary: anniversary);
  if (hat == null) return avatar;
  final current = avatar ?? const <String, Object?>{};
  if (current['wearHead'] != null || current['costume'] != null) return avatar;
  return {...current, 'wearHead': hat};
}

/// Today's check-in mood as a small bubble beside a chibi's head.
class MoodBubble extends StatelessWidget {
  const MoodBubble(this.face, {super.key, this.size = 30});
  final String face;
  final double size;
  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Container(
      width: size + 10,
      height: size + 10,
      padding: const EdgeInsets.all(5),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        shape: BoxShape.circle,
        border: Border.all(color: const Color(0xff5e3340), width: 2),
      ),
      child: Image.asset(face, width: size, height: size),
    ),
  );
}

/// The end of a long list: your chibi waves, so the bottom feels like an
/// ending rather than a gap.
class ListEnd extends StatelessWidget {
  const ListEnd({super.key});
  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 18, 0, 8),
      child: Column(
        children: [
          ExcludeSemantics(
            child: LivelyChibi(
              Chibi.of(
                myAvatar(world),
                mood: ChibiMood.happy,
                pose: ChibiPose.wave,
                full: true,
                size: 72,
              ),
            ),
          ),
          const SizedBox(height: 4),
          LocalizedText(
            'That’s everything for now',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}
