import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/backup.dart';
import '../core/domain.dart';
import '../core/playlist.dart';
import '../core/wishlist.dart';
import 'cloud_space.dart';
import 'design.dart';
import 'forms.dart';
import 'kept.dart';
import 'strings.dart';
import 'transfer.dart';
import 'trash.dart';

List<PlaylistTrack> _tracks(Entry playlist) =>
    parsePlaylistTracks(playlist.data['tracks']) ?? const [];

class CouplePlaylists extends StatelessWidget {
  const CouplePlaylists({super.key});

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final items = world.list('playlist');
    final scheme = Theme.of(context).colorScheme;
    return Frame(
      title: 'Couple Playlist',
      localizeTitle: true,
      children: [
        Panel(
          tone: CandyTone.lavender,
          stitched: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              IconHop(
                style: 3,
                child: Icon(
                  Icons.album_outlined,
                  size: 48,
                  color: scheme.primary,
                ),
              ),
              const SizedBox(height: 14),
              LocalizedText(
                'Songs that sound like us',
                style: Theme.of(context).textTheme.headlineMedium,
              ),
              const SizedBox(height: 8),
              const LocalizedText(
                'Collect the songs you love and the memories they bring back.',
              ),
              const SizedBox(height: 14),
              FilledButton.icon(
                icon: const Icon(Icons.add),
                onPressed: () => page(context, const _PlaylistForm()),
                label: const LocalizedText('New playlist'),
              ),
            ],
          ),
        ),
        if (items.isNotEmpty) const Section('Playlists', localize: true),
        for (final (item, count) in items.map(
          (item) => (item, _tracks(item).length),
        ))
          Kept(
            id: item.id,
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                item.isPrivate
                    ? Icons.lock_outline
                    : Icons.library_music_outlined,
                color: scheme.primary,
              ),
              title: Text(item.title),
              subtitle: Text(
                MiyoriStrings.of(context).vi
                    ? '$count bài'
                    : '$count ${count == 1 ? 'track' : 'tracks'}',
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => page(context, PlaylistDetail(item.id)),
            ),
          ),
      ],
    );
  }
}

class PlaylistDetail extends StatefulWidget {
  const PlaylistDetail(this.id, {super.key});
  final String id;

  @override
  State<PlaylistDetail> createState() => _PlaylistDetailState();
}

class _PlaylistDetailState extends State<PlaylistDetail> {
  bool _working = false;

  Future<void> _change(Future<void> Function() change) async {
    if (_working) return;
    setState(() => _working = true);
    await protect(context, change);
    if (mounted) setState(() => _working = false);
  }

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final item = world.entry(widget.id);
    if (item == null || item.deleted || item.kind != 'playlist') {
      return const Frame(
        title: 'Couple Playlist',
        localizeTitle: true,
        children: [
          Empty(
            'This item is unavailable',
            'It may have been removed or stored on another device.',
            Icons.link_off,
            localize: true,
            art: 'error',
          ),
        ],
      );
    }
    final account = CloudScope.maybeOf(context);
    final ledger = account?.plans;
    final cloudRow = ledger?.row(item.id);
    final tracks = _tracks(item);

    Future<void> saveTracks(List<PlaylistTrack> reordered) async {
      await world.save(
        'playlist',
        {'tracks': reordered.map((track) => track.encode()).toList()},
        id: item.id,
        merge: true,
        expectedOperation: item.operation,
      );
    }

