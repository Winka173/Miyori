import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:intl/intl.dart' show NumberFormat;

import 'package:in_app_purchase/in_app_purchase.dart' show ProductDetails;
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/cloud_avatar.dart';
import '../core/domain.dart';
import '../core/premium.dart';
import 'design.dart';
import 'haptics.dart';
import 'strings.dart';

class PremiumScope extends InheritedNotifier<Premium> {
  const PremiumScope({
    super.key,
    required Premium premium,
    required super.child,
  }) : super(notifier: premium);
  static Premium of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PremiumScope>()!.notifier!;
}

/// Cloud allowance in decimal units, as the stores and the server count it.
String storageLabel(int bytes) {
  String trim(double value) {
    final fixed = value.toStringAsFixed(value < 10 ? 1 : 0);
    return fixed.endsWith('.0') ? fixed.substring(0, fixed.length - 2) : fixed;
  }

  if (bytes >= 1000000000) return '${trim(bytes / 1000000000)} GB';
  if (bytes >= 1000000) return '${trim(bytes / 1000000)} MB';
  return '${trim(bytes / 1000)} KB';
}

/// One Plus period the store sells. [months] is 0 for Lifetime.
enum PlusPeriod {
  monthly(1, 'Monthly'),
  sixMonths(6, '6 months'),
  yearly(12, 'Yearly'),
  lifetime(0, 'Plus Lifetime');

  const PlusPeriod(this.months, this.label);
  final int months;
  final String label;

  ProductDetails? product(Premium premium) => switch (this) {
    monthly => premium.monthly,
    sixMonths => premium.sixMonths,
    yearly => premium.yearly,
    lifetime => premium.lifetime,
  };
}

/// A store price as money in the store's currency, for per-person hints.
/// The main price label always comes from the store as is.
String _money(ProductDetails product, double value) {
  final code = product.currencyCode.toUpperCase();
  const whole = {'VND', 'JPY', 'KRW', 'IDR', 'CLP', 'HUF'};
  return NumberFormat.currency(
    name: code,
    symbol: product.currencySymbol,
    decimalDigits: whole.contains(code) ? 0 : 2,
  ).format(value);
}

const _berry = Color(0xffe0457b);
const _plum = Color(0xff4a1630);

/// Miyori Plus: one purchase that covers both partners (V3 §14).
///
/// Follows proven couple-app paywalls: a hero with the two of you, perks
/// marked "for both", a plan picker that highlights Yearly with savings and
/// per-person prices, a plain "how sharing works" timeline, a Free/Plus
/// comparison, FAQ, and one sticky call to action. Prices are the store's.
class Paywall extends StatefulWidget {
  const Paywall({super.key});

  @override
  State<Paywall> createState() => _PaywallState();
}

class _PaywallState extends State<Paywall> {
  PlusPeriod? _picked;
  bool? _wasActive;
  final _burst = ValueNotifier<int>(0);

  @override
  void dispose() {
    _burst.dispose();
    super.dispose();
  }

  bool _canBuy(Premium premium, PlusPeriod period, bool legal) {
    if (!legal || period.product(premium) == null) return false;
    if (period == PlusPeriod.lifetime) {
      return premium.canBuyLifetime &&
          !(premium.plan == PremiumPlan.lifetime &&
              premium.source != PremiumSource.partner);
    }
    final ownSubscription =
        premium.source == PremiumSource.mine &&
        premium.plan == PremiumPlan.monthly;
    return premium.canBuyMonthly && !ownSubscription;
  }

