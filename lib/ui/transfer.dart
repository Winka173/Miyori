import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import '../core/backup.dart';
import '../core/backup_crypto.dart';
import '../core/cloud_account.dart';
import '../core/desk.dart';
import '../core/domain.dart';
import 'cloud_space.dart' show CloudScope;
import 'design.dart';
import 'field_dialog.dart';
import 'strings.dart';
import 'forms.dart';

class TransferView extends StatelessWidget {
  const TransferView({super.key, this.selection = const []});
  final List<Entry> selection;

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final cloud = CloudScope.maybeOf(context);
    return Frame(
      localizeTitle: true,
      title: 'Backup & transfer',
      children: [
        const Panel(
          child: LocalizedText(
            'Save an encrypted package from this device. You can open a saved package here, including an archive downloaded from a previous provider.',
          ),
        ),
        const SizedBox(height: 12),
        if (world.exists) ...[
          ListTile(
            leading: const Icon(Icons.lock_outline),
            title: const LocalizedText('Back up this space'),
            subtitle: const LocalizedText(
              'For recovery. Includes personal entries and available originals.',
            ),
            onTap: () =>
                page(context, const _ExportPackage(PackagePurpose.backup)),
          ),
          ListTile(
            leading: const Icon(Icons.ios_share),
            title: const LocalizedText('Share selected items'),
            subtitle: const LocalizedText(
              'Choose specific items to exchange with your partner.',
            ),
            onTap: () => page(
              context,
              _ExportPackage(PackagePurpose.transfer, selection: selection),
            ),
          ),
        ],
        ListTile(
          leading: const Icon(Icons.file_open_outlined),
          title: const LocalizedText('Open a package'),
          subtitle: const LocalizedText(
            'Pick a file, unlock it and review before importing.',
          ),
          onTap: () => importBackup(context),
        ),
        if ((Platform.isAndroid || onPc) && cloud?.plans != null)
          ListTile(
            leading: const Icon(Icons.cloud_download_outlined),
            title: const LocalizedText('Export cloud data'),
            subtitle: const LocalizedText(
              'Save an encrypted ZIP of your authorized cloud data.',
            ),
            onTap: () => page(context, _CloudExportView(cloud!)),
          ),
        if (world.exchangePeer != null)
          ListTile(
            leading: const Icon(Icons.link_off_outlined),
            title: const LocalizedText('Disconnect this partner'),
            subtitle: const LocalizedText(
              'Remove their imported entries from this device.',
            ),
            onTap: () => protect(context, () async {
              if (!await confirm(
                context,
                'Disconnect this partner?',
                'Their imported entries will be removed and their older packages blocked on this device. Files you shared remain with the recipient.',
                'Disconnect',
              )) {
                return;
              }
              await world.detachPartner();
            }),
          ),
        const Section('How it works', localize: true),
        const LocalizedText(
          'A file provider can copy your package between devices. Miyori only applies changes when you import. Shared packages leave out private entries and location samples. Full backups can contain private or future-dated content. Keep the passphrase separate and only share it with the intended person.',
        ),
        const SizedBox(height: 8),
        const LocalizedText(
          'Keep an encrypted backup and its passphrase to recover entries stored on this device. Shared cloud plans are restored through your account.',
        ),
        if (world.preferences['legacyLocalUpgrade'] == true)
          const LocalizedText(
            'Your own saved records from the previous connection were kept. Former partner records and downloads that were never stored on this device are unavailable.',
          ),
      ],
    );
  }
}

class _CloudExportView extends StatefulWidget {
  const _CloudExportView(this.account);

  final CloudAccount account;

  @override
  State<_CloudExportView> createState() => _CloudExportViewState();
}

class _CloudExportViewState extends State<_CloudExportView> {
  bool _photos = true;
  bool _busy = false;

