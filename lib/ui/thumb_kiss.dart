import 'dart:async';
import 'dart:math' show pi, sin;

import 'package:material_ui/material_ui.dart';

import '../core/cloud_avatar.dart' show partnerAvatar;
import '../core/cloud_love.dart' show LoveSignal;
import '../core/cloud_touch.dart';
import '../core/domain.dart';
import 'cloud_space.dart' show CloudScope;
import 'design.dart';
import 'haptics.dart';
import 'love_gestures.dart';
import 'strings.dart';

/// Thumb kiss: both partners open this page and put a thumb on the pad. Each
/// sees the other's thumb live; when the two meet, hearts burst and both
/// phones beat. While both are here, the two chibis run together and hug.
class ThumbKissPage extends StatefulWidget {
  const ThumbKissPage({super.key});
  @override
  State<ThumbKissPage> createState() => _ThumbKissPageState();
}

class _ThumbKissPageState extends State<ThumbKissPage>
    with SingleTickerProviderStateMixin {
  CloudTouch? _touch;
  Offset? _mine;
  bool _kissing = false, _wasHere = false, _invited = false;
  Timer? _beat;
  final _pad = GlobalKey();
  late final _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (KeoBong.still(context)) {
      _pulse
        ..stop()
        ..value = .5;
    } else if (!_pulse.isAnimating) {
      _pulse.repeat();
    }
    if (_touch == null) {
      final touch = CloudScope.maybeOf(context)?.touch();
      if (touch != null) {
        _touch = touch
          ..addListener(_changed)
          ..attach(this, kiss: true);
      }
    }
  }

  @override
  void dispose() {
    _beat?.cancel();
    _touch
      ?..send(null)
      ..removeListener(_changed)
      ..detach(this);
    _pulse.dispose();
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    final here = _touch?.partnerHere ?? false;
    if (here && !_wasHere) MiyoriFeedback.medium(context);
    _wasHere = here;
    _check();
    setState(() {});
  }

  void _move(Offset local, Size size) {
    final point = Offset(
      (local.dx / size.width).clamp(0.0, 1.0),
      (local.dy / size.height).clamp(0.0, 1.0),
    );
    if (_mine == null) MiyoriFeedback.light(context);
    _mine = point;
    _touch?.send(point);
    _check();
    setState(() {});
  }

  void _lift() {
    _mine = null;
    _touch?.send(null);
    _check();
    setState(() {});
  }

  /// Two thumbs within about a fingertip of each other make a kiss.
  void _check() {
    final mine = _mine, theirs = _touch?.partnerTouch;
    final kissing =
        mine != null && theirs != null && (mine - theirs).distance < .11;
    if (kissing == _kissing) return;
    _kissing = kissing;
    _beat?.cancel();
    if (!kissing) return;
    final box = _pad.currentContext?.findRenderObject();
    if (box is RenderBox && box.hasSize) {
      final middle = Offset.lerp(mine, theirs, .5)!;
      heartPop(
        context,
        at: box.localToGlobal(
          Offset(middle.dx * box.size.width, middle.dy * box.size.height),
        ),
      );
    }
    // While the thumbs stay together, both phones beat like a heart.
    _beat = Timer.periodic(const Duration(milliseconds: 900), (_) {
      if (mounted && MiyoriFeedback.haptics) playHeartbeat(beats: 1);
    });
  }

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final touch = _touch;
    if (touch == null) {
      return const Frame(
        title: 'Thumb kiss',
        localizeTitle: true,
        children: [
          Empty(
            'Thumb kiss needs your partner',
            'Connect with your partner in Our cloud, then open Thumb kiss on both phones.',
            Icons.touch_app_rounded,
          ),
        ],
      );
    }
    final partner = world.partnerName;
    final here = touch.partnerHere;
    final String title, line;
    if (touch.problem != null) {
      title = context.miyoriLabel(touch.problem!);
      line = context.miyoriLabel(
        'Thumb kiss will reconnect when you are back online.',
      );
    } else if (!touch.connected) {
      title = context.miyoriLabel('Connecting…');
      line = '';
    } else if (!here) {
      title = '${context.miyoriLabel('Waiting for')} $partner…';
      line = context.miyoriLabel('Ask them to open Thumb kiss too.');
    } else if (_kissing) {
      title = context.miyoriLabel('Thumb kiss!');
      line = context.miyoriLabel('Stay together to feel the heartbeat.');
    } else {
      title = '$partner ${context.miyoriLabel('is here')}';
      line = context.miyoriLabel(
        'Put your thumb on the pad and find each other.',
      );
    }
    return Frame(
      title: 'Thumb kiss',
      localizeTitle: true,
      children: [
        _HugStage(together: here, kissing: _kissing, pulse: _pulse),
        Semantics(
          liveRegion: true,
          child: Column(
            children: [
              Text(
                title,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleLarge,
              ),
              if (line.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(line, textAlign: TextAlign.center),
              ],
            ],
          ),
        ),
        if (touch.connected && !here) ...[
          const SizedBox(height: 12),
          Center(
            child: CandyButton(
              icon: const Icon(Icons.send_rounded),
              label: LocalizedText(
                _invited ? 'Invitation sent' : 'Invite to Thumb kiss',
              ),
              onPressed: _invited
                  ? null
                  : () => protect(context, () async {
                      final cloud = CloudScope.maybeOf(context);
                      if (cloud == null) return;
                      await cloud.love.add(
                        LoveSignal.kiss,
                        note: thumbKissNote,
                      );
                      MiyoriFeedback.sound(MiyoriSound.send);
                      if (mounted) setState(() => _invited = true);
                    }),
            ),
          ),
        ],
        const SizedBox(height: 14),
        LayoutBuilder(
          builder: (context, box) {
            final height = (MediaQuery.sizeOf(context).height * .42).clamp(
              260.0,
              440.0,
            );
            final size = Size(box.maxWidth, height);
            return Semantics(
              label: context.miyoriLabel(
                'Touch pad. Hold your thumb here; your partner sees where it is.',
              ),
              child: GestureDetector(
                // Claim vertical drags so the page doesn't scroll under the
                // thumb.
                onVerticalDragUpdate: (_) {},
                child: Listener(
                  onPointerDown: (event) => _move(event.localPosition, size),
                  onPointerMove: (event) => _move(event.localPosition, size),
                  onPointerUp: (_) => _lift(),
                  onPointerCancel: (_) => _lift(),
                  child: ClipRRect(
                    key: _pad,
                    borderRadius: BorderRadius.circular(28),
                    child: AnimatedBuilder(
                      animation: _pulse,
                      builder: (context, _) => CustomPaint(
                        size: size,
                        painter: _PadPainter(
                          mine: _mine,
                          theirs: touch.partnerTouch,
                          kissing: _kissing,
                          pulse: _pulse.value,
                          dark: Theme.of(context).brightness == Brightness.dark,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
        const SizedBox(height: 12),
        HelpLine(
          'Only the two of you share this pad.',
          'While Thumb kiss is open, your partner can see that you are here and where your thumb is. Nothing is saved.',
        ),
      ],
    );
  }
}

/// The two chibis: apart while one of you is missing, running together and
/// hugging while you are both on the page.
class _HugStage extends StatelessWidget {
  const _HugStage({
    required this.together,
    required this.kissing,
    required this.pulse,
  });
  final bool together, kissing;
  final Animation<double> pulse;

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final still = KeoBong.still(context);
    final duration = still ? Duration.zero : const Duration(milliseconds: 700);
    final curve = Curves.elasticOut;
    Widget chibi(Json? avatar, {required bool partner}) => Chibi.of(
      avatar,
      partner: partner,
      mood: kissing
          ? ChibiMood.love
          : together
          ? ChibiMood.happy
          : partner
          ? ChibiMood.sleep
          : ChibiMood.smile,
      pose: together ? ChibiPose.heart : ChibiPose.wave,
      full: true,
      size: 104,
    );
    return SizedBox(
      height: 150,
      child: Stack(
        children: [
          // Side by side, never overlapping: the gap between them closes
          // when you are both here.
          LayoutBuilder(
            builder: (context, box) => Row(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                chibi(world.profile?.data['avatar'] as Json?, partner: false),
                AnimatedContainer(
                  duration: duration,
                  curve: curve,
                  width: together ? 0 : (box.maxWidth * .3).clamp(40.0, 260.0),
                ),
                AnimatedOpacity(
                  duration: duration,
                  opacity: together ? 1 : .35,
                  child: chibi(partnerAvatar(world), partner: true),
                ),
              ],
            ),
          ),
          Align(
            alignment: const Alignment(0, -.85),
            child: AnimatedScale(
              duration: duration,
              curve: curve,
              scale: together ? 1 : 0,
              child: AnimatedBuilder(
                animation: pulse,
                builder: (context, child) => Transform.scale(
                  scale:
                      1 +
                      (kissing ? .3 : .12) * sin(pulse.value * 2 * pi).abs(),
                  child: child,
                ),
                child: const Icon(
                  Icons.favorite_rounded,
                  color: KeoBong.strawberry,
                  size: 38,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PadPainter extends CustomPainter {
  const _PadPainter({
    required this.mine,
    required this.theirs,
    required this.kissing,
    required this.pulse,
    required this.dark,
  });
  final Offset? mine, theirs;
  final bool kissing, dark;
  final double pulse;

  static const _me = KeoBong.strawberry;
  static const _partner = Color(0xFF8A6FE8);

  @override
  void paint(Canvas canvas, Size size) {
    final ground = Paint()
      ..color = kissing
          ? (dark ? const Color(0xFF4A2238) : const Color(0xFFFFE3EC))
          : (dark ? const Color(0xFF2A2233) : const Color(0xFFFFEAF1));
    canvas.drawRect(Offset.zero & size, ground);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        (Offset.zero & size).deflate(1.5),
        const Radius.circular(27),
      ),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..color = _me.withValues(alpha: kissing ? .55 : .25),
    );
    // A few soft dots so the empty pad still reads as a surface to touch.
    final dot = Paint()
      ..color = (dark ? Colors.white : _me).withValues(alpha: .16);
    for (var x = 24.0; x < size.width; x += 36) {
      for (var y = 24.0; y < size.height; y += 36) {
        canvas.drawCircle(Offset(x, y), 2.2, dot);
      }
    }
    void thumb(Offset at, Color color) {
      final c = Offset(at.dx * size.width, at.dy * size.height);
      final ring = 46 + 16 * pulse;
      canvas.drawCircle(
        c,
        ring,
        Paint()..color = color.withValues(alpha: .18 * (1 - pulse) + .06),
      );
      canvas.drawCircle(c, 30, Paint()..color = color.withValues(alpha: .35));
      canvas.drawCircle(c, 18, Paint()..color = color);
    }

    if (theirs case final at?) thumb(at, _partner);
    if (mine case final at?) thumb(at, _me);
    if (kissing && mine != null && theirs != null) {
      final m = Offset.lerp(mine, theirs, .5)!;
      final c = Offset(m.dx * size.width, m.dy * size.height);
      final s = 26 + 10 * sin(pulse * 2 * pi).abs();
      final heart = Path()
        ..moveTo(c.dx, c.dy + s * .9)
        ..cubicTo(
          c.dx - s * 1.6,
          c.dy - s * .2,
          c.dx - s * .6,
          c.dy - s * 1.3,
          c.dx,
          c.dy - s * .4,
        )
        ..cubicTo(
          c.dx + s * .6,
          c.dy - s * 1.3,
          c.dx + s * 1.6,
          c.dy - s * .2,
          c.dx,
          c.dy + s * .9,
        )
        ..close();
      canvas.drawPath(heart, Paint()..color = Colors.white);
      canvas.drawPath(
        heart,
        Paint()
          ..color = _me
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3,
      );
    }
  }

  @override
  bool shouldRepaint(_PadPainter old) =>
      old.mine != mine ||
      old.theirs != theirs ||
      old.kissing != kissing ||
      old.pulse != pulse ||
      old.dark != dark;
}
