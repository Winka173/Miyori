import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../core/cloud_account.dart';
import '../core/cloud_avatar.dart' show avatarOf;
import '../core/cloud_media.dart';
import '../core/cloud_memories.dart';
import '../core/domain.dart';
import '../core/voice.dart' show voiceWaveform;
import 'cloud_space.dart' show CloudScope;
import 'design.dart';
import 'forms.dart';
import 'strings.dart';
import 'voice.dart' show VoiceNotePlayer;

const _reactionArt = {
  'heart': ('❤️', 'Heart'),
  'hug': ('🤗', 'Hug'),
  'laugh': ('😂', 'Laugh'),
  'wow': ('😮', 'Wow'),
  'tears': ('🥲', 'Happy tears'),
  'sparkle': ('✨', 'Sparkle'),
};

/// Resolves the shared-memory hub of the signed-in, paired account.
class _Hub extends StatefulWidget {
  const _Hub({required this.builder});
  final Widget Function(BuildContext, CloudAccount, CloudMemoryHub) builder;
  @override
  State<_Hub> createState() => _HubState();
}

class _HubState extends State<_Hub> {
  bool _preparing = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_preparing || CloudScope.maybeOf(context) == null) return;
    _preparing = true;
    unawaited(
      CloudMemoryHub.prepare().then((_) {
        if (mounted) setState(() {});
      }, onError: (Object _) {}),
    );
  }

  @override
  Widget build(BuildContext context) {
    final account = CloudScope.maybeOf(context);
    final hub = account == null ? null : CloudMemoryHub.of(account);
    if (account == null || hub == null || !account.paired) {
      return const SizedBox.shrink();
    }
    return ListenableBuilder(
      listenable: Listenable.merge([hub.media, hub.memories]),
      builder: (context, _) => hub.media.available
          ? widget.builder(context, account, hub)
          : const SizedBox.shrink(),
    );
  }
}

const shareMemoryTitle = 'Share this memory?';
const shareMemoryBody =
    'The caption, story, date, place, tags and attachments upload to your couple cloud space. Photos are resized and their location data is removed. Your partner can see it until one of you removes it or you unpair.';

/// Cloud section of a memory: share to the couple space, upload progress,
/// cloud media, reactions and comments. Private memories never upload.
class SharedMemoryPanel extends StatelessWidget {
  const SharedMemoryPanel(this.item, {super.key, this.showMedia = true});
  final Entry item;

  /// Whether to show cloud attachments (false when the local originals of
  /// this memory are on the device and already displayed).
  final bool showMedia;

  @override
  Widget build(BuildContext context) => _Hub(
    builder: (context, account, hub) {
      final world = WorldScope.of(context);
      final shared = account.plans?.row(item.id) != null;
      if (item.isPrivate) {
        return const Padding(
          padding: EdgeInsets.symmetric(vertical: 8),
          child: LocalizedText('Private memories stay on this device.'),
        );
      }
      if (shared) {
        final assets = List<String>.from(item.data['assets'] as List? ?? []);
        final print = item.data['boothPrint'] as String?;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 10,
          children: [
            const Ribbon('In our cloud space', tone: CandyTone.sky),
            const LocalizedText(
              'Shared memories are protected by server access control, not end-to-end encryption.',
            ),
            if (showMedia && print != null) _BoothPrint(hub.media, print),
            if (showMedia && assets.isNotEmpty)
              CloudMediaStrip(
                hub.media,
                assets,
                speaker: avatarOf(world, partner: item.owner != world.me),
                waveform: voiceWaveform(item.data),
              ),
            MemoryFeedbackStrip(hub.memories, item.id),
          ],
        );
      }
      if (item.owner != world.me || item.data['sealed'] == true) {
        return const SizedBox.shrink();
      }
      final pending = hub.memories.pending(item.id);
      if (pending != null) return _PublishProgress(hub, pending);
      return Panel(
        tone: CandyTone.sky,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 8,
          children: [
            const LocalizedText(
              'Share this memory to your couple cloud space so your partner can see, react and comment.',
            ),
            const LocalizedText(
              'Shared memories are protected by server access control, not end-to-end encryption.',
            ),
            if (hub.media.quota?.full == true)
              const LocalizedText(
                'Your couple cloud storage is full. New uploads are paused.',
              ),
            CandyButton(
              icon: const Icon(Icons.cloud_upload_outlined),
              label: const LocalizedText('Share to cloud space'),
              onPressed: () => protect(context, () async {
                if (!await confirm(
                  context,
                  shareMemoryTitle,
                  shareMemoryBody,
                  'Share',
                )) {
                  return;
                }
                await hub.memories.publish(item, me: world.me);
              }),
            ),
          ],
        ),
      );
    },
  );
}

