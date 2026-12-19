import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/pet.dart';
import 'chibi_poses.dart';
import 'haptics.dart';
import 'keobong.dart';
import 'motion.dart' show flyHearts;
import 'strings.dart';

/// Mochi, drawn facing left. Tap to stroke it: it purrs and hearts rise.
class PetMochi extends StatefulWidget {
  const PetMochi({
    super.key,
    required this.pose,
    this.size = 64,
    this.walkOnIdle = false,
  });
  final PetPose pose;
  final double size;
  final bool walkOnIdle;

  static String frame(PetPose pose, int i) =>
      'assets/illustrations/keobong/pet/pet-${pose.name}-$i.webp';

  @override
  State<PetMochi> createState() => _PetMochiState();
}

class _PetMochiState extends State<PetMochi> {
  Timer? _beat, _purr;
  int _frame = 0;
  bool _purring = false;
  MochiMotion? _motion;
  Set<MochiMotion> _available = {};
  Object? _assetBundle;
  int _idleBeats = 0;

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
    if (old.pose != widget.pose || old.walkOnIdle != widget.walkOnIdle) {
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
    _idleBeats = 0;
    _motion = null;
    if (!KeoBong.loops || KeoBong.still(context)) return;
    _beat = Timer.periodic(petBeat(_pose), (_) {
      if (!mounted) return;
      setState(() {
        _frame = 1 - _frame;
        if (widget.walkOnIdle && _pose == PetPose.sit && ++_idleBeats >= 5) {
          _idleBeats = 0;
          _play(MochiMotion.walk);
        }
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
    final motion = _motion;
    final frame = motion == null
        ? PetMochi.frame(_pose, _frame)
        : motion.path(_frame % motion.frames);
    Widget art = Image.asset(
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
    if (motion == MochiMotion.walk) {
      final steps = MochiMotion.walk.frames;
      final turn = _frame >= steps;
      final distance = turn ? 2 * steps - _frame : _frame;
      art = Transform.translate(
        offset: Offset(-widget.size * .28 * distance / steps, 0),
        child: Transform.flip(flipX: turn, child: art),
      );
    }
    return Semantics(
      button: true,
      label: state,
      hint: labels('Stroke Mochi'),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _stroke,
        child: SizedBox.square(dimension: widget.size, child: art),
      ),
    );
  }
}