  Future<void> _save() async {
    final account = widget.account;
    final scope = account.plans;
    if (_busy || scope == null) return;
    final password = await _password(context, create: true);
    if (password == null || !mounted || _busy) return;
    setState(() => _busy = true);
    await protect(context, () async {
      final cache = await getTemporaryDirectory();
      final folder = await cache.createTemp('miyori-cloud-export-');
      try {
        final file = await account.exportCouple(
          scope,
          folder,
          password: password,
          includePhotos: _photos,
          canContinue: () => mounted,
        );
        if (!mounted || !identical(account.plans, scope)) return;
        final saved = onPc
            ? await saveCopyAs(file.path)
            : await const MethodChannel('miyori/documents')
                  .invokeMethod<bool>('saveCloudExport', {'path': file.path});
        if (mounted && saved == true) {
          note(context, 'Encrypted package saved to your chosen location.');
        }
      } finally {
        await folder.delete(recursive: true);
      }
    });
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final cloud = CloudScope.maybeOf(context);
    return Frame(
      localizeTitle: true,
      title: 'Export cloud data',
      children: [
        const Panel(
          child: LocalizedText(
            'The ZIP contains readable JSON and any shared photos you include. Use an archive app that supports AES-encrypted ZIP files. Back up entries stored on this device separately.',
          ),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const LocalizedText('Include shared photos'),
          value: _photos,
          onChanged: _busy ? null : (value) => setState(() => _photos = value),
        ),
        if (_busy) const LinearProgressIndicator(),
        FilledButton.icon(
          onPressed: _busy || cloud?.plans == null ? null : _save,
          icon: const Icon(Icons.save_alt),
          label: LocalizedText(
            _busy ? 'Preparing encrypted package…' : 'Save encrypted file',
          ),
        ),
      ],
    );
  }
}

class _ExportPackage extends StatefulWidget {
  const _ExportPackage(this.purpose, {this.selection = const []});
  final PackagePurpose purpose;
  final List<Entry> selection;

  @override
  State<_ExportPackage> createState() => _ExportPackageState();
}

class _ExportPackageState extends State<_ExportPackage> {
  late final Set<String> selected = widget.selection.map((e) => e.id).toSet();
  String? kind;
  bool busy = false;
  bool get backup => widget.purpose == PackagePurpose.backup;

