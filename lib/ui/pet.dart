import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/pet.dart';
import 'chibi_poses.dart';
import 'haptics.dart';
import 'keobong.dart';
import 'motion.dart' show flyHearts;
import 'puppet.dart';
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
  int _pokes = 0;
  MochiMotion? _motion;
  Set<MochiMotion> _available = {};
  Object? _assetBundle;

  PetPose get _pose => _purring ? PetPose.purr : widget.pose;

  int get _decodeWidth => Chibi.decodeWidth(context, widget.size);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final bundle = DefaultAssetBundle.of(context);
    if (_assetBundle != bundle) {
      _assetBundle = bundle;
      _available = {};
    }
    if (KeoBong.loops && !KeoBong.still(context)) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted || _assetBundle != bundle || KeoBong.still(context)) {
          return;
        }
        // The first frame uses only the current pose.
        _precache(PetMochi.frame(_pose, 1));
        if (_available.isNotEmpty) return;
        final assets = await ChibiPoses.assets(bundle)
            .onError((_, _) => const <String>{});
        if (!mounted || _assetBundle != bundle || KeoBong.still(context)) {
          return;
        }
        _available = {
          for (final motion in MochiMotion.values)
            if (motion.availableIn(assets)) motion,
        };
        for (final motion in _available) {
          for (var i = 0; i < motion.frames; i++) {
            _precache(motion.path(i));
          }
        }
      });
    }
    _restart();
  }

  void _precache(String path) {
    unawaited(
      precacheImage(
        ResizeImage.resizeIfNeeded(_decodeWidth, null, AssetImage(path)),
        context,
        onError: (_, _) {},
      ),
    );
  }

  @override
  void didUpdateWidget(PetMochi old) {
    super.didUpdateWidget(old);
    if (old.pose != widget.pose) {
      _restart();
      if (old.pose == PetPose.hungry && widget.pose == PetPose.sit) {
        _play(MochiMotion.eat);
      }
    }
  }

  void _restart() {
    _beat?.cancel();
    _beat = null;
    _frame = 0;
    _motion = null;
    if (!KeoBong.loops || KeoBong.still(context)) return;
    _beat = Timer.periodic(petBeat(_pose), (_) {
      if (!mounted) return;
      setState(() {
        _frame = 1 - _frame;
      });
    });
  }

  void _play(MochiMotion motion) {
    if (_purring || !_available.contains(motion) || KeoBong.still(context)) {
      return;
    }
    _beat?.cancel();
    _motion = motion;
    _frame = 0;
    _beat = Timer.periodic(Duration(milliseconds: motion.milliseconds), (_) {
      if (!mounted) return;
      setState(() {
        _frame++;
        if (_frame == 2 * motion.frames) _restart();
      });
    });
  }

  void _stroke() {
    MiyoriFeedback.light(context);
    MiyoriFeedback.sound(MiyoriSound.purr, context);
    final box = context.findRenderObject() as RenderBox?;
    if (box != null && box.hasSize) {
      flyHearts(
        context,
        from: box.localToGlobal(
          Offset(box.size.width * .45, box.size.height * .4),
        ),
        count: 5,
      );
      ChibiCouple.delight(
        context,
        box.localToGlobal(box.size.center(Offset.zero)),
      );
    }
    _purr?.cancel();
    setState(() {
      _purring = true;
      _pokes++;
    });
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
    final motion = _motion;
    final frame = motion == null
        ? PetMochi.frame(_pose, _frame)
        : motion.path(_frame % motion.frames);
    final art = Image.asset(
      frame,
      cacheWidth: _decodeWidth,
      gaplessPlayback: true,
      fit: BoxFit.contain,
      excludeFromSemantics: true,
      errorBuilder: (_, _, _) => motion == null
          ? const SizedBox.shrink()
          : Image.asset(
              PetMochi.frame(_pose, 0),
              cacheWidth: _decodeWidth,
              excludeFromSemantics: true,
            ),
    );
    return Semantics(
      button: true,
      label: state,
      hint: labels('Stroke Mochi'),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _stroke,
        child: LivingArt(
          size: Size.square(widget.size),
          face: const Offset(.42, .42),
          faceWidth: .6,
          chin: .6,
          // Quick small breaths; slow deep ones asleep.
          seconds: _pose == PetPose.sleep ? 3.8 : 2.2,
          depth: _pose == PetPose.sleep ? 2.2 : 1.6,
          looks: _pose != PetPose.sleep && _motion == null,
          rock: _pose == PetPose.sleep ? 0 : 1.2,
          rubs: _purring,
          poke: _pokes,
          child: art,
        ),
      ),
    );
  }
}
