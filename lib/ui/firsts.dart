import 'package:material_ui/material_ui.dart';

import '../core/backup.dart';
import '../core/domain.dart';
import '../core/firsts.dart';
import '../core/storage.dart';
import 'cloud_space.dart';
import 'couple_journal.dart';
import 'design.dart';
import 'forms.dart';
import 'home.dart' show MilestoneDetail;
import 'kept.dart';
import 'memory_library.dart';
import 'strings.dart';
import 'transfer.dart';
import 'trash.dart';

IconData _firstIcon(FirstMomentType type) => switch (type) {
  FirstMomentType.meeting => Icons.waving_hand_outlined,
  FirstMomentType.date => Icons.local_cafe_outlined,
  FirstMomentType.trip => Icons.luggage_outlined,
  FirstMomentType.custom => Icons.auto_awesome_outlined,
};

Future<void> openFirstFromSource(BuildContext context, Entry source) async {
  if (!firstSources.contains(source.kind) || source.deleted) return;
  final world = WorldScope.of(context);
  final existing = world
      .list(firstMomentKind)
      .where(
        (entry) =>
            entry.data['source'] == source.id &&
            entry.data['sourceKind'] == source.kind,
      )
      .firstOrNull;
  if (existing != null) {
    await page(context, FirstMomentDetail(existing.id));
    return;
  }
  await _chooseType(context, source: source);
}

Future<void> _chooseType(BuildContext context, {Entry? source}) async {
  final type = await showModalBottomSheet<FirstMomentType>(
    context: context,
    useSafeArea: true,
    builder: (context) => ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 22),
      children: [
        const Section('Add a first', localize: true),
        for (final type in FirstMomentType.values)
          ListTile(
            leading: Icon(_firstIcon(type)),
            title: LocalizedText(type.label),
            onTap: () => Navigator.pop(context, type),
          ),
      ],
    ),
  );
  if (context.mounted && type != null) {
    final world = WorldScope.of(context);
    final id = source == null ? null : world.singleton('first-from', source.id);
    final previous = id == null ? null : world.entry(id);
    await page(
      context,
      _firstEditor(context, type, source: source, id: id, entry: previous),
    );
  }
}

Widget _firstEditor(
  BuildContext context,
  FirstMomentType type, {
  Entry? source,
  Entry? entry,
  String? id,
  bool shared = false,
}) {
  final world = WorldScope.of(context);
  final linkedId = entry?.data['source'];
  final linked = linkedId is String ? world.entry(linkedId) : source;
  final lockVisibility =
      linked?.isPrivate == true ||
      linkedId != null && linked == null ||
      shared ||
      entry != null && entry.owner != world.me;
  final initial = {
    'firstType': type.name,
    'title': !{null, ''}.contains(source?.title)
        ? source!.title
        : type == FirstMomentType.custom
        ? ''
        : context.miyoriLabel(type.label),
    'date': source?.date ?? dayKey(DateTime.now()),
    if (source != null) 'source': source.id,
    if (source != null) 'sourceKind': source.kind,
  };
  return EntryEditor(
    title: entry == null ? 'Add a first' : 'Edit this first',
    kind: firstMomentKind,
    id: id,
    existing: entry,
    initial: initial,
    media: !shared,
    personal: linked?.isPrivate == true ? true : entry?.isPrivate ?? true,
    visibility: !lockVisibility,
    fields: const [
      Field('title', 'Title', required: true),
      Field('date', 'Date of this first', date: true, required: true),
      Field('body', 'Notes', lines: 4),
    ],
    normalize: (data) {
      if (!validFirstMoment(data, cloud: shared)) {
        throw const FormatException(
          'Check the date and shorten the title or notes.',
        );
      }
      return data;
    },
  );
}

Entry? _linkedSource(BuildContext context, Entry item) {
  final id = item.data['source'];
  if (id is! String) return null;
  final source = WorldScope.of(context).entry(id);
  if (source == null ||
      source.deleted ||
      source.kind != item.data['sourceKind']) {
    return null;
  }
  return source;
}

(Entry, String)? _photoFor(Entry item, Entry? source) {
  final ownPhoto = item.media.where((name) => !isVideo(name)).firstOrNull;
  if (ownPhoto != null) return (item, ownPhoto);
  final borrowed = source?.media.where((name) => !isVideo(name)).firstOrNull;
  return borrowed == null ? null : (source!, borrowed);
}

