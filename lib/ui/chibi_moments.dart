import 'dart:async';
import 'dart:math';

import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:material_ui/material_ui.dart';

import '../core/cloud_avatar.dart' show myAvatar, partnerAvatar;
import '../core/domain.dart';
import 'cloud_space.dart' show CloudScope;
import 'chibi_frame_player.dart';
import 'chibi_poses.dart';
import 'chibi_walk.dart';
import 'design.dart';
import 'haptics.dart';
import 'love_gestures.dart' show PulsingHeart, playHeartbeat;
import 'strings.dart';

const _pingDuration = Duration(milliseconds: 4200);
const _highFiveDuration = Duration(milliseconds: 1750);

/// When your partner's love ping reaches the open app, their chibi walks in
/// from the edge of the screen carrying a heart, turns to you to give it,
/// then turns round and walks off ([ChibiGait]: it faces where it goes,
/// never slides).
/// Shown once per ping, only for pings from the last two minutes.
class PingArrival extends StatefulWidget {
  const PingArrival({super.key, required this.child});
  final Widget child;
  @override
  State<PingArrival> createState() => _PingArrivalState();
}

class _PingArrivalState extends State<PingArrival>
    with SingleTickerProviderStateMixin {
  late final _run = AnimationController(vsync: this, duration: _pingDuration)
    ..addStatusListener(_done);
  final _seen = <String>{};
  bool _showing = false;

  void _done(AnimationStatus status) {
    if (status == AnimationStatus.completed && mounted) {
      setState(() => _showing = false);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final alerts = CloudScope.maybeOf(context)?.alerts;
    if (alerts == null || !alerts.paired) return;
    final now = DateTime.now();
    var fresh = false;
    for (final notice in alerts.notices) {
      if (notice.kind != 'love_ping' || !_seen.add(notice.id)) continue;
      if (!notice.read &&
          now.difference(notice.created.toLocal()).inSeconds.abs() < 120) {
        fresh = true;
      }
    }
    if (fresh && !_showing && !KeoBong.still(context)) {
      _showing = true;
      _run.forward(from: 0);
      unawaited(playHeartbeat(beats: 2));
    }
  }

  @override
  void dispose() {
    _run.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      widget.child,
      if (_showing && !KeoBong.still(context))
        _Runner(
          _run,
          onTap: () {
            if (_run.value < .78) _run.forward(from: .78);
          },
        ),
    ],
  );
}

/// Where the walk is at [t]: how far off the right edge (0 = in place),
/// the distance walked so far and the body.
(double, ChibiGait) pingWalk(double t) {
  const off = _Runner._size + 60;
  final seconds = _pingDuration.inMilliseconds / 1000;
  double walk(double p) =>
      p < .85 ? p / .85 * .92 : .92 + (p - .85) / .15 * .08;
  if (t < .30) {
    final p = walk(t / .30);
    return (
      off * (1 - p),
      ChibiGait.walking(
        distance: off * p,
        heading: -1,
        size: _Runner._size,
        elapsed: t * seconds,
      ),
    );
  }
  if (t < .34) return (0, ChibiGait.settling(-1, (t - .30) / .04));
  if (t < .40)
    return (
      0,
      ChibiGait.turning(-1, 0, (t - .34) / .06, elapsed: (t - .34) * seconds),
    );
  if (t < .78) return (0, ChibiGait.still);
  if (t < .84)
    return (
      0,
      ChibiGait.turning(0, 1, (t - .78) / .06, elapsed: (t - .78) * seconds),
    );
  final p = ((t - .84) / .16).clamp(0.0, 1.0);
  final eased = p * p * (1.6 - .6 * p);
  return (
    off * eased,
    ChibiGait.walking(
      distance: off * eased,
      heading: 1,
      size: _Runner._size,
      elapsed: (t - .84) * seconds,
    ),
  );
}

class _Runner extends StatelessWidget {
  const _Runner(this.run, {required this.onTap});
  final Animation<double> run;
  final VoidCallback onTap;

