import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../core/cloud_avatar.dart' show myAvatar, partnerAvatar;
import 'brush.dart';
import 'design.dart';
import 'haptics.dart';
import 'strings.dart';

/// The stickers that stand at the front of a look, left to right, and fly in
/// when it is chosen.
extension LookArt on MiyoriPalette {
  String get scene => 'assets/illustrations/keobong/looks/$name.webp';
  List<String> get pieces => [
    for (final piece in switch (this) {
      MiyoriPalette.rose => const ['strawberry', 'blossom', 'heart', 'cherry'],
      MiyoriPalette.violet => const ['butterfly', 'bow', 'blossom', 'moon'],
      MiyoriPalette.peach => const ['starfish', 'sun', 'shell', 'butterfly'],
      MiyoriPalette.matcha => const ['clover', 'ladybug', 'leaf', 'daisy'],
      MiyoriPalette.cloud => const ['balloons', 'cloud', 'rainbow', 'star'],
      MiyoriPalette.midnight => const ['star', 'moon', 'sparkle', 'heart'],
      MiyoriPalette.teddy => const ['cupcake', 'bubbletea', 'mushroom', 'leaf'],
      MiyoriPalette.candy => const ['lollipop', 'rainbow', 'cupcake', 'bow'],
    })
      'assets/illustrations/keobong/stickers/sticker-$piece.webp',
  ];
}

/// Theme Studio: the eight looks side by side, each a painted place with the
/// two of you in it. Swiping moves the place, the couple and the stickers at
/// three depths while the page takes on the look in the middle; that one is
/// alive. Choosing it goes back to the first page, which is painted over with it
/// (see `PaintOver`) while its stickers fly in, with one tick as they land.
class LookStudio extends StatefulWidget {
  const LookStudio({super.key});

  @override
  State<LookStudio> createState() => LookStudioState();
}

@visibleForTesting
class LookStudioState extends State<LookStudio> {
  static const looks = MiyoriPalette.values;

  PageController? _pages;
  double _fraction = 0;
  int _middle = 0;

  bool _busy = false;

