import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/cloud_sealed.dart';
import '../core/desk.dart';
import '../core/domain.dart';
import '../core/e2ee.dart';
import 'design.dart';
import 'field_dialog.dart';
import 'forms.dart';
import 'strings.dart';

/// Copy shared by the settings page and the record screens. Every claim here
/// must stay true to the implementation (V3 spec section 7).
const e2eeCoverageNote =
    'Journal entries you sync, love letters, time capsules, capsule notes and their attachments are encrypted on your phone before upload. Only your approved devices and your partner’s can open them.';
const e2eeMetadataNote =
    'Not end-to-end encrypted: who wrote something, when it changed, its type, its size and its opening time. Other Miyori features use the cloud without end-to-end encryption.';
const e2eeReleaseNote =
    'Scheduled letters and capsules open when the server’s clock reaches the opening time, even if a phone’s clock is changed. This is a server-enforced release, not cryptographic proof against a malicious server or sender.';
const e2eeRevokeNote =
    'Removing a device stops access to new and changed entries. It can’t erase what that device already opened.';
const e2eeLostKeyNote =
    'If you lose every approved device and your recovery secret, nobody can open your encrypted cloud entries again, including us. Your partner can share their entries with your new keys.';

class E2eeSettings extends StatelessWidget {
  const E2eeSettings(this.sealed, {super.key});
  final CloudSealed sealed;

  @override
  Widget build(BuildContext context) =>
      e2eeSyncEnabled ? _settings() : const SizedBox.shrink();

  Widget _settings() => ListenableBuilder(
    listenable: sealed,
    builder: (context, _) => Frame(
      title: 'Encrypted space',
      localizeTitle: true,
      actions: [
        IconButton(
          tooltip: context.miyoriLabel('Refresh'),
          icon: const Icon(Icons.refresh),
          onPressed: sealed.working ? null : () => sealed.refresh(),
        ),
      ],
      children: [
        const Section(
          'End-to-end encryption',
          subtitle: 'What stays private, and what the server can see.',
          localize: true,
        ),
        const CandyCard(
          tone: CandyTone.lavender,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              LocalizedText(e2eeCoverageNote),
              SizedBox(height: 8),
              LocalizedText(e2eeMetadataNote),
              SizedBox(height: 8),
              LocalizedText(e2eeReleaseNote),
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (sealed.working) const LinearProgressIndicator(),
        if (sealed.problem != null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: LocalizedText(
              sealed.problem!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        ...switch (sealed.state) {
          SealedState.unavailable => [
            const Empty(
              'Pair first',
              'Encrypted sync is available once you and your partner share a cloud space.',
              Icons.lock_outline,
              localize: true,
            ),
          ],
          SealedState.setup => [_Setup(sealed)],
          SealedState.awaitingApproval => [_Waiting(sealed)],
          SealedState.ready => [
            _Partner(sealed),
            const SizedBox(height: 12),
            _Devices(sealed),
            const SizedBox(height: 12),
            _Recovery(sealed),
            if (sealed.pending.isNotEmpty) ...[
              const SizedBox(height: 12),
              _Outbox(sealed),
            ],
          ],
        },
      ],
    ),
  );
}

String _deviceLabel() => Platform.isAndroid
    ? 'Android device'
    : Platform.isIOS
    ? 'Apple device'
    : onPc
    ? 'Windows PC'
    : 'Other device';

Future<void> _guard(BuildContext context, Future<void> Function() action) =>
    protect(context, action);

class _Setup extends StatelessWidget {
  const _Setup(this.sealed);
  final CloudSealed sealed;
  @override
  Widget build(BuildContext context) => Panel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const LocalizedText(
          'Turn on encrypted sync to share letters, capsules and Journal entries through your cloud space. Your private keys stay on this phone.',
        ),
        const SizedBox(height: 12),
        FilledButton.icon(
          icon: const Icon(Icons.lock_outline),
          label: const LocalizedText('Turn on encrypted sync'),
          onPressed: sealed.working
              ? null
              : () => _guard(context, () async {
                  await sealed.enable(
                    label: context.miyoriLabel(_deviceLabel()),
                  );
                  if (sealed.ready && context.mounted) {
                    await _offerRecovery(context, sealed);
                  }
                }),
        ),
      ],
    ),
  );
}