  static const _size = 112.0;

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final bottom = MediaQuery.paddingOf(context).bottom + 110;
    final chibi = Chibi.of(
      partnerAvatar(world),
      partner: true,
      mood: ChibiMood.happy,
      pose: ChibiPose.heart,
      full: true,
      size: _size,
    );
    return AnimatedBuilder(
      animation: run,
      builder: (context, _) {
        final t = run.value;
        final (away, gait) = pingWalk(t);
        // The name shows while the heart is being given.
        final bubble = t < .36
            ? 0.0
            : t < .42
            ? (t - .36) / .06
            : t < .78
            ? 1.0
            : (1 - (t - .78) / .05).clamp(0.0, 1.0);
        final presenting = t >= .40 && t < .78;
        final (gesture, gestureFrame) = t < .55
            ? (ChibiMotion.heartHands, ((t - .40) / .15 * 2).floor())
            : (ChibiMotion.blowKiss, ((t - .55) / .23 * 3).floor());
        return Positioned(
          right: 12 - away,
          bottom: bottom,
          child: Semantics(
            liveRegion: true,
            label: '${world.partnerName} · ${context.miyoriLabel('Love Ping')}',
            child: GestureDetector(
              onTap: onTap,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Opacity(
                    opacity: bubble,
                    child: Container(
                      margin: const EdgeInsets.only(top: 18, right: 4),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.surface,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: KeoBong.line, width: 2),
                      ),
                      child: Text(
                        world.partnerName,
                        style: const TextStyle(
                          fontWeight: FontWeight.w900,
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ),
                  ExcludeSemantics(
                    child: RepaintBoundary(
                      child: ChibiFigure(
                        chibi,
                        gait: gait,
                        travelMotion: t < .4 ? ChibiMotion.carry : null,
                        alternateTravelMotion: t < .22
                            ? ChibiMotion.jogHeart
                            : null,
                        gesture: presenting ? gesture : null,
                        gestureFrame: presenting ? gestureFrame : 0,
                        gestureFallback: presenting ? LivelyChibi(chibi) : null,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Pull down to refresh, with your chibi hanging from a bunch of balloons:
/// it comes down with the pull, and past the line it floats away while
/// [onRefresh] runs. Works with clamping (Android) and bouncing (iOS)
/// scroll physics.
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

class _BalloonRefreshState extends State<BalloonRefresh>
    with TickerProviderStateMixin {
  static const _line = 96.0;
  static const _height = 112.0;
  double _pull = 0;
  bool _busy = false;
  late final AnimationController _back = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
  )..addListener(() => setState(() => _pull = _from * (1 - _back.value)));
  late final _fly = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );
  double _from = 0;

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
      _back.stop();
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
      _from = _pull;
      _back.forward(from: 0);
      return;
    }
    _busy = true;
    MiyoriFeedback.light(context);
    if (!KeoBong.still(context)) _fly.forward(from: 0);
    try {
      await widget.onRefresh();
    } finally {
      if (_fly.isAnimating) await _fly.forward().orCancel.catchError((_) {});
      if (mounted) {
        setState(() {
          _busy = false;
          _pull = 0;
        });
      }
    }
  }

  @override
  void dispose() {
    _back.dispose();
    _fly.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final avatar = myAvatar(WorldScope.of(context));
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
              child: AnimatedBuilder(
                animation: _fly,
                builder: (context, _) {
                  final f = Curves.easeInCubic.transform(_fly.value);
                  final y = (_busy ? _line : _pull) - _height - f * 260;
                  final ready = _pull >= _line || _busy;
                  return Transform.translate(
                    offset: Offset(sin(_fly.value * pi * 3) * 14, y),
                    child: Semantics(
                      liveRegion: _busy,
                      label: _busy ? context.miyoriLabel('Syncing') : null,
                      child: ExcludeSemantics(
                        child: SizedBox(
                          height: _height,
                          child: Stack(
                            alignment: Alignment.topCenter,
                            children: [
                              Image.asset(
                                'assets/illustrations/keobong/stickers/sticker-balloons.webp',
                                width: 70,
                                height: 70,
                              ),
                              Positioned(
                                top: 54,
                                child: Transform.rotate(
                                  angle: _busy ? .08 : 0,
                                  child: Chibi.of(
                                    avatar,
                                    mood: ready
                                        ? ChibiMood.happy
                                        : ChibiMood.smile,
                                    size: 56,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
      ],
    );
  }
}

/// The two chibis turn to each other, walk up and high-five, sparkles
/// burst where their hands meet, then they jump back with a heart between
/// them and turn to you.
/// Gap from the centre to each chibi: far, touching, then resting.
/// Still while they turn, walking in, then a jump back (sideways only
/// while in the air).
double highFiveGap(double t) {
  if (t < .12) return 70;
  if (t < .40) return 70 * (1 - (t - .12) / .28);
  if (t < .73) return 22 * Curves.easeOut.transform((t - .40) / .33);
  return 22;
}

/// The left chibi's body at [t]; the right one is its mirror.
ChibiGait highFiveGait(double t, double size) {
  final seconds = _highFiveDuration.inMilliseconds / 1000;
  if (t < .12) return ChibiGait.turning(0, 1, t / .12, elapsed: t * seconds);
  if (t < .40) {
    return ChibiGait.walking(
      distance: 70 * (t - .12) / .28,
      heading: 1,
      size: size,
      elapsed: (t - .12) * seconds,
    );
  }
  if (t < .58) {
    return ChibiGait(yaw: 1, bob: sin(pi * (t - .40) / .18) * size * .16);
  }
  if (t < .66) return ChibiGait.settling(1, (t - .58) / .08);
  if (t < .78) return ChibiGait.turning(1, 0, (t - .66) / .12);
  return ChibiGait.still;
}

class HighFive extends StatefulWidget {
  const HighFive({super.key, this.size = 64});
  final double size;
  @override
  State<HighFive> createState() => _HighFiveState();
}

class _HighFiveState extends State<HighFive>
    with SingleTickerProviderStateMixin {
  late final _go = AnimationController(vsync: this, duration: _highFiveDuration)
    ..addListener(_tick);
  int _clap = 0;

  void _tick() {
    if (_clap == 0 && _go.value >= .40) {
      setState(() => _clap = 1);
      MiyoriFeedback.medium(context);
      unawaited(MiyoriFeedback.sound(MiyoriSound.pop, context));
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !KeoBong.still(context)) _go.forward();
    });
  }

  @override
  void dispose() {
    _go.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final still = KeoBong.still(context);
    final size = widget.size;
    return Burst(
      trigger: still ? null : _clap,
      playOnMount: still,
      count: 14,
      radius: 90,
      child: SizedBox(
        height: size + 8,
        child: AnimatedBuilder(
          animation: _go,
          builder: (context, _) {
            final t = still || _go.isCompleted ? 1.0 : _go.value;
            final gap = highFiveGap(t);
            final cheer = t >= .34 && t < .7;
            final body = highFiveGait(t, size);
            Widget chibi(Json? avatar, {bool partner = false}) {
              final drawn = Chibi.of(
                avatar,
                partner: partner,
                mood: ChibiMood.happy,
                pose: cheer ? ChibiPose.cheer : ChibiPose.none,
                full: true,
                size: size,
              );
              // Once the high five is over they keep moving on their own.
              if (t >= 1) {
                return LivelyChibi(
                  drawn,
                  delay: Duration(milliseconds: partner ? 900 : 0),
                );
              }
              final jumpTime =
                  (t - .40) * _highFiveDuration.inMilliseconds / 1000;
              if (drawn.costume == null && jumpTime >= 0) {
                final jump = ChibiMotion.jump;
                return jumpTime < ChibiFrameClock.seconds(jump.frameCount)
                    ? ChibiMotionFrame(
                        drawn,
                        jump,
                        ChibiFrameClock.atSeconds(jumpTime, jump.frameCount),
                      )
                    : drawn;
              }
              final mirrored = partner ? body.copyWith(mirror: true) : body;
              return ChibiFigure(drawn, gait: mirrored);
            }

            return Stack(
              clipBehavior: Clip.none,
              alignment: Alignment.bottomCenter,
              children: [
                if (t > .45)
                  Positioned(
                    bottom: size * .45,
                    child: Opacity(
                      opacity: ((t - .45) / .2).clamp(0.0, 1.0),
                      child: const PulsingHeart(size: 24),
                    ),
                  ),
                Positioned(
                  bottom: 0,
                  right: null,
                  child: Transform.translate(
                    offset: Offset(-size / 2 - gap + size * .08, 0),
                    child: chibi(myAvatar(world)),
                  ),
                ),
                Positioned(
                  bottom: 0,
                  child: Transform.translate(
                    offset: Offset(size / 2 + gap - size * .08, 0),
                    child: chibi(partnerAvatar(world), partner: true),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Today's question: who has answered. A chibi that answered cheers; one
/// that has not yet stands and waits.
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
              AnimatedSwitcher(
                duration: KeoBong.still(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 350),
                transitionBuilder: (child, animation) => ScaleTransition(
                  scale: CurvedAnimation(
                    parent: animation,
                    curve: Curves.elasticOut,
                  ),
                  child: child,
                ),
                child: LivelyChibi(
                  key: ValueKey(done),
                  Chibi.of(
                    avatar,
                    partner: other,
                    mood: done ? ChibiMood.happy : ChibiMood.smile,
                    pose: done ? ChibiPose.cheer : ChibiPose.none,
                    full: true,
                    size: 76,
                  ),
                  hop: done,
                  lean: other ? -1 : 1,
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
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          side(world.myName, myAvatar(world), mine),
          side(world.partnerName, partnerAvatar(world), partner, other: true),
        ],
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