  final _themes = <(Brightness, MiyoriPalette), ThemeData>{};
  ThemeData _theme(Brightness brightness, MiyoriPalette look) =>
      _themes.putIfAbsent((
        brightness,
        look,
      ), () => miyoriTheme(brightness, palette: look));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_pages == null) {
      _middle = looks.indexOf(
        MiyoriPalette.parse(WorldScope.of(context).preferences['palette']),
      );
    }
    // A phone shows the edges of both neighbours; a wide window more of them.
    final width = MediaQuery.sizeOf(context).width;
    final fraction = (296 / width).clamp(.24, .8);
    if (fraction != _fraction) {
      _fraction = fraction;
      final old = _pages;
      _pages = PageController(initialPage: _middle, viewportFraction: fraction);
      if (old != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
      }
    }
  }

  @override
  void dispose() {
    _pages?.dispose();
    super.dispose();
  }

  void _show(int index) {
    final pages = _pages!;
    if (KeoBong.still(context)) {
      pages.jumpToPage(index);
    } else {
      pages.animateToPage(
        index,
        duration: const Duration(milliseconds: 420),
        curve: Curves.easeOutCubic,
      );
    }
  }

  Future<void> _choose(MiyoriPalette look) async {
    if (_busy) return;
    setState(() => _busy = true);
    final world = WorldScope.of(context);
    final navigator = Navigator.of(context);
    final still = KeoBong.still(context);
    // Back to where the two of you live, so that the brush is seen to paint
    // it; the page that lists the looks already wears the new one.
    if (!still && navigator.canPop()) {
      navigator.popUntil((route) => route.isFirst);
      await Future<void>.delayed(const Duration(milliseconds: 380));
      if (!navigator.mounted) return;
    }
    var saved = false;
    await protect(navigator.context, () async {
      await world.setting('palette', look.name);
      saved = true;
    });
    if (mounted) setState(() => _busy = false);
    if (!saved || !navigator.mounted) return;
    if (still) {
      MiyoriFeedback.medium(navigator.context);
    } else if (navigator.overlay case final overlay?) {
      LookPieces.play(overlay, look.pieces);
    }
  }

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    return AnimatedBuilder(
      animation: _pages!,
      builder: (context, _) {
        final pages = _pages!;
        final at = pages.hasClients && pages.position.haveDimensions
            ? pages.page!.clamp(0.0, looks.length - 1.0)
            : _middle.toDouble();
        final low = at.floor(), part = at - low;
        final theme = part == 0
            ? _theme(brightness, looks[low])
            : ThemeData.lerp(
                _theme(brightness, looks[low]),
                _theme(brightness, looks[min(low + 1, looks.length - 1)]),
                part,
              );
        return Theme(
          data: theme,
          child: Builder(builder: (context) => _page(context, at)),
        );
      },
    );
  }

  Widget _page(BuildContext context, double at) {
    final world = WorldScope.of(context);
    final scheme = Theme.of(context).colorScheme;
    final current = MiyoriPalette.parse(world.preferences['palette']);
    final look = looks[at.round()];
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [scheme.primaryContainer, scheme.surface],
          stops: const [0, .6],
        ),
      ),
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          title: KineticText(context.miyoriLabel('Theme Studio'), maxLines: 1),
        ),
        body: LayoutBuilder(
          builder: (context, box) {
            final tall = (box.maxHeight * .64).clamp(170.0, 470.0);
            return ListView(
              padding: const EdgeInsets.only(bottom: 32),
              children: [
                SizedBox(
                  height: tall + 24,
                  child: PageView.builder(
                    controller: _pages,
                    clipBehavior: Clip.none,
                    onPageChanged: (i) {
                      _middle = i;
                      MiyoriFeedback.selection(context);
                    },
                    itemCount: looks.length,
                    itemBuilder: (context, i) => Padding(
                      padding: const EdgeInsets.fromLTRB(8, 12, 8, 12),
                      child: _LookCard(
                        look: looks[i],
                        off: i - at,
                        alive: i == look.index && (i - at).abs() < .02,
                        current: looks[i] == current,
                        onTap: () => i == at.round()
                            ? (looks[i] == current ? null : _choose(looks[i]))
                            : _show(i),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Column(
                    children: [
                      AnimatedSwitcher(
                        duration: KeoBong.still(context)
                            ? Duration.zero
                            : const Duration(milliseconds: 180),
                        child: Text(
                          context.miyoriLabel(look.label),
                          key: ValueKey(look),
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.headlineMedium,
                        ),
                      ),
                      const SizedBox(height: 14),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 360),
                        child: SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            onPressed: look == current || _busy
                                ? null
                                : () => _choose(look),
                            icon: Icon(
                              look == current
                                  ? Icons.check_circle
                                  : Icons.brush_outlined,
                            ),
                            label: LocalizedText(
                              look == current
                                  ? 'You’re using this look'
                                  : 'Paint our world',
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      TextButton.icon(
                        onPressed: current == MiyoriPalette.rose || _busy
                            ? null
                            : () {
                                _show(MiyoriPalette.rose.index);
                                _choose(MiyoriPalette.rose);
                              },
                        icon: const Icon(Icons.restart_alt),
                        label: const LocalizedText('Restore default theme'),
                      ),
                    ],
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

class _LookCard extends StatelessWidget {
  const _LookCard({
    required this.look,
    required this.off,
    required this.alive,
    required this.current,
    required this.onTap,
  });
  final MiyoriPalette look;

  /// How far it is from the middle, in cards.
  final double off;
  final bool alive, current;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final still = KeoBong.still(context);
    final world = WorldScope.of(context);
    final d = still ? 0.0 : off.clamp(-1.5, 1.5);
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Semantics(
      button: true,
      selected: current,
      label: context.miyoriLabel(look.label),
      onTap: onTap,
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        child: Transform.scale(
          scale: 1 - .07 * d.abs().clamp(0.0, 1.0),
          child: LayoutBuilder(
            builder: (context, box) {
              final w = box.maxWidth, h = box.maxHeight;
              final couple = min(h * .44, w * .5);
              Widget chibi(bool partner) {
                final body = Chibi.of(
                  partner ? partnerAvatar(world) : myAvatar(world),
                  partner: partner,
                  mood: ChibiMood.happy,
                  full: true,
                  size: couple,
                );
                // Only the look in the middle breathes and blinks. The same
                // widget either way, so nobody is read anew on arrival.
                return TickerMode(
                  enabled: alive,
                  child: LivelyChibi(
                    body,
                    delay: Duration(milliseconds: partner ? 400 : 0),
                  ),
                );
              }

              return Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: dark ? look.nightTint : look.tint,
                        borderRadius: BorderRadius.circular(32),
                        border: Border.all(
                          color: current
                              ? Theme.of(context).colorScheme.primary
                              : Colors.white.withValues(alpha: dark ? .3 : .9),
                          width: 4,
                          strokeAlign: BorderSide.strokeAlignOutside,
                        ),
                      ),
                    ),
                  ),
                  Positioned.fill(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(32),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          // The place, farthest: it lags behind the card.
                          Transform.translate(
                            offset: Offset(-d * w * .13, 0),
                            child: Transform.scale(
                              scale: 1.28,
                              child: Image.asset(
                                look.scene,
                                fit: BoxFit.cover,
                                alignment: Alignment.bottomCenter,
                                cacheWidth: 768,
                                excludeFromSemantics: true,
                                errorBuilder: (_, _, _) => const SizedBox(),
                              ),
                            ),
                          ),
                          // The two of you, a little nearer.
                          Positioned(
                            left: 0,
                            right: 0,
                            bottom: h * .07,
                            child: Transform.translate(
                              offset: Offset(d * w * .10, 0),
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [chibi(false), chibi(true)],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  // The stickers, nearest: they run ahead, over the edge.
                  for (final (n, piece) in look.pieces.indexed)
                    _Piece(
                      n: n,
                      asset: piece,
                      card: Size(w, h),
                      ahead: d * w * (.24 + .07 * n),
                      alive: alive,
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

/// One sticker at the front of a look: it sways now and then while its look
/// is in the middle, and flies in from outside when the look is chosen.
class _Piece extends StatelessWidget {
  const _Piece({
    required this.n,
    required this.asset,
    required this.card,
    required this.ahead,
    required this.alive,
  });
  final int n;
  final String asset;
  final Size card;
  final double ahead;
  final bool alive;

  // Where each stands: two up high, two at the feet, off the couple's faces.
  static const _spots = [
    (Offset(.04, .90), .30, -.14),
    (Offset(.90, .13), .27, .16),
    (Offset(.95, .88), .28, .10),
    (Offset(.10, .20), .20, -.18),
  ];
  @override
  Widget build(BuildContext context) {
    final (at, part, lean) = _spots[n];
    final size = min(card.width, card.height) * part;
    final picture = Image.asset(
      asset,
      width: size,
      height: size,
      cacheWidth: 256,
      excludeFromSemantics: true,
      errorBuilder: (_, _, _) => const SizedBox.shrink(),
    );
    final child = alive
        ? AmbientPulse(
            every: Duration(milliseconds: 2600 + 500 * n),
            length: const Duration(milliseconds: 1500),
            delay: Duration(milliseconds: 300 + 260 * n),
            child: picture,
            builder: (context, t, child) => Transform.translate(
              offset: Offset(0, -7 * sin(t * pi)),
              child: Transform.rotate(
                angle: lean + sin(t * pi * 2) * .12,
                child: child,
              ),
            ),
          )
        : Transform.rotate(angle: lean, child: picture);
    return Positioned(
      left: at.dx * card.width - size / 2 + ahead,
      top: at.dy * card.height - size / 2,
      child: child,
    );
  }
}
