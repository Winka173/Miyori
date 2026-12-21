import 'dart:async';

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

/// The pair appear in a hug with a chime and a medium haptic.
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
            final progress = fadeIn * (1 - fadeOut);
            return Opacity(
              opacity: progress,
              child: Stack(
                children: [
                  Positioned.fill(
                    child: ColoredBox(
                      color: KeoBong.cream.withValues(alpha: .86),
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
                              _actor(
                                chibiSize,
                                size.width,
                                progress,
                                left: true,
                              ),
                              _actor(
                                chibiSize,
                                size.width,
                                progress,
                                left: false,
                              ),
                              if (!still)
                                Positioned.fill(
                                  child: MakeUpBurst(token: met ? 1 : null),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 18),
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

  Widget _actor(
    double chibiSize,
    double width,
    double progress, {
    required bool left,
  }) {
    final chibi = Chibi.of(
      left ? widget.me : widget.partner,
      partner: !left,
      pose: ChibiPose.hug,
      mood: ChibiMood.happy,
      full: true,
      size: chibiSize,
    );
    return Positioned(
      bottom: 0,
      left: width / 2 - chibiSize * (left ? .86 : .14),
      child: Transform.scale(
        scale: .94 + .06 * Curves.easeOut.transform(progress),
        child: Transform.flip(flipX: !left, child: chibi),
      ),
    );
  }
}
