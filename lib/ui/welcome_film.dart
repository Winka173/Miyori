import 'dart:async';
import 'dart:math';

import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'design.dart';
import 'haptics.dart';
import 'pc_window.dart';
import 'strings.dart';
import 'welcome_scenes.dart';

const _pages = <(String, String)>[
  (
    'Send your heart over',
    'See how they feel and how far away they are, right on your home screen.',
  ),
  (
    'One question a day',
    'Write your own answer first. Both open once you have both replied.',
  ),
  (
    'Plan the next date',
    'Date ideas, your calendar, a bucket list and challenges for two.',
  ),
  (
    'A photo booth for two',
    'Shoot together or apart, then dress up the strip.',
  ),
  (
    'A room, a cat, so many outfits',
    'Change your chibis’ clothes and hang your photos on the wall.',
  ),
  (
    'Little surprises',
    'Letters, love coupons, doodles, gifts, voice notes and your songs.',
  ),
  (
    'Watch your story grow',
    'Memories, scrapbook, passport and time capsules, and a tree that grows with you.',
  ),
];

/// What is heard and felt while a page plays.
const _cues = <List<(double, MiyoriSound)>>[
  [
    (.95, MiyoriSound.pop),
    (1.75, MiyoriSound.send),
    (2.4, MiyoriSound.pop),
    (3.2, MiyoriSound.chime),
    (3.5, MiyoriSound.twinkle),
    (4.9, MiyoriSound.pop),
  ],
  [
    (.62, MiyoriSound.pop),
    (1.7, MiyoriSound.pop),
    (2.5, MiyoriSound.rustle),
    (3.75, MiyoriSound.rustle),
    (4.6, MiyoriSound.chime),
  ],
  [
    (.1, MiyoriSound.rustle),
    (.6, MiyoriSound.send),
    (1.6, MiyoriSound.pop),
    (2.05, MiyoriSound.pop),
    (3.6, MiyoriSound.thud),
  ],
  [
    (.4, MiyoriSound.send),
    (.85, MiyoriSound.pop),
    (1.7, MiyoriSound.pop),
    (2.55, MiyoriSound.pop),
    (3.4, MiyoriSound.pop),
    (4.5, MiyoriSound.rustle),
    (5.75, MiyoriSound.thud),
  ],
  [
    (.2, MiyoriSound.rustle),
    (2.15, MiyoriSound.pop),
    (2.75, MiyoriSound.pop),
    (3.35, MiyoriSound.pop),
    (3.95, MiyoriSound.pop),
    (4.55, MiyoriSound.pop),
    (5.45, MiyoriSound.purr),
  ],
  [
    (.5, MiyoriSound.thud),
    (1.1, MiyoriSound.pop),
    (1.35, MiyoriSound.rustle),
    (2.1, MiyoriSound.chime),
    (2.9, MiyoriSound.twinkle),
  ],
  [
    (.1, MiyoriSound.rustle),
    (1.5, MiyoriSound.pop),
    (2.2, MiyoriSound.twinkle),
    (4.9, MiyoriSound.chime),
  ],
  [
    (.3, MiyoriSound.rustle),
    (2.35, MiyoriSound.thud),
    (2.6, MiyoriSound.chime),
  ],
];

/// The welcome film: one heart leads two people through a day, and every page
/// turns out to be a picture inside the next one, down to the globe they hold. It turns its own pages; the person only watches,
/// pauses, moves on or skips. The last page holds the button that leaves. See
/// docs/WELCOME_CONTRACT.md.
class WelcomeFilm extends StatefulWidget {
  const WelcomeFilm({
    super.key,
    required this.startLabel,
    required this.onStart,
    this.startIcon = Icons.favorite_rounded,
    this.atDoor = false,
    this.covered = false,
    this.onDoor,
    this.onSkip,
  });
  final String startLabel;
  final IconData startIcon;

  /// Told where the middle of the globe is, for a way out through it.
  final ValueChanged<Offset?> onStart;

  /// Opens on the resting last page, for coming back from the setup.
  final bool atDoor;

  /// Another page stands in front: Back is not for the film.
  final bool covered;

  /// The last page was reached.
  final VoidCallback? onDoor;

