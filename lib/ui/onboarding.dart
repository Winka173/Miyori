import 'dart:async';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/cloud_avatar.dart' show onboardingAvatar;
import '../core/domain.dart';
import '../core/model.dart';
import 'cloud_space.dart';
import 'design.dart';
import 'focus_ring.dart';
import 'forms.dart';
import 'paywall.dart';
import 'pc_window.dart';
import 'strings.dart';
import 'transfer.dart';
import 'wardrobe.dart';
import 'wardrobe_editor.dart';
import 'welcome_film.dart';

/// First-run flow: the welcome film, then four steps (your name, your chibi,
/// your person and how the two of you connect). The draft is saved as the
/// user types, so leaving the app never loses the setup.
class Welcome extends StatefulWidget {
  const Welcome({super.key});
  @override
  State<Welcome> createState() => _WelcomeState();
}

enum _Step { hero, name, look, partner, connect }

class _WelcomeState extends State<Welcome>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  static const _draftKey = 'draft/onboarding';
  final name = TextEditingController(), partner = TextEditingController();
  DateTime date = DateTime.now();
  _Step step = _Step.hero;
  Json look = {};
  String connect = 'later';
  String? photo, _nameError;
  int _lookTick = 0;
  bool busy = false, _ready = false, _dirty = false;
  // The film was seen to its end: coming back rests on its last page.
  bool _filmSeen = false;
  // The setup opens out of the globe on the film's last page: 0 is the film,
  // 1 the setup. The film waits behind the first step for a way back.
  late final AnimationController _lens;
  // While the globe opens the film is one still picture: painting all of it
  // again under the growing hole took too long for a smooth way through.
  final _held = SnapshotController();
  Offset? _globe;
  bool _filmUp = false, _atGlobe = false;
  // Joining with a partner's code: no connect step, the cloud page opens
  // right after the space is made so the code can be entered there.
  bool _joining = false;
  World? _world;
  String? _owner;
  Timer? _draftTimer;
  final _lookScroll = ScrollController();
  final _partnerFocus = FocusNode();
  final _nameFocus = FocusNode();

  /// The partner's name once typing pauses: their look comes from it.

  @override
  void initState() {
    super.initState();
    _lens =
        AnimationController(
          vsync: this,
          duration: const Duration(milliseconds: 760),
        )..addStatusListener(
          (status) => _held.allowSnapshotting = status.isAnimating,
        );
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final world = WorldScope.of(context);
    if (_world == world && _owner == world.me) return;
    _world = world;
    _owner = world.me;
    unawaited(_restore(world, world.me));
  }

  Future<void> _restore(World world, String owner) async {
    _ready = false;
    try {
      final draft = await world.vault.setting(_draftKey, <String, dynamic>{});
      if (!mounted || _owner != owner || _world != world || world.exists) {
        return;
      }
      name.text = draft['name'] as String? ?? '';
      partner.text = draft['partner'] as String? ?? '';
      var saved = draft['step'] as int? ?? 0;
      // Drafts from the old two-page setup had names and date on page 1.
      if (saved == 1 && draft['look'] == null) {
        saved = name.text.trim().isEmpty
            ? _Step.name.index
            : partner.text.trim().isEmpty
            ? _Step.look.index
            : _Step.partner.index;
      }
      step = _Step.values[saved.clamp(0, _Step.values.length - 1)];
      date =
          DateTime.tryParse(draft['date'] as String? ?? '') ?? DateTime.now();
      final savedLook = draft['look'];
      look = savedLook is Map
          ? Json.from(savedLook)
          : {'skin': (draft['avatar'] as int? ?? 2).clamp(0, 5)};
      connect = switch (draft['connect']) {
        'cloud' => 'cloud',
        'nearby' => 'nearby',
        _ => 'later',
      };
      photo = (draft['media'] as List?)?.whereType<String>().firstOrNull;
      _filmSeen = draft['film'] == true;
      _joining = draft['joining'] == true && connect == 'cloud';
      if (_joining && step == _Step.connect) step = _Step.partner;
      _lens.value = step == _Step.hero ? 0 : 1;
    } catch (_) {
      if (mounted) note(context, 'The setup draft could not be recovered.');
    } finally {
      if (mounted && _owner == owner && _world == world) {
        setState(() => _ready = true);
      }
    }
  }

  void _changed({bool immediate = false}) {
    _dirty = true;
    _draftTimer?.cancel();
    if (immediate) {
      _flush();
    } else {
      _draftTimer = Timer(const Duration(milliseconds: 350), _flush);
    }
  }

  void _flush() {
    _draftTimer?.cancel();
    final world = _world;
    final owner = _owner;
    if (!_dirty || !_ready || world == null || owner == null || world.exists) {
      return;
    }
    _dirty = false;
    unawaited(
      world
          .writeDraft(_draftKey, owner, {
            'step': step.index,
            'name': name.text,
            'partner': partner.text,
            'date': dayKey(date),
            'look': Json.from(look),
            'connect': connect,
            'media': [?photo],
            'joining': _joining,
            'film': _filmSeen,
          })
          .catchError((Object _) {
            if (mounted) _dirty = true;
          }),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _flush();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _flush();
    _lens.dispose();
    _held.dispose();
    name.dispose();
    partner.dispose();
    _partnerFocus.dispose();
    _nameFocus.dispose();
    _lookScroll.dispose();
    super.dispose();
  }

  /// A keyboard user lands in the field of a step; a touch user is not met by
  /// the on-screen keyboard covering the picture.
  bool get _keyboardUser =>
      KeyboardUse.instance.active ||
      FocusManager.instance.highlightMode == FocusHighlightMode.traditional;

  void _go(_Step next) {
    if (busy) return;
    FocusManager.instance.primaryFocus?.unfocus();
    final keyboard = _keyboardUser;
    final opened = next != _Step.hero;
    if (opened != (step != _Step.hero)) {
      if (KeoBong.still(context)) {
        _lens.value = opened ? 1 : 0;
      } else {
        unawaited(
          (opened ? _lens.forward() : _lens.reverse()).orCancel.then(
            (_) => mounted ? setState(() {}) : null,
            onError: (Object _) {},
          ),
        );
      }
    }
    setState(() {
      step = next;
      // The film is let go once the setup is on its way.
      if (next.index > _Step.name.index) _filmUp = false;
    });
    if (keyboard) {
      final field = switch (next) {
        _Step.name => _nameFocus,
        _Step.partner => _partnerFocus,
        _ => null,
      };
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && step == next) field?.requestFocus();
      });
    }
    _changed(immediate: true);
  }

  /// Continue from [from]; a stale tap from a page that is leaving does
  /// nothing.
  void _next(_Step from) {
    if (from != step || step == _Step.connect) return;
    final strings = MiyoriStrings.of(context);
    switch (step) {
      case _Step.name when name.text.trim().isEmpty:
        setState(() => _nameError = strings.enterYourName);
      case _Step.partner when partner.text.trim().isEmpty:
        return;
      case _Step.partner when _joining:
        unawaited(_finish());
      default:
        _go(_Step.values[step.index + 1]);
    }
  }

  void _edit(String key, Object? value) {
    setState(() {
      if (value == null) {
        look.remove(key);
      } else {
        look[key] = value;
      }
      _lookTick++;
    });
    _changed(immediate: true);
  }

  /// Picks a random free look: hair, skin, colour, sometimes a costume,
  /// a pattern or accessories.
  void _surprise() {
    final random = Random();
    T one<T>(List<T> items) => items[random.nextInt(items.length)];
    final free = costumes.where((c) => !c.premium).toList();
    final next = <String, Object?>{
      'hair': one(const [0, 2]),
      'skin': random.nextInt(Chibi.skins.length),
      'clothes': random.nextInt(outfitColors.length),
      if (random.nextDouble() < .45) 'costume': one(free).id,
    };
    if (next['costume'] == null && random.nextDouble() < .35) {
      next['pattern'] = one(chibiPatterns.skip(1).toList()).$1;
      next['patternInk'] = random.nextInt(patternInks.length);
    }
    for (final slot in WearSlot.values) {
      if (random.nextDouble() < .4) {
        final items = wears.where((w) => w.slot == slot && !w.premium);
        next[slot.key] = one(items.toList()).id;
      }
    }
    setState(() {
      look = next;
      _lookTick++;
    });
    _changed(immediate: true);
  }

  int get _steps => _Step.values.length - (_joining ? 2 : 1);

  Future<void> _finish() async {
    if (busy) return;
    final world = WorldScope.of(context);
    final navigator = Navigator.of(context);
    final cloud = CloudScope.maybeOf(context) != null;
    final Widget? then = switch (connect) {
      'cloud' when cloud => const CloudSpaceView(),
      'nearby' => const TransferView(),
      _ => null,
    };
    setState(() => busy = true);
    var created = false;
    await protect(context, () async {
      await world.localSpace(
        name.text.trim(),
        partner.text.trim(),
        date,
        avatar: _myLook,
        partnerLook: _partnerLook,
        photo: photo,
      );
      created = true;
    });
    if (!created) {
      if (mounted) setState(() => busy = false);
      return;
    }
    // The app swaps this page for the home shell; the root navigator stays.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!navigator.mounted) return;
      celebrate(
        navigator.context,
        text: 'Welcome to your little world!',
        overlay: navigator.overlay,
      );
      if (then == null) return;
      // Let the celebration play over the new home before moving on.
      final wait = KeoBong.still(navigator.context)
          ? Duration.zero
          : const Duration(milliseconds: 2000);
      Future<void>.delayed(wait, () {
        if (navigator.mounted) {
          unawaited(navigator.push(MaterialPageRoute(builder: (_) => then)));
        }
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_ready) {
      return const Scaffold(
        body: Content(children: [SkeletonList(avatar: false)]),
      );
    }
    final film = step == _Step.hero || _lens.isAnimating || _filmUp;
    final setup = step != _Step.hero || _lens.isAnimating || _atGlobe;
    _filmUp = _filmUp || step == _Step.hero;
    // Only the page that is up can be touched, focused and read out.
    Widget layer(String key, bool up, bool alive, Widget child) => KeyedSubtree(
      key: ValueKey(key),
      child: TickerMode(
        enabled: alive,
        child: ExcludeFocus(
          excluding: !up,
          child: ExcludeSemantics(
            excluding: !up,
            child: IgnorePointer(ignoring: !up, child: child),
          ),
        ),
      ),
    );
    final up = step != _Step.hero;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (setup)
          layer(
            'setup',
            up,
            up || _lens.isAnimating,
            AnimatedBuilder(
              animation: _lens,
              builder: (context, child) => Transform.scale(
                scale: .9 + .1 * Curves.easeOutCubic.transform(_lens.value),
                child: child,
              ),
              child: RepaintBoundary(
                child: !atPc
                    ? _setup(context, up ? step : _Step.name)
                    : CallbackShortcuts(
                        // At a PC Esc is the way back, as the arrow at the top.
                        bindings: {
                          if (up && !busy)
                            const SingleActivator(
                              LogicalKeyboardKey.escape,
                            ): () =>
                                _go(_Step.values[step.index - 1]),
                        },
                        // The shortcuts' own node would take in the button.
                        child: Semantics(
                          explicitChildNodes: true,
                          child: PcGrown(
                            child: Builder(
                              builder: (context) =>
                                  _setup(context, up ? step : _Step.name),
                            ),
                          ),
                        ),
                      ),
              ),
            ),
          ),
        if (film)
          layer(
            'film',
            !up,
            !up,
            AnimatedBuilder(
              animation: _lens,
              builder: (context, child) => Offstage(
                offstage: _lens.isCompleted,
                child: CustomPaint(
                  foregroundPainter: _GlobeRim(_lens.value, _globe),
                  child: ClipPath(
                    clipper: _ThroughGlobe(_lens.value, _globe),
                    child: Transform.scale(
                      scale: 1 + .7 * Curves.easeInCubic.transform(_lens.value),
                      origin: _globe == null
                          ? Offset.zero
                          : _globe! -
                                MediaQuery.sizeOf(context).center(Offset.zero),
                      child: child,
                    ),
                  ),
                ),
              ),
              child: SnapshotWidget(
                controller: _held,
                mode: SnapshotMode.permissive,
                child: _film(context),
              ),
            ),
          ),
      ],
    );
  }

  Widget _film(BuildContext context) => WelcomeFilm(
    atDoor: _filmSeen,
    covered: step != _Step.hero,
    startLabel: MiyoriStrings.of(context).createSpace,
    onStart: (globe) {
      _filmSeen = true;
      _globe = globe;
      _go(_Step.name);
    },
    onDoor: () {
      _filmSeen = true;
      // The first step is laid out behind the globe before it opens.
      setState(() => _atGlobe = true);
      _changed(immediate: true);
    },
  );

  /// For someone whose partner is already here, or who comes back with a
  /// backup.
  Widget _otherWays(BuildContext context) {
    final strings = MiyoriStrings.of(context);
    final cloud = CloudScope.maybeOf(context) != null;
    void join(bool on) {
      setState(() {
        _joining = on;
        connect = on ? 'cloud' : 'later';
      });
      _changed(immediate: true);
    }

    if (_joining && cloud) {
      return Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            const LocalizedText('You will enter your invite code at the end.'),
            TextButton(
              onPressed: () => join(false),
              child: const LocalizedText('Undo'),
            ),
          ],
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Center(
        child: TextButton(
          onPressed: () => showModalBottomSheet<void>(
            context: context,
            showDragHandle: true,
            builder: (sheet) => SafeArea(
              child: ListView(
                shrinkWrap: true,
                children: [
                  if (cloud)
                    ListTile(
                      leading: const Icon(Icons.mark_email_unread_outlined),
                      title: const LocalizedText('I have an invite code'),
                      onTap: () {
                        Navigator.of(sheet).pop();
                        join(true);
                      },
                    ),
                  ListTile(
                    leading: const Icon(Icons.restore_rounded),
                    title: Text(strings.restoreBackup),
                    onTap: () {
                      Navigator.of(sheet).pop();
                      unawaited(importBackup(context));
                    },
                  ),
                  const SizedBox(height: 12),
                ],
              ),
            ),
          ),
          child: const LocalizedText('Already have a space?'),
        ),
      ),
    );
  }

  Widget _setup(BuildContext context, _Step step) {
    final still = KeoBong.still(context);
    final strings = MiyoriStrings.of(context);
    final currentStep = step;
    final page = switch (currentStep) {
      _Step.hero => const SizedBox.shrink(),
      _Step.name => _nameStep(context),
      _Step.look => _lookStep(context),
      _Step.partner => _partnerStep(context),
      _Step.connect => _connectStep(context),
    };
    // Tab goes through the step first, then Continue, then Back: starting on
    // Back sent Enter to the previous step (MINH33-miyori-02).
    Widget order(double at, Widget child) => FocusTraversalOrder(
      order: NumericFocusOrder(at),
      child: FocusTraversalGroup(child: child),
    );
    // On a phone on its side the keyboard leaves one strip: it belongs to the
    // field; Next on the keyboard goes on.
    final media = MediaQuery.of(context);
    final cramped =
        media.viewInsets.bottom > 0 &&
        media.size.height - media.viewInsets.bottom < 260;
    return PopScope(
      canPop: this.step == _Step.hero,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && this.step != _Step.hero) {
          _go(_Step.values[step.index - 1]);
        }
      },
      child: Scaffold(
        body: SafeArea(
          child: FocusTraversalGroup(
            policy: OrderedTraversalPolicy(),
            child: Column(
              children: [
                if (!cramped)
                  order(
                    3,
                    _TopBar(
                      step: step.index,
                      total: _steps,
                      label: strings.stepOf(step.index, _steps),
                      backLabel: strings.back,
                      onBack: busy
                          ? null
                          : () => _go(_Step.values[step.index - 1]),
                    ),
                  ),
                Expanded(
                  key: const ValueKey('step'),
                  child: order(
                    1,
                    AnimatedSwitcher(
                      duration: still
                          ? Duration.zero
                          : const Duration(milliseconds: 240),
                      switchInCurve: Curves.easeOutCubic,
                      switchOutCurve: Curves.easeInCubic,
                      transitionBuilder: (child, animation) {
                        final incoming = child.key == ValueKey(step);
                        return IgnorePointer(
                          ignoring: !incoming,
                          child: ExcludeFocus(
                            excluding: !incoming,
                            child: ExcludeSemantics(
                              excluding: !incoming,
                              child: FadeTransition(
                                opacity: animation,
                                child: child,
                              ),
                            ),
                          ),
                        );
                      },
                      child: KeyedSubtree(key: ValueKey(step), child: page),
                    ),
                  ),
                ),
                if (!cramped &&
                    (currentStep == _Step.name ||
                        currentStep == _Step.look ||
                        currentStep == _Step.partner))
                  order(
                    2,
                    Padding(
                      padding: const EdgeInsets.only(bottom: 16),
                      child: currentStep == _Step.partner
                          ? ValueListenableBuilder(
                              valueListenable: partner,
                              builder: (context, value, _) {
                                final missing = value.text.trim().isEmpty;
                                return Column(
                                  children: [
                                    _cta(
                                      context.miyoriLabel('Continue'),
                                      busy || missing
                                          ? null
                                          : () => _next(currentStep),
                                    ),
                                    if (missing)
                                      Padding(
                                        padding: const EdgeInsets.fromLTRB(
                                          20,
                                          4,
                                          20,
                                          0,
                                        ),
                                        child: Semantics(
                                          liveRegion: true,
                                          child: TextButton(
                                            onPressed: _focusPartnerName,
                                            child: Text(
                                              strings.enterPartnerName,
                                              textAlign: TextAlign.center,
                                            ),
                                          ),
                                        ),
                                      ),
                                  ],
                                );
                              },
                            )
                          : _cta(
                              context.miyoriLabel('Continue'),
                              busy ? null : () => _next(currentStep),
                            ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _scroll(
    List<Widget> children, {
    ScrollController? controller,
    double bottomPadding = 32,
  }) => LayoutBuilder(
    builder: (context, box) => ListView(
      controller: controller,
      padding: EdgeInsets.fromLTRB(
        max(20, (box.maxWidth - (_short ? 720 : 560)) / 2),
        0,
        max(20, (box.maxWidth - (_short ? 720 : 560)) / 2),
        bottomPadding,
      ),
      children: children,
    ),
  );

  /// A phone on its side: the picture stands beside the title and the field
  /// instead of pushing them out of view (MINH33-miyori-04).
  bool get _short => MediaQuery.sizeOf(context).height < 480;

  static const _sideStage = 250.0;

  Widget _intro(Widget stage, List<Widget> rest) => _short
      ? Row(
          children: [
            SizedBox(width: _sideStage, child: stage),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: rest,
              ),
            ),
          ],
        )
      : Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [stage, ...rest],
        );

  Widget _title(BuildContext context, String text, {String? subtitle}) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 14),
      child: Column(
        children: [
          KineticText(
            text,
            textAlign: TextAlign.center,
            style: theme.textTheme.headlineMedium!.copyWith(
              fontFamily: KeoBong.display,
              fontWeight: FontWeight.w800,
              height: 1.1,
              color: dark ? theme.colorScheme.onSurface : KeoBong.keyword,
            ),
          ),
          if (subtitle != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                subtitle,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: theme.colorScheme.onSurfaceVariant,
                  height: 1.35,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _cta(String label, VoidCallback? onPressed, {IconData? icon}) =>
      Padding(
        padding: EdgeInsets.only(top: _short ? 4 : 20),
        child: Center(
          child: CandyButton(
            label: Text(label),
            icon: Icon(icon ?? Icons.arrow_forward_rounded),
            onPressed: onPressed,
          ),
        ),
      );

  Json get _myLook => onboardingAvatar(look);

  void _focusPartnerName() {
    final field = _partnerFocus.context;
    if (field == null) return;
    unawaited(Scrollable.ensureVisible(field, alignment: .15));
    _partnerFocus.requestFocus();
  }

  /// The partner's figure for the whole setup, name or no name; it is saved
  /// with the space, so Home and Us show the same one (LAN34-miyori-03).
  Json get _partnerLook {
    final long = const {2, 3, 4}.contains((look['hair'] as num?)?.toInt());
    return {'hair': long ? 0 : 2, 'skin': 2, 'clothes': long ? 3 : 1};
  }

  /// Width of each chibi when two stand side by side on a stage.
  double _pairSize(BuildContext context) =>
      ((MediaQuery.sizeOf(context).width - 40 - 60) / 2).clamp(96.0, 150.0);

  Widget _nameStep(BuildContext context) {
    final strings = MiyoriStrings.of(context);
    return _scroll([
      _intro(
        _Stage(
          height: _short ? 176 : 250,
          children: [
            const Positioned.fill(
              child: SkyDecor([
                SparkleDeco(Offset(.2, .3), 9),
                SparkleDeco(Offset(.82, .22), 7, white: true),
                HeartDeco(Offset(.75, .5), 10),
              ]),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 14,
              child: Center(
                child: LivelyChibi(
                  Chibi.of(
                    _myLook,
                    pose: ChibiPose.wave,
                    full: true,
                    size: _short ? 112 : 170,
                  ),
                ),
              ),
            ),
            Positioned(
              top: 26,
              right: 24,
              child: ValueListenableBuilder(
                valueListenable: name,
                builder: (context, value, _) => ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 170),
                  child: Sticker(
                    value.text.trim().isEmpty
                        ? context.miyoriLabel('Hi!')
                        : strings.hello(value.text.trim()),
                  ),
                ),
              ),
            ),
          ],
        ),
        [
          _title(
            context,
            context.miyoriLabel('What should we call you?'),
            subtitle: context.miyoriLabel(
              'This is the name your partner sees.',
            ),
          ),
          CandyCard(
            child: TextFormField(
              controller: name,
              focusNode: _nameFocus,
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.next,
              onChanged: (_) {
                if (_nameError != null) setState(() => _nameError = null);
                _changed();
              },
              onFieldSubmitted: (_) => _next(_Step.name),
              decoration: InputDecoration(
                labelText: strings.yourName,
                errorText: _nameError,
              ),
              maxLength: 50,
            ),
          ),
          _otherWays(context),
        ],
      ),
    ]);
  }

  Widget _lookStep(BuildContext context) {
    final strings = MiyoriStrings.of(context);
    final world = WorldScope.of(context);
    final premium = PremiumScope.of(context);
    final preview = _Stage(
      height: 310,
      children: [
        const Positioned.fill(
          child: SkyDecor([
            SparkleDeco(Offset(.18, .24), 10),
            SparkleDeco(Offset(.84, .36), 8),
            SparkleDeco(Offset(.3, .6), 5, white: true),
          ]),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 14,
          child: Align(
            alignment: const Alignment(-.3, 1),
            child: Burst(
              trigger: _lookTick,
              radius: 90,
              child: LivelyChibi(Chibi.of(_myLook, full: true, size: 178)),
            ),
          ),
        ),
        if (photo != null)
          Positioned(
            top: 18,
            left: 20,
            child: Transform.rotate(
              angle: -.1,
              child: Container(
                width: 62,
                height: 62,
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  boxShadow: const [
                    BoxShadow(color: Color(0x22000000), blurRadius: 8),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: Image.file(
                    world.vault.file(photo!),
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => const Icon(Icons.person_outline),
                  ),
                ),
              ),
            ),
          ),
        Positioned(
          bottom: 10,
          right: 10,
          child: CandyButton(
            compact: true,
            icon: const Icon(Icons.casino_outlined),
            label: const LocalizedText('Surprise me'),
            onPressed: _surprise,
          ),
        ),
      ],
    );
    final title = _title(
      context,
      context.miyoriLabel('Make your chibi'),
      subtitle: context.miyoriLabel(
        'Hair, skin tone, outfits from around the world and little '
        'accessories. You can change it any time.',
      ),
    );
    final options = CandyCard(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      child: WardrobeEditor(
        config: _myLook,
        premium: premium.active,
        onLocked: () => page(context, const Paywall()),
        onChange: _edit,
      ),
    );
    final choosePhoto = OutlinedButton.icon(
      icon: const Icon(Icons.photo_outlined),
      label: Text(strings.chooseProfilePhoto),
      onPressed: () => protect(context, () async {
        final chosen = await pickMedia(context);
        if (mounted && chosen != null) {
          setState(() => photo = chosen);
          _changed(immediate: true);
        }
      }),
    );
    return LayoutBuilder(
      builder: (context, box) {
        if (box.maxWidth >= 760 &&
            MediaQuery.orientationOf(context) == Orientation.landscape) {
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1100),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Row(
                  children: [
                    Expanded(
                      flex: 2,
                      child: ListView(children: [title, preview, choosePhoto]),
                    ),
                    const SizedBox(width: 20),
                    Expanded(
                      flex: 3,
                      child: ListView(
                        padding: const EdgeInsets.only(top: 8, bottom: 16),
                        children: [options],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }
        return Stack(
          children: [
            _scroll([
              preview,
              title,
              options,
              const SizedBox(height: 12),
              choosePhoto,
            ], controller: _lookScroll),
            _miniLook(context),
          ],
        );
      },
    );
  }

  /// Small bust that floats in the corner once the big preview scrolls away,
  /// so wardrobe picks deep in the list still show on the chibi.
  Widget _miniLook(BuildContext context) {
    final still = KeoBong.still(context);
    return Positioned(
      top: 6,
      right: 16,
      child: ListenableBuilder(
        listenable: _lookScroll,
        builder: (context, _) {
          final show = _lookScroll.hasClients && _lookScroll.offset > 300;
          return IgnorePointer(
            child: ExcludeSemantics(
              child: AnimatedOpacity(
                opacity: show ? 1 : 0,
                duration: still
                    ? Duration.zero
                    : const Duration(milliseconds: 240),
                curve: Curves.easeOut,
                child: Container(
                  width: 92,
                  height: 92,
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: const Color(0xffe1effc),
                    shape: BoxShape.circle,
                    border: Border.all(color: KeoBong.powder, width: 3),
                    boxShadow: [
                      BoxShadow(
                        color: KeoBong.strawberry.withValues(alpha: .25),
                        blurRadius: 12,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: ClipOval(
                    child: Align(
                      alignment: Alignment.bottomCenter,
                      child: Chibi.of(_myLook, size: 72),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _partnerStep(BuildContext context) {
    final pair = _short ? 96.0 : _pairSize(context);
    final landscape =
        MediaQuery.orientationOf(context) == Orientation.landscape;
    final still = KeoBong.still(context);
    final motion = still ? Duration.zero : const Duration(milliseconds: 240);
    final strings = MiyoriStrings.of(context);
    final scheme = Theme.of(context).colorScheme;
    final today = DateTime.now();
    final days = DateTime.utc(
      today.year,
      today.month,
      today.day,
    ).difference(DateTime.utc(date.year, date.month, date.day)).inDays;
    final fields = <Widget>[
      _intro(
        ValueListenableBuilder(
          valueListenable: partner,
          builder: (context, value, _) {
            final named = value.text.trim().isNotEmpty;
            return _Stage(
              height: _short
                  ? 176
                  : landscape
                  // A chibi is taller than it is wide.
                  ? pair * 1.42 + 20
                  : 240,
              children: [
                const Positioned.fill(
                  child: SkyDecor([
                    SparkleDeco(Offset(.14, .26), 9),
                    SparkleDeco(Offset(.88, .2), 8, white: true),
                  ]),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 14,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      LivelyChibi(
                        Chibi.of(
                          _myLook,
                          pose: ChibiPose.heart,
                          full: true,
                          size: pair,
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.only(bottom: 92),
                        child: Burst(
                          trigger: named,
                          kind: BurstKind.hearts,
                          child: AnimatedScale(
                            scale: named ? 1 : .6,
                            duration: motion,
                            curve: Curves.easeOutBack,
                            child: Icon(
                              Icons.favorite_rounded,
                              size: 30,
                              color: named ? KeoBong.heart : KeoBong.powder,
                            ),
                          ),
                        ),
                      ),
                      AnimatedOpacity(
                        opacity: named ? 1 : .45,
                        duration: motion,
                        child: LivelyChibi(
                          Chibi.of(
                            _partnerLook,
                            partner: true,
                            mood: named ? ChibiMood.happy : ChibiMood.smile,
                            full: true,
                            size: pair,
                          ),
                          delay: const Duration(milliseconds: 700),
                        ),
                      ),
                    ],
                  ),
                ),
                Positioned(
                  top: _short ? 8 : 20,
                  right: _short ? 12 : 26,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 150),
                    child: Sticker(
                      named ? value.text.trim() : '?',
                      angle: -.12,
                      color: const Color(0xffd9ecff),
                      textColor: const Color(0xff1f3e5c),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
        [
          _title(
            context,
            context.miyoriLabel('And your person?'),
            subtitle: context.miyoriLabel(
              'They design their own chibi once you two are connected.',
            ),
          ),
          CandyCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextFormField(
                  controller: partner,
                  focusNode: _partnerFocus,
                  textCapitalization: TextCapitalization.words,
                  onChanged: (_) => _changed(),
                  decoration: InputDecoration(labelText: strings.partnerName),
                  maxLength: 50,
                ),
                const SizedBox(height: 4),
                OutlinedButton.icon(
                  icon: const Icon(Icons.calendar_today_outlined),
                  label: Text(
                    strings.togetherSince(
                      MaterialLocalizations.of(context).formatShortDate(date),
                    ),
                  ),
                  onPressed: () async {
                    final choice = await selectDate(
                      context,
                      initial: date,
                      past: true,
                    );
                    if (choice != null && mounted) {
                      setState(() => date = choice);
                      _changed(immediate: true);
                    }
                  },
                ),
              ],
            ),
          ),
        ],
      ),
      const SizedBox(height: 12),
      CandyCard(
        tone: CandyTone.rose,
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 18),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            RollingNumber('${max(0, days)}', size: 40),
            const SizedBox(width: 12),
            Flexible(
              child: Text(
                strings.daysSoFar(max(0, days)),
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  color: Theme.of(context).brightness == Brightness.dark
                      ? scheme.onSurface
                      : CandyTone.rose.onLight,
                ),
              ),
            ),
          ],
        ),
      ),
    ];
    return _scroll([
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: fields),
    ], bottomPadding: 48);
  }

  Widget _connectStep(BuildContext context) {
    final still = KeoBong.still(context);
    final strings = MiyoriStrings.of(context);
    final cloud = CloudScope.maybeOf(context) != null;
    final who = partner.text.trim();
    final options = [
      if (cloud)
        (
          'cloud',
          Icons.mark_email_unread_outlined,
          CandyTone.lavender,
          'Invite with a code',
          'Sign in to Miyori cloud and send a one-time code. Plans and the '
              'moments you choose stay in sync.',
        ),
      (
        'nearby',
        Icons.sync_alt_rounded,
        CandyTone.mint,
        'Pair offline',
        'Swap an encrypted file when you are together. Nothing passes '
            'through a server.',
      ),
      (
        'later',
        Icons.schedule_rounded,
        CandyTone.butter,
        'Later',
        'Start on your own and connect any time from Settings.',
      ),
    ];
    final chosen = options.any((o) => o.$1 == connect) ? connect : 'later';
    // The finish button stays pinned under the choices, so on a short phone
    // it never sits below the fold.
    return Column(
      children: [
        Expanded(
          child: _scroll([
            _Stage(
              height: 210,
              children: [
                const Positioned.fill(
                  child: SkyDecor([
                    HeartDeco(Offset(.5, .2), 16),
                    SparkleDeco(Offset(.2, .22), 8),
                    SparkleDeco(Offset(.8, .3), 9, white: true),
                  ]),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 14,
                  child: ChibiCouple(
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        LivelyChibi(
                          Chibi.of(_myLook, mood: ChibiMood.love, size: 120),
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(4, 0, 4, 54),
                          child: Burst(
                            trigger: chosen,
                            kind: BurstKind.hearts,
                            child: Icon(switch (chosen) {
                              'cloud' => Icons.cloud_rounded,
                              'nearby' => Icons.sync_alt_rounded,
                              _ => Icons.favorite_rounded,
                            }, color: KeoBong.heart),
                          ),
                        ),
                        LivelyChibi(
                          Chibi.of(
                            _partnerLook,
                            partner: true,
                            mood: ChibiMood.happy,
                            size: 120,
                          ),
                          delay: const Duration(milliseconds: 600),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            _title(
              context,
              strings.connectWith(who.isEmpty ? strings.yourPartner : who),
              subtitle: context.miyoriLabel(
                'Choose how you two share. Your space stays private either way.',
              ),
            ),
            for (final (i, (id, icon, tone, title, detail)) in options.indexed)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: StaggerIn(
                  index: i,
                  child: Semantics(
                    selected: chosen == id,
                    button: true,
                    child: CandyCard(
                      tone: tone,
                      selected: chosen == id,
                      onTap: busy
                          ? null
                          : () {
                              setState(() => connect = id);
                              _changed(immediate: true);
                            },
                      child: Row(
                        children: [
                          Icon(icon, size: 30, color: _onTone(context, tone)),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                LocalizedText(
                                  title,
                                  style: TextStyle(
                                    fontFamily: KeoBong.display,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 17,
                                    color: _onTone(context, tone),
                                  ),
                                ),
                                LocalizedText(
                                  detail,
                                  style: TextStyle(
                                    height: 1.3,
                                    color: _onTone(context, tone),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          AnimatedScale(
                            scale: chosen == id ? 1 : 0,
                            duration: still
                                ? Duration.zero
                                : const Duration(milliseconds: 260),
                            curve: Curves.easeOutBack,
                            child: Icon(
                              Icons.check_circle_rounded,
                              color: _onTone(context, tone),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: _cta(
            strings.finishSetup,
            busy ? null : _finish,
            icon: Icons.auto_awesome_rounded,
          ),
        ),
      ],
    );
  }

  static Color _onTone(BuildContext context, CandyTone tone) =>
      Theme.of(context).brightness == Brightness.dark
      ? Theme.of(context).colorScheme.onSurface
      : tone.onLight;
}

/// Back button and candy progress pills.
/// The opening that grows out of the globe, [t] 0 to 1.
Rect _opening(double t, Size size, Offset? globe) {
  final at = globe ?? size.center(Offset.zero);
  final far = [
    Offset.zero,
    Offset(size.width, 0),
    Offset(0, size.height),
    Offset(size.width, size.height),
  ].fold(0.0, (a, corner) => max(a, (corner - at).distance));
  return Rect.fromCircle(
    center: at,
    radius: Curves.easeInOutCubic.transform(t) * (far + 30),
  );
}

class _ThroughGlobe extends CustomClipper<Path> {
  const _ThroughGlobe(this.t, this.globe);
  final double t;
  final Offset? globe;

  @override
  Path getClip(Size size) {
    final path = Path()..addRect(Offset.zero & size);
    if (t == 0) return path;
    return path
      ..fillType = PathFillType.evenOdd
      ..addOval(_opening(t, size, globe));
  }

  @override
  bool shouldReclip(_ThroughGlobe old) => old.t != t || old.globe != globe;
}

/// The rim of the glass around the opening.
class _GlobeRim extends CustomPainter {
  const _GlobeRim(this.t, this.globe);
  final double t;
  final Offset? globe;

  @override
  void paint(Canvas canvas, Size size) {
    if (t == 0 || t == 1) return;
    final hole = _opening(t, size, globe);
    final show = sin(pi * sqrt(t));
    for (final (out, width, color) in [
      (9.0, 5.0, KeoBong.line),
      (3.5, 7.0, const Color(0xffcfeeff)),
    ]) {
      canvas.drawOval(
        hole.inflate(out * show),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = width * show
          ..color = color,
      );
    }
  }

  @override
  bool shouldRepaint(_GlobeRim old) => old.t != t || old.globe != globe;
}

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.step,
    required this.total,
    required this.label,
    required this.backLabel,
    required this.onBack,
  });
  final int step, total;
  final String label, backLabel;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final still = KeoBong.still(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 6, 20, 6),
      child: Row(
        children: [
          IconButton(
            tooltip: backLabel,
            icon: const Icon(Icons.arrow_back_rounded),
            onPressed: onBack,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Semantics(
              label: label,
              excludeSemantics: true,
              child: Row(
                children: [
                  for (var i = 1; i <= total; i++)
                    Expanded(
                      flex: i == step ? 3 : 2,
                      child: AnimatedContainer(
                        duration: still
                            ? Duration.zero
                            : const Duration(milliseconds: 380),
                        curve: Curves.easeOutCubic,
                        height: 10,
                        margin: const EdgeInsets.symmetric(horizontal: 3),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(6),
                          color: i <= step
                              ? KeoBong.heart
                              : scheme.outlineVariant.withValues(alpha: .5),
                          boxShadow: i == step
                              ? [
                                  BoxShadow(
                                    color: KeoBong.heart.withValues(alpha: .4),
                                    blurRadius: 8,
                                  ),
                                ]
                              : null,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Rounded sky box with a flower hill along the bottom.
class _Stage extends StatelessWidget {
  const _Stage({required this.height, required this.children});
  final double height;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: ClipRRect(
      borderRadius: BorderRadius.circular(KeoBong.cardRadius + 6),
      child: SizedBox(
        height: height,
        child: Stack(
          children: [
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: Theme.of(context).brightness == Brightness.dark
                        ? const [Color(0xff2a2440), Color(0xff3a2b44)]
                        : const [Color(0xffdff0ff), Color(0xfffde3ee)],
                  ),
                ),
              ),
            ),
            const Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: 70,
              child: FlowerHill(height: 70),
            ),
            ...children,
          ],
        ),
      ),
    ),
  );
}
