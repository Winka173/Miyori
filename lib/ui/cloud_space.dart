import 'dart:async';
import 'dart:math' show pi, sin;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show OAuthProvider;

import '../core/cloud_avatar.dart'
    show
        avatarShareOffKey,
        avatarKind,
        myAvatar,
        myAvatarEntry,
        partnerAvatar,
        saveMyAvatar,
        wholeAvatar;
import '../core/cloud_account.dart';
import '../core/cloud_link.dart';
import '../core/cloud_memories.dart' show albumKind, memoryKind;
import '../core/cloud_plans.dart';
import '../core/cloud_sealed.dart';
import '../core/cloud_sky.dart' show skyMomentKind, skyStarKind;
import '../core/domain.dart';
import 'date_planner.dart';
import 'cloud_account_deletion.dart';
import 'cloud_counter_card.dart';
import 'cloud_photo_gallery.dart';
import 'cloud_security.dart';
import 'design.dart';
import 'coupons.dart' show LoveCouponDetail;
import 'firsts.dart' show FirstMomentDetail;
import 'forms.dart';
import 'home.dart' show MilestoneDetail;
import 'plans.dart' show EventDetail, GoalDetail;
import 'partner_care.dart' show PartnerCare;
import 'passport.dart' show PassportDetail;
import 'virtual_gifts.dart' show VirtualGiftDetail;
import 'playlist.dart' show PlaylistDetail;
import 'strings.dart';
import 'notification_settings.dart';
import 'memory_library.dart' show Memories, MemoryDetail;
import 'pairing_moment.dart';
import 'cloud_quota.dart';
import 'guest_migration.dart';
import 'e2ee_settings.dart';
import 'transfer.dart' show TransferView;
import 'wishlist.dart' show WishDetail;

class CloudScope extends InheritedNotifier<CloudAccount> {
  const CloudScope({
    super.key,
    required CloudAccount? account,
    required super.child,
  }) : super(notifier: account);

  static CloudAccount? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<CloudScope>()?.notifier;
}

/// Records that travel through the cloud but are no plan to open or share here.
const _notPlans = {...retiredKinds, avatarKind, skyMomentKind, skyStarKind};

/// Shares the person's avatar with their partner once a cloud space is
/// synced, so each sees the other's chibi without hunting for a button.
/// It is only a look (hair, skin, outfit, accessories). "Stop sharing" in
/// Couple avatars turns this off.
class AvatarAutoShare extends StatefulWidget {
  const AvatarAutoShare({super.key, required this.child});
  final Widget child;
  @override
  State<AvatarAutoShare> createState() => _AvatarAutoShareState();
}

class _AvatarAutoShareState extends State<AvatarAutoShare> {
  final _tried = <String>{};

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final account = CloudScope.maybeOf(context);
    final plans = account?.plans;
    final room = plans?.couple;
    if (account == null ||
        plans == null ||
        room == null ||
        !account.paired ||
        account.lastSync == null ||
        _tried.contains(room)) {
      return;
    }
    final world = WorldScope.of(context);
    if (world.preferences[avatarShareOffKey] == true) return;
    final own = myAvatarEntry(world);
    if (own != null && plans.row(own.id) != null && wholeAvatar(own)) return;
    final look = myAvatar(world);
    if (look == null || world.profile == null) return;
    _tried.add(room);
    unawaited(() async {
      try {
        final saved = await saveMyAvatar(world, look);
        // Saving a published avatar stages it for the cloud by itself.
        if (plans.row(saved.id) == null) {
          await account.publish(saved.id, saved.operation);
        }
      } catch (_) {
        // Sharing the look is a convenience; the editor still offers it.
      }
    }());
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Asks before leaving a couple space and offers to save a backup first.
/// "Back up first" opens the existing backup and transfer flow and does not
/// leave; the person can come back and leave once the package is saved.
Future<bool> confirmLeave(BuildContext context) async {
  final choice = await showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: const LocalizedText('Leave this cloud space?'),
      content: const LocalizedText(
        'Both accounts will lose access to this cloud space. Copies already saved on other devices may remain. Save a backup first to keep a copy of your space on this device.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const LocalizedText('Cancel'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, 'backup'),
          child: const LocalizedText('Back up first'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, 'leave'),
          child: LocalizedText(
            'Leave cloud space',
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ),
      ],
    ),
  );
  if (choice == 'backup' && context.mounted) {
    await page(context, const TransferView());
  }
  return choice == 'leave';
}

