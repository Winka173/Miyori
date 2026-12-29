import 'package:material_ui/material_ui.dart';

import '../core/backup.dart';
import '../core/domain.dart';
import '../core/passport.dart';
import '../core/storage.dart';
import 'cloud_space.dart';
import 'couple_journal.dart';
import 'design.dart';
import 'forms.dart';
import 'kept.dart';
import 'memory_library.dart';
import 'strings.dart';
import 'transfer.dart';
import 'trash.dart';

IconData _stampIcon(PassportStamp stamp) => switch (stamp) {
  PassportStamp.sunrise => Icons.wb_twilight,
  PassportStamp.mountain => Icons.landscape_outlined,
  PassportStamp.blossom => Icons.local_florist_outlined,
  PassportStamp.arch => Icons.architecture_outlined,
};

Future<void> openPassportFromSource(BuildContext context, Entry source) async {
  if (!passportSources.contains(source.kind) || source.deleted) return;
  final world = WorldScope.of(context);
  final id = world.singleton('passport-from', source.id);
  final existing = world.entry(id);
  if (existing != null && !existing.deleted) {
    await page(context, PassportDetail(id));
  } else {
    await page(
      context,
      _passportEditor(context, source: source, item: existing, id: id),
    );
  }
}

Widget _passportEditor(
  BuildContext context, {
  Entry? source,
  Entry? item,
  String? id,
  bool shared = false,
}) {
  final world = WorldScope.of(context);
  final linkedId = item?.data['source'];
  final linked = linkedId is String ? world.entry(linkedId) : source;
  return EntryEditor(
    title: item == null ? 'Stamp a visit' : 'Edit visit',
    kind: passportKind,
    id: id,
    existing: item,
    initial: {
      'title': source?.title ?? '',
      'date': source?.date ?? dayKey(DateTime.now()),
      'stamp': PassportStamp.sunrise.label,
      if (source != null) 'source': source.id,
      if (source != null) 'sourceKind': source.kind,
    },
    media: !shared,
    personal: linked?.isPrivate == true ? true : item?.isPrivate ?? true,
    visibility:
        !shared &&
        linked?.isPrivate != true &&
        (item?.data['source'] == null || linked != null) &&
        (item == null || item.owner == world.me),
    fields: [
      const Field('title', 'Place name', required: true),
      const Field('city', 'City or town', required: true),
      const Field('country', 'Country or region', required: true),
      const Field('date', 'Visit date', required: true, date: true),
      const Field('body', 'Notes', lines: 4),
      Field(
        'stamp',
        'Passport stamp',
        choices: PassportStamp.values.map((stamp) => stamp.label).toList(),
      ),
    ],
    normalize: (data) {
      if (!validPassport(data, cloud: shared)) {
        throw const FormatException('Check the date and the place details.');
      }
      return data;
    },
  );
}

class CouplePassport extends StatelessWidget {
  const CouplePassport({super.key});

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final items = world
        .list(passportKind)
        .where((item) => validPassport(item.data))
        .toList();
    final countries = items
        .map((item) => (item.data['country'] as String).trim().toLowerCase())
        .toSet()
        .length;
    final lang = MiyoriStrings.of(context);
    final colors = Theme.of(context).colorScheme;
    return Frame(
      title: 'Couple Passport',
      localizeTitle: true,
      children: [
        Panel(
          tone: CandyTone.butter,
          stitched: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CandyIcon(
                Icons.local_post_office_outlined,
                size: 56,
                color: colors.primary,
              ),
              const SizedBox(height: 10),
              LocalizedText(
                'Places we’ve been together',
                style: Theme.of(context).textTheme.headlineMedium,
              ),
              if (items.isNotEmpty)
                Text(
                  lang.vi
                      ? '${items.length} chuyến ghé thăm, $countries quốc gia hoặc vùng lãnh thổ'
                      : '${items.length} ${items.length == 1 ? 'visit' : 'visits'} across $countries ${countries == 1 ? 'country or region' : 'countries or regions'}',
                ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                children: [
                  FilledButton.icon(
                    icon: const Icon(Icons.add),
                    label: const LocalizedText('Stamp a visit'),
                    onPressed: () => page(context, _passportEditor(context)),
                  ),
                  TextButton.icon(
                    icon: const Icon(Icons.link),
                    label: const LocalizedText('Link a saved moment'),
                    onPressed: () => page(context, const _PassportSources()),
                  ),
                ],
              ),
            ],
          ),
        ),
        if (items.isEmpty)
          const Empty(
            'No stamps yet',
            'Add a place you visited and keep a note or photo from that day.',
            Icons.local_post_office_outlined,
            localize: true,
          ),
        for (final (index, item) in items.indexed)
          Kept(
            id: item.id,
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Stamp(
                key: ValueKey(item.data['stamp']),
                delay: Duration(milliseconds: 320 + 50 * index.clamp(0, 12)),
                haptic: false,
                child: CircleAvatar(
                  backgroundColor: colors.secondaryContainer,
                  foregroundColor: colors.onSecondaryContainer,
                  child: Icon(
                    _stampIcon(PassportStamp.parse(item.data['stamp'])!),
                  ),
                ),
              ),
              title: Text(item.title),
              subtitle: Text(
                '${item.data['city']}, ${item.data['country']}\n${displayDate(context, item.date)}',
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => page(context, PassportDetail(item.id)),
            ),
          ),
      ],
    );
  }
}