  void _celebrateIfUnlocked(Premium premium) {
    final was = _wasActive;
    _wasActive = premium.active;
    if (was == false && premium.active) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _burst.value++;
        celebrate(
          context,
          text: context.miyoriLabel('Plus is on for both of you!'),
        );
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final premium = PremiumScope.of(context);
    _celebrateIfUnlocked(premium);
    final legal = termsUrl.isNotEmpty && privacyUrl.isNotEmpty;
    final limits = premium.cloud?.limits ?? const <PremiumPlan, int>{};
    final offered = [
      // Three plans read faster than four; the 6-month product stays in the
      // store and on the server for anyone who already has it.
      for (final period in PlusPeriod.values)
        if (period != PlusPeriod.sixMonths && period.product(premium) != null)
          period,
    ];
    final picked = offered.contains(_picked)
        ? _picked
        : offered.contains(PlusPeriod.yearly)
        ? PlusPeriod.yearly
        : offered.firstOrNull;
    final ownSubscription =
        premium.source == PremiumSource.mine &&
        premium.plan == PremiumPlan.monthly;
    return Scaffold(
      appBar: AppBar(title: const KineticText('Miyori Plus', maxLines: 1)),
      bottomNavigationBar: _Checkout(
        premium: premium,
        period: picked,
        enabled: picked != null && _canBuy(premium, picked, legal),
      ),
      body: Content(
        children: [
          _CoupleHero(premium: premium, burst: _burst),
          _StatusCard(premium: premium),
          const Section('Everything in Plus, for both of you', localize: true),
          _Perks(storage: limits[PremiumPlan.monthly]),
          const Section('Pick your plan', localize: true),
          if (!premium.signedIn)
            const _Note(
              Icons.person_outline,
              'Sign in to Miyori to subscribe to Plus.',
            ),
          for (final period in offered)
            _PlanOption(
              key: ValueKey(period),
              period: period,
              product: period.product(premium)!,
              monthly: premium.monthly,
              selected: period == picked,
              current:
                  premium.active &&
                  (period == PlusPeriod.lifetime
                      ? premium.plan == PremiumPlan.lifetime
                      : premium.plan == PremiumPlan.monthly),
              storage:
                  limits[period == PlusPeriod.lifetime
                      ? PremiumPlan.lifetime
                      : PremiumPlan.monthly],
              signedIn: premium.signedIn,
              onTap: () {
                MiyoriFeedback.light(context);
                setState(() => _picked = period);
              },
            ),
          if (!premium.configured || !legal || offered.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 4),
              child: LocalizedText('Purchases are unavailable in this build.'),
            ),
          if (premium.status.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Semantics(
                liveRegion: true,
                child: LocalizedText(premium.status),
              ),
            ),
          const Section('How sharing works', localize: true),
          const _ShareSteps(),
          const Section('Free or Plus', localize: true),
          _Compare(limits: limits, signedIn: premium.signedIn),
          const Section('Questions', localize: true),
          const _Faq(),
          const SizedBox(height: 8),
          const LocalizedText(
            'Restore from the same store account used for the purchase. Apple and Google purchases are handled separately.',
          ),
          Wrap(
            spacing: 8,
            children: [
              TextButton(
                onPressed:
                    !premium.waiting && (premium.ready || premium.signedIn)
                    ? premium.restore
                    : null,
                child: const LocalizedText('Restore purchases'),
              ),
              if (premium.configured && offered.isEmpty)
                TextButton(
                  onPressed: premium.refresh,
                  child: const LocalizedText('Refresh store'),
                ),
              if (ownSubscription)
                TextButton(
                  onPressed: () => _manageSubscription(),
                  child: const LocalizedText('Manage subscription'),
                ),
              TextButton(
                onPressed: () => openLegal(context, termsUrl, 'Terms of use'),
                child: const LocalizedText('Terms'),
              ),
              TextButton(
                onPressed: () =>
                    openLegal(context, privacyUrl, 'Privacy policy'),
                child: const LocalizedText('Privacy'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The two of you side by side, with a heart that beats between you.
class _CoupleHero extends StatelessWidget {
  const _CoupleHero({required this.premium, required this.burst});
  final Premium premium;
  final ValueListenable<int> burst;

  @override
  Widget build(BuildContext context) {
    final world = context.getInheritedWidgetOfExactType<WorldScope>()?.notifier;
    final gifted = premium.source == PremiumSource.partner;
    final title = gifted
        ? 'Your partner shared Plus with you'
        : premium.active
        ? 'Plus is on for both of you'
        : 'Plus for the two of you';
    final subtitle = gifted
        ? 'A little gift from the one you love. Enjoy every extra together.'
        : 'One purchase. Both of you get every Plus extra.';
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(30),
        child: DecoratedBox(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xffffd6e4), Color(0xffe9dcff), Color(0xffd7ecff)],
            ),
          ),
          child: Stack(
            children: [
              const Positioned.fill(
                child: SkyDecor([
                  CloudDeco(Offset(-.06, .04), 120),
                  CloudDeco(Offset(.72, 0), 110),
                  SparkleDeco(Offset(.9, .5), 9),
                  SparkleDeco(Offset(.08, .62), 7),
                  SparkleDeco(Offset(.5, .1), 5, white: true),
                ]),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
                child: Column(
                  children: [
                    SizedBox(
                      height: 150,
                      child: _DressUp(
                        builder: (context, worn, change) => Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Flexible(
                              child: _Person(
                                label: 'You',
                                child: _Changing(
                                  change: change,
                                  child: LivelyChibi(
                                    Chibi.of(
                                      _wearing(
                                        world == null ? null : myAvatar(world),
                                        worn,
                                      ),
                                      mood: ChibiMood.happy,
                                      size: 104,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.only(bottom: 56),
                              child: ValueListenableBuilder<int>(
                                valueListenable: burst,
                                builder: (context, tick, child) => Burst(
                                  trigger: tick,
                                  kind: BurstKind.hearts,
                                  count: 14,
                                  child: child!,
                                ),
                                child: const _Heartbeat(),
                              ),
                            ),
                            Flexible(
                              child: _Person(
                                label: 'Your partner',
                                child: _Changing(
                                  change: change,
                                  child: LivelyChibi(
                                    Chibi.of(
                                      _wearing(
                                        world == null
                                            ? null
                                            : partnerAvatar(world),
                                        worn,
                                      ),
                                      partner: true,
                                      mood: ChibiMood.happy,
                                      size: 104,
                                    ),
                                    delay: const Duration(milliseconds: 400),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    KineticText(
                      context.miyoriLabel(title),
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.headlineSmall!
                          .copyWith(color: _plum, fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      context.miyoriLabel(subtitle),
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: _plum),
                    ),
                    const SizedBox(height: 12),
                    Stamp(
                      haptic: false,
                      child: Sticker(
                        context.miyoriLabel('1 purchase · 2 people'),
                        angle: -.06,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The Plus outfits the two of you try on, in turn.
const _plusOutfits = ['aodai', 'party', 'astronaut'];

Json? _wearing(Json? avatar, String? costume) => costume == null
    ? avatar
    : {...normalizeAvatar(avatar ?? const {}), 'costume': costume};

/// Shows what Plus adds on the couple themselves: they try three of its
/// outfits on, twice round, and rest in their own clothes. `change` counts
/// the changes; at reduced motion they simply stand there.
class _DressUp extends StatefulWidget {
  const _DressUp({required this.builder});
  final Widget Function(BuildContext context, String? worn, int change) builder;

  @override
  State<_DressUp> createState() => _DressUpState();
}

class _DressUpState extends State<_DressUp> {
  static const _hold = Duration(milliseconds: 1700);
  Timer? _next;
  int _change = 0;

  @override
  void initState() {
    super.initState();
    if (KeoBong.loops || LivelyChibi.debugPlayIdle) {
      _next = Timer(const Duration(milliseconds: 1500), _step);
    }
  }

  void _step() {
    if (!mounted || KeoBong.still(context)) return;
    // Waits while another page or a sheet is on top.
    if (ModalRoute.of(context)?.isCurrent != false) {
      setState(() => _change++);
    }
    if (_change <= _plusOutfits.length * 2) _next = Timer(_hold, _step);
  }

  @override
  void dispose() {
    _next?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(
    context,
    _change == 0 || _change > _plusOutfits.length * 2
        ? null
        : _plusOutfits[(_change - 1) % _plusOutfits.length],
    _change,
  );
}

/// A small pop with sparkles as the clothes change.
class _Changing extends StatelessWidget {
  const _Changing({required this.change, required this.child});
  final int change;
  final Widget child;

  @override
  Widget build(BuildContext context) => Burst(
    trigger: change == 0 ? null : change,
    sound: false,
    count: 9,
    radius: 52,
    // One tree throughout, so the person stays in place and only the clothes
    // change: a new one would fade in from nothing at every change.
    child: TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: change.toDouble()),
      duration: KeoBong.still(context)
          ? Duration.zero
          : const Duration(milliseconds: 420),
      builder: (context, at, child) => Transform.scale(
        scale: 1 - .18 * (1 - Curves.easeOutBack.transform(_part(at))),
        alignment: Alignment.bottomCenter,
        child: child,
      ),
      child: child,
    ),
  );

  /// How far the latest change has come: 0 as it starts, 1 at rest.
  double _part(double at) => (1 - (change - at)).clamp(0.0, 1.0);
}

class _Person extends StatelessWidget {
  const _Person({required this.label, required this.child});
  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisAlignment: MainAxisAlignment.end,
    children: [
      Flexible(child: child),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: .85),
          borderRadius: BorderRadius.circular(99),
        ),
        child: Text(
          context.miyoriLabel(label),
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: _plum,
            fontWeight: FontWeight.w700,
            fontSize: 12,
          ),
        ),
      ),
    ],
  );
}

/// A heart that beats now and then between the two of you. It is a
/// timer-started one-shot ([AmbientPulse]), so widget tests still settle.
class _Heartbeat extends StatelessWidget {
  const _Heartbeat();

  @override
  Widget build(BuildContext context) => AmbientPulse(
    every: const Duration(milliseconds: 2200),
    length: const Duration(milliseconds: 700),
    jitter: 300,
    delay: const Duration(milliseconds: 500),
    builder: (context, t, child) {
      final beat = t < .5 ? sin(t * 2 * pi) : sin((t - .5) * 2 * pi) * .6;
      return Transform.scale(scale: 1 + beat.abs() * .22, child: child);
    },
    child: Container(
      width: 48,
      height: 48,
      decoration: const BoxDecoration(
        color: Colors.white,
        shape: BoxShape.circle,
        boxShadow: [BoxShadow(color: Color(0x33e0457b), blurRadius: 14)],
      ),
      child: const Icon(Icons.favorite, color: _berry, size: 28),
    ),
  );
}

class _Perks extends StatelessWidget {
  const _Perks({required this.storage});
  final int? storage;

  @override
  Widget build(BuildContext context) {
    final bytes = storage;
    final perks = <(IconData, String, CandyTone)>[
      // The one perk used every week leads the list.
      (
        Icons.cloud_outlined,
        bytes == null
            ? context.miyoriLabel('The largest shared cloud space')
            : '${context.miyoriLabel('Shared cloud space up to')} '
                  '${storageLabel(bytes)}',
        CandyTone.sky,
      ),
      (
        Icons.photo_camera_outlined,
        context.miyoriLabel('Every Photobooth design and frame'),
        CandyTone.rose,
      ),
      (
        Icons.print_outlined,
        context.miyoriLabel('High-resolution prints and keepsakes'),
        CandyTone.butter,
      ),
      (
        Icons.park_rounded,
        context.miyoriLabel('Special trees for your garden'),
        CandyTone.lavender,
      ),
      (
        Icons.face_retouching_natural,
        context.miyoriLabel('Extra outfits and details for your avatars'),
        CandyTone.mint,
      ),
    ];
    return Column(
      children: [
        for (final (i, perk) in perks.indexed)
          StaggerIn(
            index: i,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: CandyCard(
                tone: perk.$3,
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                child: Row(
                  children: [
                    CandyIcon(perk.$1, size: 36),
                    const SizedBox(width: 12),
                    Expanded(child: Text(perk.$2)),
                    const SizedBox(width: 8),
                    const _ForBoth(),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// A small "×2" tag: this perk unlocks for both partners.
class _ForBoth extends StatelessWidget {
  const _ForBoth();

  @override
  Widget build(BuildContext context) => Semantics(
    label: context.miyoriLabel('For both of you'),
    excludeSemantics: true,
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: _berry,
        borderRadius: BorderRadius.circular(99),
      ),
      child: const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.favorite, size: 11, color: Colors.white),
          SizedBox(width: 3),
          Text(
            '×2',
            style: TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w800,
              fontSize: 12,
            ),
          ),
        ],
      ),
    ),
  );
}

class _PlanOption extends StatelessWidget {
  const _PlanOption({
    super.key,
    required this.period,
    required this.product,
    required this.monthly,
    required this.selected,
    required this.current,
    required this.storage,
    required this.signedIn,
    required this.onTap,
  });
  final PlusPeriod period;
  final ProductDetails product;
  final ProductDetails? monthly;
  final bool selected, current, signedIn;
  final int? storage;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final still = KeoBong.still(context);
    final months = period.months;
    final base = monthly;
    final saving = months > 1 && base != null && base.rawPrice > 0
        ? (100 * (1 - product.rawPrice / (base.rawPrice * months))).round()
        : 0;
    final perPerson = months == 0
        ? '${_money(product, product.rawPrice / 2)} '
              '${context.miyoriLabel('per person, once')}'
        : '${_money(product, product.rawPrice / months / 2)} '
              '${context.miyoriLabel('per person a month')}';
    final badge = switch (period) {
      PlusPeriod.yearly => 'Most popular',
      PlusPeriod.lifetime => 'Pay once, keep forever',
      _ => null,
    };
    final per = switch (months) {
      1 => '/ month',
      6 => '/ 6 months',
      12 => '/ year',
      _ => null,
    };
    final bytes = storage;
    final speed = still ? Duration.zero : const Duration(milliseconds: 220);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Semantics(
        selected: selected,
        button: true,
        child: AnimatedScale(
          scale: selected ? 1 : .97,
          duration: speed,
          curve: Curves.easeOutBack,
          child: AnimatedContainer(
            duration: speed,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(KeoBong.cardRadius + 3),
              border: Border.all(
                color: selected ? _berry : Colors.transparent,
                width: 3,
              ),
              boxShadow: selected
                  ? const [BoxShadow(color: Color(0x40e0457b), blurRadius: 18)]
                  : const [],
            ),
            child: CandyCard(
              onTap: onTap,
              selected: current,
              tone: switch (period) {
                PlusPeriod.lifetime => CandyTone.butter,
                PlusPeriod.yearly => CandyTone.rose,
                _ => CandyTone.primary,
              },
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      AnimatedSwitcher(
                        duration: speed,
                        transitionBuilder: (child, animation) =>
                            ScaleTransition(scale: animation, child: child),
                        child: Icon(
                          selected ? Icons.favorite : Icons.favorite_border,
                          key: ValueKey(selected),
                          color: selected ? _berry : scheme.outline,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: LocalizedText(
                          period.label,
                          style: Theme.of(context).textTheme.titleMedium!
                              .copyWith(fontWeight: FontWeight.w800),
                        ),
                      ),
                      if (current)
                        Sticker(context.miyoriLabel('Your plan'))
                      else if (badge != null)
                        Sticker(context.miyoriLabel(badge), angle: .06),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      // A price never breaks inside the number; it shrinks
                      // to fit beside the period and the saving badge.
                      Flexible(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: AlignmentDirectional.centerStart,
                          child: Text(
                            product.price,
                            maxLines: 1,
                            softWrap: false,
                            style: Theme.of(context).textTheme.headlineSmall!
                                .copyWith(fontWeight: FontWeight.w800),
                          ),
                        ),
                      ),
                      if (per != null) ...[
                        const SizedBox(width: 6),
                        Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: LocalizedText(per),
                        ),
                      ],
                      const Spacer(),
                      if (saving >= 5)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xff2f7d4f),
                            borderRadius: BorderRadius.circular(99),
                          ),
                          child: Text(
                            '${context.miyoriLabel('Save')} $saving%',
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  // The Microsoft Store gives prices as text only.
                  if (product.rawPrice > 0)
                    Row(
                      children: [
                        const Icon(Icons.people_alt_outlined, size: 16),
                        const SizedBox(width: 6),
                        Expanded(child: Text('≈ $perPerson')),
                      ],
                    ),
                  const SizedBox(height: 4),
                  if (bytes != null)
                    Text(
                      '${context.miyoriLabel('Cloud storage for your couple')}: '
                      '${storageLabel(bytes)}',
                    )
                  else if (!signedIn)
                    const LocalizedText(
                      'Cloud storage needs a Miyori account.',
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Sticky checkout: the chosen plan's store price on a gently shining
/// button, hearts on tap, and the reassurance line people read before paying.
class _Checkout extends StatelessWidget {
  const _Checkout({
    required this.premium,
    required this.period,
    required this.enabled,
  });
  final Premium premium;
  final PlusPeriod? period;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final chosen = period;
    final product = chosen?.product(premium);
    if (chosen == null || product == null || !enabled) {
      return const SizedBox.shrink();
    }
    final note = chosen == PlusPeriod.lifetime
        ? 'One payment. Shared with your partner while you are paired.'
        : Platform.isIOS
        ? 'Renews automatically. Cancel anytime in the App Store.'
        : 'Renews automatically. Cancel anytime in Google Play.';
    return SafeArea(
      top: false,
      child: Material(
        color: Theme.of(context).colorScheme.surface,
        elevation: 8,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: double.infinity,
                child: Shine(
                  every: const Duration(seconds: 4),
                  child: CandyButton(
                    icon: const Icon(Icons.favorite),
                    onPressed: premium.waiting
                        ? null
                        : () {
                            flyHearts(context, count: 6);
                            premium.purchase(product);
                          },
                    label: Text(
                      premium.waiting
                          ? context.miyoriLabel('Waiting for the store…')
                          // Store-provided price only.
                          : '${context.miyoriLabel('Unlock Plus for both')}'
                                ' · ${product.price}',
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                context.miyoriLabel(note),
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ShareSteps extends StatelessWidget {
  const _ShareSteps();

  @override
  Widget build(BuildContext context) {
    const steps = [
      (
        Icons.shopping_bag_outlined,
        'One of you buys Plus',
        'Any plan, from Google Play or the App Store.',
      ),
      (
        Icons.link,
        'Pair your accounts',
        'Your partner unlocks Plus automatically. No second purchase, even on a different phone.',
      ),
      (
        Icons.favorite_outline,
        'Enjoy it together',
        'If you ever unpair, sharing ends. The purchase stays with the person who bought it.',
      ),
    ];
    return Column(
      children: [
        for (final (i, step) in steps.indexed)
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Column(
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: const BoxDecoration(
                        color: Color(0xffffd6e4),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        step.$1,
                        size: 20,
                        color: const Color(0xff8a1d47),
                      ),
                    ),
                    if (i < steps.length - 1)
                      Expanded(
                        child: Container(
                          width: 3,
                          margin: const EdgeInsets.symmetric(vertical: 4),
                          color: const Color(0xffffd6e4),
                        ),
                      ),
                  ],
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 16, top: 6),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        LocalizedText(
                          step.$2,
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 2),
                        LocalizedText(step.$3),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _Compare extends StatelessWidget {
  const _Compare({required this.limits, required this.signedIn});
  final Map<PremiumPlan, int> limits;
  final bool signedIn;

  @override
  Widget build(BuildContext context) {
    const rows = [
      ('Memories, calendar, moods and backup', true),
      ('Essential creative tools', true),
      ('Every Photobooth design and frame', false),
      ('High-resolution prints and keepsakes', false),
      ('Special trees for your garden', false),
      ('Extra outfits and details for your avatars', false),
    ];
    final storage = [
      ('Free', limits[PremiumPlan.free]),
      ('Plus subscription', limits[PremiumPlan.monthly]),
      ('Plus Lifetime', limits[PremiumPlan.lifetime]),
    ].where((row) => row.$2 != null).toList();
    final label = Theme.of(context).textTheme.labelLarge!;
    Widget mark(bool on) => Icon(
      on ? Icons.check_circle : Icons.remove,
      size: 20,
      color: on
          ? const Color(0xff2f7d4f)
          : Theme.of(context).colorScheme.outline,
    );
    Widget cell(Widget child) =>
        SizedBox(width: 56, child: Center(child: child));
    return CandyCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(child: SizedBox()),
              cell(LocalizedText('Free', style: label)),
              cell(
                LocalizedText(
                  'Plus',
                  style: label.copyWith(
                    color: const Color(0xffc2185b),
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const Divider(),
          for (final row in rows)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  Expanded(child: LocalizedText(row.$1)),
                  cell(mark(row.$2)),
                  cell(mark(true)),
                ],
              ),
            ),
          const Divider(),
          if (storage.isNotEmpty) ...[
            LocalizedText(
              'Cloud storage for your couple',
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
            for (final row in storage)
              Text('${context.miyoriLabel(row.$1)}: ${storageLabel(row.$2!)}'),
          ] else if (!signedIn)
            const LocalizedText('Cloud storage needs a Miyori account.'),
          const SizedBox(height: 6),
          const LocalizedText(
            'If Plus ends, nothing you saved is deleted. New cloud uploads pause above the free allowance, and you can still view, export and delete everything.',
          ),
        ],
      ),
    );
  }
}

class _Faq extends StatelessWidget {
  const _Faq();

  @override
  Widget build(BuildContext context) {
    const items = [
      (
        'Does my partner need to pay too?',
        'No. One purchase covers both of you while you are paired in Miyori.',
      ),
      (
        'We use different phones. Does it still work?',
        'Yes. Plus follows your Miyori accounts, so an Android phone and an iPhone can share it.',
      ),
      (
        'What if we unpair?',
        'Sharing ends right away. The purchase stays with the person who bought it, and nothing you saved is deleted.',
      ),
      (
        'Can I cancel a subscription?',
        'Anytime, in your store subscriptions. Plus stays on until the end of the period you paid for.',
      ),
      (
        'Which plan should we pick?',
        'Every plan unlocks the same extras and the same cloud space for both of you. Yearly costs the least per month, and Lifetime is a single payment.',
      ),
    ];
    return Column(
      children: [
        for (final item in items)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: CandyCard(
              padding: EdgeInsets.zero,
              child: ExpansionTile(
                shape: const Border(),
                collapsedShape: const Border(),
                title: LocalizedText(
                  item.$1,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                expandedCrossAxisAlignment: CrossAxisAlignment.start,
                children: [LocalizedText(item.$2)],
              ),
            ),
          ),
      ],
    );
  }
}

Future<void> _manageSubscription() async {
  final uri = Uri.parse(
    Platform.isIOS
        ? 'https://apps.apple.com/account/subscriptions'
        : 'https://play.google.com/store/account/subscriptions',
  );
  await launchUrl(uri, mode: LaunchMode.externalApplication);
}

class _StatusCard extends StatelessWidget {
  const _StatusCard({required this.premium});
  final Premium premium;

  @override
  Widget build(BuildContext context) {
    final cloud = premium.cloud;
    final source = premium.source;
    final lines = <String>[];
    String? dated;
    if (source == PremiumSource.mine && cloud != null) {
      if (cloud.state == PremiumState.grace) {
        lines.add(
          'Your store is retrying the payment. Plus stays on during the grace period.',
        );
      }
      final end = cloud.expiresAt;
      if (cloud.plan == PremiumPlan.monthly && end != null) {
        final day = MaterialLocalizations.of(context)
            .formatMediumDate(end.toLocal());
        dated =
            '${context.miyoriLabel(cloud.renewing ? 'Renews on' : 'Ends on')} $day';
      }
    } else if (source == PremiumSource.partner) {
      lines.add('Your partner shares Plus with you while you are paired.');
    } else if (source == PremiumSource.device) {
      lines.add('Verified by the store on this device.');
    }
    final issue = switch (cloud?.ownState) {
      PremiumState.onHold => 'Your subscription payment is on hold. Update your payment method in your store account to keep Plus.',
      PremiumState.paused => 'Your subscription is paused.',
      PremiumState.expired when source != PremiumSource.mine =>
        'Your subscription has ended. Everything you saved stays.',
      PremiumState.revoked =>
        'A purchase was refunded or revoked. Everything you saved stays.',
      PremiumState.pending =>
        'Payment is pending. Plus opens after store confirmation.',
      _ => null,
    };
    if (issue != null && !lines.contains(issue)) lines.add(issue);
    if (cloud != null && !premium.cloudFresh) {
      lines.add('Showing the last verified status. Connect to refresh.');
    }
    final storage = cloud?.storage;
    if (!premium.active && lines.isEmpty && storage == null) {
      return const SizedBox.shrink();
    }
    final title = switch ((source, premium.plan)) {
      (PremiumSource.partner, _) => 'Shared by your partner',
      (_, PremiumPlan.monthly) => 'Plus subscription is active',
      (_, PremiumPlan.lifetime) => 'Plus Lifetime is active',
      _ => 'Free plan',
    };
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: CandyCard(
        tone: premium.active ? CandyTone.mint : CandyTone.butter,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (premium.active)
                  const Stamp(child: Icon(Icons.verified_outlined))
                else
                  const Icon(Icons.info_outline),
                const SizedBox(width: 10),
                Expanded(
                  child: LocalizedText(
                    title,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
              ],
            ),
            if (dated != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(dated),
              ),
            for (final line in lines)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: LocalizedText(line),
              ),
            if (storage != null)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(
                  '${context.miyoriLabel('Cloud storage')}: '
                  '${storageLabel(storage.used)} / ${storageLabel(storage.limit)}',
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Note extends StatelessWidget {
  const _Note(this.icon, this.text);
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 20),
        const SizedBox(width: 10),
        Expanded(child: LocalizedText(text)),
      ],
    ),
  );
}

Future<void> openLegal(BuildContext context, String url, String title) async {
  if (url.isNotEmpty) {
    final uri = Uri.tryParse(url);
    if (uri != null &&
        uri.scheme == 'https' &&
        await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      return;
    }
  }
  if (!context.mounted) return;
  await page(
    context,
    Frame(
      title: title,
      localizeTitle: true,
      children: [
        LocalizedText(
          title == 'Privacy policy'
              ? 'Miyori saves your entries on this device. If you connect a partner account, you can choose to sync supported plans, share photos, answer a daily question, send a ping or share a temporary approximate location and status. Miyori uses camera, photo and location access when you choose those features. Manage your connection, local backups, reminders and device erasure in Settings.'
              : 'Plus subscriptions renew each month, every 6 months or each year, and Plus Lifetime is a one-time purchase, both through your app store. With a Miyori account, the purchase is checked by our server and shared with your current partner. Your store controls payment, refunds, cancellation and restoration. Prices appear only when the store provides them.',
        ),
      ],
    ),
  );
}
