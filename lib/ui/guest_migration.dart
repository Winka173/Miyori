import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/cloud_account.dart';
import '../core/cloud_plans.dart';
import '../core/cloud_sealed.dart';
import '../core/guest_migration.dart';
import 'design.dart';
import 'e2ee_settings.dart';
import 'strings.dart';
import 'transfer.dart';

/// Display names of the kinds that can live in the cloud space.
String cloudKindName(String kind) => switch (kind) {
  'event' => 'Calendar',
  'goal' => 'Bucket list',
  'milestone' => 'Milestones',
  'wishlist' => 'Love Wishlist',
  'notes' => 'Shared notes',
  'playlist' => 'Couple Playlist',
  'expense' => 'Couple Expenses',
  'first_moment' => 'Our Firsts',
  'coupon' => 'Love Coupons',
  'partner_care' => 'Partner profile',
  'passport' => 'Couple Passport',
  'virtual_gift' => 'Virtual Gifts',
  'date_idea' => 'Date ideas',
  'date_jar' => 'Date Jar',
  'counter' => 'Relationship start date',
  _ => kind,
};

/// Count label. Proposed as MiyoriStrings.entryCount for the lead.
String entryCount(BuildContext context, int count) =>
    Localizations.localeOf(context).languageCode == 'vi'
    ? '$count mục'
    : count == 1
    ? '1 entry'
    : '$count entries';

const _flagDefaults = {'guest_migration': true, 'cloud_restore': true};

/// A card that suggests the migration or a restore once per couple on this
/// device, after pairing. Hidden when there is nothing to do, after "Not now",
/// or when the server switches the matching feature flag off.
class GuestMigrationOffer extends StatefulWidget {
  const GuestMigrationOffer(this.account, {super.key});
  final CloudAccount account;

  @override
  State<GuestMigrationOffer> createState() => _GuestMigrationOfferState();
}

class _GuestMigrationOfferState extends State<GuestMigrationOffer> {
  Future<MigrationOffer>? _offer;
  CloudPlans? _ledger;

  Future<MigrationOffer> _load(CloudPlans ledger) async {
    final offer = await widget.account.guestMigration(ledger).offer();
    if (offer == MigrationOffer.none) return offer;
    final flags = await widget.account.featureFlags(defaults: _flagDefaults);
    final enabled = offer == MigrationOffer.migrate
        ? flags['guest_migration'] != false
        : flags['cloud_restore'] != false;
    return enabled ? offer : MigrationOffer.none;
  }

