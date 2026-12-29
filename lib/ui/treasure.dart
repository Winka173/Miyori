import 'dart:math';

import 'package:material_ui/material_ui.dart';

import 'haptics.dart';
import 'keobong.dart';
import 'motion.dart';

const _art = 'assets/illustrations/keobong/treasure/';

double _span(double t, double start, double end) =>
    ((t - start) / (end - start)).clamp(0.0, 1.0);

/// One painted part, [width] wide.
Widget _part(
  String name,
  double width, {
  Color? tint,
  double? height,
  BoxFit fit = BoxFit.contain,
}) => Image.asset(
  '$_art$name.webp',
  width: width,
  height: height,
  fit: fit,
  color: tint,
  colorBlendMode: tint == null ? null : BlendMode.modulate,
  gaplessPlayback: true,
  excludeFromSemantics: true,
  errorBuilder: (_, _, _) => SizedBox(width: width, height: height),
);

/// Reads the pictures an opening will need, so that none is missing from its
/// first frames.
void _warm(BuildContext context, List<String> names) {
  for (final name in names) {
    precacheImage(AssetImage('$_art$name.webp'), context, onError: (_, _) {});
  }
}

enum TreasureKind { gift, capsule, cookie }

/// A painted keepsake that opens: a gift box throws off its lid, a jar pops
/// its cork, a fortune cookie cracks and lets its note out. Holding still
/// until opened; tapping it while closed rattles it.
class Treasure extends StatefulWidget {
  const Treasure({
    super.key,
    required this.kind,
    this.opening = false,
    this.onOpened,
    this.size = 150,
    this.locked = false,
  });
  final TreasureKind kind;
  final bool opening, locked;
  final VoidCallback? onOpened;
  final double size;
  @override
  State<Treasure> createState() => _TreasureState();
}