class _Code extends StatelessWidget {
  const _Code(this.publicKey);
  final List<int> publicKey;
  @override
  Widget build(BuildContext context) => FutureBuilder<String>(
    future: E2ee.deviceCode(publicKey),
    builder: (context, snapshot) => SelectableText(
      snapshot.data ?? '…',
      style: Theme.of(context).textTheme.titleLarge?.copyWith(
        fontFeatures: const [FontFeature.tabularFigures()],
        letterSpacing: 1.5,
      ),
    ),
  );
}

class _Waiting extends StatelessWidget {
  const _Waiting(this.sealed);
  final CloudSealed sealed;

  Future<void> _restore(BuildContext context) async {
    final secret = await showDialog<String>(
      context: context,
      builder: (_) => const RecoverySecretDialog(),
    );
    if (secret == null || !context.mounted) return;
    await _guard(context, () async {
      await sealed.restore(secret);
      if (context.mounted) {
        note(context, 'This device can open your encrypted space.');
      }
    });
  }

  Future<void> _startOver(BuildContext context) async {
    if (!await confirm(
          context,
          'Start over with new keys?',
          'Entries only your old keys could open stay unreadable. Your partner will see that your keys changed and can share their entries again. Your other devices must be approved again.',
          'Start over',
        ) ||
        !context.mounted) {
      return;
    }
    await _guard(context, () async {
      final secret = await sealed.rotateKeys();
      if (context.mounted) await showRecoverySecret(context, secret);
    });
  }

  @override
  Widget build(BuildContext context) {
    final key = sealed.devicePublic;
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const LocalizedText(
            'This device is waiting for approval. Open Encrypted space on a device where it is already on and approve this code:',
          ),
          const SizedBox(height: 10),
          if (key != null) _Code(key),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            icon: const Icon(Icons.key_outlined),
            label: const LocalizedText('Restore with recovery secret'),
            onPressed: sealed.working ? null : () => _restore(context),
          ),
          const SizedBox(height: 16),
          const LocalizedText(e2eeLostKeyNote),
          TextButton(
            onPressed: sealed.working ? null : () => _startOver(context),
            child: const LocalizedText('I lost my devices and secret'),
          ),
        ],
      ),
    );
  }
}

class _Partner extends StatelessWidget {
  const _Partner(this.sealed);
  final CloudSealed sealed;

  @override
  Widget build(BuildContext context) {
    final partner = sealed.partner;
    final changed = sealed.partnerKeyChanged;
    return CandyCard(
      tone: changed ? CandyTone.rose : CandyTone.mint,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LocalizedText(
            'Safety number',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 6),
          if (partner?.signPublic == null)
            const LocalizedText(
              'Your partner hasn’t turned on encrypted sync yet. Entries you sync now are shared with them once they do.',
            )
          else ...[
            if (changed)
              const LocalizedText(
                'Your partner’s keys changed. This happens after a new phone, a reset or a recovery. Compare the new safety number in person or on a call before trusting it. Until then, new entries are not shared with their devices.',
              )
            else
              LocalizedText(
                sealed.partnerVerified
                    ? 'You compared this number with your partner.'
                    : 'Compare this number with the one on your partner’s phone. If they match, nobody is in between.',
              ),
            const SizedBox(height: 8),
            FutureBuilder<String?>(
              future: sealed.safetyNumber(),
              builder: (context, snapshot) => SelectableText(
                snapshot.data ?? '…',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontFeatures: const [FontFeature.tabularFigures()],
                  letterSpacing: 1.2,
                ),
              ),
            ),
            if (changed || !sealed.partnerVerified)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.verified_user_outlined),
                  label: const LocalizedText('The numbers match'),
                  onPressed: sealed.working
                      ? null
                      : () => _guard(context, sealed.trustPartner),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _Devices extends StatelessWidget {
  const _Devices(this.sealed);
  final CloudSealed sealed;

  Future<void> _approve(BuildContext context, SealedDevice device) async {
    final code = await E2ee.deviceCode(device.encPublic);
    if (!context.mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const LocalizedText('Approve this device?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const LocalizedText(
              'Approve only if the new device shows exactly this code. It will be able to open your encrypted entries.',
            ),
            const SizedBox(height: 12),
            SelectableText(code, style: Theme.of(context).textTheme.titleLarge),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const LocalizedText('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const LocalizedText('The codes match'),
          ),
        ],
      ),
    );
    if (ok == true && context.mounted) {
      await _guard(
        context,
        () => sealed.approve(device.id, shown: device.encPublic),
      );
    }
  }