  /// Replaces Skip, which otherwise goes to the last page.
  final VoidCallback? onSkip;

  @override
  State<WelcomeFilm> createState() => _WelcomeFilmState();
}

class _WelcomeFilmState extends State<WelcomeFilm>
    with TickerProviderStateMixin {
  static final _door = filmSeconds.length - 1;

  /// How long a finished page stays before the next one comes.
  static const _rests = Duration(milliseconds: 750);
  final _cast = FilmCast();
  final _pictureKey = GlobalKey();
  final _life = ValueNotifier<double>(0);
  late final AnimationController _play;
  late final Ticker _clock;
  late int _page = widget.atDoor ? _door : 0;
  int _loads = 0;
  double _heard = 0, _drag = 0;
  bool _turning = false, _waiting = false, _paused = false;
  Timer? _onward;

  /// Words that are spoken or need scrolling get all the time they need.
  bool get _hurried =>
      !_still &&
      !_paused &&
      !MediaQuery.accessibleNavigationOf(context) &&
      MediaQuery.textScalerOf(context).scale(10) < 15;

  bool get _still => KeoBong.still(context);

  @override
  void initState() {
    super.initState();
    _play = AnimationController(vsync: this, duration: _length(_page))
      ..addListener(_cue)
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed) _turnSoon();
      });
    if (widget.atDoor) {
      _rest();
    } else {
      _waiting = true;
    }
    _clock = createTicker(
      (elapsed) => _life.value = elapsed.inMicroseconds / 1e6,
    );
    unawaited(
      _cast.load(() {
        if (!mounted) return;
        setState(() => _loads++);
        if (!_waiting || !_painted(_page)) return;
        _waiting = false;
        if (!_paused) unawaited(_play.forward());
      }),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final alive = KeoBong.loops && !_still;
    if (alive && !_clock.isActive) unawaited(_clock.start());
    if (!alive && _clock.isActive) _clock.stop();
    if (_still) _rest();
  }

  @override
  void dispose() {
    _guard?.cancel();
    _onward?.cancel();
    _clock.dispose();
    _play.dispose();
    _life.dispose();
    _cast.dispose();
    super.dispose();
  }

  void _rest() {
    _waiting = false;
    _heard = double.infinity;
    _play.value = 1;
  }

  Duration _length(int page) => Duration(
    milliseconds: (filmSeconds[page] / filmPace[page] * 1000).round(),
  );

  /// The page has played to its end: the next one comes by itself.
  void _turnSoon() {
    _onward?.cancel();
    if (_turning || _page == _door || !mounted || !_hurried) return;
    if (_heard == double.infinity) return;
    _onward = Timer(_rests, () {
      if (mounted && _hurried && ModalRoute.isCurrentOf(context) != false) {
        unawaited(_next());
      }
    });
  }

  void _toggle() {
    setState(() => _paused = !_paused);
    _onward?.cancel();
    if (_paused) return _play.stop();
    if (_play.value < 1) {
      if (!_waiting) unawaited(_play.forward());
    } else {
      unawaited(_next());
    }
  }

  /// The first page needs the first paintings, the others all of them. Until
  /// then a page holds its first frame, which is where the last one rested.
  bool _painted(int page) => _loads >= (page == 0 ? 1 : 2);

  void _cue() {
    final now = _play.value * filmSeconds[_page];
    if (_turning) return;
    for (final (at, sound) in _cues[_page]) {
      if (at > _heard && at <= now) {
        unawaited(MiyoriFeedback.sound(sound, context));
        if (sound == MiyoriSound.chime || sound == MiyoriSound.thud) {
          MiyoriFeedback.light(context);
        }
      }
    }
    _heard = max(_heard, now);
  }

  /// The second half of a double tap never presses the next page's button.
  bool get _fresh => _guard?.isActive ?? false;
  Timer? _guard;

  Future<void> _next() async {
    if (_page == _door || _turning || _fresh) return;
    _onward?.cancel();
    if (!_still && !_waiting && _play.value < 1) {
      // Run out the page quickly so the next one starts where it rested.
      _turning = true;
      await _play.animateTo(1, duration: const Duration(milliseconds: 260));
      if (!mounted) return;
      _turning = false;
    }
    _show(_page + 1, play: true);
  }

  void _show(int page, {required bool play}) {
    _guard?.cancel();
    _onward?.cancel();
    _guard = Timer(const Duration(milliseconds: 350), () {});
    setState(() {
      _page = page;
      // Going on plays; going back stays there to be looked at.
      _paused = !play && !_still && page != _door;
    });
    _play.duration = _length(page);
    if (play && !_still) {
      // It lives on inside the new page the way it stands right now.
      _cast.forget(page - 1);
      _heard = 0;
      _play.value = 0;
      _waiting = !_painted(page);
      if (!_waiting) unawaited(_play.forward());
    } else {
      _rest();
    }
    if (page == _door) widget.onDoor?.call();
  }

  void _leave() {
    final box = _pictureKey.currentContext?.findRenderObject();
    widget.onStart(
      box is RenderBox && box.hasSize
          ? box.localToGlobal(filmGlass(box.size, _top(context)).$1)
          : null,
    );
  }

  /// The part of the picture under the bar with the buttons.
  double _top(BuildContext context) => MediaQuery.paddingOf(context).top + 52;

  void _back() {
    if (_page > 0 && !_turning) _show(_page - 1, play: false);
  }

  void _skip() {
    if (_turning) return;
    if (widget.onSkip case final skip?) return skip();
    _show(_door, play: true);
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final size = media.size;
    final side = size.width > size.height && size.width >= 560;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final surface = Theme.of(context).colorScheme.surface;
    final panel = Color.lerp(surface, filmGlow(_page), dark ? .10 : .34)!;
    final darkSky = _page == 3 || _page == 6;
    return PopScope(
      canPop: _page == 0 || widget.covered,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && !widget.covered) _back();
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: darkSky ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
        child: CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.arrowRight): _next,
            const SingleActivator(LogicalKeyboardKey.arrowLeft): _back,
            // At a PC the usual keys: on, back, and out to the last page.
            if (atPc) ...{
              const SingleActivator(LogicalKeyboardKey.enter): _press,
              const SingleActivator(LogicalKeyboardKey.space): _press,
              const SingleActivator(LogicalKeyboardKey.pageDown): _next,
              const SingleActivator(LogicalKeyboardKey.pageUp): _back,
              if (_page != _door || widget.onSkip != null)
                const SingleActivator(LogicalKeyboardKey.escape): _skip,
            },
          },
          child: Focus(
            autofocus: true,
            skipTraversal: true,
            child: Scaffold(
              backgroundColor: panel,
              body: GestureDetector(
                excludeFromSemantics: true,
                behavior: HitTestBehavior.translucent,
                onHorizontalDragStart: (_) => _drag = 0,
                onHorizontalDragUpdate: (d) => _drag += d.primaryDelta ?? 0,
                onHorizontalDragEnd: (d) {
                  final fling = d.primaryVelocity ?? 0;
                  if (_drag < -48 || fling < -350) {
                    unawaited(_next());
                  } else if (_drag > 48 || fling > 350) {
                    _back();
                  }
                },
                child: side
                    ? Row(
                        children: [
                          Expanded(child: _picture(media, media.padding.top)),
                          SizedBox(
                            width: (size.width * .42).clamp(
                              280.0,
                              460.0 * pcGrow(size),
                            ),
                            child: PcGrown(
                              window: size,
                              child: Builder(
                                builder: (context) =>
                                    _panel(context, panel, side: true),
                              ),
                            ),
                          ),
                        ],
                      )
                    : Column(
                        children: [
                          Expanded(
                            child: Stack(
                              clipBehavior: Clip.none,
                              children: [
                                // Runs on under the panel's round corners.
                                Positioned(
                                  left: 0,
                                  right: 0,
                                  top: 0,
                                  bottom: -24,
                                  child: _picture(media, media.padding.top),
                                ),
                              ],
                            ),
                          ),
                          ConstrainedBox(
                            constraints: BoxConstraints(
                              maxHeight: size.height * .64,
                            ),
                            child: _panel(context, panel, side: false),
                          ),
                        ],
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _picture(MediaQueryData media, double inset) {
    final strings = (
      question: context.miyoriLabel(
        'Which drink do you order when you cannot decide?',
      ),
      answer: context.miyoriLabel('Bubble tea'),
    );
    return Stack(
      children: [
        Positioned.fill(
          child: ExcludeSemantics(
            child: RepaintBoundary(
              child: AnimatedBuilder(
                animation: Listenable.merge([_play, _life]),
                builder: (context, _) => CustomPaint(
                  key: _pictureKey,
                  painter: FilmPainter(
                    cast: _cast,
                    page: _page,
                    time: _play.value * filmSeconds[_page],
                    life: _life.value,
                    words: strings,
                    top: _top(context),
                    version: _loads,
                  ),
                ),
              ),
            ),
          ),
        ),
        Positioned(
          left: 12 + media.padding.left,
          right: 12,
          top: inset + 6,
          child: Row(
            children: [
              const Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: _LanguagePill(),
                ),
              ),
              const SizedBox(width: 8),
              if (_page != _door && !_still) ...[
                Tooltip(
                  message: context.miyoriLabel(_paused ? 'Resume' : 'Pause'),
                  child: _Pill(
                    onPressed: _toggle,
                    child: Icon(
                      _paused ? Icons.play_arrow_rounded : Icons.pause_rounded,
                      size: 22,
                      semanticLabel: context.miyoriLabel(
                        _paused ? 'Resume' : 'Pause',
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
              ],
              if (_page != _door)
                _Pill(
                  onPressed: _skip,
                  child: Text(context.miyoriLabel('Skip')),
                ),
            ],
          ),
        ),
      ],
    );
  }

  /// The page's button.
  void _press() {
    if (_page != _door) {
      unawaited(_next());
    } else if (!_fresh) {
      _leave();
    }
  }

  Widget _panel(BuildContext context, Color color, {required bool side}) {
    final strings = MiyoriStrings.of(context);
    final door = _page == _door;
    final length = _still ? Duration.zero : const Duration(milliseconds: 420);
    final button = CandyButton(
      key: const ValueKey('film-button'),
      label: Text(
        door ? widget.startLabel : context.miyoriLabel('Next'),
        textAlign: TextAlign.center,
      ),
      icon: Icon(door ? widget.startIcon : Icons.arrow_forward_rounded),
      onPressed: _press,
    );
    final words = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (door)
          _words(strings.tagline.replaceAll('\n', ' '), null)
        else
          // Every page takes the room of the longest one, so the picture
          // keeps its size.
          Stack(
            alignment: Alignment.center,
            children: [
              for (final (title, line) in _pages)
                Visibility(
                  visible: false,
                  maintainSize: true,
                  maintainAnimation: true,
                  maintainState: true,
                  child: _words(
                    context.miyoriLabel(title),
                    context.miyoriLabel(line),
                    measure: true,
                  ),
                ),
              _words(
                context.miyoriLabel(_pages[_page].$1),
                context.miyoriLabel(_pages[_page].$2),
              ),
            ],
          ),
      ],
    );
    // An AnimatedSize with no duration breaks its own layout.
    Widget grow(Widget child) => _still
        ? child
        : AnimatedSize(
            duration: length,
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: child,
          );
    return AnimatedContainer(
      duration: length,
      decoration: BoxDecoration(
        color: color,
        borderRadius: side
            ? null
            : const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: SafeArea(
        top: side,
        left: false,
        child: Align(
          heightFactor: side ? null : 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: grow(
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _Hearts(page: _page, length: length),
                    const SizedBox(height: 10),
                    Flexible(child: SingleChildScrollView(child: words)),
                    const SizedBox(height: 14),
                    button,
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _words(String title, String? line, {bool measure = false}) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final roomy = MediaQuery.sizeOf(context).shortestSide >= 700;
    final style =
        (roomy
                ? theme.textTheme.displaySmall!
                : theme.textTheme.headlineMedium!)
            .copyWith(
              fontFamily: KeoBong.display,
              fontWeight: FontWeight.w800,
              height: 1.08,
              color: dark ? theme.colorScheme.onSurface : KeoBong.keyword,
            );
    final still = measure || _still;
    final body = Text(
      line ?? '',
      textAlign: TextAlign.center,
      style: theme.textTheme.bodyLarge!.copyWith(
        fontWeight: FontWeight.w600,
        height: 1.35,
        color: dark ? theme.colorScheme.onSurfaceVariant : KeoBong.ink,
      ),
    );
    return Column(
      key: measure ? null : ValueKey(title),
      mainAxisSize: MainAxisSize.min,
      children: [
        // The headline grows less than the text around it, so a word stays
        // whole.
        MediaQuery.withClampedTextScaling(
          maxScaleFactor: 1.4,
          child: Semantics(
            header: !measure,
            liveRegion: !measure,
            child: still
                ? Text(title, textAlign: TextAlign.center, style: style)
                : KineticText(
                    title,
                    textAlign: TextAlign.center,
                    effect: Kinetic.pop,
                    style: style,
                  ),
          ),
        ),
        if (line != null) ...[
          const SizedBox(height: 6),
          if (still) body else StaggerIn(index: 2, child: body),
        ],
      ],
    );
  }
}

/// A heart for each page: how far the film is.
class _Hearts extends StatelessWidget {
  const _Hearts({required this.page, required this.length});
  final int page;
  final Duration length;

  @override
  Widget build(BuildContext context) => Semantics(
    label: MiyoriStrings.of(context).stepOf(page + 1, filmSeconds.length),
    excludeSemantics: true,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < filmSeconds.length; i++)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: AnimatedScale(
              duration: length,
              curve: Curves.easeOutBack,
              scale: i == page ? 1 : .68,
              child: AnimatedOpacity(
                duration: length,
                opacity: i <= page ? 1 : .32,
                child: Image.asset(
                  'assets/illustrations/keobong/stickers/sticker-heart.webp',
                  width: 22,
                  height: 22,
                  cacheWidth: 96,
                  errorBuilder: (_, _, _) =>
                      const SizedBox.square(dimension: 22),
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

/// A small white control that stays readable over any sky.
class _Pill extends StatelessWidget {
  const _Pill({required this.child, required this.onPressed});
  final Widget child;
  final VoidCallback onPressed;

  static ButtonStyle get style => TextButton.styleFrom(
    backgroundColor: Colors.white.withValues(alpha: .88),
    foregroundColor: KeoBong.keyword,
    minimumSize: const Size(56, 40),
    padding: const EdgeInsets.symmetric(horizontal: 14),
    shape: const StadiumBorder(),
    textStyle: const TextStyle(
      fontFamily: KeoBong.body,
      fontWeight: FontWeight.w800,
      fontSize: 15,
    ),
  );

  @override
  Widget build(BuildContext context) => MediaQuery.withClampedTextScaling(
    maxScaleFactor: 1.5,
    child: TextButton(style: style, onPressed: onPressed, child: child),
  );
}

class _LanguagePill extends StatelessWidget {
  const _LanguagePill();

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final strings = MiyoriStrings.of(context);
    final saved = world.preferences['language'];
    final options = {
      'system': strings.automatic,
      'en': 'English',
      'vi': 'Tiếng Việt',
    };
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.5,
      child: MenuAnchor(
        menuChildren: [
          for (final MapEntry(key: code, value: name) in options.entries)
            MenuItemButton(
              leadingIcon: Icon(
                (options.containsKey(saved) ? saved : 'system') == code
                    ? Icons.check_rounded
                    : null,
              ),
              onPressed: () =>
                  protect(context, () => world.setting('language', code)),
              child: Text(name),
            ),
        ],
        builder: (context, menu, _) => Tooltip(
          message: strings.languageLabel,
          child: TextButton.icon(
            style: _Pill.style,
            icon: const Icon(Icons.language_rounded, size: 20),
            label: Text(
              strings.vi ? 'Tiếng Việt' : 'English',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            onPressed: () => menu.isOpen ? menu.close() : menu.open(),
          ),
        ),
      ),
    );
  }
}

/// The film again, from Settings: it changes nothing and ends where it began.
class WelcomeReplay extends StatelessWidget {
  const WelcomeReplay({super.key});

  @override
  Widget build(BuildContext context) {
    void leave() => Navigator.of(context).pop();
    return WelcomeFilm(
      startLabel: context.miyoriLabel('Back to Miyori'),
      onStart: (_) => leave(),
      onSkip: leave,
    );
  }
}