class _TreasureState extends State<Treasure> with TickerProviderStateMixin {
  late final _open = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1500),
  );
  late final _shake = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 560),
  );
  int _burst = 0;

  @override
  void initState() {
    super.initState();
    _open.addStatusListener((status) {
      if (status == AnimationStatus.completed) widget.onOpened?.call();
    });
    if (widget.opening) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _play());
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _warm(context, switch (widget.kind) {
      TreasureKind.gift => const [],
      TreasureKind.capsule => const ['cork', 'jar'],
      TreasureKind.cookie => const ['cookie-l', 'cookie-r', 'letter'],
    });
  }

  // After this frame: onOpened may rebuild the page that is building now.
  void _finish() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted) _open.value = 1; // tells onOpened
  });

  void _play() {
    if (!mounted) return;
    if (KeoBong.still(context)) {
      _finish();
      return;
    }
    MiyoriFeedback.medium(context);
    _shake.forward(from: 0).whenComplete(() {
      if (!mounted) return;
      MiyoriFeedback.sound(
        widget.kind == TreasureKind.capsule
            ? MiyoriSound.pop
            : MiyoriSound.rustle,
        context,
      );
      setState(() => _burst++);
      _open.forward(from: 0);
    });
  }

  @override
  void didUpdateWidget(Treasure old) {
    super.didUpdateWidget(old);
    if (widget.opening && !old.opening) _play();
  }

  @override
  void dispose() {
    _open.dispose();
    _shake.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: widget.opening || KeoBong.still(context)
        ? null
        : () {
            MiyoriFeedback.selection(context);
            _shake.forward(from: 0);
          },
    child: ExcludeSemantics(
      child: Burst(
        trigger: _burst == 0 ? null : _burst,
        kind: widget.kind == TreasureKind.gift
            ? BurstKind.confetti
            : BurstKind.sparkles,
        count: 14,
        radius: widget.size * .62,
        child: AnimatedBuilder(
          animation: Listenable.merge([_open, _shake]),
          builder: (context, _) {
            // It winds up: each rattle is a little stronger than the last.
            final s = _shake.value;
            final shake = _shake.isAnimating
                ? sin(s * pi * 6) * sin(s * pi) * (.6 + .6 * s)
                : 0.0;
            final squash = _shake.isAnimating ? .05 * sin(s * pi) : 0.0;
            final w = widget.size;
            return SizedBox.square(
              dimension: w,
              child: Transform(
                alignment: const Alignment(0, .84),
                transform: Matrix4.identity()
                  ..rotateZ(shake * .15)
                  ..scaleByDouble(1 + squash, 1 - squash, 1, 1),
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    ...switch (widget.kind) {
                      TreasureKind.gift => _gift(_open.value, w),
                      TreasureKind.capsule => _capsule(_open.value, w),
                      TreasureKind.cookie => _cookie(_open.value, w),
                    },
                    if (widget.locked)
                      Positioned(
                        right: w * .02,
                        bottom: w * .02,
                        child: _part('lock', w * .3),
                      ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    ),
  );

  /// Painted hearts that float out of the opening at ([x], [y]).
  Iterable<Widget> _hearts(double t, double w, double x, double y) sync* {
    for (var i = 0; i < 4; i++) {
      final rise = _span(t, .2 + i * .09, .82 + i * .06);
      if (rise == 0 || rise == 1) continue;
      final size = w * (.12 + .025 * (i % 3));
      yield Positioned(
        left:
            w * (x + (i - 1.5) * .11 * rise) -
            size / 2 +
            sin(rise * pi * 2 + i) * w * .03,
        top: w * (y - .62 * Curves.easeOut.transform(rise)) - size / 2,
        child: Opacity(
          opacity: min(rise * 6, 1 - _span(rise, .65, 1)),
          child: Image.asset(
            'assets/illustrations/keobong/stickers/sticker-heart.webp',
            width: size,
            cacheWidth: 128,
            excludeFromSemantics: true,
            errorBuilder: (_, _, _) => const SizedBox.shrink(),
          ),
        ),
      );
    }
  }

  List<Widget> _gift(double t, double w) {
    final off = Curves.easeOutBack.transform(_span(t, 0, .45));
    // The lid sits just over the rim until it is thrown.
    return [
      _part('gift-base', w),
      ..._hearts(t, w, .5, .5),
      Transform.translate(
        offset: Offset(-w * .3 * off, w * (.115 - .36 * off)),
        child: Transform.rotate(angle: -.55 * off, child: _part('gift-lid', w)),
      ),
    ];
  }

  List<Widget> _capsule(double t, double w) {
    final pop = Curves.easeOutBack.transform(_span(t, 0, .35));
    final fall = Curves.easeIn.transform(_span(t, .3, .7));
    return [
      _part('jar', w),
      ..._hearts(t, w, .44, .2),
      Positioned(
        left: w * (.195 + .42 * pop),
        top: w * (-.05 - .32 * pop + .2 * fall),
        child: Opacity(
          opacity: 1 - _span(t, .55, .72),
          child: Transform.rotate(
            angle: 1.5 * pop + .6 * fall,
            child: _part('cork', w * .5),
          ),
        ),
      ),
      if (t < .04) _part('jar-bow', w),
    ];
  }

  List<Widget> _cookie(double t, double w) {
    if (t == 0) return [_part('cookie', w)];
    final crack = Curves.easeOutBack.transform(_span(t, 0, .32));
    final slip = Curves.easeOutCubic.transform(_span(t, .22, .8));
    Widget half(String name, double side) => Transform(
      alignment: Alignment(side * .1, .5),
      transform: Matrix4.identity()
        ..translateByDouble(side * w * .13 * crack, w * .02 * crack, 0, 1)
        ..rotateZ(side * .32 * crack),
      child: _part(name, w),
    );
    return [
      if (slip > 0)
        Positioned(
          left: w * .28,
          top: w * (.42 - .44 * slip),
          child: Transform.rotate(
            angle: -.1 * slip,
            child: Transform.scale(
              scale: .5 + .5 * slip,
              child: _part('letter', w * .44),
            ),
          ),
        ),
      half('cookie-l', -1),
      half('cookie-r', 1),
    ];
  }
}

/// A painted envelope: its wax seal springs off, the flap turns up on its
/// fold and the letter rises out of the pocket. [color] is its paper.
class Envelope extends StatefulWidget {
  const Envelope({
    super.key,
    this.color = const Color(0xffffd3dc),
    this.opening = false,
    this.locked = false,
    this.onOpened,
    this.width = 190,
  });
  final Color color;
  final bool opening, locked;
  final VoidCallback? onOpened;
  final double width;
  @override
  State<Envelope> createState() => _EnvelopeState();
}

class _EnvelopeState extends State<Envelope>
    with SingleTickerProviderStateMixin {
  late final _open = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  );
  int _wiggle = 0;

  @override
  void initState() {
    super.initState();
    _open.addStatusListener((status) {
      if (status == AnimationStatus.completed) widget.onOpened?.call();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _warm(context, const ['letter']);
  }

  @override
  void didUpdateWidget(Envelope old) {
    super.didUpdateWidget(old);
    if (widget.opening && !old.opening) {
      if (KeoBong.still(context)) {
        // After this frame: onOpened may rebuild the page that is building.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _open.value = 1; // tells onOpened
        });
      } else {
        MiyoriFeedback.light(context);
        MiyoriFeedback.sound(MiyoriSound.rustle, context);
        _open.forward(from: 0);
      }
    }
  }

  @override
  void dispose() {
    _open.dispose();
    super.dispose();
  }

  // The parts share one frame of 640 × 448.
  static const _ratio = 448 / 640;

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: widget.locked ? () => setState(() => _wiggle++) : null,
    child: ExcludeSemantics(
      child: Wiggle(
        trigger: _wiggle,
        child: AnimatedBuilder(
          animation: _open,
          builder: (context, _) => _draw(_open.value),
        ),
      ),
    ),
  );

  Widget _draw(double t) {
    final w = widget.width, h = w * _ratio;
    final paper = widget.color;
    // The flap needs room above the envelope once it stands up.
    final head = w * .24;
    final seal = _span(t, 0, .24);
    final turn = Curves.easeInOutCubic.transform(_span(t, .12, .5));
    final up = Curves.easeOutBack.transform(_span(t, .44, 1));
    final flap = Positioned(
      left: 0,
      top: head,
      child: Transform(
        // Folds on its top edge, toward the eye and over.
        alignment: const Alignment(0, -.97),
        transform: Matrix4.identity()
          ..setEntry(3, 2, .0012)
          ..rotateX(-pi * turn),
        child: _part(
          'env-flap',
          w,
          height: h,
          tint: Color.lerp(paper, Colors.white, .25 - .25 * turn),
        ),
      ),
    );
    return SizedBox(
      width: w,
      height: head + h,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            left: 0,
            top: head,
            child: _part('env-back', w, height: h, tint: paper),
          ),
          if (turn > .5) flap,
          if (t > .12)
            Positioned(
              left: w * .16,
              top: head + h * .1 - h * .62 * up,
              // Only as tall as the pocket hides, so it never shows below.
              child: _part(
                'letter',
                w * .68,
                height: h * .84,
                fit: BoxFit.fill,
              ),
            ),
          Positioned(
            left: 0,
            top: head,
            child: _part('env-pocket', w, height: h, tint: paper),
          ),
          if (turn <= .5) flap,
          if (seal < 1)
            Positioned(
              left: w * .5 - w * .1,
              top:
                  head +
                  h * .5 -
                  w * .08 +
                  w * .5 * seal * seal -
                  w * .3 * seal,
              child: Opacity(
                opacity: 1 - _span(seal, .6, 1),
                child: Transform.rotate(
                  angle: 1.8 * seal,
                  child: Transform.scale(
                    scale: 1 + .35 * sin(seal * pi),
                    child: _part('seal', w * .2),
                  ),
                ),
              ),
            ),
          if (widget.locked)
            Positioned(
              right: w * .02,
              bottom: -w * .03,
              child: _part('lock', w * .2),
            ),
        ],
      ),
    );
  }
}