class _PassportSources extends StatelessWidget {
  const _PassportSources();

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final memories = world.list('memory');
    final journal = world.list('journal');
    return Frame(
      title: 'Link a saved moment',
      localizeTitle: true,
      children: [
        for (final (title, icon, items) in [
          ('Memories', Icons.photo_album_outlined, memories),
          ('Our Journal', Icons.edit_note, journal),
        ]) ...[
          Section(title, localize: true),
          if (items.isEmpty) const LocalizedText('Nothing saved here yet'),
          for (final item in items)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(item.isPrivate ? Icons.lock_outline : icon),
              title: Text(item.title),
              subtitle: Text(displayDate(context, item.date)),
              onTap: () => openPassportFromSource(context, item),
            ),
        ],
      ],
    );
  }
}

class PassportDetail extends StatelessWidget {
  const PassportDetail(this.id, {super.key});
  final String id;

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final account = CloudScope.maybeOf(context);
    final plan = account?.plans?.row(id);
    final item = world.entry(id);
    if (item == null ||
        item.kind != passportKind ||
        item.deleted ||
        !validPassport(item.data)) {
      return const Frame(
        title: 'Couple Passport',
        localizeTitle: true,
        children: [LocalizedText('This item is unavailable')],
      );
    }
    final sourceId = item.data['source'];
    final candidate = sourceId is String ? world.entry(sourceId) : null;
    final source =
        candidate != null &&
            !candidate.deleted &&
            candidate.kind == item.data['sourceKind']
        ? candidate
        : null;
    final ownPhotos = item.media.where((name) => !isVideo(name)).toList();
    final photoOwner = ownPhotos.isEmpty ? source : item;
    final photos = (photoOwner?.media ?? []).where((name) => !isVideo(name));
    final stamp = PassportStamp.parse(item.data['stamp'])!;
    final colors = Theme.of(context).colorScheme;
    return Frame(
      title: 'Couple Passport',
      localizeTitle: true,
      actions: [
        IconButton(
          icon: const Icon(Icons.edit_outlined),
          tooltip: context.miyoriLabel('Edit visit'),
          onPressed: () => page(
            context,
            _passportEditor(context, item: item, shared: plan != null),
          ),
        ),
        IconButton(
          icon: const Icon(Icons.delete_outline),
          tooltip: context.miyoriLabel('Remove visit'),
          onPressed: () => protect(context, () async {
            if (await confirm(
              context,
              'Remove this visit?',
              'The linked moment stays in its original collection.',
              'Remove',
            )) {
              final gone = await world.save(
                passportKind,
                item.data,
                id: id,
                deleted: true,
                expectedOperation: item.operation,
              );
              if (!context.mounted) return;
              offerUndo(context, 'Removed.', before: item, after: gone);
              Navigator.pop(context);
            }
          }),
        ),
      ],
      children: [
        Panel(
          color: colors.secondaryContainer,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Stamp(
                key: ValueKey(stamp),
                delay: const Duration(milliseconds: 260),
                child: Icon(
                  _stampIcon(stamp),
                  size: 39,
                  color: colors.onSecondaryContainer,
                  semanticLabel: context.miyoriLabel(stamp.label),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                item.title,
                style: Theme.of(context).textTheme.headlineMedium
                    ?.copyWith(color: colors.onSecondaryContainer),
              ),
              Text(
                '${item.data['city']}, ${item.data['country']}',
                style: TextStyle(color: colors.onSecondaryContainer),
              ),
              Text(
                displayDate(context, item.date),
                style: TextStyle(color: colors.onSecondaryContainer),
              ),
              if (item.isPrivate)
                LocalizedText(
                  'Only for me',
                  style: TextStyle(color: colors.onSecondaryContainer),
                ),
            ],
          ),
        ),
        if (item.body.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: SelectableText(item.body),
          ),
        if (photoOwner != null)
          for (final photo in photos)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: AspectRatio(
                aspectRatio: 1.4,
                child: MediaTile(photoOwner, photo, fit: BoxFit.contain),
              ),
            ),
        if (source != null)
          ListTile(
            leading: const Icon(Icons.link),
            title: const LocalizedText('Open linked moment'),
            subtitle: Text(source.title),
            onTap: () => page(
              context,
              source.kind == 'memory'
                  ? MemoryDetail(source.id)
                  : JournalEntryView(source.id),
            ),
          )
        else if (sourceId != null)
          const LocalizedText(
            'The linked moment is unavailable on this device.',
          ),
        if (plan != null)
          LocalizedText(
            plan.failed
                ? 'Review your change in Cloud space.'
                : plan.queue.isEmpty
                ? 'Synced with your partner'
                : 'Waiting to sync',
          ),
        if (account?.publishable.any((entry) => entry.id == id) == true)
          OutlinedButton.icon(
            icon: const Icon(Icons.cloud_upload_outlined),
            label: const LocalizedText('Share visit to cloud'),
            onPressed: () => protect(context, () async {
              if (await confirm(
                context,
                'Share this visit?',
                'Your partner can see and edit the shared place, date and notes.',
                'Share',
              )) {
                await account!.publish(id, item.operation);
              }
            }),
          ),
        if (plan == null && source?.isPrivate != true && canTransfer(item))
          OutlinedButton.icon(
            icon: const Icon(Icons.ios_share),
            label: const LocalizedText('Share selected items'),
            onPressed: () => page(context, TransferView(selection: [item])),
          ),
      ],
    );
  }
}
