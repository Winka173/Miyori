part of 'memory_library.dart';

class MemoryPrint extends StatelessWidget {
  const MemoryPrint(
    this.item, {
    super.key,
    this.trash = false,
    this.onOpen,
    this.grid = false,
  });
  final Entry item;
  final bool trash, grid;
  final VoidCallback? onOpen;
  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final local = localMemoryMedia(world, item);
    final image = ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: local != null
          ? HeroMode(
              enabled: !KeoBong.still(context),
              child: Hero(
                tag: memoryHeroTag(local.id),
                child: MediaTile(local, local.media.first),
              ),
            )
          : item.data['assets'] is List || item.data['boothPrint'] is String
          ? CloudMemoryCover(item)
          : ColoredBox(
              color: Theme.of(context).colorScheme.primaryContainer,
              child: const Center(child: Icon(Icons.notes_outlined)),
            ),
    );
    return Panel(
      padding: const EdgeInsets.all(8),
      onTap: onOpen ?? () => page(context, MemoryDetail(item.id, trash: trash)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (grid)
            Expanded(
              child: SizedBox(width: double.infinity, child: image),
            )
          else
            AspectRatio(aspectRatio: .98, child: image),
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 10, 6, 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  context.miyoriTitle(item.title),
                  style: grid
                      ? Theme.of(context).textTheme.titleMedium
                      : Theme.of(context).textTheme.titleLarge,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  displayDate(context, item.date),
                  style: Theme.of(context).textTheme.bodySmall,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                if (grid)
                  Text(
                    item.owner == world.me ? world.myName : world.partnerName,
                    style: Theme.of(context).textTheme.bodySmall,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Shared by a memory's thumbnail and the first photo of its detail page,
/// so opening a memory flies the photo into place.
String memoryHeroTag(String entryId) => 'memory-media/$entryId';

/// The entry whose local attachments show for [item]: the item itself, or
/// for a shared cloud memory the local original kept on this device.
Entry? localMemoryMedia(World world, Entry item) {
  if (item.media.isNotEmpty) return item;
  return world
      .list('memory', includeCloud: false, trash: item.deleted)
      .where((entry) => entry.id == item.id && entry.media.isNotEmpty)
      .firstOrNull;
}

class MemoryDetail extends StatelessWidget {
  const MemoryDetail(
    this.id, {
    super.key,
    this.trash = false,
    this.neighbors = const [],
  });
  final String id;
  final bool trash;
  final List<String> neighbors;
  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final item = world.entry(id);
    if (item == null || item.kind != 'memory' || item.deleted != trash) {
      return const Frame(
        title: 'Memory',
        localizeTitle: true,
        children: [LocalizedText('This memory is unavailable.')],
      );
    }
    final favorite = world.preferences['favorite/$id'] == true;
    final index = neighbors.indexOf(id);
    final albums = world
        .list('album')
        .where(
          (album) =>
              (!item.isPrivate || album.isPrivate) &&
              memoryAlbumMembers(album).contains(id),
        );
    final resurfacing = world.preferences['hideResurface/$id'] != true;
    Entry? source(String key) {
      final id = item.data[key];
      final entry = id is String ? world.entry(id) : null;
      return entry?.deleted == false ? entry : null;
    }

    void openNeighbor(int shift) {
      final target = neighbors[index + shift];
      Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) =>
              MemoryDetail(target, trash: trash, neighbors: neighbors),
        ),
      );
    }

    return Frame(
      title: context.miyoriTitle(item.title),
      localizeTitle: false,
      actions: [
        if (!trash)
          Builder(
            builder: (button) => IconButton(
              tooltip: context.miyoriLabel(
                favorite ? 'Remove favorite' : 'Favorite memory',
              ),
              onPressed: () => protect(context, () async {
                await world.setting('favorite/$id', !favorite);
                // Celebrate only once the favourite is actually saved.
                if (!favorite && button.mounted) flyHearts(button, count: 4);
              }),
              icon: Icon(favorite ? Icons.bookmark : Icons.bookmark_outline),
            ),
          ),
        if (!trash)
          IconButton(
            tooltip: context.miyoriLabel('Edit memory'),
            onPressed: () => page(context, memoryEditor(existing: item)),
            icon: const Icon(Icons.edit_outlined),
          ),
      ],
      children: [
        if (localMemoryMedia(world, item) case final local?)
          _MemoryAttachments(local, key: ValueKey(local.operation)),
        if (index >= 0 && neighbors.length > 1)
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              IconButton(
                tooltip: context.miyoriLabel('Previous memory'),
                onPressed: index > 0 ? () => openNeighbor(-1) : null,
                icon: const Icon(Icons.chevron_left),
              ),
              Text(
                '${MaterialLocalizations.of(context).formatDecimal(index + 1)} / '
                '${MaterialLocalizations.of(context).formatDecimal(neighbors.length)}',
              ),
              IconButton(
                tooltip: context.miyoriLabel('Next memory'),
                onPressed: index + 1 < neighbors.length
                    ? () => openNeighbor(1)
                    : null,
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.bookmark_outline),
          title: Text(displayDate(context, item.date)),
          subtitle: Text(
            '${item.owner == world.me ? world.myName : world.partnerName} · ${context.miyoriLabel(item.isPrivate ? 'Only for me' : 'Shared')}',
          ),
        ),
        if ((item.data['location'] as String? ?? '').isNotEmpty)
          Text(item.data['location'] as String),
        if (item.body.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Text(item.body),
          ),
        if (item.data['tags'] case final String tags
            when tags.trim().isNotEmpty)
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              for (final tag
                  in tags
                      .split(',')
                      .map((tag) => tag.trim())
                      .where((tag) => tag.isNotEmpty))
                Chip(label: Text(context.miyoriTitle(tag))),
            ],
          ),
        if (!trash && albums.isNotEmpty)
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final album in albums)
                ActionChip(
                  avatar: const Icon(Icons.folder_outlined, size: 18),
                  label: Text(album.title),
                  onPressed: () => page(context, _AlbumDetail(album.id)),
                ),
            ],
          ),
        if (trash)
          FilledButton(
            onPressed: () => protect(context, () async {
              await world.save(
                'memory',
                item.data,
                id: item.id,
                expectedOperation: item.operation,
              );
              if (context.mounted) Navigator.pop(context);
            }),
            child: const LocalizedText('Restore memory'),
          ),
        if (!trash) ...[
          SharedMemoryPanel(
            item,
            showMedia: localMemoryMedia(world, item) == null,
          ),
          CalendarRecordAction(item),
          OutlinedButton.icon(
            icon: const Icon(Icons.collections_bookmark_outlined),
            label: const LocalizedText('Keep in Our Firsts'),
            onPressed: () => openFirstFromSource(context, item),
          ),
          OutlinedButton.icon(
            icon: const Icon(Icons.local_post_office_outlined),
            label: const LocalizedText('Stamp in Couple Passport'),
            onPressed: () => openPassportFromSource(context, item),
          ),
          OutlinedButton.icon(
            icon: const Icon(Icons.edit_note),
            label: const LocalizedText('Reflect in Journal'),
            onPressed: () => journalFromSource(context, item),
          ),
          Wrap(
            spacing: 8,
            children: [
              if (source('booth') case final booth?
                  when booth.kind == 'booth' || booth.kind == 'booth_local')
                OutlinedButton.icon(
                  icon: const Icon(Icons.camera_alt_outlined),
                  label: const LocalizedText('Open Photobooth session'),
                  onPressed: () => page(context, BoothSession(booth.id)),
                ),
              if (source('checkinSource') case final checkin?
                  when checkin.kind == 'checkin')
                OutlinedButton.icon(
                  icon: const Icon(Icons.spa_outlined),
                  label: const LocalizedText('Open check-in'),
                  onPressed: () => page(context, CheckinDetail(checkin.id)),
                ),
              if (source('goalSource') case final goal?
                  when goal.kind == 'goal')
                OutlinedButton.icon(
                  icon: const Icon(Icons.flag_outlined),
                  label: const LocalizedText('Open adventure'),
                  onPressed: () => page(context, GoalDetail(goal.id)),
                ),
            ],
          ),
          Wrap(
            spacing: 8,
            children: [
              OutlinedButton.icon(
                icon: const Icon(Icons.ios_share),
                label: const LocalizedText('Share card'),
                onPressed: () => page(
                  context,
                  Keepsake(
                    title: context.miyoriTitle(item.title),
                    subtitle: displayDate(context, item.date),
                    art: item.media.isEmpty
                        ? null
                        : MediaTile(
                            item,
                            item.media.first,
                            fit: BoxFit.contain,
                          ),
                  ),
                ),
              ),
              if (!item.isPrivate)
                OutlinedButton.icon(
                  icon: const Icon(Icons.auto_awesome),
                  label: const LocalizedText('Name a star'),
                  onPressed: () async {
                    final name = await askText(
                      context,
                      'Name this star',
                      'Star name',
                    );
                    if (name == null || name.isEmpty || !context.mounted) {
                      return;
                    }
                    await protect(context, () async {
                      await world.save('star', {
                        'title': name,
                        'source': item.id,
                        'date': item.date,
                      }, id: world.singleton('star', item.id));
                      if (context.mounted) {
                        note(context, 'Added to Our Galaxy.');
                      }
                    });
                  },
                ),
              if (item.owner == world.me)
                TextButton.icon(
                  icon: const Icon(Icons.delete_outline),
                  label: const LocalizedText('Move to trash'),
                  onPressed: () async {
                    if (!await confirm(
                      context,
                      'Move memory to trash?',
                      'You can restore it from Trash. Your partner’s copy changes when they import your deletion. Existing backups retain their copy.',
                      'Move to trash',
                    )) {
                      return;
                    }
                    if (!context.mounted) return;
                    await protect(context, () async {
                      final gone = await world.save(
                        'memory',
                        item.data,
                        id: item.id,
                        deleted: true,
                        expectedOperation: item.operation,
                      );
                      if (!context.mounted) return;
                      offerUndo(context, 'Removed.', before: item, after: gone);
                      Navigator.pop(context);
                    });
                  },
                ),
            ],
          ),
          if (world
              .list('album')
              .where((album) => !item.isPrivate || album.isPrivate)
              .isNotEmpty)
            PopupMenuButton<Entry>(
              tooltip: context.miyoriLabel('Add to album'),
              child: const ListTile(
                leading: Icon(Icons.folder_copy_outlined),
                title: LocalizedText('Add to album'),
              ),
              onSelected: (album) => protect(context, () async {
                final members = {
                  ...List<String>.from(album.data['members'] as List? ?? []),
                  item.id,
                };
                await world.save(
                  'album',
                  {'members': members.toList()},
                  id: album.id,
                  merge: true,
                  expectedOperation: album.operation,
                );
              }),
              itemBuilder: (_) => [
                for (final album
                    in world
                        .list('album')
                        .where((album) => !item.isPrivate || album.isPrivate))
                  PopupMenuItem(value: album, child: Text(album.title)),
              ],
            ),
          if (!item.isPrivate)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const LocalizedText('Show in On this day'),
              value: resurfacing,
              onChanged: (enabled) => protect(
                context,
                () => world.setting('hideResurface/$id', !enabled),
              ),
            ),
          Thread(item),
        ],
      ],
    );
  }
}

