import 'package:material_ui/material_ui.dart';

import '../core/backup.dart';
import '../core/coupons.dart';
import '../core/domain.dart';
import '../core/reminders.dart';
import 'cloud_space.dart';
import 'design.dart';
import 'forms.dart';
import 'kept.dart';
import 'moments.dart';
import 'strings.dart';
import 'transfer.dart';

Widget _couponDraft({Entry? item, String title = '', String body = ''}) =>
    EntryEditor(
      title: item == null ? 'New coupon' : 'Edit coupon draft',
      kind: couponKind,
      existing: item,
      personal: true,
      initial: {'title': title, 'body': body, 'status': 'draft', 'expiry': ''},
      fields: const [
        Field('title', 'Coupon title', required: true),
        Field('body', 'What’s on offer?', lines: 4),
        Field('expiry', 'Expires on', date: true, clearable: true),
      ],
      normalize: (data) {
        if (!validCoupon(data)) {
          throw const FormatException(
            'Check the date and shorten the title or notes.',
          );
        }
        return data;
      },
    );

Future<void> _newCoupon(BuildContext context) async {
  final template = await showModalBottomSheet<(String, String)>(
    context: context,
    useSafeArea: true,
    builder: (context) => ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 22),
      children: [
        const Section('Choose a coupon', localize: true),
        for (final (title, body, icon) in [
          (
            'Coffee on me',
            'I’ll make your favourite drink. Choose a time that suits us both.',
            Icons.coffee_outlined,
          ),
          (
            'A walk together',
            'Let’s take a slow walk somewhere we both like.',
            Icons.directions_walk,
          ),
          (
            'Your pick for movie night',
            'Choose a film and we’ll find an evening we both have free.',
            Icons.movie_outlined,
          ),
          ('Write your own coupon', '', Icons.edit_outlined),
        ])
          ListTile(
            leading: Icon(icon),
            title: LocalizedText(title),
            onTap: () => Navigator.pop(
              context,
              body.isEmpty
                  ? ('', '')
                  : (context.miyoriLabel(title), context.miyoriLabel(body)),
            ),
          ),
      ],
    ),
  );
  if (template == null || !context.mounted) return;
  await page(context, _couponDraft(title: template.$1, body: template.$2));
}

class LoveCoupons extends StatefulWidget {
  const LoveCoupons({super.key});

  @override
  State<LoveCoupons> createState() => _LoveCouponsState();
}

class _LoveCouponsState extends State<LoveCoupons> {
  bool _archived = false;

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final ledger = CloudScope.maybeOf(context)?.plans;
    final now = DateTime.now();
    final items = world
        .list(couponKind)
        .where(
          (item) =>
              world.couponShown(item) &&
              (couponStatus(item.data, now) == CouponStatus.archived) ==
                  _archived,
        );
    final scheme = Theme.of(context).colorScheme;
    return Frame(
      title: 'Love Coupons',
      localizeTitle: true,
      children: [
        Panel(
          tone: CandyTone.rose,
          stitched: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CandyIcon(
                Icons.local_activity_outlined,
                size: 56,
                color: scheme.primary,
              ),
              const SizedBox(height: 10),
              LocalizedText(
                'A little something for you',
                style: Theme.of(context).textTheme.headlineMedium,
              ),
              const SizedBox(height: 10),
              FilledButton.icon(
                onPressed: () => _newCoupon(context),
                icon: const Icon(Icons.add),
                label: const LocalizedText('New coupon'),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Wrap(
            spacing: 8,
            children: [
              ChoiceChip(
                label: const LocalizedText('Coupons'),
                selected: !_archived,
                onSelected: (_) => setState(() => _archived = false),
              ),
              ChoiceChip(
                label: const LocalizedText('Archived'),
                selected: _archived,
                onSelected: (_) => setState(() => _archived = true),
              ),
            ],
          ),
        ),
        if (items.isEmpty)
          Empty(
            _archived ? 'No archived coupons' : 'No coupons yet',
            _archived
                ? 'Coupons you archive will appear here.'
                : CloudScope.maybeOf(context)?.paired == true
                ? 'Write a small offer for your partner.'
                : 'Write a small offer or import a coupon from your partner.',
            Icons.local_activity_outlined,
            localize: true,
            art: _archived ? 'pet/pet-nap' : 'pet/pet-box',
          ),
        for (final item in items)
          Kept(
            id: item.id,
            view: _archived,
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(item.title),
              subtitle: LocalizedText(
                (couponStatus(
                          item.data,
                          ledger?.row(item.id) == null ? now : now.toUtc(),
                        ) ??
                        CouponStatus.draft)
                    .label,
              ),
              leading: Icon(
                item.owner == world.me
                    ? Icons.local_activity_outlined
                    : Icons.mark_email_unread_outlined,
                color: scheme.primary,
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => page(context, LoveCouponDetail(item.id)),
            ),
          ),
      ],
    );
  }
}

