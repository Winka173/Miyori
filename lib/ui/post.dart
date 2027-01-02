import 'dart:async';

import 'package:clock/clock.dart';
import 'package:material_ui/material_ui.dart';

import '../core/cloud_sealed.dart';
import '../core/cloud_love.dart' show LoveSignal;
import '../core/domain.dart';
import '../core/letters_capsules.dart';
import '../core/model.dart' show World;
import 'cloud_love_page.dart';
import 'cloud_space.dart' show CloudScope;
import 'design.dart';
import 'love_signal_art.dart';
import 'moments.dart';
import 'e2ee_settings.dart' show SealedSyncButton;
import 'kept.dart';
import 'memory_library.dart' show memoryEditor;
import 'reminder_access.dart';
import 'strings.dart';
import 'forms.dart';
import 'transfer.dart';
import 'world_views.dart' show AvatarArt;
import 'thumb_kiss.dart' show ThumbKissPage;

const letterModes = [
  'Open immediately',
  'Scheduled',
  'Birthday',
  'Anniversary',
  'Good morning',
  'Good night',
  'Apology',
  'Thank you',
  'Missing you',
  'Future',
];
const letterFields = [
  Field('title', 'Subject', required: true),
  Field('body', 'Dear…', lines: 9, required: true),
  Field('mode', 'Occasion', choices: letterModes),
  Field('paper', 'Stationery', choices: ['Cream', 'Lavender', 'Rose', 'Sage']),
  Field('envelope', 'Envelope', choices: ['Twilight', 'Apricot', 'Orchid']),
  Field('font', 'Type style', choices: ['Storybook', 'Ink', 'Typewriter']),
  Field('signature', 'Signature'),
];

Widget writeLetter({Entry? draft, Json initial = const {}}) => EntryEditor(
  title: draft == null
      ? initial[replyToKey] == null
            ? 'Write a letter'
            : 'Reply with a letter'
      : 'Edit draft',
  kind: 'letter',
  personal: true,
  schedule: true,
  media: true,
  fields: letterFields,
  existing: draft,
  initial: {'mode': 'Open immediately', ...initial},
  submit: 'Save draft',
  normalize: (data) => stampCreated(data, fallback: draft?.updated),
);

/// Local copy of the opening marker for letters and capsules.
Entry? openedMarker(World world, Entry item) => world
    .list('opened')
    .where((e) => e.data['parent'] == item.id && e.owner == world.me)
    .firstOrNull;

/// Records that this person opened [item]. It re-checks the opening time
/// against the clock, so a notification or link that arrives early (or names
/// a record that is still sealed) can never open it.
Future<void> markOpened(World world, Entry item) {
  final current = world.entry(item.id) ?? item;
  if (!canOpenNow(current, clock.now())) {
    return Future.error(StateError('This is still sealed.'));
  }
  return world.save(
    'opened',
    {'parent': item.id},
    id: world.singleton('opened', '${world.me}/${item.id}'),
    personal: true,
    createOnly: true,
  );
}

/// Rebuilds a screen once the next opening time passes, so a sealed letter
/// or capsule turns ready while it is on screen. Long waits re-arm daily.
mixin RefreshAtUnlock<T extends StatefulWidget> on State<T> {
  Timer? _unlockTimer;
  DateTime? _unlockAt;

  void refreshAt(DateTime? at) {
    if (at == _unlockAt) return;
    _unlockTimer?.cancel();
    _unlockTimer = null;
    _unlockAt = at;
    if (at == null) return;
    final wait = at.difference(clock.now());
    if (wait.isNegative) return;
    const longest = Duration(hours: 12);
    _unlockTimer = Timer(
      wait > longest ? longest : wait + const Duration(milliseconds: 20),
      () {
        _unlockAt = null;
        if (mounted) setState(() {});
      },
    );
  }

  @override
  void dispose() {
    _unlockTimer?.cancel();
    super.dispose();
  }
}

/// The encrypted couple space, when cloud sync is configured and paired.
CloudSealed? sealedSpace(BuildContext context) =>
    CloudSealed.of(CloudScope.maybeOf(context));

/// Rebuilds [builder] when the encrypted space changes.
Widget withSealedSpace(
  BuildContext context,
  Widget Function(BuildContext context, CloudSealed? sealed) builder,
) {
  final sealed = sealedSpace(context);
  return sealed == null
      ? builder(context, null)
      : ListenableBuilder(
          listenable: sealed,
          builder: (context, _) => builder(context, sealed),
        );
}

/// Title for a record whose content is not available on this device.
String sealedTitle(BuildContext context, Entry item, String sealed) =>
    switch (item.data[sealedPlaceholderKey]) {
      null => item.title,
      'sealed' => context.miyoriLabel(sealed),
      _ => context.miyoriLabel('Can’t be opened on this device yet'),
    };

String _onDate(BuildContext context, String label, DateTime instant) =>
    '${context.miyoriLabel(label)} ${displayLocalMoment(context, instant)}';

class _Fact extends StatelessWidget {
  const _Fact(this.icon, this.text, {this.onTap});
  final IconData icon;
  final String text;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: EdgeInsets.zero,
    dense: true,
    leading: Icon(icon, size: 20),
    title: Text(text),
    trailing: onTap == null ? null : const Icon(Icons.chevron_right),
    onTap: onTap,
  );
}

class Letters extends StatefulWidget {
  const Letters({super.key});
  @override
  State<Letters> createState() => _LettersState();
}

class _LettersState extends State<Letters> with RefreshAtUnlock {
  var filter = 'Inbox';

  /// The letter typed in Write letter and kept with "Save draft" on Back:
  /// it is not an entry yet, so Drafts lists it from the editor's own copy.
  Json? _pending;
  bool _pendingLoaded = false;