  Future<void> _revoke(BuildContext context, SealedDevice device) async {
    final self = device.id == sealed.deviceId;
    if (!await confirm(
          context,
          self ? 'Turn off encrypted sync here?' : 'Remove this device?',
          e2eeRevokeNote,
          'Remove',
        ) ||
        !context.mounted) {
      return;
    }
    await _guard(context, () => sealed.revoke(device.id));
  }

  Future<void> _rotate(BuildContext context) async {
    if (!await confirm(
          context,
          'Replace your keys?',
          'You get new keys and a new recovery secret. Your other devices must be approved again, and your partner will see that your keys changed. Use this after removing a lost or stolen device.',
          'Replace keys',
        ) ||
        !context.mounted) {
      return;
    }
    await _guard(context, () async {
      final secret = await sealed.rotateKeys();
      if (context.mounted) await showRecoverySecret(context, secret);
    });
  }

  @override
  Widget build(BuildContext context) {
    final devices = [
      ...?sealed.me?.devices.where((device) => !device.recovery),
    ];
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LocalizedText(
            'Your devices',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          for (final device in devices)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                device.id == sealed.deviceId
                    ? Icons.smartphone
                    : device.pending
                    ? Icons.hourglass_top
                    : device.active
                    ? Icons.devices
                    : Icons.block,
              ),
              title: Text(
                [
                  if (device.label.isNotEmpty) device.label,
                  if (device.id == sealed.deviceId)
                    context.miyoriLabel('This device'),
                ].join(' · '),
              ),
              subtitle: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  LocalizedText(switch (device.status) {
                    'active' => 'Approved',
                    'pending' => 'Waiting for approval',
                    _ => 'Removed',
                  }),
                  _Code(device.encPublic),
                ],
              ),
              trailing: device.pending
                  ? FilledButton(
                      onPressed: sealed.working
                          ? null
                          : () => _approve(context, device),
                      child: const LocalizedText('Approve'),
                    )
                  : device.active
                  ? IconButton(
                      tooltip: context.miyoriLabel('Remove device'),
                      icon: const Icon(Icons.remove_circle_outline),
                      onPressed: sealed.working
                          ? null
                          : () => _revoke(context, device),
                    )
                  : null,
            ),
          const LocalizedText(e2eeRevokeNote),
          TextButton(
            onPressed: sealed.working ? null : () => _rotate(context),
            child: const LocalizedText('Replace my keys'),
          ),
        ],
      ),
    );
  }
}

class _Recovery extends StatelessWidget {
  const _Recovery(this.sealed);
  final CloudSealed sealed;

