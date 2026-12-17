import 'dart:async';
import 'dart:math' show pi, sin;

import 'package:material_ui/material_ui.dart';

import '../core/cloud_avatar.dart' show myAvatar, partnerAvatar;
import '../core/domain.dart';
import 'design.dart';
import 'haptics.dart';
import 'stage_motion.dart' show MakeUpBurst;
import 'strings.dart';

/// Preference key prefix: one flag per couple space, so the moment plays
/// once per space on this device.
const pairingMomentSetting = 'pairingMoment';

final Map<String, Future<void>> _moments = {};

/// The pairing moment: both chibis hop in from opposite edges, meet in the
/// middle and hug while hearts rain, with the chime and a medium haptic.
/// Plays once per couple space ([room]) on this device; the joiner's code
/// path and the inviter's "paired" change share one run. Completes when it
/// ends or is tapped away, so guest migration can follow.
Future<void> celebratePairing(BuildContext context, {String? room}) {
  final key = '$pairingMomentSetting:${room ?? 'space'}';
  final running = _moments[key];
  if (running != null) return running;
  final world = WorldScope.of(context);
  if (world.preferences[key] == true) return Future.value();
  final done = Completer<void>();
  _moments[key] = done.future;
  unawaited(world.setting(key, true).catchError((Object _) {}));
  MiyoriFeedback.medium(context);
  MiyoriFeedback.sound(MiyoriSound.chime, context);
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) {
    done.complete();
    return done.future;
  }
  late OverlayEntry entry;
  entry = OverlayEntry(
    builder: (_) => PairingMoment(
      me: myAvatar(world),
      partner: partnerAvatar(world),
      onDone: () {
        if (done.isCompleted) return;
        entry.remove();
        done.complete();
      },
    ),
  );
  overlay.insert(entry);
  return done.future;
}

double _span(double t, double start, double end) =>
    ((t - start) / (end - start)).clamp(0.0, 1.0);

/// Full-screen pairing scene (about 2.8 s, tap to skip). Under Reduce
/// Motion it shows the two chibis hugging with the text, still, for the
/// same time.
class PairingMoment extends StatefulWidget {
  const PairingMoment({
    super.key,
    required this.me,
    required this.partner,
    required this.onDone,
  });
  final Json? me, partner;
  final VoidCallback onDone;
  @override
  State<PairingMoment> createState() => _PairingMomentState();
}

class _PairingMomentState extends State<PairingMoment>
    with SingleTickerProviderStateMixin {
  static const _meet = .24;
  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2800),
  );

  @override
  void initState() {
    super.initState();
    _controller.forward().whenCompleteOrCancel(widget.onDone);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final still = KeoBong.still(context);
    final size = MediaQuery.sizeOf(context);
    final chibiSize = (size.width * .34).clamp(96.0, 150.0);
    final text = context.miyoriLabel('You two are connected');
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onDone,
      child: Semantics(
        liveRegion: true,
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) {
            final t = still ? .5 : _controller.value;
            final fadeIn = still ? 1.0 : _span(t, 0, .08);
            final fadeOut = still ? 0.0 : _span(t, .9, 1);
            final met = t >= _meet;
            return Opacity(
              opacity: fadeIn * (1 - fadeOut),
              child: Stack(
                children: [
                  Positioned.fill(
                    child: ColoredBox(
                      color: KeoBong.cream.withValues(alpha: .86),
                    ),
                  ),
                  if (!still)
                    Positioned.fill(
                      child: RepaintBoundary(
                        child: CustomPaint(
                          painter: HeartRainPainter(_span(t, _meet, .96)),
                        ),
                      ),
                    ),
                  Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: size.width,
                          height: chibiSize * 170 / 120 + 24,
                          child: Stack(
                            clipBehavior: Clip.none,
                            alignment: Alignment.bottomCenter,
                            children: [
                              _actor(t, chibiSize, size.width, left: true),
                              _actor(t, chibiSize, size.width, left: false),
                              if (!still)
                                Positioned.fill(
                                  child: MakeUpBurst(token: met ? 1 : null),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 18),
                        if (met || still)
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 24),
                            child: KineticText(
                              text,
                              effect: Kinetic.pop,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontFamily: KeoBong.display,
                                fontSize: 26,
                                fontWeight: FontWeight.w800,
                                color: KeoBong.keyword,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  /// One chibi: hops in from its edge (two bounces) waving, then hugs.
  Widget _actor(
    double t,
    double chibiSize,
    double width, {
    required bool left,
  }) {
    final still = KeoBong.still(context);
    final met = still || t >= _meet;
    final chibi = Chibi.of(
      left ? widget.me : widget.partner,
      partner: !left,
      pose: met ? ChibiPose.hug : ChibiPose.wave,
      mood: ChibiMood.happy,
      full: true,
      size: chibiSize,
    );
    final arrive = still
        ? 1.0
        : Curves.easeOutBack.transform(_span(t, .02, _meet));
    final side = left ? -1 : 1;
    final rest = side * chibiSize * .36;
    final start = side * (width / 2 + chibiSize);
    final x = start + (rest - start) * arrive;
    final hop = still || met ? 0.0 : (sin(arrive * pi * 2).abs() * 22);
    // A small squeeze when they meet.
    final squeeze = still ? 0.0 : sin(pi * _span(t, _meet, _meet + .12)) * .05;
    return Transform.translate(
      offset: Offset(x, -hop),
      child: Transform(
        alignment: Alignment.bottomCenter,
        transform: Matrix4.diagonal3Values(1 + squeeze, 1 - squeeze, 1),
        child: Transform.flip(flipX: !left, child: chibi),
      ),
    );
  }
}