void _openSource(BuildContext context, Entry entry) {
  final Widget screen = switch (entry.kind) {
    'journal' => JournalEntryView(entry.id),
    'milestone' => MilestoneDetail(entry.id),
    _ => MemoryDetail(entry.id),
  };
  page(context, screen);
}

class OurFirsts extends StatelessWidget {
  const OurFirsts({super.key});

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final items = world
        .list(firstMomentKind)
        .where((entry) => validFirstMoment(entry.data))
        .toList();
    return Frame(
      title: 'Our Firsts',
      localizeTitle: true,
      children: [
        Panel(
          padding: EdgeInsets.zero,
          tone: CandyTone.lavender,
          stitched: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const ClipRRect(
                borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
                child: SizedBox(
                  height: 130,
                  child: SceneImage(SceneArtwork.firsts),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    LocalizedText(
                      'How it all began',
                      style: Theme.of(context).textTheme.headlineMedium,
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        FilledButton.icon(
                          onPressed: () => _chooseType(context),
                          icon: const Icon(Icons.add),
                          label: const LocalizedText('Add a first'),
                        ),
                        TextButton.icon(
                          onPressed: () =>
                              page(context, const _FirstSourcePicker()),
                          icon: const Icon(Icons.link),
                          label: const LocalizedText('Link a saved moment'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        if (items.isEmpty)
          const Empty(
            'No firsts saved yet',
            'Add a date and a note, or link a moment you already saved.',
            Icons.bookmark_outline,
            localize: true,
          ),
        for (var i = 0; i < items.length; i++)
          Kept(
            id: items[i].id,
            child: StaggerIn(index: i, flip: true, child: _FirstCard(items[i])),
          ),
      ],
    );
  }
}

class _FirstSourcePicker extends StatelessWidget {
  const _FirstSourcePicker();

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    return Frame(
      title: 'Link a saved moment',
      localizeTitle: true,
      children: [
        for (final (kind, title, icon) in [
          ('milestone', 'Milestones', Icons.auto_awesome_outlined),
          ('memory', 'Memories', Icons.photo_album_outlined),
          ('journal', 'Our Journal', Icons.edit_note),
        ]) ...[
          Section(title, localize: true),
          if (world.list(kind).isEmpty)
            const LocalizedText('Nothing saved here yet'),
          for (final item in world.list(kind))
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(item.isPrivate ? Icons.lock_outline : icon),
              title: Text(item.title),
              subtitle: Text(displayDate(context, item.date)),
              onTap: () => openFirstFromSource(context, item),
            ),
        ],
      ],
    );
  }
}

class _FirstCard extends StatelessWidget {
  const _FirstCard(this.item);
  final Entry item;

  @override
  Widget build(BuildContext context) {
    final type = FirstMomentType.parse(item.data['firstType'])!;
    final photo = _photoFor(item, _linkedSource(context, item));
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Panel(
        padding: const EdgeInsets.all(10),
        child: ListTile(
          contentPadding: EdgeInsets.zero,
          leading: photo == null
              ? Icon(
                  _firstIcon(type),
                  color: Theme.of(context).colorScheme.primary,
                )
              : ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: SizedBox(
                    width: 54,
                    height: 54,
                    child: MediaTile(photo.$1, photo.$2),
                  ),
                ),
          title: Text(item.title),
          subtitle: Text(displayDate(context, item.date)),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => page(context, FirstMomentDetail(item.id)),
        ),
      ),
    );
  }
}

class FirstMomentDetail extends StatelessWidget {
  const FirstMomentDetail(this.id, {super.key});
  final String id;

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final item = world.entry(id);
    final account = CloudScope.maybeOf(context);
    final ledger = account?.plans;
    final row = ledger?.row(id);
    if (item == null ||
        item.deleted ||
        item.kind != firstMomentKind ||
        !validFirstMoment(item.data)) {
      return const Frame(
        title: 'Our Firsts',
        localizeTitle: true,
        children: [
          Empty(
            'This item is unavailable',
            'It may have been removed or stored on another device.',
            Icons.bookmark_outline,
            localize: true,
            art: 'error',
          ),
        ],
      );
    }
    final type = FirstMomentType.parse(item.data['firstType'])!;
    final source = _linkedSource(context, item);
    final ownPhotos = item.media.where((name) => !isVideo(name)).toList();
    final photoOwner = ownPhotos.isNotEmpty ? item : source;
    final photos = ownPhotos.isNotEmpty
        ? ownPhotos
        : source?.media.where((name) => !isVideo(name)).toList() ??
              const <String>[];
    final chosen = world.preferences['widgetFirstMoment'] == id;
    return Frame(
      title: 'Our Firsts',
      localizeTitle: true,
      actions: [
        IconButton(
          tooltip: context.miyoriLabel('Edit this first'),
          icon: const Icon(Icons.edit_outlined),
          onPressed: () => page(
            context,
            _firstEditor(context, type, entry: item, shared: row != null),
          ),
        ),
        IconButton(
          tooltip: context.miyoriLabel('Remove this first'),
          icon: const Icon(Icons.delete_outline),
          onPressed: () => protect(context, () async {
            if (!await confirm(
              context,
              'Remove this first?',
              'The linked moment stays in its original collection.',
              'Remove',
            )) {
              return;
            }
            final gone = await world.save(
              firstMomentKind,
              item.data,
              id: id,
              deleted: true,
              expectedOperation: item.operation,
            );
            if (!context.mounted) return;
            offerUndo(context, 'Removed.', before: item, after: gone);
            Navigator.pop(context);
          }),
        ),
      ],
      children: [
        Panel(
          tone: CandyTone.lavender,
          stitched: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                _firstIcon(type),
                color: Theme.of(context).colorScheme.primary,
              ),
              const SizedBox(height: 8),
              if (item.title != context.miyoriLabel(type.label))
                LocalizedText(
                  type.label,
                  style: Theme.of(context).textTheme.labelLarge,
                ),
              Semantics(
                header: true,
                child: Text(
                  item.title,
                  style: Theme.of(context).textTheme.headlineMedium,
                ),
              ),
              const SizedBox(height: 4),
              Text(displayDate(context, item.date)),
              if (item.isPrivate) const LocalizedText('Only for me'),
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
              child: ClipRRect(
                borderRadius: BorderRadius.circular(22),
                child: AspectRatio(
                  aspectRatio: 1.35,
                  child: MediaTile(
                    photoOwner,
                    photo,
                    full: true,
                    fit: BoxFit.contain,
                  ),
                ),
              ),
            ),
        if (source != null)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.link),
            title: const LocalizedText('Open linked moment'),
            subtitle: Text(source.title),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _openSource(context, source),
          )
        else if (item.data.containsKey('source'))
          const LocalizedText(
            'The linked moment is unavailable on this device.',
          ),
        if (!item.isPrivate &&
            source?.isPrivate != true &&
            Theme.of(context).platform == TargetPlatform.android)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const LocalizedText('Show in Our Firsts widget'),
            subtitle: const LocalizedText(
              'Allow selected titles in Widget Studio to show this moment.',
            ),
            value: chosen,
            onChanged: (show) =>
                world.setting('widgetFirstMoment', show ? id : ''),
          ),
        if (row != null)
          LocalizedText(
            row.failed
                ? 'Review your change in Cloud space.'
                : row.queue.isEmpty
                ? 'Synced with your partner'
                : 'Waiting to sync',
          ),
        if (account?.publishable.any((entry) => entry.id == id) == true)
          OutlinedButton.icon(
            icon: const Icon(Icons.cloud_upload_outlined),
            label: const LocalizedText('Share this first to cloud'),
            onPressed: () => protect(context, () async {
              if (!await confirm(
                context,
                'Share this first?',
                'Your partner can see and edit its title, date and notes.',
                'Share',
              )) {
                return;
              }
              if (!identical(account!.plans, ledger)) {
                throw const FormatException('Cloud space is unavailable.');
              }
              await account.publish(id, item.operation);
            }),
          ),
        if (row == null && source?.isPrivate != true && canTransfer(item))
          OutlinedButton.icon(
            icon: const Icon(Icons.ios_share),
            label: const LocalizedText('Share selected items'),
            onPressed: () => page(context, TransferView(selection: [item])),
          ),
      ],
    );
  }
}