  @override
  Widget build(BuildContext context) {
    final ledger = widget.account.paired ? widget.account.plans : null;
    if (ledger == null || ledger.closed) return const SizedBox.shrink();
    if (!identical(ledger, _ledger)) {
      _ledger = ledger;
      _offer = _load(ledger);
    }
    return FutureBuilder<MigrationOffer>(
      future: _offer,
      builder: (context, snapshot) {
        final offer = snapshot.data;
        if (offer == null || offer == MigrationOffer.none) {
          return const SizedBox.shrink();
        }
        final migrate = offer == MigrationOffer.migrate;
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Panel(
            tone: migrate ? CandyTone.mint : CandyTone.sky,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                LocalizedText(
                  migrate
                      ? 'Bring your guest space to the cloud'
                      : 'Restore from our space',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 6),
                LocalizedText(
                  migrate
                      ? 'Choose which shared plans to copy into your cloud space. Private entries stay on this device.'
                      : 'Your shared cloud plans are on this device now. See what the cloud can and cannot restore.',
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    CandyButton(
                      compact: true,
                      label: LocalizedText(migrate ? 'Review' : 'Open'),
                      onPressed: () async {
                        await page(
                          context,
                          migrate
                              ? GuestMigrationPage(widget.account)
                              : CloudRestorePage(widget.account),
                        );
                        if (mounted) setState(() => _offer = _load(ledger));
                      },
                    ),
                    TextButton(
                      onPressed: () => protect(context, () async {
                        await widget.account.guestMigration(ledger).dismiss();
                        if (mounted) {
                          setState(
                            () => _offer = Future.value(MigrationOffer.none),
                          );
                        }
                      }),
                      child: const LocalizedText('Not now'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Opens the wizard after the first pairing on this device when there is
/// something to copy or restore. Safe to call more than once.
Future<void> offerGuestMigration(
  BuildContext context,
  CloudAccount account,
) async {
  final ledger = account.plans;
  if (ledger == null || !account.paired) return;
  final offer = await account.guestMigration(ledger).offer();
  if (offer == MigrationOffer.none || !context.mounted) return;
  final flags = await account.featureFlags(defaults: _flagDefaults);
  if (!context.mounted) return;
  if (offer == MigrationOffer.migrate && flags['guest_migration'] != false) {
    await page(context, GuestMigrationPage(account));
  } else if (offer == MigrationOffer.restore &&
      flags['cloud_restore'] != false) {
    await page(context, CloudRestorePage(account));
  }
}

enum _Stage { preview, copying, syncing, done }

class GuestMigrationPage extends StatefulWidget {
  const GuestMigrationPage(this.account, {super.key});
  final CloudAccount account;

  @override
  State<GuestMigrationPage> createState() => _GuestMigrationPageState();
}

class _GuestMigrationPageState extends State<GuestMigrationPage> {
  CloudPlans? _ledger;
  GuestMigration? _migration;
  MigrationPreview? _preview;
  MigrationCheckpoint? _checkpoint;
  MigrationResult? _result;
  int? _allowance;
  final _chosen = <String>{};
  bool _consent = false;
  bool _leaving = false;
  _Stage _stage = _Stage.preview;
  int _done = 0, _total = 0;
  String? _message;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _leaving = true;
    super.dispose();
  }

  bool _active(CloudPlans ledger) =>
      mounted &&
      !_leaving &&
      identical(widget.account.plans, ledger) &&
      !ledger.closed;

  Future<void> _load() async {
    final ledger = widget.account.plans;
    if (ledger == null || !widget.account.paired) {
      setState(
        () => _message = 'Pair with your partner in Our cloud space first.',
      );
      return;
    }
    try {
      // Pull first so entries already in the cloud are recognised.
      await widget.account.refresh();
      if (!_active(ledger)) return;
      final migration = widget.account.guestMigration(ledger);
      final preview = await migration.preview();
      final checkpoint = await migration.checkpoint();
      final allowance = await widget.account.migrationAllowance(ledger);
      if (!_active(ledger)) return;
      setState(() {
        _ledger = ledger;
        _migration = migration;
        _preview = preview;
        _checkpoint = checkpoint;
        _allowance = allowance;
        _result = checkpoint?.result;
        _chosen
          ..clear()
          ..addAll(
            checkpoint != null && !checkpoint.finished
                ? checkpoint.kinds
                : preview.kinds.values
                      .where((kind) => kind.ready.isNotEmpty)
                      .map((kind) => kind.kind),
          );
        _message = null;
      });
    } catch (_) {
      if (mounted) {
        setState(
          () => _message = 'Cloud space is unavailable. You can try again.',
        );
      }
    }
  }

  Future<void> _start() async {
    final migration = _migration, ledger = _ledger;
    if (migration == null || ledger == null || _chosen.isEmpty || !_consent) {
      return;
    }
    setState(() {
      _stage = _Stage.copying;
      _message = null;
    });
    try {
      await migration.run(
        _chosen,
        allowance: _allowance,
        canContinue: () => _active(ledger),
        onProgress: (done, total) {
          if (mounted) {
            setState(() {
              _done = done;
              _total = total;
            });
          }
        },
      );
      if (!_active(ledger)) return;
      setState(() => _stage = _Stage.syncing);
      for (var round = 0; round < 60 && _active(ledger); round++) {
        await widget.account.refresh();
        if (!ledger.pending && !ledger.syncing) break;
        if (widget.account.failure != null) break;
      }
      if (!_active(ledger)) return;
      final result = await migration.reconcile();
      final checkpoint = await migration.checkpoint();
      if (!mounted) return;
      setState(() {
        _result = result;
        _checkpoint = checkpoint;
        _stage = _Stage.done;
      });
    } on FormatException catch (error) {
      if (mounted) {
        setState(() {
          _message = error.message;
          _stage = _Stage.preview;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _message =
              'The copy stopped. Your progress is saved; you can resume.';
          _stage = _Stage.preview;
        });
      }
    }
  }

  Future<void> _check() async {
    final migration = _migration;
    if (migration == null) return;
    await widget.account.refresh();
    final result = await migration.reconcile();
    if (mounted) setState(() => _result = result);
  }

  @override
  Widget build(BuildContext context) {
    final preview = _preview;
    final theme = Theme.of(context).textTheme;
    final busy = _stage == _Stage.copying || _stage == _Stage.syncing;
    return PopScope(
      canPop: !busy,
      child: Frame(
        title: 'Move to our cloud space',
        localizeTitle: true,
        children: [
          const LocalizedText(
            'Copy shared plans from this device into the cloud space you share with your partner. Nothing is copied until you choose. Everything stays on this device too.',
          ),
          const SizedBox(height: 12),
          if (_message case final message?)
            Semantics(liveRegion: true, child: LocalizedText(message)),
          if (preview == null && _message == null)
            LinearProgressIndicator(
              semanticsLabel: context.miyoriLabel('Working…'),
            ),
          if (preview != null && _stage == _Stage.preview) ...[
            if (_checkpoint case final point?
                when !point.finished && point.staged.isNotEmpty)
              Panel(
                tone: CandyTone.butter,
                child: const LocalizedText(
                  'A previous copy was interrupted. Continue to finish it. Entries already copied are not sent again.',
                ),
              ),
            const Section('What can go to the cloud', localize: true),
            if (preview.kinds.isEmpty)
              const LocalizedText(
                'Nothing on this device can be copied to the cloud space.',
              ),
            for (final kind in preview.kinds.values)
              CheckboxListTile(
                value: _chosen.contains(kind.kind),
                onChanged: kind.ready.isEmpty
                    ? null
                    : (value) => setState(
                        () => value == true
                            ? _chosen.add(kind.kind)
                            : _chosen.remove(kind.kind),
                      ),
                title: LocalizedText(cloudKindName(kind.kind)),
                subtitle: Text(
                  [
                    '${context.miyoriLabel('Ready')}: ${entryCount(context, kind.ready.length)}',
                    if (kind.inCloud > 0)
                      '${context.miyoriLabel('Already in the cloud')}: ${kind.inCloud}',
                    if (kind.private + kind.sealed + kind.partner > 0)
                      '${context.miyoriLabel('Stays on this device')}: ${kind.private + kind.sealed + kind.partner}',
                    if (kind.unsupported > 0)
                      '${context.miyoriLabel('Cannot be shared')}: ${kind.unsupported}',
                  ].join(' · '),
                ),
              ),
            const Section('Stays on this device', localize: true),
            Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${context.miyoriLabel('Private entries')}: ${entryCount(context, preview.privateCount)}',
                  ),
                  Text(
                    '${context.miyoriLabel('Journal, letters, capsules and other local-only entries')}: ${entryCount(context, preview.localOnlyCount)}',
                  ),
                  const SizedBox(height: 6),
                  const LocalizedText(
                    'Private entries never upload. Photos and attachments are not part of this copy. Keep an encrypted backup to move local-only content to another device.',
                  ),
                ],
              ),
            ),
            if (_allowance case final allowance?)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  '${context.miyoriLabel('Cloud space room for new entries')}: $allowance',
                  style: theme.bodySmall,
                ),
              ),
            CheckboxListTile(
              value: _consent,
              onChanged: preview.ready == 0
                  ? null
                  : (value) => setState(() => _consent = value == true),
              title: const LocalizedText(
                'I agree to copy the chosen kinds to our cloud space, where my partner can see them.',
              ),
            ),
            const SizedBox(height: 8),
            CandyButton(
              label: LocalizedText(
                _checkpoint != null && !_checkpoint!.finished
                    ? 'Continue copying'
                    : 'Start copying',
              ),
              icon: const Icon(Icons.cloud_upload_outlined),
              onPressed: _consent && _chosen.isNotEmpty && preview.ready > 0
                  ? _start
                  : null,
            ),
          ],
          if (busy) ...[
            LocalizedText(
              _stage == _Stage.copying
                  ? 'Copying to the cloud space…'
                  : 'Syncing with the cloud space…',
              style: theme.titleMedium,
            ),
            const SizedBox(height: 8),
            LinearProgressIndicator(
              value: _stage == _Stage.copying && _total > 0
                  ? _done / _total
                  : null,
              semanticsLabel: context.miyoriLabel('Copying'),
            ),
            if (_stage == _Stage.copying)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text('$_done / $_total'),
              ),
          ],
          if (_result case final result?
              when _stage == _Stage.done ||
                  (_stage == _Stage.preview && _checkpoint?.finished == true))
            _ResultPanel(
              result: result,
              onCheck: () => protect(context, _check),
            ),
        ],
      ),
    );
  }
}

