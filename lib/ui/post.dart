import 'package:material_ui/material_ui.dart';

import '../core/domain.dart';
import 'cloud_love_page.dart';
import 'cloud_space.dart' show CloudScope;
import 'design.dart';
import 'strings.dart';
import 'forms.dart';
import 'transfer.dart';
import 'world_views.dart' show AvatarArt;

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
  title: draft == null ? 'Write a letter' : 'Edit draft',
  kind: 'letter',
  personal: true,
  schedule: true,
  media: true,
  fields: letterFields,
  existing: draft,
  initial: {'mode': 'Open immediately', ...initial},
  submit: 'Save draft',
);

class Letters extends StatefulWidget {
  const Letters({super.key});
  @override
  State<Letters> createState() => _LettersState();
}

class _LettersState extends State<Letters> {
  var filter = 'Inbox';
  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final items = world.list('letter').where((item) {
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
          tooltip: 'Letter templates',
          icon: const Icon(Icons.style_outlined),
          onPressed: () => page(
            context,
            Frame(
              title: 'Letter templates',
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
        onPressed: () async {
          final draft = await page<Entry>(context, writeLetter());
          if (draft != null && context.mounted) {
            await page(context, LetterDetail(draft.id));
          }
        },
      ),
      children: [
        const Section(
          'The postbox',
          subtitle: 'A few words can go a long way.',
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
                label: Text(name),
                selected: filter == name,
                onSelected: (_) => setState(() => filter = name),
              ),
          ],
        ),
        if (items.isEmpty)
          const Empty(
            'The postbox is quiet',
            'Letters in this collection will appear here.',
            Icons.markunread_mailbox_outlined,
          ),
        for (final item in items)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Panel(
              onTap: () => page(context, LetterDetail(item.id)),
              child: Row(
                children: [
                  const Icon(Icons.mail_outline, size: 33),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.title,
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        Text(
                          item.isPrivate
                              ? 'Draft'
                              : item.owner == world.me
                              ? 'Saved for sharing'
                              : 'From ${world.partnerName}',
                        ),
                      ],
                    ),
                  ),
                  if (item.sealed(DateTime.now()) ||
                      item.data['sealed'] == true)
                    const Icon(Icons.lock_outline),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class LetterDetail extends StatefulWidget {
  const LetterDetail(this.id, {super.key});
  final String id;
  @override
  State<LetterDetail> createState() => _LetterDetailState();
}

class _LetterDetailState extends State<LetterDetail> {
  bool open = false, busy = false;
  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final item = world.entry(widget.id);
    if (item == null || item.deleted) {
      return const Frame(title: 'Letter', children: []);
    }
    final received = item.owner != world.me;
    final locked =
        received &&
        (item.sealed(DateTime.now()) || item.data['sealed'] == true);
    final favorite = world.preferences['favorite/${item.id}'] == true;
    final archived = world.preferences['archive/${item.id}'] == true;
    final opened = world.list('opened').any((e) => e.data['parent'] == item.id);
    final show = !locked && (open || !received || opened);
    final sheet = switch (item.data['paper']) {
      'Lavender' => const Color(0xffece0fb),
      'Rose' => const Color(0xffffe0e6),
      'Sage' => const Color(0xffe0efda),
      _ => paper,
    };
    return Frame(
      title: item.title,
      actions: [
        IconButton(
          tooltip: favorite ? 'Remove favorite' : 'Favorite letter',
          onPressed: () => world.setting('favorite/${item.id}', !favorite),
          icon: Icon(favorite ? Icons.bookmark : Icons.bookmark_outline),
        ),
        IconButton(
          tooltip: archived ? 'Unarchive letter' : 'Archive letter',
          onPressed: () => world.setting('archive/${item.id}', !archived),
          icon: Icon(
            archived ? Icons.unarchive_outlined : Icons.archive_outlined,
          ),
        ),
      ],
      children: [
        AnimatedSwitcher(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 450),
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
                        Text(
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
                      Icon(
                        locked ? Icons.lock_outline : Icons.mail_outline,
                        size: 82,
                        color: switch (item.data['envelope']) {
                          'Apricot' => const Color(0xffa44d36),
                          'Orchid' => dusk,
                          _ => Theme.of(context).colorScheme.primary,
                        },
                      ),
                      const SizedBox(height: 12),
                      Text(
                        locked
                            ? '${context.miyoriLabel('Opens')} ${displayLocalMoment(context, item.releaseAt!)}'
                            : 'A letter from ${world.partnerName}',
                      ),
                      if (!locked)
                        FilledButton(
                          onPressed: () => protect(context, () async {
                            tapFeedback();
                            await world.save(
                              'opened',
                              {'parent': item.id},
                              id: world.singleton(
                                'opened',
                                '${world.me}/${item.id}',
                              ),
                              personal: true,
                            );
                            if (mounted) setState(() => open = true);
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
                      final data = {...item.data}..remove('_uploaders');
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
        ] else if (!received)
          OutlinedButton.icon(
            icon: const Icon(Icons.ios_share),
            onPressed: () => page(context, TransferView(selection: [item])),
            label: const LocalizedText('Share encrypted letter'),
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

Widget capsuleEditor({
  Json initial = const {},
  String? parent,
  DateTime? opens,
}) => EntryEditor(
  title: parent == null ? 'Seal a time capsule' : 'Contribute to a capsule',
  kind: parent == null ? 'capsule' : 'contribution',
  schedule: parent == null,
  mustSchedule: parent == null,
  media: true,
  video: true,
  submit: parent == null ? 'Seal capsule' : 'Seal contribution',
  initial: initial,
  fields: [
    const Field('title', 'Title', required: true),
    const Field('body', 'Letter to our future selves', lines: 6),
    const Field('predictions', 'Predictions', lines: 3),
    const Field('promises', 'Promises', lines: 3),
    const Field('questions', 'Questions for us', lines: 3),
    if (parent == null)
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
  onSave: null,
);

class Capsules extends StatelessWidget {
  const Capsules({super.key});
  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final capsules = world.list('capsule');
    return Frame(
      title: 'Time capsules',
      fab: FloatingActionButton.extended(
        icon: const Icon(Icons.add),
        label: const LocalizedText('Capsule'),
        onPressed: () => page(context, capsuleEditor()),
      ),
      children: [
        Scene(
          height: 178,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'For someday',
                style: Theme.of(context).textTheme.headlineLarge!
                    .copyWith(color: paper),
              ),
              const Text(
                'Leave a little of today\nfor the people you’ll become.',
                style: TextStyle(color: paper),
              ),
            ],
          ),
        ),
        const Section('Your capsules'),
        if (capsules.isEmpty)
          const Empty(
            'Waiting for someday',
            'Choose an opening date and save a letter, photo, or video for later.',
            Icons.inventory_2_outlined,
          ),
        for (final item in capsules)
          ListTile(
            leading: Icon(
              item.sealed(DateTime.now()) || item.data['sealed'] == true
                  ? Icons.lock_outline
                  : Icons.inventory_2_outlined,
            ),
            title: Text(item.title),
            subtitle: Text(
              item.releaseAt == null
                  ? ''
                  : displayLocalMoment(context, item.releaseAt!),
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => page(context, CapsuleDetail(item.id)),
          ),
      ],
    );
  }
}

class CapsuleDetail extends StatefulWidget {
  const CapsuleDetail(this.id, {super.key});
  final String id;
  @override
  State<CapsuleDetail> createState() => _CapsuleDetailState();
}

class _CapsuleDetailState extends State<CapsuleDetail> {
  bool opened = false;
  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final item = world.entry(widget.id);
    if (item == null) return const Frame(title: 'Capsule', children: []);
    final release = item.releaseAt;
    final duration = release?.difference(DateTime.now());
    final locked = item.sealed(DateTime.now()) || item.data['sealed'] == true;
    final contributions = world
        .list('contribution')
        .where((e) => e.data['capsule'] == item.id);
    return Frame(
      title: item.title,
      children: [
        AnimatedSwitcher(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 500),
          child: !opened || locked
              ? Panel(
                  key: const ValueKey('sealed'),
                  child: Column(
                    children: [
                      Icon(
                        locked
                            ? Icons.lock_clock_outlined
                            : Icons.inventory_2_outlined,
                        size: 68,
                      ),
                      const SizedBox(height: 10),
                      Text(
                        locked ? 'Sealed for the future' : 'It’s time',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      if (duration != null && duration.inSeconds > 0)
                        Text(
                          duration.inDays > 0
                              ? '${duration.inDays} days and ${duration.inHours % 24} hours'
                              : '${duration.inHours} hours and ${duration.inMinutes % 60} minutes',
                        ),
                      if (release != null)
                        Text(displayLocalMoment(context, release)),
                      Text('${1 + contributions.length} contributions'),
                      if (!locked)
                        FilledButton(
                          onPressed: () {
                            tapFeedback();
                            setState(() => opened = true);
                          },
                          child: const LocalizedText('Open capsule'),
                        ),
                      if (item.data['sealed'] == true)
                        const Text(
                          'This older capsule was never downloaded to this device.',
                        ),
                      if (item.owner == world.me && item.data['sealed'] != true)
                        OutlinedButton(
                          onPressed: () =>
                              page(context, TransferView(selection: [item])),
                          child: const LocalizedText('Share encrypted capsule'),
                        ),
                    ],
                  ),
                )
              : Column(
                  key: const ValueKey('opened'),
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final part in [
                      item,
                      ...contributions,
                    ].where((e) => e.data['sealed'] != true)) ...[
                      Section(part.title),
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
                  ],
                ),
        ),
        if (locked && release != null && release.isAfter(DateTime.now()))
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

class LovePing extends StatefulWidget {
  const LovePing({super.key, this.localOnly = false});
  final bool localOnly;
  @override
  State<LovePing> createState() => _LovePingState();
}

class _LovePingState extends State<LovePing> {
  String? animation;
  bool saving = false;
  Future<void> send(String title, String symbol, {String? reply}) async {
    if (saving) return;
    saving = true;
    final world = WorldScope.of(context);
    await protect(context, () async {
      tapFeedback();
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
        localHistory: const LovePing(localOnly: true),
      );
    }
    final world = WorldScope.of(context);
    final favorites = List<String>.from(
      world.preferences['pings'] as List? ?? [],
    );
    return Frame(
      title: 'Love Ping',
      children: [
        Scene(
          height: 165,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'A little signal',
                style: Theme.of(context).textTheme.headlineLarge!
                    .copyWith(color: paper),
              ),
              AnimatedSwitcher(
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 320),
                transitionBuilder: (child, movement) =>
                    ScaleTransition(scale: movement, child: child),
                child: Text(
                  animation?.split('/').first ??
                      'Keep a little thought or share it.',
                  key: ValueKey(animation),
                  style: TextStyle(
                    color: apricot,
                    fontSize: animation == null ? 15 : 42,
                  ),
                ),
              ),
            ],
          ),
        ),
        if (favorites.isNotEmpty) ...[
          const Section('Favorites'),
          Wrap(
            spacing: 8,
            children: [
              for (final title in favorites)
                ActionChip(
                  label: Text(title),
                  onPressed: () => send(title, pings[title] ?? '✦'),
                ),
            ],
          ),
        ],
        const Section(
          'Save a ping',
          subtitle:
              'Saved to history here. Use Share on a saved ping to send it.',
        ),
        for (final ping in pings.entries)
          ListTile(
            leading: Text(
              ping.value,
              style: Theme.of(context).textTheme.headlineMedium,
            ),
            title: Text(ping.key),
            onTap: () => send(ping.key, ping.value),
            trailing: IconButton(
              tooltip: 'Favorite ${ping.key}',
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
        const Section('History'),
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
            title: Text('${item.data['symbol'] ?? '✦'}  ${item.title}'),
            subtitle: Text(
              item.owner == world.me
                  ? 'Saved on this device'
                  : 'Imported from a package',
            ),
            trailing: item.owner != world.me
                ? IconButton(
                    tooltip: 'Save a hug in reply',
                    icon: const Icon(Icons.reply),
                    onPressed: () => send('A hug back', '✿', reply: item.id),
                  )
                : IconButton(
                    tooltip: 'Share this ping',
                    icon: const Icon(Icons.ios_share),
                    onPressed: () => shareText(
                      context,
                      "${item.data['symbol'] ?? '✦'} ${item.title}",
                    ),
                  ),
          ),
      ],
    );
  }
}
