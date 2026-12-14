import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/cloud_love.dart' show LoveSignal;
import '../core/cloud_touch.dart';
import 'cloud_space.dart' show CloudScope;
import 'design.dart';
import 'haptics.dart';
import 'love_gestures.dart' show playHeartbeat;
import 'motion.dart' show flyHearts;
import 'stage_motion.dart' show PoseSwap;
import 'strings.dart';

/// Whether this person is holding the couple on Home right now; a hug
/// happens when the partner holds too (see [CloudTouch.partnerHolding]).
class HugHold extends ChangeNotifier {
  bool _holding = false;
  bool get holding => _holding;
  set holding(bool value) {
    if (value == _holding) return;
    _holding = value;
    notifyListeners();
  }
}

/// Wraps the partner's chibi: a tap touches it on their phone (head →
/// stroke, cheek → poke, tummy → tickle); holding asks for a hug.
/// Without the live channel the touch goes as a Love Ping.
class PartnerTouch extends StatefulWidget {
  const PartnerTouch({
    super.key,
    required this.child,
    required this.touch,
    required this.hold,
  });
  final Widget child;
  final CloudTouch? touch;
  final HugHold hold;
  @override
  State<PartnerTouch> createState() => _PartnerTouchState();
}

String _boopFor(Offset p, Size size) {
  final head = p.dy < size.height * .72;
  final cheek =
      head &&
      p.dy > size.height * .4 &&
      (p.dx < size.width * .33 || p.dx > size.width * .67);
  return cheek
      ? 'poke'
      : head
      ? 'pat'
      : 'tickle';
}

class _PartnerTouchState extends State<PartnerTouch> {
  Offset? _down;
  DateTime _at = DateTime.now();
  Timer? _holdTimer;
  int _reaction = 0;

  @override
  void dispose() {
    _holdTimer?.cancel();
    super.dispose();
  }

  void _pointerDown(PointerDownEvent e) {
    _down = e.localPosition;
    _at = DateTime.now();
    _holdTimer?.cancel();
    _holdTimer = Timer(const Duration(milliseconds: 450), () {
      if (!mounted) return;
      MiyoriFeedback.medium(context);
      widget.hold.holding = true;
      widget.touch?.hold(true);
    });
  }

  void _pointerUp(PointerUpEvent e) {
    _holdTimer?.cancel();
    if (widget.hold.holding) {
      widget.hold.holding = false;
      widget.touch?.hold(false);
      return;
    }
    final down = _down;
    if (down == null ||
        (e.localPosition - down).distance > 12 ||
        DateTime.now().difference(_at) > const Duration(milliseconds: 400)) {
      return;
    }
    final box = context.findRenderObject() as RenderBox?;
    if (box == null) return;
    unawaited(_send(_boopFor(down, box.size)));
  }

  void _cancel(PointerCancelEvent e) {
    _holdTimer?.cancel();
    if (widget.hold.holding) {
      widget.hold.holding = false;
      widget.touch?.hold(false);
    }
  }

  Future<void> _send(String kind) async {
    setState(() => _reaction++);
    if (widget.touch?.boop(kind) ?? false) return;
    // Not here right now: the touch waits for them as a Love Ping.
    final love = CloudScope.maybeOf(context)?.love;
    if (love == null || !love.available) return;
    try {
      await love.add(LoveSignal.hug, note: kind);
    } catch (_) {
      // A failed ping is retried by the outbox; nothing to show here.
    }
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: _pointerDown,
    onPointerUp: _pointerUp,
    onPointerCancel: _cancel,
    child: PoseSwap(token: _reaction, child: widget.child),
  );
}

/// Wraps your own chibi: when the partner touches it, it squashes, hearts
/// float up and a bubble says what happened. Holding it asks for a hug.
class SelfTouch extends StatefulWidget {
  const SelfTouch({
    super.key,
    required this.child,
    required this.touch,
    required this.hold,
    required this.partnerName,
  });
  final Widget child;
  final CloudTouch? touch;
  final HugHold hold;
  final String partnerName;
  @override
  State<SelfTouch> createState() => _SelfTouchState();
}

class _SelfTouchState extends State<SelfTouch> {
  StreamSubscription<String>? _boops;
  String? _said;
  int _reaction = 0;
  Timer? _clear, _holdTimer;

  @override
  void initState() {
    super.initState();
    _listen();
  }

  @override
  void didUpdateWidget(SelfTouch old) {
    super.didUpdateWidget(old);
    if (!identical(old.touch, widget.touch)) _listen();
  }

  void _listen() {
    unawaited(_boops?.cancel());
    _boops = widget.touch?.boops.listen(_booped);
  }

  void _booped(String kind) {
    if (!mounted) return;
    MiyoriFeedback.light(context);
    final box = context.findRenderObject() as RenderBox?;
    if (box != null && box.hasSize) {
      flyHearts(
        context,
        from: box.localToGlobal(box.size.center(Offset.zero)),
        count: kind == 'pat' ? 5 : 3,
      );
    }
    setState(() {
      _reaction++;
      _said = switch (kind) {
        'pat' => 'strokes your head',
        'poke' => 'pokes your cheek',
        _ => 'tickles you',
      };
    });
    _clear?.cancel();
    _clear = Timer(const Duration(milliseconds: 2200), () {
      if (mounted) setState(() => _said = null);
    });
  }

  @override
  void dispose() {
    unawaited(_boops?.cancel());
    _clear?.cancel();
    _holdTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final said = _said;
    return Listener(
      onPointerDown: (_) {
        _holdTimer?.cancel();
        _holdTimer = Timer(const Duration(milliseconds: 450), () {
          if (!mounted) return;
          MiyoriFeedback.medium(context);
          widget.hold.holding = true;
          widget.touch?.hold(true);
        });
      },
      onPointerUp: (_) => _letGo(),
      onPointerCancel: (_) => _letGo(),
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.topCenter,
        children: [
          PoseSwap(token: _reaction, child: widget.child),
          Positioned(
            top: -30,
            child: IgnorePointer(
              child: AnimatedOpacity(
                opacity: said == null ? 0 : 1,
                duration: const Duration(milliseconds: 200),
                child: said == null
                    ? const SizedBox.shrink()
                    : Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: Theme.of(context).colorScheme.surface,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: const Color(0xff5e3340),
                            width: 1.6,
                          ),
                        ),
                        child: Text(
                          '${widget.partnerName} ${context.miyoriLabel(said)}',
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 12,
                          ),
                        ),
                      ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _letGo() {
    _holdTimer?.cancel();
    if (widget.hold.holding) {
      widget.hold.holding = false;
      widget.touch?.hold(false);
    }
  }
}

/// Heartbeats on both phones while the two of you hold the couple.
Future<void> hugHeartbeat() => playHeartbeat(beats: 2);