class _PublishProgress extends StatelessWidget {
  const _PublishProgress(this.hub, this.pending);
  final CloudMemoryHub hub;
  final PendingPublish pending;

  @override
  Widget build(BuildContext context) {
    final jobs = [for (final id in pending.jobs) ?hub.media.job(id)];
    final done = jobs.where((job) => job.done).length;
    final active = jobs
        .map((job) => hub.media.progress(job.id))
        .whereType<double>()
        .firstOrNull;
    final problem =
        pending.problem ??
        jobs.map((job) => job.problem).whereType<String>().firstOrNull;
    return Panel(
      tone: CandyTone.sky,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          const LocalizedText('Uploading attachments'),
          LinearProgressIndicator(
            value: jobs.isEmpty ? null : (done + (active ?? 0)) / jobs.length,
          ),
          Text('$done / ${jobs.length}'),
          if (problem != null) LocalizedText(problem),
          Wrap(
            spacing: 8,
            children: [
              if (jobs.any((job) => job.problem != null && !job.done))
                TextButton(
                  onPressed: () => protect(context, () async {
                    for (final job in jobs) {
                      await hub.media.retry(job.id);
                    }
                  }),
                  child: const LocalizedText('Retry'),
                ),
              TextButton(
                onPressed: () => protect(
                  context,
                  () => hub.memories.abandon(pending.memory),
                ),
                child: const LocalizedText('Cancel upload'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _BoothPrint extends StatefulWidget {
  const _BoothPrint(this.media, this.print);
  final CloudMedia media;
  final String print;
  @override
  State<_BoothPrint> createState() => _BoothPrintState();
}

class _BoothPrintState extends State<_BoothPrint> {
  late final Future<Uint8List> _bytes = widget.media.boothPrint(widget.print);

  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List>(
    future: _bytes,
    builder: (context, snapshot) => ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: AspectRatio(
        aspectRatio: 1.15,
        child: snapshot.hasData
            ? Image.memory(
                snapshot.data!,
                fit: BoxFit.contain,
                semanticLabel: context.miyoriLabel('Photobooth print'),
              )
            : snapshot.hasError
            ? const Center(
                child: LocalizedText('This print is no longer shared.'),
              )
            : const Skeleton(height: double.infinity, radius: 0),
      ),
    ),
  );
}

/// Finalized cloud attachments of a shared memory, read through short-lived
/// signed URLs.
class CloudMediaStrip extends StatefulWidget {
  const CloudMediaStrip(
    this.media,
    this.assets, {
    super.key,
    this.speaker,
    this.waveform = const [],
  });
  final CloudMedia media;
  final List<String> assets;

  /// Whoever made the memory: their chibi lip-syncs to a voice note.
  final Json? speaker;

  /// The voice note's stored loudness bars, when the memory has them.
  final List<int> waveform;
  @override
  State<CloudMediaStrip> createState() => _CloudMediaStripState();
}

class _CloudMediaStripState extends State<CloudMediaStrip> {
  late Future<List<CloudMediaInfo>> _items = widget.media.info(widget.assets);

  @override
  void didUpdateWidget(CloudMediaStrip old) {
    super.didUpdateWidget(old);
    if (old.assets.join() != widget.assets.join()) {
      _items = widget.media.info(widget.assets);
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<CloudMediaInfo>>(
    future: _items,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return const LocalizedText('Shared attachments could not be loaded.');
      }
      final items = snapshot.data;
      if (items == null) return const SkeletonList(rows: 2, avatar: false);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (items.length < widget.assets.length)
            const LocalizedText('Some attachments are no longer shared.'),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final item in items)
                _MediaTileCloud(
                  widget.media,
                  item,
                  speaker: widget.speaker,
                  waveform: widget.waveform,
                ),
            ],
          ),
        ],
      );
    },
  );
}

class _MediaTileCloud extends StatefulWidget {
  const _MediaTileCloud(
    this.media,
    this.item, {
    this.speaker,
    this.waveform = const [],
  });
  final CloudMedia media;
  final CloudMediaInfo item;
  final Json? speaker;
  final List<int> waveform;
  @override
  State<_MediaTileCloud> createState() => _MediaTileCloudState();
}

class _MediaTileCloudState extends State<_MediaTileCloud> {
  late final Future<Uint8List>? _thumb = widget.item.hasThumb
      ? widget.media.thumbnail(widget.item)
      : null;