  @override
  Widget build(BuildContext context) {
    final has =
        sealed.me?.devices.any((device) => device.recovery && device.active) ??
        false;
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LocalizedText(
            'Recovery secret',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 6),
          LocalizedText(
            has
                ? 'A recovery secret is set. Creating a new one replaces the old one.'
                : 'No recovery secret yet. Without one, losing this phone means losing your encrypted entries.',
          ),
          const SizedBox(height: 6),
          const LocalizedText(e2eeLostKeyNote),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            icon: const Icon(Icons.key_outlined),
            label: LocalizedText(
              has ? 'Create a new recovery secret' : 'Create recovery secret',
            ),
            onPressed: sealed.working
                ? null
                : () => _guard(context, () async {
                    final secret = await sealed.createRecoverySecret();
                    if (context.mounted) {
                      await showRecoverySecret(context, secret);
                    }
                  }),
          ),
        ],
      ),
    );
  }
}

Future<void> _offerRecovery(BuildContext context, CloudSealed sealed) async {
  if (!await confirm(
        context,
        'Create a recovery secret now?',
        'It lets a new phone open your encrypted entries if this one is lost.',
        'Create',
      ) ||
      !context.mounted) {
    return;
  }
  await _guard(context, () async {
    final secret = await sealed.createRecoverySecret();
    if (context.mounted) await showRecoverySecret(context, secret);
  });
}

/// Shows a new recovery secret once and asks the person to type its last
/// group back, so it is saved before the dialog closes.
Future<void> showRecoverySecret(BuildContext context, String secret) =>
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (context) => _SecretDialog(secret),
    );

class _SecretDialog extends StatefulWidget {
  const _SecretDialog(this.secret);
  final String secret;
  @override
  State<_SecretDialog> createState() => _SecretDialogState();
}

class _SecretDialogState extends State<_SecretDialog> {
  final _check = TextEditingController();
  bool _confirming = false;

  @override
  void dispose() {
    _check.dispose();
    super.dispose();
  }

  bool get _matches =>
      _check.text.trim().toUpperCase() == widget.secret.split('-').last;

  @override
  Widget build(BuildContext context) => FieldDialog(
    title: 'Your recovery secret',
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const LocalizedText(
          'Write it down or save it in a password manager. Miyori shows it only once and can’t show it again.',
        ),
        const SizedBox(height: 12),
        SelectableText(
          widget.secret,
          style: Theme.of(context).textTheme.titleMedium
              ?.copyWith(fontFamily: 'monospace', letterSpacing: 1),
        ),
        TextButton.icon(
          icon: const Icon(Icons.copy),
          label: const LocalizedText('Copy'),
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: widget.secret));
            if (context.mounted) {
              note(context, 'Copied. Paste it somewhere safe.');
            }
          },
        ),
        if (_confirming) ...[
          const SizedBox(height: 8),
          const LocalizedText(
            'Type the last group of five characters to confirm you saved it.',
          ),
          TextField(
            controller: _check,
            autocorrect: false,
            enableSuggestions: false,
            textCapitalization: TextCapitalization.characters,
            onChanged: (_) => setState(() {}),
          ),
        ],
      ],
    ),
    actions: [
      if (!_confirming)
        FilledButton(
          onPressed: () => setState(() => _confirming = true),
          child: const LocalizedText('I saved it'),
        )
      else
        FilledButton(
          onPressed: _matches ? () => Navigator.pop(context) : null,
          child: const LocalizedText('Done'),
        ),
    ],
  );
}

class _Outbox extends StatelessWidget {
  const _Outbox(this.sealed);
  final CloudSealed sealed;
  @override
  Widget build(BuildContext context) => Panel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LocalizedText(
          'Waiting to sync',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        for (final item in sealed.pending)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(
              item.problem == null
                  ? Icons.cloud_upload_outlined
                  : Icons.error_outline,
            ),
            title: Text(
              item.removed
                  ? context.miyoriLabel('Removal')
                  : (item.data['title'] as String? ?? ''),
            ),
            subtitle: LocalizedText(item.problem ?? 'Pending'),
            trailing: Wrap(
              children: [
                if (item.conflictRevision != null)
                  TextButton(
                    onPressed: () =>
                        _guard(context, () => sealed.keepThisVersion(item.id)),
                    child: const LocalizedText('Keep this version'),
                  )
                else if (item.problem != null)
                  IconButton(
                    tooltip: context.miyoriLabel('Try again'),
                    icon: const Icon(Icons.refresh),
                    onPressed: () =>
                        _guard(context, () => sealed.retry(item.id)),
                  ),
                if (item.problem != null)
                  IconButton(
                    tooltip: context.miyoriLabel('Discard'),
                    icon: const Icon(Icons.close),
                    onPressed: () =>
                        _guard(context, () => sealed.discard(item.id)),
                  ),
              ],
            ),
          ),
      ],
    ),
  );
}