  Future<void> _loadPending(World world) async {
    try {
      final draft = await world.vault.setting(
        'draft/letter/new',
        <String, dynamic>{},
      );
      final fields = draft['fields'];
      final hasText =
          draft['id'] != null &&
          fields is Map &&
          fields.values.any(
            (v) =>
                v is String && v.trim().isNotEmpty && v != 'Open immediately',
          );
      if (mounted) {
        setState(() {
          _pending = hasText ? Json.from(draft) : null;
          _pendingLoaded = true;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _pendingLoaded = true);
    }
  }

  Future<void> _openEditor(
    BuildContext context,
    World world,
    Widget view,
  ) async {
    final result = await page<Entry>(context, view);
    if (!mounted) return;
    await _loadPending(world);
    if (result != null && context.mounted) {
      letterMoment(context);
      await page(context, LetterDetail(result.id));
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_pendingLoaded) unawaited(_loadPending(WorldScope.of(context)));
  }

  @override
  Widget build(BuildContext context) =>
      withSealedSpace(context, (context, sealed) => _build(context, sealed));

  Widget _build(BuildContext context, CloudSealed? sealed) {
    final world = WorldScope.of(context);
    final now = clock.now();
    final letters = withSealed(world, sealed, 'letter');
    refreshAt(nextUnlock(letters, now));
    final waiting = letters.any(
      (item) =>
          isSealed(item, now) &&
          releaseNotifiesMe(item, world.me) &&
          world.preferences['archive/${item.id}'] != true,
    );
    final items = letters.where((item) {
      final favorite = world.preferences['favorite/${item.id}'] == true;
      final archive = world.preferences['archive/${item.id}'] == true;
      return switch (filter) {
        'Favorites' => favorite,
        'Archive' => archive,
        'Drafts' => item.isPrivate && !archive,
        'Sent' => item.owner == world.me && !item.isPrivate && !archive,
        _ => item.owner != world.me && !archive,
      };
    });
    return Frame(
      title: 'Love letters',
      actions: [
        IconButton(
          tooltip: context.miyoriLabel('Letter templates'),
          icon: const Icon(Icons.style_outlined),
          onPressed: () => page(
            context,
            Frame(
              title: 'Letter templates',
              localizeTitle: true,
              children: [
                FilledButton(
                  onPressed: () => page(
                    context,
                    const EntryEditor(
                      title: 'Save a letter template',
                      kind: 'letter_template',
                      personal: true,
                      fields: letterFields,
                    ),
                  ),
                  child: const LocalizedText('New template'),
                ),
                for (final template in world.list('letter_template'))
                  ListTile(
                    title: Text(template.title),
                    onTap: () =>
                        page(context, writeLetter(initial: template.data)),
                  ),
              ],
            ),
          ),
        ),
      ],
      fab: FloatingActionButton.extended(
        icon: const Icon(Icons.edit_outlined),
        label: const LocalizedText('Write letter'),
        onPressed: () => _openEditor(context, world, writeLetter()),
      ),
      children: [
        const Section(
          'The postbox',
          subtitle: 'A few words can go a long way.',
          localize: true,
        ),
        Wrap(
          spacing: 8,
          children: [
            for (final name in [
              'Inbox',
              'Sent',
              'Drafts',
              'Favorites',
              'Archive',
            ])
              ChoiceChip(
                label: LocalizedText(name),
                selected: filter == name,
                onSelected: (_) => setState(() => filter = name),
              ),
          ],
        ),
        if (waiting && filter == 'Inbox') const ReadyNoticeHint('letter'),
        if (filter == 'Drafts' && _pending != null)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Panel(
              onTap: () => _openEditor(context, world, writeLetter()),
              child: Row(
                children: [
                  const Icon(Icons.edit_note, size: 33),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          ((_pending!['fields'] as Map)['title'] as String?)
                                      ?.trim()
                                      .isNotEmpty ==
                                  true
                              ? ((_pending!['fields'] as Map)['title']
                                    as String)
                              : context.miyoriLabel('Letter draft'),
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Sticker(
                            context.miyoriLabel('Draft'),
                            angle: 0,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        if (items.isEmpty && !(filter == 'Drafts' && _pending != null))
          const Empty(
            'The postbox is quiet',
            'Letters in this collection will appear here.',
            Icons.markunread_mailbox_outlined,
            localize: true,
            art: './chibi-minh-letter',
          ),
        for (final item in items)
          Kept(
            id: item.id,
            view: filter,
            child: Padding(
              padding: const EdgeInsets.only(top: 10),
              child: _LetterTile(item, now: now),
            ),
          ),
      ],
    );
  }
}

class _LetterTile extends StatelessWidget {
  const _LetterTile(this.item, {required this.now});
  final Entry item;
  final DateTime now;
  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final opened = openedMarker(world, item);
    final state = letterState(
      item,
      me: world.me,
      opened: opened != null,
      now: now,
    );
    final created = createdAt(item);
    final when = switch (state) {
      LetterState.scheduled when item.releaseAt != null => _onDate(
        context,
        'Opens',
        item.releaseAt!,
      ),
      LetterState.opened => _onDate(context, 'Opened on', opened!.updated),
      _ when created != null => _onDate(context, 'Written on', created),
      _ => null,
    };
    final from = item.isPrivate
        ? null
        : item.owner == world.me
        ? '${context.miyoriLabel('To')} ${world.partnerName}'
        : '${context.miyoriLabel('From')} ${world.partnerName}';
    return Panel(
      onTap: () => page(context, LetterDetail(item.id)),
      child: Row(
        children: [
          Icon(switch (state) {
            LetterState.draft => Icons.edit_note,
            LetterState.scheduled => Icons.lock_clock_outlined,
            LetterState.ready => Icons.mark_email_unread_outlined,
            LetterState.opened => Icons.drafts_outlined,
            LetterState.saved => Icons.mail_outline,
          }, size: 33),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  sealedTitle(context, item, 'A sealed letter'),
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Sticker(
                    context.miyoriLabel(letterStateLabel(state)),
                    angle: 0,
                  ),
                ),
                if (from != null) Text(from),
                if (when != null) Text(when),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class LetterDetail extends StatefulWidget {
  const LetterDetail(this.id, {super.key});
  final String id;
  @override
  State<LetterDetail> createState() => _LetterDetailState();
}

class _LetterDetailState extends State<LetterDetail> with RefreshAtUnlock {
  bool open = false, busy = false, opening = false;

  // The mark that it was opened is saved first and alone would show the
  // letter: this holds it back until the envelope has opened on screen.
  bool unsealing = false;

  Future<void> _delete(Entry item) async {
    final world = WorldScope.of(context);
    final ok = await confirm(
      context,
      item.isPrivate ? 'Delete this draft?' : 'Delete this letter?',
      item.isPrivate ? 'The draft will be removed from this device.' : 'The letter will be removed from this device. A copy already shared in a transfer stays on the other phone unless that phone imports this deletion.',
      'Delete',
    );
    if (!ok || !mounted) return;
    await protect(context, () async {
      await world.save('letter', item.data, id: item.id, deleted: true);
      if (mounted) Navigator.of(context).pop();
    });
  }

  Future<void> _reply(Entry item) async {
    final draft = await page<Entry>(
      context,
      writeLetter(
        initial: letterReplyInitial(item, prefix: context.miyoriLabel('Re:')),
      ),
    );
    if (draft != null && mounted) {
      await page(context, LetterDetail(draft.id));
    }
  }

  @override
  Widget build(BuildContext context) =>
      withSealedSpace(context, (context, sealed) => _build(context, sealed));

  Widget _build(BuildContext context, CloudSealed? sealed) {
    final world = WorldScope.of(context);
    final item = entryWithSealed(world, sealed, widget.id);
    if (item == null || item.deleted) {
      return const Frame(title: 'Letter', localizeTitle: true, children: []);
    }
    final now = clock.now();
    refreshAt(nextUnlock([item], now));
    final unreadable =
        item.data[sealedPlaceholderKey] != null && !isSealed(item, now);
    final received = item.owner != world.me;
    final locked = received && isSealed(item, now);
    final favorite = world.preferences['favorite/${item.id}'] == true;
    final archived = world.preferences['archive/${item.id}'] == true;
    final marker = openedMarker(world, item);
    final opened = marker != null && !unsealing;
    final show = !locked && !unreadable && (open || !received || opened);
    final created = createdAt(item);
    final replyTo = item.data[replyToKey] as String?;
    final original = replyTo == null ? null : world.entry(replyTo);
    final originalTitle =
        original?.title ?? item.data[replyTitleKey] as String? ?? '';
    final sheet = switch (item.data['paper']) {
      'Lavender' => const Color(0xffece0fb),
      'Rose' => const Color(0xffffe0e6),
      'Sage' => const Color(0xffe0efda),
      _ => paper,
    };
    return Frame(
      title: sealedTitle(context, item, 'A sealed letter'),
      localizeTitle: false,
      actions: [
        IconButton(
          tooltip: context.miyoriLabel(
            favorite ? 'Remove favorite' : 'Favorite letter',
          ),
          onPressed: () => world.setting('favorite/${item.id}', !favorite),
          icon: Icon(favorite ? Icons.bookmark : Icons.bookmark_outline),
        ),
        IconButton(
          tooltip: context.miyoriLabel(
            archived ? 'Unarchive letter' : 'Archive letter',
          ),
          onPressed: () => world.setting('archive/${item.id}', !archived),
          icon: Icon(
            archived ? Icons.unarchive_outlined : Icons.archive_outlined,
          ),
        ),
        IconButton(
          tooltip: context.miyoriLabel('Delete letter'),
          onPressed: busy ? null : () => _delete(item),
          icon: const Icon(Icons.delete_outline),
        ),
      ],
      children: [
        Panel(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Sticker(
                    context.miyoriLabel(
                      letterStateLabel(
                        letterState(
                          item,
                          me: world.me,
                          opened: opened,
                          now: now,
                        ),
                      ),
                    ),
                    angle: 0,
                  ),
                ),
              ),
              if (!item.isPrivate)
                _Fact(
                  Icons.person_outline,
                  received
                      ? '${context.miyoriLabel('From')} ${world.partnerName}'
                      : '${context.miyoriLabel('To')} ${world.partnerName}',
                ),
              if (created != null)
                _Fact(
                  Icons.edit_calendar_outlined,
                  _onDate(context, 'Written on', created),
                ),
              if (item.releaseAt != null)
                _Fact(
                  Icons.lock_clock_outlined,
                  _onDate(
                    context,
                    item.sealed(now) ? 'Opens' : 'Could open from',
                    item.releaseAt!,
                  ),
                ),
              if (marker != null)
                _Fact(
                  Icons.drafts_outlined,
                  _onDate(context, 'Opened on', marker.updated),
                ),
              if (replyTo != null)
                _Fact(
                  Icons.reply,
                  '${context.miyoriLabel('In reply to')} “$originalTitle”',
                  onTap: original == null || original.deleted
                      ? null
                      : () => page(context, LetterDetail(original.id)),
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        AnimatedSwitcher(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 450),
          transitionBuilder: (child, animation) => FadeTransition(
            opacity: animation,
            child: SlideTransition(
              position: Tween(begin: const Offset(0, .08), end: Offset.zero)
                  .animate(
                    CurvedAnimation(
                      parent: animation,
                      curve: Curves.easeOutBack,
                    ),
                  ),
              child: child,
            ),
          ),
          child: show
              ? DecoratedBox(
                  key: const ValueKey('paper'),
                  decoration: BoxDecoration(
                    color: sheet,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          item.title,
                          style: const TextStyle(
                            color: ink,
                            fontFamily: 'Fraunces',
                            fontSize: 28,
                          ),
                        ),
                        const Divider(color: dusk),
                        TypeText(
                          item.body,
                          style: TextStyle(
                            height: 1.55,
                            fontSize: 19,
                            color: ink,
                            fontFamily: switch (item.data['font']) {
                              'Ink' => 'Jakarta',
                              'Typewriter' => 'monospace',
                              _ => 'Fraunces',
                            },
                          ),
                        ),
                        if ((item.data['signature'] as String? ?? '')
                            .isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 14),
                            child: Text(
                              item.data['signature'] as String,
                              style: const TextStyle(
                                fontFamily: 'Fraunces',
                                color: ink,
                                fontStyle: FontStyle.italic,
                                fontSize: 22,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                )
              : Panel(
                  key: const ValueKey('envelope'),
                  child: Column(
                    children: [
                      Envelope(
                        locked: locked,
                        opening: opening,
                        onOpened: () {
                          if (mounted) setState(() => open = true);
                        },
                        color: switch (item.data['envelope']) {
                          'Apricot' => const Color(0xffffd9b8),
                          'Orchid' => const Color(0xffe4d4fb),
                          _ => const Color(0xffffd3dc),
                        },
                      ),
                      const SizedBox(height: 12),
                      Text(
                        locked && item.releaseAt != null
                            ? _onDate(context, 'Opens', item.releaseAt!)
                            : locked
                            ? context.miyoriLabel('Sealed for the future')
                            : '${context.miyoriLabel('A letter from')} ${world.partnerName}',
                      ),
                      if (locked)
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(
                            scheduleClockNote(context),
                            textAlign: TextAlign.center,
                          ),
                        ),
                      if (unreadable)
                        const Padding(
                          padding: EdgeInsets.only(top: 6),
                          child: LocalizedText(sealedUnreadableNote),
                        ),
                      if (!locked && !unreadable)
                        FilledButton(
                          onPressed: unsealing
                              ? null
                              : () => protect(context, () async {
                                  tapFeedback();
                                  setState(() => unsealing = true);
                                  try {
                                    await markOpened(world, item);
                                  } catch (_) {
                                    if (mounted) {
                                      setState(() => unsealing = false);
                                    }
                                    rethrow;
                                  }
                                  if (mounted) setState(() => opening = true);
                                }),
                          child: const LocalizedText('Open envelope'),
                        ),
                    ],
                  ),
                ),
        ),
        if (show)
          for (final image in item.media)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: AspectRatio(
                aspectRatio: 1.4,
                child: MediaTile(item, image, full: true, fit: BoxFit.contain),
              ),
            ),
        const SizedBox(height: 12),
        LocalizedText(
          item.isPrivate
              ? 'Drafts stay on this device. You can edit a draft until you seal it.'
              : received
              ? 'Letters can’t be changed after they arrive. Archive or delete only affects this device.'
              : 'Sealed letters can’t be edited. Once a letter is shared in a transfer, it can’t be unsent.',
        ),
        if (item.isPrivate) ...[
          const SizedBox(height: 12),
          OutlinedButton(
            onPressed: busy
                ? null
                : () => page(context, writeLetter(draft: item)),
            child: const LocalizedText('Edit draft'),
          ),
          FilledButton.icon(
            icon: const Icon(Icons.send_outlined),
            label: const LocalizedText('Seal letter on this device'),
            onPressed: busy
                ? null
                : () async {
                    if (['Scheduled', 'Future'].contains(item.data['mode']) &&
                        item.releaseAt == null) {
                      note(
                        context,
                        'Choose an opening date in Edit draft first.',
                      );
                      return;
                    }
                    setState(() => busy = true);
                    await protect(context, () async {
                      final sentId = world.singleton('sent-letter', item.id);
                      final data = stampCreated({
                        ...item.data,
                      }, fallback: item.updated)..remove('_uploaders');
                      if (world.entry(sentId) == null) {
                        await world.save(
                          'letter',
                          data,
                          id: sentId,
                          releaseAt: item.releaseAt,
                        );
                      }
                      await world.save(
                        'letter',
                        item.data,
                        id: item.id,
                        deleted: true,
                      );
                      if (context.mounted) {
                        Navigator.of(context).pushReplacement(
                          MaterialPageRoute<void>(
                            builder: (_) => LetterDetail(sentId),
                          ),
                        );
                      }
                    });
                    if (mounted) setState(() => busy = false);
                  },
          ),
        ] else if (!received) ...[
          OutlinedButton.icon(
            icon: const Icon(Icons.ios_share),
            onPressed: () => page(context, TransferView(selection: [item])),
            label: const LocalizedText('Share encrypted letter'),
          ),
          if (world.entry(item.id) != null)
            SealedSyncButton(
              sealed,
              item,
              label: 'Send encrypted to our space',
            ),
        ],
        if (show && received)
          FilledButton.tonalIcon(
            icon: const Icon(Icons.reply),
            onPressed: () => _reply(item),
            label: const LocalizedText('Reply with a letter'),
          ),
        if (show && !item.isPrivate)
          OutlinedButton.icon(
            icon: const Icon(Icons.inventory_2_outlined),
            onPressed: () => page(
              context,
              capsuleEditor(
                initial: {
                  'title': item.title,
                  'body': item.body,
                  'media': item.media,
                },
              ),
            ),
            label: const LocalizedText('Put in a time capsule'),
          ),
      ],
    );
  }
}

const sealedUnreadableNote =
    'This device has no key for it yet. It opens after your partner’s app shares it with this device, or after you approve this device or restore your recovery secret.';

const capsuleSealingNote =
    'Sealing hides the capsule in Miyori until its opening time on this phone’s clock. It’s a promise to each other, not a tamper-proof lock.';
const capsuleForMeNote =
    'A capsule for me stays private on this device and isn’t included in transfers.';

Widget capsuleEditor({
  Json initial = const {},
  String? parent,
  DateTime? opens,
}) => Builder(
  builder: (context) {
    final world = WorldScope.of(context);
    return EntryEditor(
      title: parent == null ? 'Seal a time capsule' : 'Contribute to a capsule',
      kind: parent == null ? 'capsule' : 'contribution',
      schedule: parent == null,
      mustSchedule: parent == null,
      media: true,
      video: true,
      submit: parent == null ? 'Seal capsule' : 'Seal contribution',
      description: parent == null ? capsuleSealingNote : null,
      initial: {if (parent == null) recipientKey: recipientBoth, ...initial},
      fields: [
        const Field('title', 'Title', required: true),
        const Field('body', 'Letter to our future selves', lines: 6),
        const Field('predictions', 'Predictions', lines: 3),
        const Field('promises', 'Promises', lines: 3),
        const Field('questions', 'Questions for us', lines: 3),
        if (parent == null) ...[
          const Field('recipient', 'For', choices: capsuleRecipients),
          const Field(
            'occasion',
            'Occasion',
            choices: [
              'Anniversary',
              'Birthday',
              'One year',
              'Five years',
              'Custom',
            ],
          ),
        ],
      ],
      onSave: parent != null
          ? null
          : (data, _, release) => world.save(
              'capsule',
              stampCreated(data),
              personal: data[recipientKey] == recipientMe,
              releaseAt: release,
              replaceRelease: true,
            ),
    );
  },
);

class Capsules extends StatefulWidget {
  const Capsules({super.key});
  @override
  State<Capsules> createState() => _CapsulesState();
}

class _CapsulesState extends State<Capsules> with RefreshAtUnlock {
  @override
  Widget build(BuildContext context) =>
      withSealedSpace(context, (context, sealed) => _build(context, sealed));

  Widget _build(BuildContext context, CloudSealed? sealed) {
    final world = WorldScope.of(context);
    final now = clock.now();
    final capsules = withSealed(world, sealed, 'capsule');
    refreshAt(nextUnlock(capsules, now));
    final groups = <CapsuleState, List<Entry>>{
      for (final state in CapsuleState.values) state: [],
    };
    for (final item in capsules) {
      groups[capsuleState(
            item,
            opened: openedMarker(world, item) != null,
            archived: world.preferences['archive/${item.id}'] == true,
            now: now,
          )]!
          .add(item);
    }
    groups[CapsuleState.sealed]!.sort(
      (a, b) => (a.releaseAt ?? now).compareTo(b.releaseAt ?? now),
    );
    return Frame(
      title: 'Time capsules',
      fab: FloatingActionButton.extended(
        icon: const Icon(Icons.add),
        label: const LocalizedText('Capsule'),
        onPressed: () => page(context, capsuleEditor()),
      ),
      children: [
        Scene(
          artwork: SceneArtwork.capsule,
          height: 178,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                context.miyoriLabel('For someday'),
                style: Theme.of(context).textTheme.headlineLarge!
                    .copyWith(color: paper),
              ),
              Text(
                context.miyoriLabel(
                  'Leave a little of today\nfor the people you’ll become.',
                ),
                style: const TextStyle(color: paper),
              ),
            ],
          ),
        ),
        if (groups[CapsuleState.sealed]!.any(
          (item) => releaseNotifiesMe(item, world.me),
        ))
          const ReadyNoticeHint('capsule'),
        if (capsules.isEmpty) ...[
          const Section('Your capsules', localize: true),
          const Empty(
            'Waiting for someday',
            'Choose an opening date and save a letter, photo, or video for later.',
            Icons.inventory_2_outlined,
            localize: true,
          ),
        ],
        for (final group in groups.entries)
          if (group.value.isNotEmpty) ...[
            Section(switch (group.key) {
              CapsuleState.sealed => 'Sealed',
              CapsuleState.ready => 'Ready to open',
              CapsuleState.opened => 'Opened',
              CapsuleState.archived => 'Archived',
            }, localize: true),
            for (final item in group.value)
              Kept(
                id: item.id,
                child: _CapsuleTile(item, state: group.key, now: now),
              ),
          ],
      ],
    );
  }
}

String _recipientText(BuildContext context, Entry item) =>
    '${context.miyoriLabel('For')}: ${context.miyoriLabel(switch (capsuleRecipient(item.data)) {
      CapsuleRecipient.both => recipientBoth,
      CapsuleRecipient.partner => recipientPartner,
      CapsuleRecipient.me => recipientMe,
    })}';

class _CapsuleTile extends StatelessWidget {
  const _CapsuleTile(this.item, {required this.state, required this.now});
  final Entry item;
  final CapsuleState state;
  final DateTime now;
  @override
  Widget build(BuildContext context) {
    final release = item.releaseAt;
    return ListTile(
      leading: Icon(switch (state) {
        CapsuleState.sealed => Icons.lock_outline,
        CapsuleState.ready => Icons.card_giftcard_outlined,
        CapsuleState.opened => Icons.inventory_2_outlined,
        CapsuleState.archived => Icons.archive_outlined,
      }),
      title: Text(sealedTitle(context, item, 'A sealed capsule')),
      subtitle: Text(
        [
          if (release != null)
            _onDate(
              context,
              isSealed(item, now) ? 'Opens' : 'Could open from',
              release,
            ),
          _recipientText(context, item),
        ].join('\n'),
      ),
      isThreeLine: release != null,
      trailing: const Icon(Icons.chevron_right),
      onTap: () => page(context, CapsuleDetail(item.id)),
    );
  }
}

class CapsuleDetail extends StatefulWidget {
  const CapsuleDetail(this.id, {super.key});
  final String id;
  @override
  State<CapsuleDetail> createState() => _CapsuleDetailState();
}

class _CapsuleDetailState extends State<CapsuleDetail> with RefreshAtUnlock {
  bool opened = false, opening = false;

  // Holds the inside back until the jar has opened on screen (see the letter).
  bool unsealing = false;

  Future<void> _delete(Entry item, {required bool locked}) async {
    final world = WorldScope.of(context);
    final ok = await confirm(
      context,
      locked ? 'Cancel this capsule?' : 'Delete this capsule?',
      'The capsule and its contents will be deleted from this device. A copy already shared in a transfer stays on the other phone unless that phone imports this deletion.',
      locked ? 'Cancel capsule' : 'Delete capsule',
    );
    if (!ok || !mounted) return;
    await protect(context, () async {
      await world.save('capsule', item.data, id: item.id, deleted: true);
      // Tombstone this device's own contributions so they don't outlive the
      // capsule; a partner's contributions stay theirs to delete.
      for (final part in world.list('contribution').toList()) {
        if (part.data['capsule'] == item.id && part.owner == world.me) {
          await world.save(
            'contribution',
            part.data,
            id: part.id,
            deleted: true,
          );
        }
      }
      if (mounted) Navigator.of(context).pop();
    });
  }

  Future<void> _respond(Entry item) async {
    final world = WorldScope.of(context);
    final current =
        ((item.data[responsesKey] as Map?)?[world.me] as Map?)?['text']
            as String?;
    final text = await askText(
      context,
      'Your response',
      'A few words back to the past',
      initial: current,
    );
    if (text == null || !mounted) return;
    await protect(context, () async {
      await world.save(
        'capsule',
        capsuleWithResponse(item, world.me, text),
        id: item.id,
      );
    });
  }

  @override
  Widget build(BuildContext context) =>
      withSealedSpace(context, (context, sealed) => _build(context, sealed));

  Widget _build(BuildContext context, CloudSealed? sealed) {
    final world = WorldScope.of(context);
    final item = entryWithSealed(world, sealed, widget.id);
    if (item == null || item.deleted) {
      return const Frame(title: 'Capsule', localizeTitle: true, children: []);
    }
    final local = world.entry(item.id) != null;
    // Contributions can follow a capsule that is in the encrypted space.
    final inSpace = !local || sealed?.syncOf(item.id) == SealedSync.synced;
    final now = clock.now();
    refreshAt(nextUnlock([item], now));
    final release = item.releaseAt;
    final duration = release?.difference(now);
    final unreadable =
        item.data[sealedPlaceholderKey] != null && !isSealed(item, now);
    final locked = isSealed(item, now) || unreadable;
    final marker = openedMarker(world, item);
    final archived = world.preferences['archive/${item.id}'] == true;
    final revealed = !locked && (opened || marker != null && !unsealing);
    final mine = item.owner == world.me;
    final created = createdAt(item) ?? item.updated;
    final contributions = withSealed(
      world,
      sealed,
      'contribution',
    ).where((e) => e.data['capsule'] == item.id);
    final responses = Map<String, dynamic>.from(
      item.data[responsesKey] as Map? ?? const {},
    );
    final savedMemory = world
        .list('memory')
        .any((e) => e.data[memorySourceKey] == item.id);
    return Frame(
      title: sealedTitle(context, item, 'A sealed capsule'),
      localizeTitle: false,
      actions: [
        IconButton(
          tooltip: context.miyoriLabel(
            archived ? 'Unarchive capsule' : 'Archive capsule',
          ),
          onPressed: () => world.setting('archive/${item.id}', !archived),
          icon: Icon(
            archived ? Icons.unarchive_outlined : Icons.archive_outlined,
          ),
        ),
        IconButton(
          tooltip: context.miyoriLabel(
            locked ? 'Cancel capsule' : 'Delete capsule',
          ),
          onPressed: () => _delete(item, locked: locked),
          icon: const Icon(Icons.delete_outline),
        ),
      ],
      children: [
        AnimatedSwitcher(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 500),
          child: !revealed
              ? Panel(
                  key: const ValueKey('sealed'),
                  child: Column(
                    children: [
                      Treasure(
                        kind: TreasureKind.capsule,
                        locked: locked,
                        opening: opening,
                        size: 140,
                        onOpened: () {
                          if (!mounted) return;
                          setState(() => opened = true);
                          celebrate(context, text: 'Hello from the past!');
                        },
                      ),
                      const SizedBox(height: 10),
                      Text(
                        context.miyoriLabel(
                          locked ? 'Sealed for the future' : 'It’s time',
                        ),
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      if (duration != null && duration.inSeconds > 0)
                        Text(MiyoriStrings.of(context).timeLeft(duration)),
                      if (release != null)
                        Text(displayLocalMoment(context, release)),
                      Text(_recipientText(context, item)),
                      Text(
                        MiyoriStrings.of(context)
                            .contributions(1 + contributions.length),
                      ),
                      if (unreadable) const LocalizedText(sealedUnreadableNote),
                      if (!locked)
                        FilledButton(
                          onPressed: unsealing
                              ? null
                              : () => protect(context, () async {
                                  tapFeedback();
                                  setState(() => unsealing = true);
                                  try {
                                    await markOpened(world, item);
                                  } catch (_) {
                                    if (mounted) {
                                      setState(() => unsealing = false);
                                    }
                                    rethrow;
                                  }
                                  if (mounted) setState(() => opening = true);
                                }),
                          child: const LocalizedText('Open capsule'),
                        ),
                      if (item.data['sealed'] == true)
                        const LocalizedText(
                          'This older capsule was never downloaded to this device.',
                        ),
                      if (locked) ...[
                        if (releaseNotifiesMe(item, world.me))
                          const ReadyNoticeHint('capsule'),
                        const SizedBox(height: 10),
                        Text(
                          context.miyoriLabel(capsuleSealingNote),
                          textAlign: TextAlign.center,
                        ),
                        Text(
                          scheduleClockNote(context),
                          textAlign: TextAlign.center,
                        ),
                      ],
                      if (mine &&
                          !item.isPrivate &&
                          item.data['sealed'] != true) ...[
                        OutlinedButton(
                          onPressed: () =>
                              page(context, TransferView(selection: [item])),
                          child: const LocalizedText('Share encrypted capsule'),
                        ),
                        if (local)
                          SealedSyncButton(
                            sealed,
                            item,
                            label: 'Send encrypted to our space',
                          ),
                      ],
                      for (final part in contributions)
                        if (inSpace &&
                            part.owner == world.me &&
                            world.entry(part.id) != null)
                          SealedSyncButton(
                            sealed,
                            part,
                            label: 'Send my contribution encrypted',
                          ),
                    ],
                  ),
                )
              : Column(
                  key: const ValueKey('opened'),
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text(_onDate(context, 'Written on', created)),
                    ),
                    if (marker != null)
                      Text(_onDate(context, 'Opened on', marker.updated)),
                    for (final part in [item, ...contributions].where(
                      (e) =>
                          e.data['sealed'] != true &&
                          e.data[sealedPlaceholderKey] == null,
                    )) ...[
                      Section(part.title, localize: false),
                      for (final key in [
                        'body',
                        'predictions',
                        'promises',
                        'questions',
                      ])
                        if ((part.data[key] as String? ?? '').isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: Text(part.data[key] as String),
                          ),
                      for (final name in part.media)
                        AspectRatio(
                          aspectRatio: 1.4,
                          child: MediaTile(part, name, full: true),
                        ),
                    ],
                    const Section('Responses', localize: true),
                    for (final response in responses.entries)
                      if (response.value is Map)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(Icons.chat_bubble_outline),
                          title: Text(
                            (response.value as Map)['text'] as String? ?? '',
                          ),
                          subtitle: Text(
                            response.key == world.me
                                ? world.myName
                                : world.partnerName,
                          ),
                        ),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        if (local)
                          OutlinedButton.icon(
                            icon: const Icon(Icons.edit_outlined),
                            onPressed: () => _respond(item),
                            label: LocalizedText(
                              responses.containsKey(world.me)
                                  ? 'Edit your response'
                                  : 'Write a response',
                            ),
                          ),
                        FilledButton.tonalIcon(
                          icon: Icon(
                            savedMemory
                                ? Icons.check
                                : Icons.photo_album_outlined,
                          ),
                          onPressed: savedMemory
                              ? null
                              : () => page(
                                  context,
                                  memoryEditor(
                                    initial: capsuleMemoryData(item),
                                    personal: item.isPrivate,
                                    id: world.singleton(
                                      'capsule-memory',
                                      item.id,
                                    ),
                                  ),
                                ),
                          label: LocalizedText(
                            savedMemory
                                ? 'Saved to Memories'
                                : 'Save to Memories',
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
        ),
        if (locked && release != null && release.isAfter(now))
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: FilledButton.tonal(
              onPressed: () => page(
                context,
                EntryEditor(
                  title: 'Add to this capsule',
                  kind: 'contribution',
                  media: true,
                  video: true,
                  fields: const [
                    Field('title', 'Title', required: true),
                    Field('body', 'Letter', lines: 5),
                    Field('predictions', 'Predictions', lines: 3),
                    Field('promises', 'Promises', lines: 3),
                    Field('questions', 'Questions', lines: 3),
                  ],
                  onSave: (data, _, _) {
                    if (!release.isAfter(DateTime.now())) {
                      throw StateError('The capsule has opened.');
                    }
                    return world.save('contribution', {
                      ...data,
                      'capsule': item.id,
                    }, releaseAt: release);
                  },
                ),
              ),
              child: const LocalizedText('Add a contribution'),
            ),
          ),
        const SizedBox(height: 12),
        LocalizedText(
          item.isPrivate
              ? capsuleForMeNote
              : 'If you unpair, this capsule stays on this device.',
        ),
      ],
    );
  }
}

const pings = <String, String>{
  'Send a hug': '✿',
  'Send a kiss': '♡',
  'Missing you': '☾',
  'Thinking of you': '✦',
  'I love you': '♥',
  'Good morning': '☀',
  'Good night': '☽',
  'Come here': '↟',
  'Call me': '☎',
  'You are special': '✧',
};

/// The painting and little scene that go with a ping saved here.
LoveSignal? _signalOf(String title) => switch (title) {
  'A hug back' => LoveSignal.hug,
  'Call me' => LoveSignal.call,
  'Come here' => LoveSignal.coming,
  'You are special' => LoveSignal.proud,
  _ => LoveSignal.values.where((s) => s.action == title).firstOrNull,
};

class LovePing extends StatefulWidget {
  const LovePing({
    super.key,
    this.localOnly = false,
    this.sendHeartbeat = false,
  });
  final bool localOnly;

  /// Opened from the widget's heart: send a heartbeat as soon as it opens.
  final bool sendHeartbeat;
  @override
  State<LovePing> createState() => _LovePingState();
}

class _LovePingState extends State<LovePing> {
  String? animation;
  bool saving = false;
  Future<void> send(
    String title,
    String symbol, {
    String? reply,
    BuildContext? from,
  }) async {
    if (saving) return;
    saving = true;
    final world = WorldScope.of(context);
    await protect(context, () async {
      tapFeedback();
      final origin = from ?? context;
      final signal = _signalOf(title);
      if (signal != null) {
        signalMoment(context, signal);
      } else if (origin.mounted) {
        flyHearts(origin, count: 6);
      }
      await world.save('ping', {
        'title': title,
        'symbol': symbol,
        'reply': ?reply,
      });
      if (mounted) {
        setState(
          () => animation = '$symbol/${DateTime.now().microsecondsSinceEpoch}',
        );
      }
    });
    saving = false;
  }

  @override
  Widget build(BuildContext context) {
    final cloud = CloudScope.maybeOf(context);
    if (!widget.localOnly && cloud?.paired == true) {
      return CloudLovePage(
        cloud!,
        sendHeartbeat: widget.sendHeartbeat,
        localHistory: const LovePing(localOnly: true),
      );
    }
    final world = WorldScope.of(context);
    final favorites = List<String>.from(
      world.preferences['pings'] as List? ?? [],
    );
    return Frame(
      title: 'Love Ping',
      actions: [
        // Thumb kiss is a kind of ping now (it had its own tile before).
        IconButton(
          tooltip: context.miyoriLabel('Thumb kiss'),
          icon: const Icon(Icons.touch_app_rounded),
          onPressed: () => page(context, const ThumbKissPage()),
        ),
      ],
      children: [
        Scene(
          artwork: SceneArtwork.ping,
          height: 165,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              LocalizedText(
                'A little signal',
                style: Theme.of(context).textTheme.headlineLarge!
                    .copyWith(color: paper),
              ),
              // As high as the sign that replaces the sentence, so the list
              // below stays where it is.
              ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 62),
                child: AnimatedSwitcher(
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 320),
                  transitionBuilder: (child, movement) =>
                      ScaleTransition(scale: movement, child: child),
                  child: KineticText(
                    animation?.split('/').first ??
                        context.miyoriLabel(
                          'Keep a little thought or share it.',
                        ),
                    key: ValueKey(animation),
                    effect: Kinetic.pop,
                    style: TextStyle(
                      color: apricot,
                      fontSize: animation == null ? 15 : 42,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        if (favorites.isNotEmpty) ...[
          const Section('Favorites', localize: true),
          Wrap(
            spacing: 8,
            children: [
              for (final title in favorites)
                Builder(
                  builder: (chip) => ActionChip(
                    label: LocalizedText(title),
                    onPressed: () =>
                        send(title, pings[title] ?? '✦', from: chip),
                  ),
                ),
            ],
          ),
        ],
        const Section(
          'Save a ping',
          subtitle:
              'Saved to history here. Use Share on a saved ping to send it.',
          localize: true,
        ),
        for (final ping in pings.entries)
          Builder(
            builder: (tileContext) => ListTile(
              leading: switch (_signalOf(ping.key)) {
                final signal? => LoveSignalArt(signal, size: 46),
                null => Text(
                  ping.value,
                  style: Theme.of(context).textTheme.headlineMedium,
                ),
              },
              title: LocalizedText(ping.key),
              onTap: () => send(ping.key, ping.value, from: tileContext),
              trailing: IconButton(
                tooltip: MiyoriStrings.of(context)
                    .favoritePing(context.miyoriLabel(ping.key)),
                icon: Icon(
                  favorites.contains(ping.key) ? Icons.star : Icons.star_border,
                ),
                onPressed: () => world.setting(
                  'pings',
                  favorites.contains(ping.key)
                      ? favorites.where((e) => e != ping.key).toList()
                      : [...favorites, ping.key],
                ),
              ),
            ),
          ),
        OutlinedButton.icon(
          icon: const Icon(Icons.edit_outlined),
          label: const LocalizedText('Write a custom ping'),
          onPressed: () async {
            final message = await askText(
              context,
              'A little message',
              'Message',
            );
            if (!context.mounted || message == null || message.isEmpty) return;
            final symbol = await askText(
              context,
              'Choose a symbol',
              'Emoji or symbol',
            );
            if (symbol == null || !mounted) return;
            await send(
              message,
              symbol.isEmpty ? '✦' : symbol.characters.take(3).toString(),
            );
          },
        ),
        const Section('History', localize: true),
        for (final item in world.list('ping').take(40))
          ListTile(
            leading: SizedBox.square(
              dimension: 42,
              child: AvatarArt(
                config: Json.from(
                  (item.owner == world.me ? world.profile : world.partner)
                              ?.data['avatar']
                          as Map? ??
                      {},
                ),
              ),
            ),
            title: Text(
              '${item.data['symbol'] ?? '✦'}  ${context.miyoriLabel(item.title)}',
            ),
            subtitle: LocalizedText(
              item.owner == world.me
                  ? 'Saved on this device'
                  : 'Imported from a package',
            ),
            trailing: item.owner != world.me
                ? IconButton(
                    tooltip: context.miyoriLabel('Save a hug in reply'),
                    icon: const Icon(Icons.reply),
                    onPressed: () => send('A hug back', '✿', reply: item.id),
                  )
                : IconButton(
                    tooltip: context.miyoriLabel('Share this ping'),
                    icon: const Icon(Icons.ios_share),
                    onPressed: () => shareText(
                      context,
                      "${item.data['symbol'] ?? '✦'} ${context.miyoriLabel(item.title)}",
                    ),
                  ),
          ),
      ],
    );
  }
}
