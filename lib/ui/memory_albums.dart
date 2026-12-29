part of 'memory_library.dart';

class _AlbumOrder extends StatefulWidget {
  const _AlbumOrder();
  @override
  State<_AlbumOrder> createState() => _AlbumOrderState();
}

class _AlbumOrderState extends State<_AlbumOrder> {
  bool saving = false;

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final albums = memoryAlbums(world);
    return Scaffold(
      appBar: AppBar(title: const LocalizedText('Reorder albums')),
      body: SafeArea(
        top: false,
        child: Content.slivers(
          semanticChildCount: albums.length,
          slivers: [
            SliverList.builder(
              itemCount: albums.length,
              itemBuilder: (context, index) => ListTile(
                key: ValueKey(albums[index].id),
                title: Text(albums[index].title),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final (offset, icon, label) in [
                      (-1, Icons.arrow_upward, 'Move up'),
                      (1, Icons.arrow_downward, 'Move down'),
                    ])
                      IconButton(
                        tooltip: context.miyoriLabel(label),
                        icon: Icon(icon),
                        onPressed:
                            saving ||
                                index + offset < 0 ||
                                index + offset >= albums.length
                            ? null
                            : () async {
                                final order = albums
                                    .map((album) => album.id)
                                    .toList();
                                order.insert(
                                  index + offset,
                                  order.removeAt(index),
                                );
                                setState(() => saving = true);
                                await protect(
                                  context,
                                  () =>
                                      world.setting('memoryAlbumOrder', order),
                                );
                                if (mounted) setState(() => saving = false);
                              },
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Widget _albumEditor([Entry? item]) => EntryEditor(
  title: item == null ? 'New album' : 'Edit album',
  kind: 'album',
  existing: item,
  fields: const [
    Field('title', 'Album name', required: true),
    Field('body', 'About this album', lines: 3),
  ],
  visibility: true,
  description: 'Shared albums show shared memories. Personal albums can also hold your private memories.',
);

class _AlbumTile extends StatelessWidget {
  const _AlbumTile(this.album);
  final Entry album;

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final entries = albumMemories(album, world.list('memory'));
    final cover = albumCover(album, entries);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Panel(
        onTap: () => page(context, _AlbumDetail(album.id)),
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: SizedBox.square(
                dimension: 62,
                child: cover == null
                    ? ColoredBox(
                        color: Theme.of(context).colorScheme.primaryContainer,
                        child: const Icon(Icons.folder_outlined),
                      )
                    : MediaTile(cover, cover.media.first),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    album.title,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  Text(
                    '${MiyoriStrings.of(context).memoryCount(entries.length)} ? ${context.miyoriLabel(album.isPrivate ? 'Only for me' : 'Shared')}',
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right),
          ],
        ),
      ),
    );
  }
}

class _AlbumDetail extends StatelessWidget {
  const _AlbumDetail(this.id);
  final String id;

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final album = world.entry(id);
    if (album == null || album.deleted) {
      return const Frame(
        title: 'Album',
        localizeTitle: true,
        children: [LocalizedText('This album is unavailable.')],
      );
    }
    final entries = albumMemories(album, world.list('memory'));
    final cover = albumCover(album, entries);
    final ids = entries.map((item) => item.id).toList(growable: false);
    return Frame(
      title: album.title,
      localizeTitle: false,
      actions: [
        IconButton(
          tooltip: context.miyoriLabel('Edit album'),
          onPressed: () => page(context, _albumEditor(album)),
          icon: const Icon(Icons.edit_outlined),
        ),
        IconButton(
          tooltip: context.miyoriLabel('Delete album'),
          icon: const Icon(Icons.delete_outline),
          onPressed: () async {
            final approved = await confirm(
              context,
              'Delete this album?',
              'The album will be removed. Its memories stay in your scrapbook.',
              'Delete',
            );
            if (!approved || !context.mounted) return;
            await protect(context, () async {
              await world.save(
                'album',
                album.data,
                id: id,
                deleted: true,
                expectedOperation: album.operation,
              );
              if (context.mounted) Navigator.pop(context);
            });
          },
        ),
      ],
      children: [
        if (cover != null)
          ClipRRect(
            borderRadius: BorderRadius.circular(22),
            child: AspectRatio(
              aspectRatio: 2.1,
              child: MediaTile(cover, cover.media.first),
            ),
          ),
        Section(
          context.miyoriLabel(album.isPrivate ? 'Only for me' : 'Shared'),
          subtitle: MiyoriStrings.of(context).memoryCount(entries.length),
        ),
        if (album.body.isNotEmpty) Text(album.body),
        Wrap(
          spacing: 8,
          children: [
            FilledButton.tonalIcon(
              icon: const Icon(Icons.playlist_add),
              label: const LocalizedText('Manage memories'),
              onPressed: () => page(context, _ManageAlbum(album)),
            ),
            if (CloudScope.maybeOf(context) case final account?
                when account.paired &&
                    !album.isPrivate &&
                    album.owner == world.me &&
                    account.plans != null &&
                    account.plans!.row(album.id) == null)
              OutlinedButton.icon(
                icon: const Icon(Icons.cloud_upload_outlined),
                label: const LocalizedText('Share album to cloud space'),
                onPressed: () => protect(context, () async {
                  if (!await confirm(
                    context,
                    'Share this album?',
                    'The album name, description and the list of its memories go to your couple cloud space. Share each memory to show it there. Shared memories are protected by server access control, not end-to-end encryption.',
                    'Share',
                  )) {
                    return;
                  }
                  await account.publish(album.id, album.operation);
                }),
              ),
            if (entries.where((item) => item.media.isNotEmpty).length > 1)
              OutlinedButton.icon(
                icon: const Icon(Icons.photo_outlined),
                label: const LocalizedText('Choose cover'),
                onPressed: () async {
                  final chosen = await showModalBottomSheet<String>(
                    context: context,
                    useSafeArea: true,
                    builder: (context) {
                      final photos = entries
                          .where((item) => item.media.isNotEmpty)
                          .toList();
                      return SafeArea(
                        child: ListView.builder(
                          itemCount: photos.length,
                          itemBuilder: (context, index) {
                            final item = photos[index];
                            return ListTile(
                              leading: SizedBox.square(
                                dimension: 46,
                                child: MediaTile(item, item.media.first),
                              ),
                              title: Text(context.miyoriTitle(item.title)),
                              trailing: item.id == cover?.id
                                  ? const Icon(Icons.check)
                                  : null,
                              onTap: () => Navigator.pop(context, item.id),
                            );
                          },
                        ),
                      );
                    },
                  );
                  if (chosen != null && context.mounted) {
                    await protect(
                      context,
                      () async => world.save(
                        'album',
                        {'coverMemory': chosen},
                        id: id,
                        merge: true,
                        expectedOperation: album.operation,
                      ),
                    );
                  }
                },
              ),
          ],
        ),
        if (entries.isEmpty)
          const Empty(
            'An album waiting for memories',
            'Add memories from your scrapbook.',
            Icons.folder_open_outlined,
            localize: true,
            art: 'duo/duo-fort',
          ),
        for (final item in entries.take(40))
          ListTile(
            title: Text(context.miyoriTitle(item.title)),
            subtitle: Text(displayDate(context, item.date)),
            leading: item.media.isEmpty
                ? const Icon(Icons.notes_outlined)
                : SizedBox.square(
                    dimension: 48,
                    child: MediaTile(item, item.media.first),
                  ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => page(context, MemoryDetail(item.id, neighbors: ids)),
          ),
        if (entries.length > 40)
          TextButton(
            onPressed: () => page(context, _AlbumEntries(album.id)),
            child: const LocalizedText('View all memories'),
          ),
      ],
    );
  }
}

class _AlbumEntries extends StatelessWidget {
  const _AlbumEntries(this.id);
  final String id;
  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final album = world.entry(id);
    final items = album == null || album.deleted
        ? <Entry>[]
        : albumMemories(album, world.list('memory'));
    final ids = items.map((item) => item.id).toList(growable: false);
    return Scaffold(
      appBar: AppBar(title: Text(album?.title ?? context.miyoriLabel('Album'))),
      body: Content.slivers(
        slivers: [
          _MemoryGrid(
            items,
            open: (item) =>
                page(context, MemoryDetail(item.id, neighbors: ids)),
          ),
        ],
      ),
    );
  }
}

class _ManageAlbum extends StatefulWidget {
  const _ManageAlbum(this.album);
  final Entry album;
  @override
  State<_ManageAlbum> createState() => _ManageAlbumState();
}

class _ManageAlbumState extends State<_ManageAlbum> {
  late final selected = memoryAlbumMembers(widget.album);
  String query = '';
  bool arrange = false, saving = false;

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final all = world
        .list('memory')
        .where((item) => widget.album.isPrivate || !item.isPrivate)
        .toList();
    final byId = {for (final item in all) item.id: item};
    final visible = all
        .where(
          (item) =>
              foldMemorySearch(item.title).contains(foldMemorySearch(query)),
        )
        .toList();
    final ordered = selected.where(byId.containsKey).toList();
    return Scaffold(
      appBar: AppBar(
        title: const LocalizedText('Manage memories'),
        actions: [
          TextButton(
            onPressed: saving
                ? null
                : () async {
                    setState(() => saving = true);
                    await protect(context, () async {
                      final current = world.entry(widget.album.id);
                      if (current == null || current.deleted) {
                        throw const FormatException(
                          'This album is unavailable.',
                        );
                      }
                      await world.save(
                        'album',
                        {
                          'members': selected.toList(),
                          if (!selected.contains(current.data['coverMemory']))
                            'coverMemory': null,
                        },
                        id: current.id,
                        merge: true,
                        expectedOperation: widget.album.operation,
                      );
                      if (context.mounted) Navigator.pop(context);
                    });
                    if (mounted) setState(() => saving = false);
                  },
            child: const LocalizedText('Save'),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: Wrap(
                  spacing: 8,
                  children: [
                    ChoiceChip(
                      label: const LocalizedText('Select memories'),
                      selected: !arrange,
                      onSelected: (_) => setState(() => arrange = false),
                    ),
                    ChoiceChip(
                      label: const LocalizedText('Reorder memories'),
                      selected: arrange,
                      onSelected: (_) => setState(() => arrange = true),
                    ),
                  ],
                ),
              ),
            ),
            if (!arrange)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: TextField(
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.search),
                    labelText: context.miyoriLabel('Search memories'),
                  ),
                  onChanged: (value) => setState(() => query = value),
                ),
              ),
            Expanded(
              child: arrange
                  ? ListView.builder(
                      itemCount: ordered.length,
                      itemBuilder: (context, index) {
                        final item = byId[ordered[index]]!;
                        return ListTile(
                          key: ValueKey(item.id),
                          title: Text(context.miyoriTitle(item.title)),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              for (final (delta, icon, label) in [
                                (-1, Icons.arrow_upward, 'Move up'),
                                (1, Icons.arrow_downward, 'Move down'),
                              ])
                                IconButton(
                                  tooltip: context.miyoriLabel(label),
                                  icon: Icon(icon),
                                  onPressed:
                                      index + delta < 0 ||
                                          index + delta >= ordered.length
                                      ? null
                                      : () {
                                          final values = selected.toList();
                                          final old = values.indexOf(item.id);
                                          final next = values.indexOf(
                                            ordered[index + delta],
                                          );
                                          values[old] = values[next];
                                          values[next] = item.id;
                                          setState(
                                            () => selected
                                              ..clear()
                                              ..addAll(values),
                                          );
                                        },
                                ),
                            ],
                          ),
                        );
                      },
                    )
                  : ListView.builder(
                      itemCount: visible.length,
                      itemBuilder: (context, index) {
                        final item = visible[index];
                        return CheckboxListTile(
                          key: ValueKey(item.id),
                          title: Text(context.miyoriTitle(item.title)),
                          subtitle: Text(displayDate(context, item.date)),
                          value: selected.contains(item.id),
                          onChanged: saving
                              ? null
                              : (checked) => setState(() {
                                  if (checked == true) {
                                    selected.add(item.id);
                                  } else {
                                    selected.remove(item.id);
                                  }
                                }),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