  Future<void> _open() => protect(context, () async {
    final file = await widget.media.original(widget.item);
    if (!mounted) return;
    final label = context.miyoriLabel(switch (widget.item.kind) {
      CloudMediaKind.image => 'Shared photo',
      CloudMediaKind.audio => 'Shared voice note',
      CloudMediaKind.video => 'Shared video',
    });
    await page(
      context,
      Scaffold(
        appBar: AppBar(title: Text(label)),
        body: SafeArea(
          child: _MediaViewer(
            widget.item,
            file,
            speaker: widget.speaker,
            waveform: widget.waveform,
          ),
        ),
      ),
    );
  });

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final icon = switch (item.kind) {
      CloudMediaKind.image => Icons.photo_outlined,
      CloudMediaKind.audio => Icons.mic_none,
      CloudMediaKind.video => Icons.play_circle_outline,
    };
    final seconds = ((item.durationMs ?? 0) / 1000).round();
    return Semantics(
      button: true,
      label: context.miyoriLabel(switch (item.kind) {
        CloudMediaKind.image => 'Open shared photo',
        CloudMediaKind.audio => 'Play shared voice note',
        CloudMediaKind.video => 'Play shared video',
      }),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: _open,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: SizedBox.square(
            dimension: 96,
            child: Stack(
              fit: StackFit.expand,
              children: [
                ColoredBox(
                  color: Theme.of(context).colorScheme.primaryContainer,
                ),
                if (_thumb != null)
                  FutureBuilder<Uint8List>(
                    future: _thumb,
                    builder: (context, snapshot) => snapshot.hasData
                        ? Image.memory(
                            snapshot.data!,
                            fit: BoxFit.cover,
                            excludeFromSemantics: true,
                          )
                        : const SizedBox.shrink(),
                  ),
                if (item.kind != CloudMediaKind.image)
                  Center(
                    child: CircleAvatar(
                      backgroundColor: Theme.of(context).colorScheme.surface,
                      child: Icon(icon),
                    ),
                  ),
                if (seconds > 0)
                  Positioned(
                    right: 6,
                    bottom: 6,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.surface,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Text(
                          '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}',
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MediaViewer extends StatelessWidget {
  const _MediaViewer(
    this.item,
    this.file, {
    this.speaker,
    this.waveform = const [],
  });
  final CloudMediaInfo item;
  final File file;
  final Json? speaker;
  final List<int> waveform;

  @override
  Widget build(BuildContext context) => switch (item.kind) {
    CloudMediaKind.image => InteractiveViewer(
      maxScale: 5,
      child: Center(child: Image.file(file, fit: BoxFit.contain)),
    ),
    CloudMediaKind.video => VideoView(file),
    CloudMediaKind.audio => Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: VoiceNotePlayer(
          file: file,
          duration: Duration(milliseconds: item.durationMs ?? 0),
          waveform: waveform.isEmpty ? List.filled(32, 50) : waveform,
          speaker: speaker,
        ),
      ),
    ),
  };
}

/// Reactions and comments on a shared memory. Either partner reads; each
/// person edits or deletes only their own comment.
class MemoryFeedbackStrip extends StatefulWidget {
  const MemoryFeedbackStrip(this.memories, this.memory, {super.key});
  final CloudMemories memories;
  final String memory;
  @override
  State<MemoryFeedbackStrip> createState() => _MemoryFeedbackStripState();
}

class _MemoryFeedbackStripState extends State<MemoryFeedbackStrip> {
  final _text = TextEditingController();
  late Future<MemoryFeedback> _feedback;
  int _seen = -1;
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload({bool fresh = false}) {
    _seen = widget.memories.changes;
    _feedback = widget.memories.feedback(widget.memory, fresh: fresh);
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (_sending) return;
    setState(() => _sending = true);
    await protect(context, () async {
      await widget.memories.comment(widget.memory, _text.text);
      _text.clear();
    });
    if (mounted) setState(() => _sending = false);
  }

  Future<void> _edit(MemoryComment comment) async {
    final text = await askText(
      context,
      'Edit comment',
      'Comment',
      initial: comment.body,
    );
    if (text == null || !mounted) return;
    await protect(
      context,
      () => widget.memories.editComment(widget.memory, comment.id, text),
    );
  }

  Future<void> _delete(MemoryComment comment) async {
    if (!await confirm(
          context,
          'Delete this comment?',
          'Your partner will no longer see it.',
          'Delete',
        ) ||
        !mounted) {
      return;
    }
    await protect(
      context,
      () => widget.memories.deleteComment(widget.memory, comment.id),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_seen != widget.memories.changes) _reload();
    final world = WorldScope.of(context);
    final local = MaterialLocalizations.of(context);
    return FutureBuilder<MemoryFeedback>(
      future: _feedback,
      builder: (context, snapshot) {
        final feedback = snapshot.data;
        return Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 8,
            children: [
              Row(
                children: [
                  Expanded(
                    child: LocalizedText(
                      'Reactions and comments',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  IconButton(
                    tooltip: context.miyoriLabel('Refresh comments'),
                    onPressed: () => setState(() => _reload(fresh: true)),
                    icon: const Icon(Icons.refresh),
                  ),
                ],
              ),
              if (snapshot.hasError)
                const LocalizedText('Comments could not be loaded.'),
              if (feedback == null && !snapshot.hasError)
                const SkeletonList(rows: 2),
              if (feedback != null) ...[
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final code in memoryReactions)
                      ChoiceChip(
                        label: Text(_reactionArt[code]!.$1),
                        tooltip: context.miyoriLabel(_reactionArt[code]!.$2),
                        selected: feedback.mine == code,
                        onSelected: (selected) => protect(
                          context,
                          () => widget.memories.react(
                            widget.memory,
                            selected ? code : null,
                          ),
                        ),
                      ),
                  ],
                ),
                if (feedback.partner case final code?)
                  Text('${world.partnerName}: ${_reactionArt[code]?.$1 ?? ''}'),
                if (feedback.comments.isEmpty)
                  const LocalizedText('No comments yet.'),
                for (final comment in feedback.comments)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(comment.body),
                    subtitle: Text(
                      '${comment.mine ? world.myName : world.partnerName} · '
                      '${local.formatShortDate(comment.created.toLocal())}'
                      '${comment.edited == null ? '' : ' · ${context.miyoriLabel('Edited')}'}',
                    ),
                    trailing: comment.mine
                        ? PopupMenuButton<String>(
                            tooltip: context.miyoriLabel('Comment options'),
                            onSelected: (action) => action == 'edit'
                                ? _edit(comment)
                                : _delete(comment),
                            itemBuilder: (context) => [
                              PopupMenuItem(
                                value: 'edit',
                                child: Text(context.miyoriLabel('Edit')),
                              ),
                              PopupMenuItem(
                                value: 'delete',
                                child: Text(context.miyoriLabel('Delete')),
                              ),
                            ],
                          )
                        : null,
                  ),
                TextField(
                  controller: _text,
                  maxLength: memoryCommentLimit,
                  minLines: 1,
                  maxLines: 4,
                  enabled: !_sending,
                  decoration: InputDecoration(
                    labelText: context.miyoriLabel('Add a comment'),
                    suffixIcon: IconButton(
                      tooltip: context.miyoriLabel('Send comment'),
                      onPressed: _sending ? null : _send,
                      icon: const Icon(Icons.send_outlined),
                    ),
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

/// Cover thumbnail for a shared memory whose originals are not on this
/// device (for example a memory the partner shared).
class CloudMemoryCover extends StatelessWidget {
  const CloudMemoryCover(this.item, {super.key});
  final Entry item;

  @override
  Widget build(BuildContext context) {
    final assets = List<String>.from(item.data['assets'] as List? ?? []);
    final print = item.data['boothPrint'] as String?;
    final fallback = ColoredBox(
      color: Theme.of(context).colorScheme.primaryContainer,
      child: const Center(child: Icon(Icons.cloud_outlined)),
    );
    if (assets.isEmpty && print == null) return fallback;
    return _Hub(
      builder: (context, account, hub) => FutureBuilder<Uint8List?>(
        future: _covers.putIfAbsent(
          '${hub.media.room}/${item.id}/${item.operation}',
          () {
            while (_covers.length >= 60) {
              _covers.remove(_covers.keys.first);
            }
            return _cover(hub.media, assets, print);
          },
        ),
        builder: (context, snapshot) => snapshot.data == null
            ? fallback
            : Image.memory(
                snapshot.data!,
                fit: BoxFit.cover,
                cacheWidth: 480,
                excludeFromSemantics: true,
              ),
      ),
    );
  }

  static final _covers = <String, Future<Uint8List?>>{};

  static Future<Uint8List?> _cover(
    CloudMedia media,
    List<String> assets,
    String? print,
  ) async {
    try {
      if (print != null) {
        return await cloudMediaThumbnail(await media.boothPrint(print));
      }
      final items = await media.info(assets);
      final first = items.where((item) => item.hasThumb).firstOrNull;
      return first == null ? null : await media.thumbnail(first);
    } catch (_) {
      return null;
    }
  }
}