class LoveCouponDetail extends StatefulWidget {
  const LoveCouponDetail(this.id, {super.key});
  final String id;

  @override
  State<LoveCouponDetail> createState() => _LoveCouponDetailState();
}

class _LoveCouponDetailState extends State<LoveCouponDetail> {
  bool _busy = false;

  Future<void> _run(Future<void> Function() operation) async {
    if (_busy) return;
    setState(() => _busy = true);
    await protect(context, operation);
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final account = CloudScope.maybeOf(context);
    final ledger = account?.plans;
    final item = world.entry(widget.id);
    final row = ledger?.row(widget.id);
    if (item == null ||
        item.kind != couponKind ||
        item.deleted ||
        !validCoupon(item.data)) {
      return const Frame(
        title: 'Love Coupons',
        localizeTitle: true,
        children: [LocalizedText('This item is unavailable')],
      );
    }
    final now = row == null ? DateTime.now() : DateTime.now().toUtc();
    final state = couponStatus(item.data, now)!;
    final expiry = item.data['expiry'] as String;
    final issuer = item.owner == world.me;
    final chosen = world.preferences['widgetCoupon'] == item.id;
    final labels = context.miyoriLabel;
    final colors = Theme.of(context).colorScheme;

    Future<void> move(
      CouponStatus next,
      String title,
      String description,
      String action,
    ) => _run(() async {
      if (!await confirm(context, title, description, action)) return;
      if (!mounted) return;
      if (row != null && !identical(account!.plans, ledger)) {
        throw const FormatException('Cloud space is unavailable.');
      }
      await world.save(
        couponKind,
        {'status': next.name},
        merge: true,
        id: item.id,
        personal: state == CouponStatus.draft && next == CouponStatus.available
            ? false
            : null,
        expectedOperation: item.operation,
      );
      if (next == CouponStatus.redeemed && context.mounted) {
        couponMoment(context, used: true, text: 'Coupon used!');
      }
    });

    return Frame(
      title: 'Love Coupons',
      localizeTitle: true,
      actions: [
        if (issuer && state == CouponStatus.draft)
          IconButton(
            tooltip: labels('Edit coupon draft'),
            icon: const Icon(Icons.edit_outlined),
            onPressed: _busy
                ? null
                : () => page(context, _couponDraft(item: item)),
          ),
      ],
      children: [
        Stack(
          clipBehavior: Clip.none,
          children: [
            Panel(
              tone: CandyTone.lavender,
              stitched: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.local_activity_outlined,
                    color: colors.primary,
                    size: 34,
                  ),
                  const SizedBox(height: 10),
                  Semantics(
                    container: true,
                    header: true,
                    child: Text(
                      item.title,
                      style: Theme.of(context).textTheme.headlineMedium,
                    ),
                  ),
                  const SizedBox(height: 7),
                  Semantics(
                    container: true,
                    liveRegion: true,
                    child: LocalizedText(
                      state.label,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  if (item.body.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: SelectableText(item.body),
                    ),
                  const SizedBox(height: 12),
                  Semantics(
                    container: true,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${labels('From')} ${issuer ? world.myName : world.partnerName}',
                        ),
                        Text(
                          '${labels('To')} ${issuer ? world.partnerName : world.myName}',
                        ),
                        if (expiry.isNotEmpty)
                          Text(
                            '${labels('Expires on')} ${displayDate(context, expiry)}',
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (state == CouponStatus.redeemed)
              Positioned(
                right: 14,
                top: 10,
                child: Stamp(
                  key: ValueKey('used-${item.id}'),
                  child: Sticker(
                    labels('Used'),
                    angle: 0,
                    color: KeoBong.candyEdge,
                    textColor: Colors.white,
                  ),
                ),
              ),
          ],
        ),
        if (_busy) const LinearProgressIndicator(),
        if (row != null)
          LocalizedText(
            row.failed
                ? 'Review your change in Cloud space.'
                : row.queue.isEmpty
                ? 'Synced with your partner'
                : 'Waiting to sync',
          ),
        if (row == null && !issuer && state == CouponStatus.requested)
          const LocalizedText(
            'Send the encrypted response to your partner so they can review it.',
          ),
        if (issuer && state == CouponStatus.draft)
          FilledButton(
            onPressed: _busy
                ? null
                : () => move(
                    CouponStatus.available,
                    'Make this coupon available?',
                    'You can then send it to your partner. Both of you can choose whether and when to use it.',
                    'Make available',
                  ),
            child: const LocalizedText('Make available'),
          ),
        if (!issuer && state == CouponStatus.available)
          FilledButton(
            onPressed: _busy
                ? null
                : () => move(
                    CouponStatus.requested,
                    'Request to use this coupon?',
                    'Your partner can confirm or decline.',
                    'Request redemption',
                  ),
            child: const LocalizedText('Request redemption'),
          ),
        if (state == CouponStatus.requested) ...[
          if (issuer)
            FilledButton(
              onPressed: _busy
                  ? null
                  : () => move(
                      CouponStatus.redeemed,
                      'Confirm redemption?',
                      'Confirm when you have both agreed to use this coupon.',
                      'Confirm redemption',
                    ),
              child: const LocalizedText('Confirm redemption'),
            ),
          OutlinedButton(
            onPressed: _busy
                ? null
                : () => move(
                    CouponStatus.available,
                    issuer ? 'Decline this request?' : 'Withdraw your request?',
                    'The coupon becomes available again.',
                    issuer ? 'Decline request' : 'Withdraw request',
                  ),
            child: LocalizedText(
              issuer ? 'Decline request' : 'Withdraw request',
            ),
          ),
        ],
        if (state == CouponStatus.available &&
            account?.publishable.any((entry) => entry.id == item.id) == true)
          OutlinedButton.icon(
            icon: const Icon(Icons.cloud_upload_outlined),
            label: const LocalizedText('Send coupon to partner'),
            onPressed: _busy
                ? null
                : () => _run(() async {
                    if (!await confirm(
                      context,
                      'Send this coupon?',
                      'Your partner can view it and request to use it.',
                      'Send coupon to partner',
                    )) {
                      return;
                    }
                    if (!identical(account!.plans, ledger)) {
                      throw const FormatException(
                        'Cloud space is unavailable.',
                      );
                    }
                    await account.publish(item.id, item.operation);
                  }),
          ),
        if (row == null && canTransfer(item))
          OutlinedButton.icon(
            icon: const Icon(Icons.ios_share),
            label: const LocalizedText('Share selected items'),
            onPressed: _busy
                ? null
                : () => page(context, TransferView(selection: [item])),
          ),
        if (issuer && state != CouponStatus.archived)
          TextButton(
            onPressed: _busy
                ? null
                : () => move(
                    CouponStatus.archived,
                    'Archive this coupon?',
                    'You can bring it back or delete it in Archived.',
                    'Archive coupon',
                  ),
            child: const LocalizedText('Archive coupon'),
          ),
        if (state == CouponStatus.archived) ...[
          if (issuer)
            OutlinedButton.icon(
              icon: const Icon(Icons.restore),
              label: const LocalizedText('Bring back'),
              onPressed: _busy
                  ? null
                  : () => _run(() async {
                      if (row != null &&
                          !await confirm(
                            context,
                            'Bring this coupon back?',
                            'Your partner’s copy stays archived. You get a new draft with the same words to check and send again.',
                            'Bring back',
                          )) {
                        return;
                      }
                      await world.bringBackCoupon(item);
                      if (!context.mounted) return;
                      note(
                        context,
                        row == null
                            ? 'Restored.'
                            : 'The new draft is in Coupons.',
                      );
                      if (row != null) Navigator.pop(context);
                    }),
            ),
          TextButton(
            onPressed: _busy
                ? null
                : () => _run(() async {
                    if (!await confirm(
                      context,
                      'Delete this coupon?',
                      row != null || !issuer
                          ? 'It leaves this phone. Your partner still has their copy.'
                          : item.isPrivate
                          ? 'This cannot be undone. Existing backups keep their copy.'
                          : 'This cannot be undone. A copy you already sent stays with your partner.',
                      'Delete coupon',
                    )) {
                      return;
                    }
                    await world.deleteCoupon(item);
                    if (!context.mounted) return;
                    note(context, 'Coupon deleted.');
                    Navigator.pop(context);
                  }),
            child: LocalizedText(
              'Delete coupon',
              style: TextStyle(color: colors.error),
            ),
          ),
        ],
        if (state != CouponStatus.draft && !item.isPrivate)
          OutlinedButton.icon(
            icon: const Icon(Icons.photo_outlined),
            label: const LocalizedText('Share card'),
            onPressed: () =>
                page(context, Keepsake(title: item.title, subtitle: item.body)),
          ),
        if (expiry.isNotEmpty &&
            (state == CouponStatus.available ||
                state == CouponStatus.requested))
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const LocalizedText('Remind me before expiry'),
            subtitle: LocalizedText(
              ReminderPreferences(world.preferences).allowed
                          .contains('coupon') &&
                      world.preferences['notifications'] == true
                  ? 'At 9:00 AM the day before expiry, subject to quiet hours.'
                  : 'Enable Coupon expiry reminders in Settings to receive this reminder.',
            ),
            value: world.preferences['couponReminder/${item.id}'] == true,
            onChanged: (value) =>
                world.setting('couponReminder/${item.id}', value),
          ),
        if (!item.isPrivate &&
            Theme.of(context).platform == TargetPlatform.android)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const LocalizedText('Show on home-screen coupon widgets'),
            subtitle: const LocalizedText(
              'Allow selected titles in Widget Studio to show this coupon.',
            ),
            value: chosen,
            onChanged: (show) =>
                world.setting('widgetCoupon', show ? item.id : ''),
          ),
      ],
    );
  }
}