/// A small action for record screens: syncs a shared entry to the
/// encrypted couple space, or shows its sync state.
class SealedSyncButton extends StatelessWidget {
  const SealedSyncButton(
    this.sealed,
    this.entry, {
    super.key,
    this.label = 'Sync encrypted to our space',
  });
  final CloudSealed? sealed;
  final Entry entry;
  final String label;

  @override
  Widget build(BuildContext context) {
    final space = sealed;
    if (!e2eeSyncEnabled ||
        space == null ||
        space.state == SealedState.unavailable) {
      return const SizedBox.shrink();
    }
    return ListenableBuilder(
      listenable: space,
      builder: (context, _) {
        if (!space.ready) {
          return OutlinedButton.icon(
            icon: const Icon(Icons.lock_outline),
            label: const LocalizedText('Set up encrypted sync'),
            onPressed: () => page(context, E2eeSettings(space)),
          );
        }
        final state = space.syncOf(entry.id);
        return switch (state) {
          SealedSync.none => OutlinedButton.icon(
            icon: const Icon(Icons.enhanced_encryption_outlined),
            label: LocalizedText(label),
            onPressed: () => protect(context, () async {
              if (!await confirm(
                    context,
                    'Sync encrypted?',
                    '$e2eeCoverageNote\n\n$e2eeMetadataNote',
                    'Sync',
                  ) ||
                  !context.mounted) {
                return;
              }
              await space.publish(entry);
              if (context.mounted) {
                note(context, 'Encrypted and queued for your space.');
              }
            }),
          ),
          SealedSync.synced => ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.lock),
            title: const LocalizedText('Synced encrypted to your space'),
            trailing: TextButton(
              onPressed: () => protect(context, () async {
                if (await confirm(
                      context,
                      'Remove the cloud copy?',
                      'Your partner’s app removes it on the next sync. Copies they already opened may remain on their devices.',
                      'Remove',
                    ) &&
                    context.mounted) {
                  await space.unpublish(entry.id);
                }
              }),
              child: const LocalizedText('Remove from cloud'),
            ),
          ),
          SealedSync.pending => const ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.cloud_upload_outlined),
            title: LocalizedText('Waiting to sync encrypted'),
          ),
          SealedSync.failed || SealedSync.conflict => ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.error_outline),
            title: const LocalizedText('Encrypted sync needs attention'),
            trailing: TextButton(
              onPressed: () => page(context, E2eeSettings(space)),
              child: const LocalizedText('Open'),
            ),
          ),
        };
      },
    );
  }
}

/// Asks for the recovery secret that opens an encrypted space.
class RecoverySecretDialog extends StatefulWidget {
  const RecoverySecretDialog({super.key});
  @override
  State<RecoverySecretDialog> createState() => _RecoverySecretDialogState();
}

class _RecoverySecretDialogState extends State<RecoverySecretDialog> {
  final _secret = TextEditingController();

  @override
  void dispose() {
    _secret.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FieldDialog(
    title: 'Restore with recovery secret',
    content: TextField(
      controller: _secret,
      autocorrect: false,
      enableSuggestions: false,
      textCapitalization: TextCapitalization.characters,
      decoration: InputDecoration(
        labelText: context.miyoriLabel('Recovery secret'),
        hintText: context.miyoriLabel('XXXXX-XXXXX-…'),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const LocalizedText('Cancel'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, _secret.text),
        child: const LocalizedText('Restore'),
      ),
    ],
  );
}