class _MemoryAttachments extends StatefulWidget {
  const _MemoryAttachments(this.item, {super.key});
  final Entry item;
  @override
  State<_MemoryAttachments> createState() => _MemoryAttachmentsState();
}

class _MemoryAttachmentsState extends State<_MemoryAttachments> {
  int selected = 0;

  // The first photo arrives by Hero flight; later ones develop in.
  bool _browsed = false;
  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final names = item.media;
    final name = names[selected];
    final label = MiyoriStrings.of(context)
        .attachmentNumber(selected + 1, names.length);
    final world = WorldScope.of(context);
    // Double-tap the photo to favourite the memory, with a heart pop.
    final photo = LoveTap(
      onLove: () async {
        final key = 'favorite/${item.id}';
        if (world.preferences[key] != true) await world.setting(key, true);
        return true;
      },
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: AspectRatio(
          aspectRatio: 1.15,
          child: MediaTile(
            item,
            name,
            key: ValueKey(name),
            full: true,
            fit: BoxFit.contain,
          ),
        ),
      ),
    );
    return Column(
      children: [
        if (_browsed)
          Develop(key: ValueKey('develop/$name'), child: photo)
        else
          HeroMode(
            enabled: !KeoBong.still(context),
            child: Hero(tag: memoryHeroTag(item.id), child: photo),
          ),
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 4,
          children: [
            if (names.length > 1)
              IconButton(
                tooltip: context.miyoriLabel('Previous attachment'),
                onPressed: selected > 0
                    ? () => setState(() {
                        _browsed = true;
                        selected--;
                      })
                    : null,
                icon: const Icon(Icons.chevron_left),
              ),
            Text(label),
            if (names.length > 1)
              IconButton(
                tooltip: context.miyoriLabel('Next attachment'),
                onPressed: selected + 1 < names.length
                    ? () => setState(() {
                        _browsed = true;
                        selected++;
                      })
                    : null,
                icon: const Icon(Icons.chevron_right),
              ),
            if (!isVideo(name))
              IconButton(
                tooltip: context.miyoriLabel('Open full photo'),
                icon: const Icon(Icons.fullscreen),
                onPressed: () => page(
                  context,
                  Builder(
                    builder: (context) {
                      final current = WorldScope.of(context).entry(item.id);
                      return Scaffold(
                        appBar: AppBar(title: Text(label)),
                        body:
                            current == null ||
                                current.deleted != item.deleted ||
                                !current.media.contains(name)
                            ? const Center(
                                child: LocalizedText(
                                  'Attachment unavailable on this device.',
                                ),
                              )
                            : SafeArea(
                                child: InteractiveViewer(
                                  maxScale: 5,
                                  child: MediaTile(
                                    current,
                                    name,
                                    full: true,
                                    fit: BoxFit.contain,
                                  ),
                                ),
                              ),
                      );
                    },
                  ),
                ),
              ),
            IconButton(
              tooltip: context.miyoriLabel('Share original'),
              icon: const Icon(Icons.ios_share),
              onPressed: () => protect(context, () async {
                final world = WorldScope.of(context);
                if (!await world.getMedia(item, name)) {
                  throw const FormatException(
                    'Attachment unavailable on this device.',
                  );
                }
                if (context.mounted) {
                  await shareFile(context, world.vault.file(name).path);
                }
              }),
            ),
          ],
        ),
      ],
    );
  }
}