  @override
  Widget build(BuildContext context) {
    final kinds = transferableKinds
        .where((k) => _selectable(k).isNotEmpty)
        .toList();
    final shown = kind ?? kinds.firstOrNull;
    final candidates = shown == null ? <Entry>[] : _selectable(shown);
    return Frame(
      localizeTitle: true,
      title: backup ? 'Encrypted backup' : 'Share selected items',
      children: [
        if (backup)
          const LocalizedText(
            'Use this backup to recover your own device or merge an older copy of the same space. It contains personal items. Choose a passphrase you can keep safe.',
          )
        else ...[
          Text(MiyoriStrings.of(context).selectedItems(selected.length)),
          if (kinds.isEmpty)
            const Empty(
              'Nothing to share yet',
              'Add a shared memory, plan or another shared item.',
              Icons.folder_open_outlined,
              localize: true,
              art: 'offline',
            ),
          if (shown != null)
            DropdownButtonFormField<String>(
              initialValue: shown,
              decoration: InputDecoration(
                labelText: context.miyoriLabel('Item type'),
              ),
              items: [
                for (final value in kinds)
                  DropdownMenuItem(
                    value: value,
                    child: LocalizedText(_kindName(value)),
                  ),
              ],
              onChanged: busy ? null : (value) => setState(() => kind = value),
            ),
          for (final item in candidates)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: selected.contains(item.id),
              title: Text(
                item.title.isEmpty
                    ? context.miyoriLabel(_kindName(item.kind))
                    : context.miyoriTitle(item.title),
              ),
              subtitle: Text(
                item.deleted
                    ? context.miyoriLabel(
                        'Deletion to apply on the other device',
                      )
                    : displayDate(context, item.date),
              ),
              onChanged: busy
                  ? null
                  : (enabled) => setState(() {
                      if (enabled == true) {
                        selected.add(item.id);
                      } else {
                        selected.remove(item.id);
                      }
                    }),
            ),
          const LocalizedText(
            'Share the passphrase separately. An imported letter or capsule follows the clock on the receiving device, and anyone who can unlock the package can read its contents outside Miyori.',
          ),
        ],
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: busy || !backup && selected.isEmpty
              ? null
              : () => export(toFiles: true),
          icon: busy
              ? const SizedBox.square(
                  dimension: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.save_alt),
          label: LocalizedText(
            busy ? 'Preparing encrypted package…' : 'Save encrypted file',
          ),
        ),
        OutlinedButton.icon(
          onPressed: busy || !backup && selected.isEmpty
              ? null
              : () => export(toFiles: false),
          icon: const Icon(Icons.share_outlined),
          label: const LocalizedText('Open share sheet'),
        ),
      ],
    );
  }

  List<Entry> _selectable(String kind) {
    final world = WorldScope.of(context);
    return [
      ...world.list(kind, includeCloud: false),
      ...world.list(kind, trash: true, includeCloud: false),
    ].where((entry) => canSendTransfer(entry, world.me)).toList();
  }

  Future<void> export({required bool toFiles}) async {
    if (busy) return;
    final world = WorldScope.of(context);
    final password = await _password(context, create: true);
    if (password == null || !mounted || busy) return;
    setState(() => busy = true);
    await protect(context, () async {
      final space = world.space;
      if (space == null) throw const FormatException('Create a space first.');
      final temporary = await getTemporaryDirectory();
      final staging = await temporary.createTemp('miyori-export-');
      try {
        final file = backup
            ? await world.writeBackup(working: staging, password: password)
            : await writePackage(
                vault: world.vault,
                working: staging,
                password: password,
                purpose: widget.purpose,
                spaceId: space.id,
                author: world.me,
                recipient: world.exchangePeer,
                entries: [
                  for (final entry in await world.vault.readAll())
                    if (selected.contains(entry.id) &&
                        canSendTransfer(entry, world.me))
                      entry,
                ],
              );
        if (!mounted) return;
        if (toFiles) {
          final saved = onPc
              ? await saveCopyAs(file.path)
              : await const MethodChannel('miyori/documents')
                    .invokeMethod<bool>('save', {'path': file.path});
          if (mounted && saved == true) {
            note(context, 'Encrypted package saved to your chosen location.');
          }
        } else {
          await shareFile(context, file.path);
        }
      } finally {
        if (await staging.exists()) await staging.delete(recursive: true);
      }
    });
    if (mounted) setState(() => busy = false);
  }
}

Future<void> importBackup(BuildContext context, {String? source}) async {
  final world = WorldScope.of(context);
  await protect(context, () async {
    final path = source ?? (await FilePicker.pickFiles()).firstOrNull?.path;
    if (path == null || !context.mounted) return;
    final encrypted = await BackupCrypto.isEncrypted(path);
    if (!context.mounted) return;
    final password = encrypted ? await _password(context) : null;
    if (!context.mounted || encrypted && password == null) return;
    if (!encrypted &&
        !await confirm(
          context,
          'Open an older backup?',
          'Miyori can recover its previous readable ZIP format on a fresh installation. Open only a file you trust.',
          'Review backup',
        )) {
      return;
    }
    if (!context.mounted) return;
    final temporary = await getTemporaryDirectory();
    if (!context.mounted) return;
    final package = await _withProgress(
      context,
      'Checking the package…',
      () => readPackage(path, temporary, password: password),
    );
    try {
      if (!context.mounted) return;
      final backup = package.purpose == PackagePurpose.backup;
      final approved = await confirm(
        context,
        backup ? 'Restore this backup?' : 'Import these shared items?',
        MiyoriStrings.of(context)
            .reviewPackage(package.entries.length, package.media.length),
        backup ? 'Restore' : 'Import items',
      );
      if (!approved || !context.mounted) return;
      final result = await _withProgress(
        context,
        'Importing to this device…',
        () => world.importPackage(package),
      );
      if (context.mounted) {
        note(
          context,
          MiyoriStrings.of(context)
              .importResult(result.applied, result.unchanged, result.conflicts),
        );
      }
    } finally {
      await package.dispose();
    }
  });
}