class _ResultPanel extends StatelessWidget {
  const _ResultPanel({required this.result, required this.onCheck});
  final MigrationResult result;
  final VoidCallback onCheck;

  @override
  Widget build(BuildContext context) {
    final label = context.miyoriLabel;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Panel(
        tone: result.complete ? CandyTone.mint : CandyTone.butter,
        child: Semantics(
          liveRegion: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              LocalizedText(
                result.complete
                    ? 'Copy complete and verified'
                    : 'Copy needs attention',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 6),
              Text('${label('Copied')}: ${result.staged}'),
              Text('${label('Synced')}: ${result.synced}'),
              if (result.confirmed case final confirmed?)
                Text('${label('Confirmed by the cloud')}: $confirmed'),
              if (result.pending > 0)
                Text('${label('Waiting to sync')}: ${result.pending}'),
              if (result.failed > 0)
                Text('${label('Needs review')}: ${result.failed}'),
              if (result.overAllowance > 0)
                Text('${label('Not copied')}: ${result.overAllowance}'),
              Text('${label('Still on this device')}: ${result.localKept}'),
              for (final issue in result.discrepancies)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: LocalizedText(issue),
                ),
              if (!result.complete)
                TextButton.icon(
                  onPressed: onCheck,
                  icon: const Icon(Icons.refresh),
                  label: const LocalizedText('Check again'),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Restore on a newly signed-in device: shows what came back from the cloud
/// space and explains what only an encrypted backup can bring back.
class CloudRestorePage extends StatefulWidget {
  const CloudRestorePage(this.account, {super.key, this.openRecovery});
  final CloudAccount account;

  /// Opens the end-to-end encryption recovery flow when it is available.
  final VoidCallback? openRecovery;

  @override
  State<CloudRestorePage> createState() => _CloudRestorePageState();
}

class _CloudRestorePageState extends State<CloudRestorePage> {
  Future<RestoreSummary?>? _summary;

  @override
  void initState() {
    super.initState();
    _summary = _load();
  }

  Future<RestoreSummary?> _load() async {
    final ledger = widget.account.plans;
    if (ledger == null || !widget.account.paired) return null;
    await widget.account.refresh();
    if (ledger.closed) return null;
    final world = widget.account.world;
    return restoreSummary(world, ledger, local: await world.vault.readAll());
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return Frame(
      title: 'Restore from our space',
      localizeTitle: true,
      actions: [
        IconButton(
          tooltip: context.miyoriLabel('Check again'),
          icon: const Icon(Icons.refresh),
          onPressed: () => setState(() => _summary = _load()),
        ),
      ],
      children: [
        FutureBuilder<RestoreSummary?>(
          future: _summary,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return LinearProgressIndicator(
                semanticsLabel: context.miyoriLabel('Working…'),
              );
            }
            final summary = snapshot.data;
            if (snapshot.hasError || summary == null) {
              return const LocalizedText(
                'Sign in and pair in Our cloud space to restore shared plans.',
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Section('Restored from the cloud', localize: true),
                Panel(
                  tone: CandyTone.mint,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (summary.cloudByKind.isEmpty)
                        const LocalizedText(
                          'Your cloud space has no shared plans yet.',
                        ),
                      for (final kind in summary.cloudByKind.entries)
                        Text(
                          '${context.miyoriLabel(cloudKindName(kind.key))}: ${entryCount(context, kind.value)}',
                        ),
                      if (summary.syncing || summary.pending > 0)
                        const LocalizedText('Still syncing. Check again soon.'),
                      if (summary.needsReview > 0)
                        Text(
                          '${context.miyoriLabel('Needs review in Our cloud space')}: ${summary.needsReview}',
                        ),
                      const SizedBox(height: 6),
                      LocalizedText(
                        'Shared photos open from the cloud gallery when you view them.',
                        style: theme.bodySmall,
                      ),
                    ],
                  ),
                ),
                if (e2eeSyncEnabled) ...[
                  const Section('Encrypted items', localize: true),
                  Panel(
                    tone: CandyTone.lavender,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const LocalizedText(
                          'End-to-end encrypted items can be read on this device only after you enter your recovery secret or approve this device from another one.',
                        ),
                        TextButton.icon(
                          onPressed:
                              widget.openRecovery ??
                              () => page(
                                context,
                                E2eeSettings(widget.account.sealed),
                              ),
                          icon: const Icon(Icons.key_outlined),
                          label: const LocalizedText('Enter recovery secret'),
                        ),
                      ],
                    ),
                  ),
                ],
                const Section('Not in the cloud', localize: true),
                Panel(
                  tone: CandyTone.butter,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const LocalizedText(
                        'Local-only content never left the device it was made on, so the cloud cannot restore it: private entries, journal entries, letters and capsules kept on the device, voice notes, original photos and attachments, and drafts.',
                      ),
                      if (summary.localOnlyCount + summary.privateCount > 0)
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(
                            '${context.miyoriLabel('Only on this device')}: ${entryCount(context, summary.localOnlyCount + summary.privateCount)}',
                          ),
                        ),
                      const SizedBox(height: 6),
                      const LocalizedText(
                        'To move them, save an encrypted .miyori backup on the old device and import it here.',
                      ),
                      TextButton.icon(
                        onPressed: () => page(context, const TransferView()),
                        icon: const Icon(Icons.folder_copy_outlined),
                        label: const LocalizedText('Backup & transfer'),
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ],
    );
  }
}
