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

class Paywall extends StatelessWidget {
  const Paywall({super.key});
  @override
  Widget build(BuildContext context) {
    final premium = PremiumScope.of(context);
    final product = premium.lifetime;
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
        const Section('Make it yours', localize: true),
        const ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(Icons.check_circle_outline),
          title: LocalizedText('Free'),
          subtitle: LocalizedText(
            'Your memories, calendar, check-ins, backup, and essential creative tools.',
          ),
        ),
        const ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(Icons.auto_awesome_outlined),
          title: LocalizedText('Plus Lifetime'),
          subtitle: LocalizedText(
            'Extra Photobooth designs, high-resolution prints, skies, trees and avatar details. One payment through your store account.',
          ),
        ),
        if (premium.active)
          const ListTile(
            leading: Stamp(child: Icon(Icons.verified_outlined)),
            title: LocalizedText('Plus is active'),
          )
        else if (product != null &&
            termsUrl.isNotEmpty &&
            privacyUrl.isNotEmpty)
          FilledButton(
            onPressed: premium.waiting ? null : () => premium.purchase(product),
            child: Text(
              premium.waiting
                  ? context.miyoriLabel('Waiting for the store…')
                  : '${context.miyoriLabel('Get Lifetime')} · ${product.price}',
            ),
          )
        else
          const LocalizedText('Purchases are unavailable in this build.'),
        if (premium.status.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: LocalizedText(premium.status),
          ),
        const LocalizedText(
          'Restore from the same store account used for the purchase. Apple and Google purchases are handled separately.',
        ),
        Wrap(
          spacing: 8,
          children: [
            TextButton(
              onPressed: premium.ready && !premium.waiting
                  ? premium.restore
                  : null,
              child: const LocalizedText('Restore purchases'),
            ),
            if (premium.configured && product == null)
              TextButton(
                onPressed: premium.refresh,
                child: const LocalizedText('Refresh store'),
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
              : 'Plus Lifetime is a one-time purchase through the store on this device. Your store controls payment, refunds and restoration. Store access and prices appear when a product is available.',
        ),
      ],
    ),
  );
}