class CloudSpaceView extends StatefulWidget {
  const CloudSpaceView({super.key, this.inviteCode});
  final String? inviteCode;

  @override
  State<CloudSpaceView> createState() => _CloudSpaceViewState();
}

class _CloudSpaceViewState extends State<CloudSpaceView> {
  final _email = TextEditingController();
  final _code = TextEditingController();
  late final _inviteCode = TextEditingController(text: widget.inviteCode);
  String? _codeAddress;
  String? _message;
  bool _busy = false, _pushing = false;
  bool? _wasPaired;

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await action();
    } on FormatException catch (error) {
      if (mounted) setState(() => _message = error.message);
    } catch (_) {
      if (mounted) {
        setState(
          () => _message = 'This could not be completed. Try again when ready.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _email.dispose();
    _code.dispose();
    _inviteCode.dispose();
    super.dispose();
  }

  static final _fullCode = RegExp(r'^[a-f0-9]{32}$');
  String get _typedInvite => _inviteCode.text.trim().toLowerCase();

  Future<void> _join(CloudAccount account) async {
    final code = _typedInvite;
    if (!_fullCode.hasMatch(code)) {
      throw const FormatException('Enter the full invite code.');
    }
    if (!await confirm(
      context,
      'Accept this invitation?',
      'You and your partner will be able to share plans in this space.',
      'Join partner',
    )) {
      return;
    }
    switch (await account.join(code)) {
      case 'paired':
        if (mounted) _inviteCode.clear();
        if (mounted) {
          await celebratePairing(context, room: account.room);
        }
        if (mounted) {
          await offerGuestMigration(context, account);
        }
      case 'rate_limited':
        throw const FormatException(
          'Too many attempts. Try again in 15 minutes.',
        );
      case 'already_member':
        throw const FormatException('This account already has a couple space.');
      default:
        throw const FormatException(
          'This invite has expired or is unavailable.',
        );
    }
  }

  Future<void> _setPush(CloudAccount account, bool enabled) async {
    setState(() => _pushing = true);
    try {
      await _run(() => account.alerts.setDevicePush(enabled));
    } finally {
      if (mounted) setState(() => _pushing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final account = CloudScope.maybeOf(context);
    final labels = context.miyoriLabel;
    final scheme = Theme.of(context).colorScheme;
    final signedIn = account?.signedIn == true;
    final paired = account?.paired == true;
    // The inviter's side: the partner joined while this page was open.
    if (_wasPaired == false && paired && signedIn) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) celebratePairing(context, room: account?.room);
      });
    }
    _wasPaired = paired;
    final invite = account?.invite;
    final ledger = account?.plans;
    final entries = [
      for (final entry in account?.publishable ?? <Entry>[])
        if (!_notPlans.contains(entry.kind)) entry,
    ];
    final pending =
        ledger?.rows.where((row) => row.queue.isNotEmpty).toList() ?? [];
    final shared =
        (ledger?.rows
                  .where(
                    (row) =>
                        row.queue.isEmpty &&
                        !row.entry.deleted &&
                        cloudPlanKinds.contains(row.entry.kind) &&
                        !_notPlans.contains(row.entry.kind),
                  )
                  .map((row) => row.entry)
                  .toList() ??
              <Entry>[])
          ..sort((first, second) => second.updated.compareTo(first.updated));
    final subtitle = paired
        ? 'You are connected with your partner.'
        : signedIn
        ? 'Invite your partner or enter their code.'
        : 'Sign in to share selected plans with your partner.';
    return Frame(
      title: 'Our cloud space',
      localizeTitle: true,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(24),
          child: const SizedBox(
            height: 136,
            child: SceneImage(SceneArtwork.sweetheart),
          ),
        ),
        const SizedBox(height: 14),
        LocalizedText(
          paired ? 'Together on two devices' : 'Two people, one space',
          style: Theme.of(context).textTheme.headlineMedium,
        ),
        const SizedBox(height: 4),
        LocalizedText(subtitle),
        if (_busy || account?.refreshing == true)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: LinearProgressIndicator(semanticsLabel: labels('Working…')),
          ),
        if ((_message ?? account?.failure) case final message?)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Semantics(liveRegion: true, child: LocalizedText(message)),
          ),
        if (account == null)
          const LocalizedText(
            'Cloud space needs to be configured for this build.',
          )
        else if (!signedIn) ...[
          _signIn(context, account),
          FutureBuilder<String?>(
            future: account.deletionReceipt(),
            builder: (context, snapshot) => snapshot.data == null
                ? const SizedBox.shrink()
                : ListTile(
                    leading: const Icon(Icons.history),
                    title: const LocalizedText('Check deletion status'),
                    onTap: () => page(context, CloudAccountDeletion(account)),
                  ),
          ),
        ] else if (account.needsFactor) ...[
          const LocalizedText(
            'Verify with your authenticator to open your cloud space.',
          ),
          FilledButton.icon(
            onPressed: _busy
                ? null
                : () => _run(() => verifyCloudFactor(context, account)),
            icon: const Icon(Icons.verified_user_outlined),
            label: const LocalizedText('Verify with your authenticator'),
          ),
          TextButton(
            onPressed: _busy ? null : () => _run(account.signOut),
            child: const LocalizedText('Sign out'),
          ),
        ] else ...[
          if (account.email case final email?)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.account_circle_outlined),
              title: Text(email),
              subtitle: const LocalizedText('Signed in'),
            ),
          if (!account.hasRoom)
            ValueListenableBuilder(
              valueListenable: _inviteCode,
              builder: (context, value, _) {
                // With an invite in hand, joining is the step that counts.
                final invited = _fullCode.hasMatch(_typedInvite);
                final create = _busy ? null : () => _run(account.startCouple);
                final join = _busy ? null : () => _run(() => _join(account));
                const createIcon = Icon(Icons.person_add_alt_1_outlined);
                const createLabel = LocalizedText('Create a couple space');
                const joinLabel = LocalizedText('Join partner');
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (invited)
                      OutlinedButton.icon(
                        onPressed: create,
                        icon: createIcon,
                        label: createLabel,
                      )
                    else
                      FilledButton.icon(
                        onPressed: create,
                        icon: createIcon,
                        label: createLabel,
                      ),
                    const SizedBox(height: 18),
                    TextField(
                      controller: _inviteCode,
                      enabled: !_busy,
                      autocorrect: false,
                      textInputAction: TextInputAction.done,
                      decoration: InputDecoration(
                        labelText: labels('Partner’s invite code'),
                      ),
                    ),
                    if (invited) ...[
                      const SizedBox(height: 10),
                      FilledButton(onPressed: join, child: joinLabel),
                    ] else
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: TextButton(onPressed: join, child: joinLabel),
                      ),
                  ],
                );
              },
            )
          else if (!paired) ...[
            const SizedBox(height: 10),
            if (invite == null)
              FilledButton.icon(
                onPressed: _busy ? null : () => _run(account.createInvite),
                icon: const Icon(Icons.link),
                label: const LocalizedText('Create invite code'),
              )
            else ...[
              const _WaitingForPartner(),
              Panel(
                color: scheme.secondaryContainer,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    LocalizedText(
                      'Invite code',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    SelectableText(
                      invite.code,
                      style: TextStyle(color: scheme.onSecondaryContainer),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '${labels('Expires at')} ${MaterialLocalizations.of(context).formatTimeOfDay(TimeOfDay.fromDateTime(invite.expiry.toLocal()))}',
                    ),
                    Wrap(
                      spacing: 8,
                      children: [
                        TextButton.icon(
                          onPressed: _busy
                              ? null
                              : () => _run(() async {
                                  await Clipboard.setData(
                                    ClipboardData(text: invite.code),
                                  );
                                  if (context.mounted) {
                                    note(context, 'Invite code copied.');
                                  }
                                }),
                          icon: const Icon(Icons.copy_outlined),
                          label: const LocalizedText('Copy code'),
                        ),
                        TextButton(
                          onPressed: _busy
                              ? null
                              : () => _run(
                                  () => shareText(
                                    context,
                                    CloudLink.invitation(invite.code)
                                        .toString(),
                                  ),
                                ),
                          child: const LocalizedText('Share link'),
                        ),
                        TextButton(
                          onPressed: _busy ? null : () => _showQr(invite.code),
                          child: const LocalizedText('Show QR code'),
                        ),
                        TextButton(
                          onPressed: _busy
                              ? null
                              : () => _run(account.cancelInvite),
                          child: const LocalizedText('Cancel invite'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
            const LocalizedText(
              'Share the code only with your partner. They have 30 minutes to join.',
            ),
            const SizedBox(height: 6),
            const LocalizedText(
              'An invite is for one person only. A couple space holds just the two of you, and the code stops working once your partner joins.',
            ),
          ] else if (ledger != null) ...[
            if (account.alerts.available &&
                account.alerts.known &&
                !account.alerts.enabled) ...[
              Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    LocalizedText(
                      'Hear from your partner',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 4),
                    const LocalizedText(
                      'Notifications are off on this phone. Turn them on to get Love Pings, moods and answers while Miyori is closed.',
                    ),
                    const SizedBox(height: 10),
                    FilledButton.icon(
                      onPressed: _busy || account.alerts.busy
                          ? null
                          : () => _setPush(account, true),
                      icon: const Icon(Icons.notifications_active_outlined),
                      label: const LocalizedText('Turn on notifications'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
            ],
            CloudCounterCard(account),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.photo_album_outlined),
              title: const LocalizedText('Shared photos'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => page(context, CloudPhotoGallery(account)),
            ),
            const SizedBox(height: 12),
            const Section('Shared plans', localize: true),
            const LocalizedText(
              'You can share plans, gift ideas, playlists and coupons.',
            ),
            if (pending.isNotEmpty) ...[
              const SizedBox(height: 8),
              for (final row in pending) _pending(context, ledger, row),
            ],
            for (final plan in shared.take(4))
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.cloud_done_outlined),
                title: Text(plan.title),
                subtitle: const LocalizedText('Synced with your partner'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => page(context, switch (plan.kind) {
                  memoryKind => MemoryDetail(plan.id),
                  albumKind => const Memories(),
                  'event' => EventDetail(plan.id, plan.date),
                  'goal' => GoalDetail(plan.id),
                  'wishlist' => WishDetail(plan.id),
                  'playlist' => PlaylistDetail(plan.id),
                  'first_moment' => FirstMomentDetail(plan.id),
                  'coupon' => LoveCouponDetail(plan.id),
                  'partner_care' => const PartnerCare(),
                  'passport' => PassportDetail(plan.id),
                  'virtual_gift' => VirtualGiftDetail(plan.id),
                  'date_idea' => DateIdeaDetail(plan.id),
                  'date_jar' => DateIdeaDetail(plan.data['idea'] as String),
                  _ => MilestoneDetail(plan.id),
                }),
              ),
            if (entries.isNotEmpty)
              const Section('Share from this device', localize: true),
            for (final entry in entries)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.event_note_outlined),
                title: Text(entry.title),
                subtitle: const LocalizedText('On this device'),
                trailing: const Icon(Icons.cloud_upload_outlined),
                onTap: _busy
                    ? null
                    : () => _run(() async {
                        if (await confirm(
                          context,
                          'Share this plan?',
                          'Your partner will be able to read and edit this plan on their devices.',
                          'Share plan',
                        )) {
                          await account.publish(entry.id, entry.operation);
                        }
                      }),
              ),
            if (pending.isEmpty && entries.isEmpty && shared.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 12),
                child: LocalizedText(
                  'Create a shared plan in Calendar, Goals or Milestones to share it here.',
                ),
              ),
            if (account.lastSync case final lastSync?)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(
                  '${labels('Last sync')} ${MaterialLocalizations.of(context).formatTimeOfDay(TimeOfDay.fromDateTime(lastSync))}',
                ),
              ),
          ],
          const Divider(),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.devices_outlined),
            title: const LocalizedText('Signed-in devices'),
            onTap: _busy ? null : () => page(context, CloudDevices(account)),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.verified_user_outlined),
            title: const LocalizedText('Two-step verification'),
            onTap: _busy ? null : () => page(context, CloudSecurity(account)),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.delete_outline, color: scheme.error),
            title: const LocalizedText('Delete account'),
            onTap: _busy
                ? null
                : () => page(context, CloudAccountDeletion(account)),
          ),
          CloudQuotaCard(account),
          if (e2eeSyncEnabled && account.paired)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.lock_outline),
              title: const LocalizedText('Encrypted space'),
              subtitle: const LocalizedText(
                'What stays private, and what the server can see.',
              ),
              onTap: () => page(context, E2eeSettings(account.sealed)),
            ),
          if (account.alerts.available) ...[
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              secondary: const Icon(Icons.notifications_outlined),
              title: const LocalizedText(
                'Partner notifications on this device',
              ),
              // The first switch-on fetches a push token and can take a few
              // seconds; say so instead of looking stuck.
              subtitle: _pushing ? const LocalizedText('Working…') : null,
              value: account.alerts.enabled,
              onChanged: _busy || account.alerts.busy
                  ? null
                  : (enabled) => _setPush(account, enabled),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.tune),
              title: const LocalizedText('Notification settings'),
              onTap: () => page(context, const NotificationSettings()),
            ),
          ],
          Wrap(
            spacing: 8,
            children: [
              TextButton.icon(
                onPressed: _busy || account.refreshing ? null : account.refresh,
                icon: const Icon(Icons.sync),
                label: const LocalizedText('Sync now'),
              ),
              TextButton(
                onPressed: _busy ? null : () => _run(account.signOut),
                child: const LocalizedText('Sign out'),
              ),
              if (account.hasRoom)
                TextButton(
                  onPressed: _busy
                      ? null
                      : () => _run(() async {
                          if (await confirmLeave(context)) {
                            await account.leave();
                          }
                        }),
                  child: LocalizedText(
                    'Leave cloud space',
                    style: TextStyle(color: scheme.error),
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }

  Future<void> _showQr(String code) => showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: const LocalizedText('Invite QR code'),
      content: SingleChildScrollView(
        child: Center(
          child: QrImageView(
            data: CloudLink.invitation(code).toString(),
            backgroundColor: Colors.white,
            size: 200,
            semanticsLabel: context.miyoriLabel('Invite QR code'),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const LocalizedText('Close'),
        ),
      ],
    ),
  );

  Widget _signIn(BuildContext context, CloudAccount account) {
    final labels = context.miyoriLabel;
    final sentTo = _codeAddress;
    final email = signInOffered('email');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 12),
        if (email) ...[
          TextField(
            controller: _email,
            enabled: !_busy && sentTo == null,
            autofillHints: const [AutofillHints.email],
            keyboardType: TextInputType.emailAddress,
            autocorrect: false,
            decoration: InputDecoration(labelText: labels('Email address')),
          ),
          if (sentTo != null) ...[
            const SizedBox(height: 12),
            const LocalizedText('Check your email for a 6-digit sign-in code.'),
            TextField(
              controller: _code,
              enabled: !_busy,
              autofillHints: const [AutofillHints.oneTimeCode],
              keyboardType: TextInputType.number,
              maxLength: 6,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: InputDecoration(
                labelText: labels('Sign-in code'),
                counterText: '',
              ),
            ),
          ],
          const SizedBox(height: 10),
          FilledButton(
            onPressed: _busy
                ? null
                : () => _run(() async {
                    if (sentTo != null) {
                      final code = _code.text.trim();
                      if (code.length != 6) {
                        throw const FormatException('Enter the 6-digit code.');
                      }
                      await account.verifyCode(sentTo, code);
                      if (!mounted) return;
                      _code.clear();
                      setState(() => _codeAddress = null);
                      return;
                    }
                    final address = _email.text.trim();
                    if (!RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$')
                        .hasMatch(address)) {
                      throw const FormatException(
                        'Enter a valid email address.',
                      );
                    }
                    await account.requestCode(address);
                    if (mounted) setState(() => _codeAddress = address);
                  }),
            child: LocalizedText(
              sentTo == null ? 'Send sign-in code' : 'Verify code',
            ),
          ),
          if (sentTo != null)
            TextButton(
              onPressed: _busy
                  ? null
                  : () => setState(() {
                      _code.clear();
                      _codeAddress = null;
                    }),
              child: const LocalizedText('Change email or resend code'),
            ),
        ],
        if (sentTo == null) ...[
          for (final (provider, label) in [
            if (signInOffered('google'))
              (OAuthProvider.google, 'Continue with Google'),
            if (signInOffered('apple'))
              (OAuthProvider.apple, 'Continue with Apple'),
          ])
            OutlinedButton(
              onPressed: _busy
                  ? null
                  : () => _run(() async {
                      if (!await account.signInWith(provider)) {
                        throw const FormatException(
                          'Could not open the sign-in page.',
                        );
                      }
                    }),
              child: LocalizedText(label),
            ),
        ],
      ],
    );
  }

  Widget _pending(BuildContext context, CloudPlans ledger, CloudPlanRow row) {
    final conflict = row.conflict;
    final counter = row.entry.kind == 'counter';
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            counter
                ? '${context.miyoriLabel('Relationship start date')} · ${displayDate(context, row.entry.date)}'
                : row.entry.title,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          LocalizedText(
            conflict != null
                ? 'Both devices changed this plan.'
                : row.failed
                ? 'The server could not accept this plan.'
                : 'Waiting to sync',
          ),
          if (conflict != null) ...[
            Text(
              conflict.deleted
                  ? context.miyoriLabel('Deleted on the other device.')
                  : '${context.miyoriLabel('Other version')} · ${counter ? displayDate(context, conflict.date) : conflict.title}',
            ),
            if (!conflict.deleted && conflict.body.isNotEmpty)
              Text(conflict.body),
            Wrap(
              children: [
                if (!conflict.deleted)
                  TextButton(
                    onPressed: _busy
                        ? null
                        : () => _run(() async {
                            if (await confirm(
                              context,
                              'Keep your edits?',
                              'This replaces the shared version with your edits.',
                              'Keep my edits',
                            )) {
                              await ledger.keepLocal(row.entry.id);
                            }
                          }),
                    child: const LocalizedText('Keep my edits'),
                  ),
                TextButton(
                  onPressed: _busy
                      ? null
                      : () => _run(() async {
                          if (await confirm(
                            context,
                            'Use the other version?',
                            'This discards the changes waiting on this device.',
                            'Use other version',
                          )) {
                            await ledger.useServer(row.entry.id);
                          }
                        }),
                  child: const LocalizedText('Use other version'),
                ),
              ],
            ),
          ] else if (row.failed)
            TextButton(
              onPressed: _busy
                  ? null
                  : () => _run(() async {
                      final account = CloudScope.maybeOf(context);
                      await ledger.discardRejected(row.entry.id);
                      await account?.refresh();
                    }),
              child: const LocalizedText('Discard rejected change'),
            ),
        ],
      ),
    );
  }
}