    return Frame(
      title: 'Couple Playlist',
      localizeTitle: true,
      actions: [
        IconButton(
          icon: const Icon(Icons.edit_outlined),
          tooltip: context.miyoriLabel('Edit playlist'),
          onPressed: _working
              ? null
              : () => page(
                  context,
                  _PlaylistForm(item: item, shared: cloudRow != null),
                ),
        ),
        PopupMenuButton<String>(
          enabled: !_working,
          itemBuilder: (_) => const [
            PopupMenuItem(
              value: 'remove',
              child: LocalizedText('Remove playlist'),
            ),
          ],
          onSelected: (_) => _change(() async {
            if (!await confirm(
              context,
              'Remove playlist?',
              'This playlist and its track notes will be removed.',
              'Remove',
            )) {
              return;
            }
            final gone = await world.save(
              'playlist',
              {},
              id: item.id,
              merge: true,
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
        Text(item.title, style: Theme.of(context).textTheme.headlineMedium),
        if (item.isPrivate) const LocalizedText('Private'),
        if (cloudRow != null)
          LocalizedText(
            cloudRow.failed
                ? 'Review your change in Cloud space.'
                : cloudRow.queue.isNotEmpty
                ? 'Waiting to sync'
                : 'Synced with your partner',
          ),
        const SizedBox(height: 12),
        if (tracks.length < maxPlaylistTracks)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: FilledButton.tonalIcon(
              icon: const Icon(Icons.add),
              label: const LocalizedText('Add a track'),
              onPressed: _working
                  ? null
                  : () => page(context, _TrackForm(playlist: item)),
            ),
          ),
        if (tracks.isEmpty)
          const Empty(
            'Start with one song',
            'Add a song title, the artist and a memory you want to keep.',
            Icons.music_note_outlined,
            localize: true,
          ),
        for (final (position, track) in tracks.indexed)
          _TrackTile(
            key: ValueKey(track.id),
            track: track,
            enabled: !_working,
            canMoveUp: position > 0,
            canMoveDown: position + 1 < tracks.length,
            edit: () => page(context, _TrackForm(playlist: item, track: track)),
            move: (offset) => _change(() async {
              final ordered = [...tracks]..removeAt(position);
              ordered.insert(position + offset, track);
              await saveTracks(ordered);
            }),
            remove: () => _change(() async {
              if (await confirm(
                context,
                'Remove track?',
                'This track and its note will be removed from this playlist.',
                'Remove',
              )) {
                await saveTracks([...tracks]..removeAt(position));
              }
            }),
          ),
        if (account?.publishable.any((entry) => entry.id == item.id) == true)
          FilledButton.tonalIcon(
            icon: const Icon(Icons.cloud_upload_outlined),
            label: const LocalizedText('Share playlist to cloud'),
            onPressed: _working
                ? null
                : () => _change(() async {
                    if (!await confirm(
                      context,
                      'Share this playlist?',
                      'Your partner will be able to open and edit the playlist, including its track notes.',
                      'Share',
                    )) {
                      return;
                    }
                    if (!identical(account!.plans, ledger)) {
                      throw const FormatException(
                        'Cloud space is unavailable.',
                      );
                    }
                    await account.publish(item.id, item.operation);
                  }),
          ),
        if (cloudRow == null && canTransfer(item))
          OutlinedButton.icon(
            icon: const Icon(Icons.ios_share),
            label: const LocalizedText('Share selected items'),
            onPressed: _working
                ? null
                : () => page(context, TransferView(selection: [item])),
          ),
      ],
    );
  }
}

class _TrackTile extends StatelessWidget {
  const _TrackTile({
    super.key,
    required this.track,
    required this.enabled,
    required this.canMoveUp,
    required this.canMoveDown,
    required this.edit,
    required this.move,
    required this.remove,
  });

  final PlaylistTrack track;
  final bool enabled, canMoveUp, canMoveDown;
  final VoidCallback edit, remove;
  final ValueChanged<int> move;

  @override
  Widget build(BuildContext context) {
    final link = wishLink(track.link);
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Panel(
        padding: const EdgeInsets.fromLTRB(14, 6, 6, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Its own node: next to a selectable note the title and the
            // artist were never read out.
            Semantics(
              container: true,
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.music_note_outlined, color: colors.primary),
                title: Text(track.title),
                subtitle: track.artist.isEmpty ? null : Text(track.artist),
                trailing: PopupMenuButton<String>(
                  enabled: enabled,
                  tooltip: context.miyoriLabel('Track options'),
                  itemBuilder: (_) => [
                    const PopupMenuItem(
                      value: 'edit',
                      child: LocalizedText('Edit track'),
                    ),
                    if (canMoveUp)
                      const PopupMenuItem(
                        value: 'up',
                        child: LocalizedText('Move up'),
                      ),
                    if (canMoveDown)
                      const PopupMenuItem(
                        value: 'down',
                        child: LocalizedText('Move down'),
                      ),
                    const PopupMenuItem(
                      value: 'remove',
                      child: LocalizedText('Remove'),
                    ),
                  ],
                  onSelected: (action) => switch (action) {
                    'edit' => edit(),
                    'up' => move(-1),
                    'down' => move(1),
                    _ => remove(),
                  },
                ),
              ),
            ),
            if (track.notes.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(right: 8, bottom: 6),
                child: SelectableText(track.notes),
              ),
            if (link != null)
              TextButton.icon(
                icon: const Icon(Icons.open_in_new),
                label: const LocalizedText('Open music link'),
                onPressed: () => protect(context, () async {
                  if (!await launchUrl(
                    link,
                    mode: LaunchMode.externalApplication,
                  )) {
                    throw const FormatException(
                      'This link could not be opened.',
                    );
                  }
                }),
              ),
          ],
        ),
      ),
    );
  }
}

class _PlaylistForm extends StatefulWidget {
  const _PlaylistForm({this.item, this.shared = false});
  final Entry? item;
  final bool shared;

