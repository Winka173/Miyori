import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/pet.dart';
import 'haptics.dart';
import 'keobong.dart';
import 'motion.dart' show flyHearts;
import 'strings.dart';

/// Mochi, drawn facing left. Tap to stroke it: it purrs and hearts rise.
class PetMochi extends StatefulWidget {
  const PetMochi({super.key, required this.pose, this.size = 64});
  final PetPose pose;
  final double size;

  static String frame(PetPose pose, int i) =>
      'assets/illustrations/keobong/pet/pet-${pose.name}-$i.webp';

  @override
  State<PetMochi> createState() => _PetMochiState();
}

class _PetMochiState extends State<PetMochi> {
  Timer? _beat, _purr;
  int _frame = 0;
  bool _purring = false;

  PetPose get _pose => _purring ? PetPose.purr : widget.pose;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    for (final pose in PetPose.values) {
      for (var i = 0; i < 2; i++) {
        unawaited(
          precacheImage(
            AssetImage(PetMochi.frame(pose, i)),
            context,
          ).catchError((Object _) {}),
        );
      }
    }
    _restart();
  }

  @override
  void didUpdateWidget(PetMochi old) {
    super.didUpdateWidget(old);
    if (old.pose != widget.pose) _restart();
  }

  void _restart() {
    _beat?.cancel();
    _beat = null;
    _frame = 0;
    if (!KeoBong.loops || KeoBong.still(context)) return;
    _beat = Timer.periodic(petBeat(_pose), (_) {
      if (mounted) setState(() => _frame = 1 - _frame);
    });
  }

  void _stroke() {
    MiyoriFeedback.light(context);
    MiyoriFeedback.sound(MiyoriSound.purr, context);
    final box = context.findRenderObject() as RenderBox?;
    if (box != null && box.hasSize) {
      flyHearts(
        context,
        from: box.localToGlobal(box.size.topCenter(Offset.zero)),
        count: 3,
      );
    }
    _purr?.cancel();
    setState(() => _purring = true);
    _restart();
    _purr = Timer(const Duration(milliseconds: 2400), () {
      if (!mounted) return;
      setState(() => _purring = false);
      _restart();
    });
  }

  @override
  void dispose() {
    _beat?.cancel();
    _purr?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final labels = context.miyoriLabel;
    final state = labels(switch (_pose) {
      PetPose.sit => 'Mochi is content',
      PetPose.sleep => 'Mochi is asleep',
      PetPose.happy => 'Mochi is happy for you two',
      PetPose.sad => 'Mochi is worried',
      PetPose.hungry => 'Mochi is hungry',
      PetPose.purr => 'Mochi is purring',
    });
    return Semantics(
      button: true,
      label: state,
      hint: labels('Stroke Mochi'),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _stroke,
        child: SizedBox.square(
          dimension: widget.size,
          child: Image.asset(
            PetMochi.frame(_pose, _frame),
            gaplessPlayback: true,
            fit: BoxFit.contain,
            excludeFromSemantics: true,
            errorBuilder: (_, _, _) => const SizedBox.shrink(),
          ),
        ),
      ),
    );
  }
}