/// The pending partner stays faint while the heart beats between you.
class _WaitingForPartner extends StatefulWidget {
  const _WaitingForPartner();
  @override
  State<_WaitingForPartner> createState() => _WaitingForPartnerState();
}

class _WaitingForPartnerState extends State<_WaitingForPartner>
    with SingleTickerProviderStateMixin {
  late final _beat = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (KeoBong.still(context)) {
      _beat.value = .5;
    } else if (!_beat.isAnimating) {
      _beat.repeat();
    }
  }

  @override
  void dispose() {
    _beat.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final partner = world.partnerName;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        children: [
          AnimatedBuilder(
            animation: _beat,
            builder: (context, _) {
              final t = _beat.value;
              // Two quick thumps, then a rest, like a heartbeat.
              final thump = t < .15
                  ? sin(t / .15 * pi)
                  : t < .32
                  ? .7 * sin((t - .17) / .15 * pi).clamp(0, 1)
                  : 0.0;
              return Row(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Chibi.of(
                    myAvatar(world),
                    mood: ChibiMood.happy,
                    pose: ChibiPose.wave,
                    full: true,
                    size: 92,
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 0, 8, 46),
                    child: Transform.scale(
                      scale: 1 + .28 * thump,
                      child: const Icon(
                        Icons.favorite_rounded,
                        color: KeoBong.strawberry,
                        size: 30,
                      ),
                    ),
                  ),
                  Opacity(
                    opacity: .4,
                    child: Chibi.of(
                      partnerAvatar(world),
                      partner: true,
                      mood: ChibiMood.happy,
                      full: true,
                      size: 92,
                    ),
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 6),
          Text(
            '${context.miyoriLabel('Waiting for')} $partner…',
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ],
      ),
    );
  }
}