Future<T> _withProgress<T>(
  BuildContext context,
  String label,
  Future<T> Function() work,
) async {
  final navigator = Navigator.of(context, rootNavigator: true);
  final dialog = DialogRoute<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => PopScope(
      canPop: false,
      child: AlertDialog(
        title: LocalizedText(label),
        content: const LinearProgressIndicator(),
      ),
    ),
  );
  navigator.push(dialog);
  try {
    return await work();
  } finally {
    if (navigator.mounted && dialog.isActive) navigator.removeRoute(dialog);
  }
}

Future<String?> _password(BuildContext context, {bool create = false}) =>
    showDialog<String>(
      context: context,
      builder: (_) => PassphraseDialog(create),
    );

class PassphraseDialog extends StatefulWidget {
  const PassphraseDialog(this.create, {super.key});
  final bool create;

  @override
  State<PassphraseDialog> createState() => _PassphraseDialogState();
}

class _PassphraseDialogState extends State<PassphraseDialog> {
  final form = GlobalKey<FormState>();
  final phrase = TextEditingController(), verify = TextEditingController();
  bool hidden = true;

  @override
  void dispose() {
    phrase.dispose();
    verify.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FieldDialog(
    title: widget.create ? 'Protect this package' : 'Unlock package',
    content: Form(
      key: form,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (widget.create)
            const Padding(
              padding: EdgeInsets.only(bottom: 16),
              child: LocalizedText(
                'Use at least 12 characters. Miyori cannot recover this passphrase.',
              ),
            ),
          TextFormField(
            controller: phrase,
            obscureText: hidden,
            autocorrect: false,
            enableSuggestions: false,
            maxLength: 128,
            decoration: InputDecoration(
              labelText: context.miyoriLabel('Passphrase'),
              suffixIcon: IconButton(
                tooltip: context.miyoriLabel(
                  hidden ? 'Show passphrase' : 'Hide passphrase',
                ),
                onPressed: () => setState(() => hidden = !hidden),
                icon: Icon(hidden ? Icons.visibility : Icons.visibility_off),
              ),
            ),
            validator: (value) =>
                (value ?? '').runes.length < (widget.create ? 12 : 1)
                ? context.miyoriLabel(
                    widget.create
                        ? 'Enter at least 12 characters.'
                        : 'Enter your passphrase.',
                  )
                : null,
          ),
          if (widget.create)
            TextFormField(
              controller: verify,
              autocorrect: false,
              enableSuggestions: false,
              obscureText: hidden,
              maxLength: 128,
              decoration: InputDecoration(
                labelText: context.miyoriLabel('Confirm passphrase'),
              ),
              validator: (value) => value == phrase.text
                  ? null
                  : context.miyoriLabel('Passphrases differ.'),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const LocalizedText('Cancel'),
      ),
      FilledButton(
        onPressed: () {
          if (form.currentState!.validate()) {
            Navigator.pop(context, phrase.text);
          }
        },
        child: LocalizedText(widget.create ? 'Encrypt' : 'Unlock'),
      ),
    ],
  );
}

String _kindName(String value) => switch (value) {
  'journal' => 'Journal',
  'memory' => 'Memories',
  'goal' => 'Bucket list',
  'event' => 'Calendar',
  'milestone' => 'Milestones',
  'wishlist' => 'Love Wishlist',
  'playlist' => 'Couple Playlist',
  'notes' || 'expense' || 'checkin' => 'Items from earlier versions',
  'first_moment' => 'Our Firsts',
  'coupon' => 'Love Coupons',
  'partner_care' => 'Partner profile',
  'passport' => 'Couple Passport',
  'virtual_gift' => 'Virtual Gifts',
  'voice_note' => 'Voice of Love',
  'challenge' => 'Challenges',
  'scrapbook' => 'Photo Scrapbook',
  'letter' => 'Letters',
  'capsule' => 'Capsules',
  'ping' => 'Love Pings',
  'daily_answer' => 'Daily answers',
  'booth' || 'booth_frame' => 'Photobooth',
  _ => value,
};