  @override
  State<_PlaylistForm> createState() => _PlaylistFormState();
}

class _PlaylistFormState extends State<_PlaylistForm> {
  late final TextEditingController _title = TextEditingController(
    text: widget.item?.title,
  );
  late bool _private = widget.item?.isPrivate ?? true;
  bool _saving = false;

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Frame(
    title: widget.item == null ? 'New playlist' : 'Edit playlist',
    localizeTitle: true,
    children: [
      TextField(
        controller: _title,
        enabled: !_saving,
        autofocus: true,
        maxLength: maxTrackTitle,
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(
          labelText: context.miyoriLabel('Playlist name'),
        ),
      ),
      if (!widget.shared &&
          (widget.item == null ||
              widget.item!.owner == WorldScope.of(context).me))
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: _private,
          onChanged: _saving
              ? null
              : (value) => setState(() => _private = value),
          title: const LocalizedText('Only for me'),
        ),
      FilledButton(
        onPressed: _title.text.trim().isEmpty || _saving ? null : _save,
        child: const LocalizedText('Save'),
      ),
    ],
  );

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    await protect(context, () async {
      final item = widget.item;
      final values = {
        'title': _title.text.trim(),
        'tracks': item?.data['tracks'] ?? [],
      };
      if (!validPlaylist(values)) {
        throw const FormatException('Shorten the playlist name.');
      }
      final result = await WorldScope.of(context).save(
        'playlist',
        values,
        id: item?.id,
        personal: _private,
        expectedOperation: item?.operation,
      );
      if (!mounted) return;
      if (item == null) {
        await Navigator.pushReplacement<void, void>(
          context,
          MaterialPageRoute(builder: (_) => PlaylistDetail(result.id)),
        );
      } else {
        Navigator.pop(context);
      }
    });
    if (mounted) setState(() => _saving = false);
  }
}

class _TrackForm extends StatefulWidget {
  const _TrackForm({required this.playlist, this.track});
  final Entry playlist;
  final PlaylistTrack? track;

  @override
  State<_TrackForm> createState() => _TrackFormState();
}

class _TrackFormState extends State<_TrackForm> {
  late final _title = TextEditingController(text: widget.track?.title);
  late final _artist = TextEditingController(text: widget.track?.artist);
  late final _notes = TextEditingController(text: widget.track?.notes);
  late final _link = TextEditingController(text: widget.track?.link);
  bool _saving = false;

  @override
  void dispose() {
    for (final controller in [_title, _artist, _notes, _link]) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Frame(
    title: widget.track == null ? 'Add a track' : 'Edit track',
    localizeTitle: true,
    children: [
      for (final (controller, label, limit, lines) in [
        (_title, 'Song title', maxTrackTitle, 1),
        (_artist, 'Artist', maxTrackArtist, 1),
        (_notes, 'Notes', maxTrackNotes, 3),
        (_link, 'Music link (optional)', maxTrackLink, 1),
      ])
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: TextField(
            controller: controller,
            enabled: !_saving,
            maxLength: limit,
            maxLines: lines,
            autofocus: controller == _title,
            keyboardType: controller == _link ? TextInputType.url : null,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(labelText: context.miyoriLabel(label)),
          ),
        ),
      FilledButton(
        onPressed: _title.text.trim().isEmpty || _saving ? null : _save,
        child: const LocalizedText('Save'),
      ),
    ],
  );

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    await protect(context, () async {
      final playlist = widget.playlist;
      final previous = widget.track;
      final address = _link.text.trim();
      final link = wishLink(address);
      if (address.isNotEmpty && link == null) {
        throw const FormatException('Enter a valid HTTPS link.');
      }
      final track = PlaylistTrack(
        id: previous?.id ?? uuid.v4(),
        title: _title.text.trim(),
        artist: _artist.text.trim(),
        notes: _notes.text.trim(),
        link: link?.toString() ?? '',
      );
      final tracks = [
        for (final current in _tracks(playlist))
          if (current.id == track.id) track else current,
        if (previous == null) track,
      ];
      final changed = {
        'title': playlist.title,
        'tracks': tracks.map((track) => track.encode()).toList(),
      };
      if (!validPlaylist(changed)) {
        throw const FormatException(
          'The playlist is full. Remove a track or shorten its notes.',
        );
      }
      await WorldScope.of(context).save(
        'playlist',
        changed,
        id: playlist.id,
        merge: true,
        expectedOperation: playlist.operation,
      );
      if (!mounted) return;
      if (previous == null) flyHearts(context);
      Navigator.pop(context);
    });
    if (mounted) setState(() => _saving = false);
  }
}
