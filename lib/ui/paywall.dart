import 'dart:io';

import 'package:in_app_purchase/in_app_purchase.dart' show ProductDetails;
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/premium.dart';
import 'design.dart';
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

class Paywall extends StatelessWidget {
  const Paywall({super.key});

  @override
  Widget build(BuildContext context) {
    final premium = PremiumScope.of(context);
    final legal = termsUrl.isNotEmpty && privacyUrl.isNotEmpty;
    final limits = premium.cloud?.limits ?? const <PremiumPlan, int>{};
    final ownMonthly =
        premium.source == PremiumSource.mine &&
        premium.plan == PremiumPlan.monthly;
    return Frame(
      title: 'Miyori Plus',
      children: [
        Shine(
          child: Scene(
            height: 215,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                LocalizedText(
                  'More room\nfor the two of you',
                  style: Theme.of(context).textTheme.headlineLarge!
                      .copyWith(color: paper),
                ),
                const SizedBox(height: 8),
                const LocalizedText(
                  'Creative extras for your little world.',
                  style: TextStyle(color: paper),
                ),
              ],
            ),
          ),
        ),
        _StatusCard(premium: premium),
        const Section('Choose a plan', localize: true),
        _PlanCard(
          title: 'Free',
          body: 'Your memories, calendar, check-ins, backup, and essential creative tools.',
          storage: limits[PremiumPlan.free],
          signedIn: premium.signedIn,
          current: premium.plan == PremiumPlan.free,
        ),
        _PlanCard(
          title: 'Plus subscription',
          body: 'Every Plus extra and the largest cloud space for both of you. Pay monthly, every 6 months or yearly through your store account. Cancel anytime in your store subscriptions.',
          storage: limits[PremiumPlan.monthly],
          signedIn: premium.signedIn,
          current: premium.plan == PremiumPlan.monthly,
          action: _subscriptionButtons(
            context,
            premium,
            enabled: premium.canBuyMonthly && legal && !ownMonthly,
          ),
        ),
        _PlanCard(
          title: 'Plus Lifetime',
          body: 'Extra Photobooth designs, high-resolution prints, skies, trees and avatar details. One payment through your store account.',
          storage: limits[PremiumPlan.lifetime],
          signedIn: premium.signedIn,
          current: premium.plan == PremiumPlan.lifetime,
          action: _buy(
            context,
            premium,
            premium.lifetime,
            'Get Lifetime',
            enabled:
                premium.canBuyLifetime &&
                legal &&
                !(premium.plan == PremiumPlan.lifetime &&
                    premium.source != PremiumSource.partner),
          ),
        ),
        if (!premium.configured ||
            !legal ||
            (premium.lifetime == null && premium.monthly == null))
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
        const Section('For the two of you', localize: true),
        const _Note(
          Icons.favorite_outline,
          'When you are paired, your Plus is shared with your partner at no extra cost. The purchase stays with the person who bought it, and sharing ends if you unpair.',
        ),
        const _Note(
          Icons.cloud_outlined,
          'Monthly and Lifetime unlock the same extras. They differ only in cloud storage for your couple space.',
        ),
        const _Note(
          Icons.lock_outline,
          'If Plus ends, nothing you saved is deleted. New cloud uploads pause above the free allowance, and you can still view, export and delete everything.',
        ),
        const SizedBox(height: 8),
        const LocalizedText(
          'Restore from the same store account used for the purchase. Apple and Google purchases are handled separately.',
        ),
        Wrap(
          spacing: 8,
          children: [
            TextButton(
              onPressed: !premium.waiting && (premium.ready || premium.signedIn)
                  ? premium.restore
                  : null,
              child: const LocalizedText('Restore purchases'),
            ),
            if (premium.configured &&
                premium.lifetime == null &&
                premium.monthly == null)
              TextButton(
                onPressed: premium.refresh,
                child: const LocalizedText('Refresh store'),
              ),
            if (ownMonthly)
              TextButton(
                onPressed: () => _manageSubscription(),
                child: const LocalizedText('Manage subscription'),
              ),
            TextButton(
              onPressed: () => openLegal(context, termsUrl, 'Terms of use'),
              child: const LocalizedText('Terms'),
            ),
            TextButton(
              onPressed: () => openLegal(context, privacyUrl, 'Privacy policy'),
              child: const LocalizedText('Privacy'),
            ),
          ],
        ),
      ],
    );
  }

  Widget? _subscriptionButtons(
    BuildContext context,
    Premium premium, {
    required bool enabled,
  }) {
    if (!premium.signedIn) {
      return const LocalizedText('Sign in to Miyori to subscribe to Plus.');
    }
    final buttons = [
      _buy(context, premium, premium.monthly, 'Monthly', enabled: enabled),
      _buy(context, premium, premium.sixMonths, '6 months', enabled: enabled),
      _buy(context, premium, premium.yearly, 'Yearly', enabled: enabled),
    ].nonNulls.toList();
    if (buttons.isEmpty) return null;
    return Wrap(spacing: 8, runSpacing: 8, children: buttons);
  }

  Widget? _buy(
    BuildContext context,
    Premium premium,
    ProductDetails? product,
    String label, {
    required bool enabled,
    String? unavailable,
  }) {
    if (unavailable != null) return LocalizedText(unavailable);
    if (product == null || !enabled) return null;
    return CandyButton(
      compact: true,
      onPressed: premium.waiting ? null : () => premium.purchase(product),
      label: Text(
        premium.waiting
            ? context.miyoriLabel('Waiting for the store…')
            // Store-provided price only; Miyori never shows its own price.
            : '${context.miyoriLabel(label)} · ${product.price}',
      ),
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

class _PlanCard extends StatelessWidget {
  const _PlanCard({
    required this.title,
    required this.body,
    required this.storage,
    required this.signedIn,
    required this.current,
    this.action,
  });
  final String title, body;
  final int? storage;
  final bool signedIn, current;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final bytes = storage;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: CandyCard(
        selected: current,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: LocalizedText(
                    title,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                if (current) Sticker(context.miyoriLabel('Your plan')),
              ],
            ),
            const SizedBox(height: 6),
            LocalizedText(body),
            const SizedBox(height: 8),
            if (bytes != null)
              Text(
                '${context.miyoriLabel('Cloud storage for your couple')}: '
                '${storageLabel(bytes)}',
              )
            else if (!signedIn)
              const LocalizedText('Cloud storage needs a Miyori account.'),
            if (action != null) ...[const SizedBox(height: 12), action!],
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
