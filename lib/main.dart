import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' show max;

import 'package:app_links/app_links.dart';
import 'package:cryptography/cryptography.dart';
import 'package:material_ui/material_ui.dart';

import 'core/cloud_avatar.dart' show myAvatar, partnerAvatar;

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:quick_actions/quick_actions.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:sqflite/sqflite.dart' as mobile show databaseFactory;

import 'core/app_lock.dart';
import 'core/cloud_account.dart';
import 'core/cloud_link.dart';
import 'core/desk.dart';
import 'core/device.dart';
import 'core/destination.dart';
import 'core/model.dart';
import 'core/diagnostics.dart';
import 'core/premium.dart';
import 'core/storage.dart';
import 'ui/app_lock.dart';
import 'ui/booth.dart';
import 'ui/brush.dart';
import 'ui/cloud_booth_page.dart';
import 'ui/cloud_space.dart';
import 'ui/wishlist.dart';
import 'ui/playlist.dart';
import 'ui/firsts.dart';
import 'ui/partner_care.dart';
import 'ui/passport.dart';
import 'ui/virtual_gifts.dart';
import 'ui/challenges.dart';
import 'ui/relationship_book.dart';
import 'ui/voice.dart';
import 'ui/wrapped.dart';
import 'ui/date_planner.dart';
import 'ui/scrapbook.dart';
import 'ui/wallpaper.dart';
import 'ui/coupons.dart';
import 'ui/connect.dart';
import 'ui/couple_journal.dart';
import 'ui/daily_question.dart';
import 'ui/design.dart';
import 'ui/desk.dart';
import 'ui/focus_ring.dart';
import 'ui/haptics.dart' show effectsSetting;
import 'ui/home.dart';
import 'ui/inbox.dart';
import 'ui/incoming_share.dart';
import 'ui/journal.dart';
import 'ui/painted.dart';
import 'ui/paywall.dart';
import 'ui/plans.dart';
import 'ui/platform_settings.dart';
import 'ui/post.dart';
import 'ui/reminder_access.dart';
import 'ui/transfer.dart';
import 'ui/thumb_kiss.dart';
import 'ui/together.dart';
import 'ui/today_mood.dart';
import 'ui/world_views.dart';
import 'ui/strings.dart';
import 'core/cloud_sky.dart';
import 'core/cloud_widget_feed.dart';
import 'core/cloud_memories.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  if (Platform.isAndroid) unawaited(_requestHighRefreshRate());
  trackTaps();
  unawaited(Painted.warm());
  // Keep a content-free trail of recent failures for "Copy diagnostic info".
  final previous = FlutterError.onError;
  FlutterError.onError = (details) {
    Diagnostics.record(details.exception, where: 'flutter');
    previous?.call(details);
  };
  WidgetsBinding.instance.platformDispatcher.onError = (error, stack) {
    Diagnostics.record(error, where: 'platform');
    return false;
  };
  runApp(const Bootstrap());
}

Future<void> _requestHighRefreshRate() async {
  try {
    await const MethodChannel('miyori/display')
        .invokeMethod<void>('requestHighRefreshRate');
  } on PlatformException {
    // Refresh rate is a best-effort display preference.
  } on MissingPluginException {
    // The native bridge is optional for this engine.
  }
}

class Bootstrap extends StatefulWidget {
  const Bootstrap({super.key});
  @override
  State<Bootstrap> createState() => _BootstrapState();
}

class _BootstrapState extends State<Bootstrap> {
  World? world;
  CloudAccount? cloud;
  bool error = false;
  bool _showProgress = false;
  Timer? _progressTimer;
  SkySync? sky;
  @override
  void initState() {
    super.initState();
    // Open the vault now, in parallel with the first frame (the engine's
    // first frame alone takes several hundred milliseconds on a slow GPU),
    // so the tabs exist as early as possible: a tap before then has nothing
    // to land on.
    unawaited(start());
  }

  Future<void> start() async {
    _progressTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _showProgress = true);
    });
    try {
      const secure = FlutterSecureStorage();
      // Legacy key clean-up: off the start-up path.
      unawaited(secure.delete(key: 'miyori/supabase').catchError((_) {}));
      var encoded = await secure.read(key: 'miyori/vault');
      if (encoded == null) {
        encoded = base64Encode(newKey());
        await secure.write(key: 'miyori/vault', value: encoded);
      }
      final support = await getApplicationSupportDirectory();
      final vault = await Vault.open(
        // sqflite itself has no Windows side.
        onPc ? databaseFactoryFfi : mobile.databaseFactory,
        support.path,
        SecretKey(base64Decode(encoded)),
      );
      final model = World(vault);
      await model.initialize();
      if (!mounted) return;
      _progressTimer?.cancel();
      setState(() => world = model);
      if (CloudAccount.configured) {
        await CloudMemoryHub.prepare();
        if (!mounted) return;
        unawaited(startCloud(model));
      }
    } catch (_) {
      _progressTimer?.cancel();
      if (mounted) setState(() => error = true);
    }
  }

  Future<void> startCloud(World model) async {
    try {
      final account = await CloudAccount.open(model);
      if (mounted) {
        setState(() => cloud = account);
        if (account != null) {
          final sync = sky = SkySync(
            model,
            () => account.plans,
            sealed: account.sealed,
          );
          account.addListener(sync.schedule);
          account.sealed.addListener(sync.schedule);
          model.addListener(sync.schedule);
        }
      } else {
        account?.dispose();
      }
    } catch (_) {
      // Cloud initialization is optional. Keep encrypted local access available.
    }
  }

  @override
  void dispose() {
    _progressTimer?.cancel();
    cloud?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final model = world;
    if (model != null) {
      return _FirstLight(
        child: Miyori(world: model, cloud: cloud),
      );
    }
    return MaterialApp(
      title: 'Miyori',
      debugShowCheckedModeBanner: false,
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      supportedLocales: const [Locale('en'), Locale('vi')],
      theme: miyoriTheme(Brightness.light),
      darkTheme: miyoriTheme(Brightness.dark),
      home: Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Miyori',
                style: TextStyle(
                  fontFamily: KeoBong.display,
                  fontWeight: FontWeight.w800,
                  fontSize: 44,
                ),
              ),
              const SizedBox(height: 16),
              if (error) ...[
                const LocalizedText('The local space could not be opened.'),
                TextButton(
                  onPressed: () {
                    setState(() {
                      error = false;
                      _showProgress = false;
                    });
                    unawaited(start());
                  },
                  child: const LocalizedText('Try again'),
                ),
              ] else if (_showProgress)
                const SizedBox.square(
                  dimension: 24,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The app fades up once as it opens, instead of cutting in. It is there and
/// can be touched from its first frame.
class _FirstLight extends StatelessWidget {
  const _FirstLight({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final platform = View.of(context).platformDispatcher;
    if (platform.accessibilityFeatures.disableAnimations) return child;
    return ColoredBox(
      color: platform.platformBrightness == Brightness.dark
          ? MiyoriPalette.rose.night
          : MiyoriPalette.rose.surface,
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOut,
        builder: (context, t, child) => Opacity(opacity: t, child: child),
        child: child,
      ),
    );
  }
}

class Miyori extends StatefulWidget {
  const Miyori({
    super.key,
    required this.world,
    this.cloud,
    this.platform = true,
    this.authenticate,
  });
  final World world;
  final CloudAccount? cloud;
  final bool platform;
  final DeviceAuthentication? authenticate;
  @override
  State<Miyori> createState() => _MiyoriState();
}

class _MiyoriState extends State<Miyori> with WidgetsBindingObserver {
  final navigator = GlobalKey<NavigatorState>();
  late final AppLock lock = AppLock(world, authenticate: widget.authenticate);
  ({String link, bool trusted})? deferredDestination;

  /// A link that arrived before the space existed. It opens once onboarding
  /// (or a restore) creates the space.
  ({String link, bool trusted})? setupDestination;
  bool? _nativeShield;
  late final premium = Premium(cache: VaultEntitlementCache(world.vault));
  final device = DeviceServices();
  StreamSubscription<Uri>? links;
  String? lastLink;
  ({bool available, String language})? shortcutsPublished;
  bool shortcutBusy = false;
  late bool _hadSpace;
  final sharedFiles = IncomingContent();
  final shortcuts = const QuickActions();
  DateTime? lastLinkTime;
  World get world => widget.world;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    lock.addListener(_accessChanged);
    device.remoteUnread = () {
      final alerts = widget.cloud?.alerts;
      return alerts == null || !alerts.signedIn
          ? null
          : (count: alerts.unread, events: alerts.unreadEvents);
    };
    device.cloudFeed = () => cloudWidgetFeed(widget.cloud);
    widget.cloud?.addListener(_cloudChanged);
    _hadSpace = world.exists;
    world.addListener(_openAfterSetup);
    if (!widget.platform) return;
    world.addListener(refreshDevice);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(launch());
    });
  }

  @override
  void didUpdateWidget(Miyori oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (identical(oldWidget.cloud, widget.cloud)) return;
    oldWidget.cloud?.removeListener(_cloudChanged);
    widget.cloud?.addListener(_cloudChanged);
    _attachBilling();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _cloudChanged();
    });
  }

  void _cloudChanged() {
    if (widget.cloud?.takePushOpen() case (:final notice)?) {
      unawaited(_openPush(notice));
    }
    refreshDevice();
  }

  /// A tapped push opens what it is about; Activity when that is not known.
  Future<void> _openPush(String? id) async {
    final cloud = widget.cloud;
    // On a slow connection the page takes a moment; say that the tap counted.
    var said = false;
    final slow = Timer(const Duration(milliseconds: 900), () {
      final context = navigator.currentContext;
      if (context == null || lock.locked || !lock.active) return;
      said = true;
      note(context, 'Opening your partner’s update…');
    });
    final notice = id == null || cloud == null
        ? null
        : await cloud.pushedNotice(id);
    slow.cancel();
    if (!mounted) return;
    if (said && navigator.currentContext != null) {
      ScaffoldMessenger.of(navigator.currentContext!).hideCurrentSnackBar();
    }
    if (notice != null) {
      unawaited(cloud!.alerts.read(notice).catchError((Object _) {}));
    }
    final target = notice == null ? null : noticeDestination(notice, cloud);
    openDestination(
      (target ?? const AppDestination(Destination.activity)).link,
    );
  }

  Future<void> launch() async {
    try {
      final appLinks = AppLinks();
      links = appLinks.uriLinkStream.listen(
        (uri) => openDestination(uri.toString()),
      );
      final uri = await appLinks.getInitialLink();
      if (uri != null) openDestination(uri.toString());
    } catch (_) {}
    if (Platform.isAndroid) {
      try {
        final uri = await const MethodChannel('miyori/links')
            .invokeMethod<String>('takeLaunchLink');
        if (uri != null) openDestination(uri);
      } catch (_) {}
    }
    if (!onPc) {
      try {
        await shortcuts.initialize(openDestination);
        await updateShortcuts();
      } catch (_) {}
    }
    try {
      final initial = await device.initialize(
        (route) => openDestination(route, trusted: true),
      );
      if (initial != null) openDestination(initial, trusted: true);
    } catch (_) {}
    if (Platform.isAndroid || Platform.isIOS) {
      sharedFiles.listen(
        navigator,
        canReview: () => lock.active && !lock.locked,
      );
    }
    unawaited(premium.initialize());
    _attachBilling();
    refreshDevice();
  }

  void _attachBilling() => premium.attach(
    widget.cloud == null ? null : SupabaseBilling.shared(changes: widget.cloud),
  );

  void refreshDevice() {
    final hasSpace = world.exists;
    if (_hadSpace && !hasSpace) unawaited(sharedFiles.clear());
    _hadSpace = hasSpace;
    unawaited(device.update(world));
    unawaited(updateShortcuts());
    unawaited(_updateShield());
    if (hasSpace) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) sharedFiles.review(heldOnly: true);
      });
    }
  }

  void _openAfterSetup() {
    final next = setupDestination;
    if (next == null || !world.exists) return;
    setupDestination = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) openDestination(next.link, trusted: next.trusted);
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  Future<void> _updateShield() async {
    if (!widget.platform || (!Platform.isAndroid && !Platform.isIOS && !onPc)) {
      return;
    }
    final enabled = lock.enabled;
    if (enabled == _nativeShield) return;
    _nativeShield = enabled;
    try {
      await const MethodChannel('miyori/privacy')
          .invokeMethod<void>('protect', enabled);
    } catch (_) {
      if (_nativeShield == enabled) _nativeShield = null;
    }
  }

  void _accessChanged() {
    unawaited(_updateShield());
    widget.cloud?.presence.unlocked(lock.active && !lock.locked);
    if (lock.coversContent) FocusManager.instance.primaryFocus?.unfocus();
    if (!lock.active || lock.locked) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !lock.active || lock.locked) return;
      final next = deferredDestination;
      deferredDestination = null;
      if (next != null) openDestination(next.link, trusted: next.trusted);
      sharedFiles.review();
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  Future<void> updateShortcuts() async {
    if (onPc) return;
    final available = world.exists;
    final language =
        world.language ??
        WidgetsBinding.instance.platformDispatcher.locale.languageCode;
    final signature = (available: available, language: language);
    if (shortcutBusy || shortcutsPublished == signature) return;
    shortcutBusy = true;
    final vi = language == 'vi';
    try {
      if (available) {
        final count = Platform.isIOS
            ? 4
            : await const MethodChannel('miyori/launcher')
                      .invokeMethod<int>('shortcutLimit') ??
                  0;
        final options = <ShortcutItem>[
          ShortcutItem(
            type: const AppDestination(Destination.checkin).link,
            icon: Platform.isAndroid ? 'ic_shortcut_checkin' : null,
            localizedTitle: vi ? 'Cảm xúc hôm nay' : 'Today’s mood',
          ),
          ShortcutItem(
            type: const AppDestination(Destination.ping).link,
            icon: Platform.isAndroid ? 'ic_shortcut_ping' : null,
            localizedTitle: vi ? 'Gửi lời yêu thương' : 'Love Ping',
          ),
          ShortcutItem(
            type: const AppDestination(Destination.memories).link,
            icon: Platform.isAndroid ? 'ic_shortcut_memories' : null,
            localizedTitle: vi ? 'Kỷ niệm' : 'Memories',
          ),
          ShortcutItem(
            type: const AppDestination(Destination.calendar).link,
            icon: Platform.isAndroid ? 'ic_shortcut_calendar' : null,
            localizedTitle: vi ? 'Lịch của hai đứa' : 'Calendar',
          ),
          ShortcutItem(
            type: const AppDestination(Destination.booth).link,
            icon: Platform.isAndroid ? 'ic_shortcut_booth' : null,
            localizedTitle: 'Photobooth',
          ),
          ShortcutItem(
            type: const AppDestination(Destination.goals).link,
            icon: Platform.isAndroid ? 'ic_shortcut_goals' : null,
            localizedTitle: vi ? 'Điều muốn làm cùng nhau' : 'Bucket list',
          ),
        ];
        await shortcuts.setShortcutItems(options.take(count).toList());
      } else {
        await shortcuts.clearShortcutItems();
      }
      shortcutsPublished = signature;
    } catch (_) {
      // Launchers can omit quick actions.
    } finally {
      shortcutBusy = false;
    }
    if (mounted &&
        (available != world.exists ||
            language !=
                (world.language ??
                    WidgetsBinding
                        .instance
                        .platformDispatcher
                        .locale
                        .languageCode))) {
      unawaited(updateShortcuts());
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    lock.visibility(state);
    // A PC window that lost the focus is still on the screen.
    widget.cloud?.foreground(
      state == AppLifecycleState.resumed ||
          onPc && state == AppLifecycleState.inactive,
    );
    if (widget.platform && state == AppLifecycleState.resumed) {
      world.refreshDate();
      unawaited(premium.refresh());
      unawaited(device.reloadTimezone().then((_) => refreshDevice()));
    }
  }

  void openDestination(String raw, {bool trusted = false}) {
    final destination = AppDestination.parse(raw);
    final invite = CloudLink.inviteCode(raw);
    if ((destination == null && invite == null) || !mounted) return;
    if (lock.locked || !lock.active) {
      deferredDestination = (link: raw, trusted: trusted);
      return;
    }
    final now = DateTime.now();
    final link = destination?.link ?? raw;
    if (link == lastLink &&
        lastLinkTime != null &&
        now.difference(lastLinkTime!).inSeconds < 2) {
      return;
    }
    lastLink = link;
    lastLinkTime = now;
    void push() {
      final nav = navigator.currentState;
      if (!mounted || nav == null) return;
      if (lock.locked || !lock.active) {
        lastLink = null;
        deferredDestination = (link: raw, trusted: trusted);
        return;
      }
      if (invite != null) {
        nav.push(
          MaterialPageRoute<void>(
            builder: (_) => CloudSpaceView(inviteCode: invite),
          ),
        );
        return;
      }
      if (destination == null) return;
      if (!world.exists && destination.kind != Destination.transfer) {
        // Keep the link through onboarding instead of dropping it.
        setupDestination = (link: raw, trusted: trusted);
        lastLink = null;
        note(
          nav.context,
          'Finish setting up your space. Miyori will open this link next.',
        );
        return;
      }
      final selection = destination.target;
      final item = selection == null ? null : world.entry(selection);
      final unavailable =
          destination.space != null && destination.space != world.space?.id ||
          selection != null &&
              destination.kind != Destination.cloudBooth &&
              (item == null ||
                  item.deleted ||
                  item.isPrivate && !trusted ||
                  !destination.recordKinds.contains(item.kind));
      final Widget screen;
      if (unavailable) {
        screen = const Frame(
          title: 'Item unavailable',
          localizeTitle: true,
          children: [
            Empty(
              'This item is unavailable',
              'It may have been removed or stored on another device. You can open a shared package from Settings.',
              Icons.link_off,
              localize: true,
            ),
          ],
        );
      } else {
        screen = switch (destination.kind) {
          Destination.world => Home(device: device, openLink: openDestination),
          Destination.transfer => const TransferView(),
          Destination.activity => Inbox(
            open: openDestination,
            showImported: true,
          ),
          Destination.counter => const RelationshipTimeline(),
          Destination.ping => LovePing(sendHeartbeat: destination.heartbeat),
          Destination.thumbKiss =>
            widget.cloud?.paired == true
                ? const ThumbKissPage()
                : const LovePing(),
          Destination.booth =>
            item == null ? const Booth() : BoothSession(item.id),
          Destination.cloudBooth => CloudBoothLinkPage(selection!),
          // Daily check-in became Today's mood.
          Destination.checkin => const MoodPage(),
          Destination.memories => const Memories(),
          Destination.onThisDay => const Memories(onThisDay: true),
          Destination.journal => const CoupleJournal(),
          Destination.journalEntry => JournalEntryView(item!.id),
          Destination.together => const TogetherDirectory(),
          Destination.questions => const DailyQuestion(),
          Destination.dates => const DatePlannerPage(),
          // Widgets live on a phone's home screen.
          Destination.widgets =>
            onPc ? SettingsView(device) : const WidgetSettings(),
          Destination.us => WorldDirectory(device: device),
          Destination.memory => MemoryDetail(item!.id),
          Destination.calendar => const CalendarView(),
          Destination.event => EventDetail(
            item!.id,
            destination.occurrence ?? item.date,
          ),
          Destination.goals => const Goals(),
          Destination.goal => GoalDetail(item!.id),
          Destination.capsules => const Capsules(),
          Destination.capsule => CapsuleDetail(item!.id),
          Destination.letters => const Letters(),
          Destination.letter => LetterDetail(item!.id),
          Destination.tree => const TreeView(),
          Destination.avatar => const Avatars(),
          Destination.milestone => MilestoneDetail(item!.id),
          Destination.wishlistItem => WishDetail(item!.id),
          Destination.playlist => PlaylistDetail(item!.id),
          Destination.firsts => const OurFirsts(),
          Destination.firstMoment => FirstMomentDetail(item!.id),
          Destination.coupons => const LoveCoupons(),
          Destination.coupon => LoveCouponDetail(item!.id),
          Destination.partnerCare ||
          Destination.careDetails => const PartnerCare(),
          Destination.passport => const CouplePassport(),
          Destination.passportEntry => PassportDetail(item!.id),
          Destination.gifts => const VirtualGifts(),
          Destination.gift => VirtualGiftDetail(item!.id),
          Destination.wrapped => const LoveWrapped(),
          Destination.challenges => const Challenges(),
          Destination.challenge => ChallengeDetail(item!.id),
          Destination.relationshipBook => const RelationshipBookPage(),
          Destination.voiceNotes => const VoiceOfLovePage(),
          Destination.scrapbook => const ScrapbookLibrary(),
          Destination.wallpapers => const CoupleWallpapers(),
        };
      }
      if (screen case final KeptPage kept) {
        nav.restorablePush(kept.keptRoute);
      } else {
        nav.push(MaterialPageRoute<void>(builder: (_) => screen));
      }
    }

    if (navigator.currentState == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => push());
      WidgetsBinding.instance.scheduleFrame();
    } else {
      push();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    world.removeListener(refreshDevice);
    world.removeListener(_openAfterSetup);
    widget.cloud?.removeListener(_cloudChanged);
    links?.cancel();
    sharedFiles.dispose();
    lock.removeListener(_accessChanged);
    lock.dispose();
    premium.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => WorldScope(
    world: world,
    child: CloudScope(
      account: widget.cloud,
      child: PremiumScope(
        premium: premium,
        child: Builder(
          builder: (context) {
            final active = WorldScope.of(context);
            final palette = MiyoriPalette.parse(active.preferences['palette']);
            return AppLockScope(
              lock: lock,
              child: ReminderAccessScope(
                access: device.reminderAccess,
                child: MaterialApp(
                  title: 'Miyori',
                  scrollBehavior: onPc ? const DeskScroll() : null,
                  navigatorKey: navigator,
                  restorationScopeId: 'miyori',
                  debugShowCheckedModeBanner: false,
                  localizationsDelegates: GlobalMaterialLocalizations.delegates,
                  supportedLocales: const [Locale('en'), Locale('vi')],
                  locale: switch (active.preferences['language']) {
                    'vi' => const Locale('vi'),
                    'en' => const Locale('en'),
                    _ => null,
                  },
                  builder: (context, child) {
                    Widget gate = PrivacyGate(
                      lock: lock,
                      // Another palette, light or dark: painted over the
                      // whole app with a brush.
                      child: PaintOver(
                        look: (palette, Theme.of(context).brightness),
                        child: FocusRing(child: AvatarAutoShare(child: child!)),
                      ),
                    );
                    if (onPc) {
                      gate = DeskBack(navigator: navigator, child: gate);
                    }
                    // Effects: Off runs the app as if the OS asked for
                    // reduced motion (every KeoBong.still check follows).
                    if (active.preferences[effectsSetting] != 'off') {
                      return gate;
                    }
                    return MediaQuery(
                      data: MediaQuery.of(context)
                          .copyWith(disableAnimations: true),
                      child: gate,
                    );
                  },
                  // The brush uncovers the finished look, not one on its way.
                  themeAnimationDuration: Duration.zero,
                  theme: miyoriTheme(Brightness.light, palette: palette),
                  darkTheme: miyoriTheme(Brightness.dark, palette: palette),
                  themeMode: switch (active.preferences['theme']) {
                    'Dark' => ThemeMode.dark,
                    'Light' => ThemeMode.light,
                    _ => ThemeMode.system,
                  },
                  home: active.exists
                      ? Shell(device: device, openLink: openDestination)
                      : const Welcome(),
                ),
              ),
            );
          },
        ),
      ),
    ),
  );
}

class Shell extends StatefulWidget {
  const Shell({super.key, required this.device, required this.openLink});
  final DeviceServices device;
  final void Function(String) openLink;
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell>
    with RestorationMixin, SingleTickerProviderStateMixin {
  final selected = RestorableInt(0);

  // The tab left and the tab opened pass each other a few pixels sideways, so
  // the page is never empty between them. Every tab stays built: it keeps its
  // state and scroll position.
  late final _tabIn = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
    value: 1,
  );
  int? _leaving;

  Future<void> _select(int index) async {
    final from = selected.value;
    if (index == from) return;
    final still = MediaQuery.disableAnimationsOf(context);
    setState(() {
      selected.value = index;
      _leaving = still ? null : from;
    });
    if (still) {
      _tabIn.value = 1;
      return;
    }
    _tabIn.value = 0;
    // The first picture of the new tab can take long: draw it, all but
    // invisible, before the time runs.
    for (var i = 0; i < 3; i++) {
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted || selected.value != index) return;
    }
    await _tabIn.forward().orCancel.catchError((_) {});
    if (mounted && selected.value == index && _tabIn.isCompleted) {
      setState(() => _leaving = null);
    }
  }

  /// One of the four tabs, [child], while it is open, leaving or put away.
  Widget _tab(int index, int open, Widget child) {
    final leaving = _leaving == index && index != open;
    final shown = index == open || leaving;
    return Offstage(
      key: ValueKey(index),
      offstage: !shown,
      child: IgnorePointer(
        ignoring: index != open,
        child: ExcludeSemantics(
          excluding: index != open,
          child: ExcludeFocus(
            excluding: index != open,
            // Tabs put away stop ticking: chibis stop blinking, skies stop
            // twinkling until the tab is shown again.
            child: TickerMode(
              enabled: shown,
              child: AnimatedBuilder(
                animation: _tabIn,
                child: RepaintBoundary(child: child),
                builder: (context, child) {
                  final t = _tabIn.value;
                  final side = open >= (_leaving ?? open) ? 1.0 : -1.0;
                  final (opacity, dx) = !shown
                      ? (1.0, 0.0)
                      : leaving
                      ? (
                          1 - Curves.easeIn.transform((t / .5).clamp(0.0, 1.0)),
                          -side * 28 * Curves.easeOutCubic.transform(t),
                        )
                      : (
                          max(
                            .01,
                            Curves.easeOut.transform((t / .7).clamp(0.0, 1.0)),
                          ),
                          side * 28 * (1 - Curves.easeOutCubic.transform(t)),
                        );
                  return Opacity(
                    opacity: opacity,
                    child: Transform.translate(
                      offset: Offset(dx, 0),
                      child: child,
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  String get restorationId => 'primary_navigation';

  @override
  void restoreState(RestorationBucket? oldBucket, bool initialRestore) =>
      registerForRestoration(selected, 'selected_v3');

  @override
  void dispose() {
    _tabIn.dispose();
    selected.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final items = _items(context);
    final wide = deskWide(context);
    final tabs = Stack(
      fit: StackFit.expand,
      children: [
        // Four tabs: today, what we write, what we do together, and us
        // (keepsakes, profile, widgets and settings).
        for (final (i, tab) in [
          Home(device: widget.device, openLink: widget.openLink),
          const CoupleJournal(),
          const TogetherDirectory(),
          WorldDirectory(device: widget.device),
        ].indexed)
          _tab(i, selected.value.clamp(0, 3), tab),
      ],
    );
    if (!wide) {
      return Scaffold(
        body: tabs,
        bottomNavigationBar: FloatingNavBar(
          selected: selected.value.clamp(0, 3),
          onSelected: _select,
          mascot: Chibi.of(myAvatar(world), mood: ChibiMood.happy, size: 34),
          items: items,
        ),
      );
    }
    return CallbackShortcuts(
      bindings: {
        for (final (i, key) in const [
          LogicalKeyboardKey.digit1,
          LogicalKeyboardKey.digit2,
          LogicalKeyboardKey.digit3,
          LogicalKeyboardKey.digit4,
        ].indexed)
          SingleActivator(key, control: true): () => _select(i),
      },
      child: Focus(
        autofocus: true,
        skipTraversal: true,
        child: Scaffold(
          body: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              CandyRail(
                items: items,
                selected: selected.value.clamp(0, 3),
                onSelected: _select,
                names: '${world.myName} & ${world.partnerName}',
                couple: [
                  Chibi.of(myAvatar(world), mood: ChibiMood.happy, size: 68),
                  Chibi.of(
                    partnerAvatar(world),
                    partner: true,
                    mood: ChibiMood.happy,
                    size: 68,
                  ),
                ],
              ),
              Expanded(child: tabs),
            ],
          ),
        ),
      ),
    );
  }

  List<FloatingNavItem> _items(BuildContext context) => [
    FloatingNavItem(
      MiyoriStrings.of(context).home,
      Icons.home_outlined,
      Icons.home_rounded,
    ),
    FloatingNavItem(
      context.miyoriLabel('Journal'),
      Icons.menu_book_outlined,
      Icons.menu_book_rounded,
    ),
    FloatingNavItem(
      context.miyoriLabel('Together'),
      Icons.favorite_border_rounded,
      Icons.favorite_rounded,
    ),
    FloatingNavItem(
      context.miyoriLabel('Us'),
      Icons.people_outline_rounded,
      Icons.people_alt_rounded,
    ),
  ];
}
