import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import '../core/cloud_booth.dart';
import '../core/cloud_memories.dart';
import '../core/cloud_photos.dart';
import '../core/composition.dart';
import '../core/destination.dart';
import '../core/domain.dart';
import 'booth.dart' show CameraFrame, PartnerSide, savePrintToGallery;
import 'cloud_space.dart' show CloudScope;
import 'design.dart';
import 'moments.dart';
import 'forms.dart';
import 'memory_library.dart' show MemoryDetail;
import 'photo_picker.dart';
import 'print_editor.dart';
import 'strings.dart';

Future<int?> pickCloudBoothTemplate(BuildContext context) => showDialog<int>(
  context: context,
  builder: (context) => SimpleDialog(
    title: const LocalizedText('Choose a shared print template'),
    children: [
      for (var index = 0; index < cloudBoothTemplateCount; index++)
        SimpleDialogOption(
          onPressed: () => Navigator.pop(context, index),
          child: Row(
            children: [
              Icon(
                Icons.photo_outlined,
                color: templates[index].ink,
                shadows: [Shadow(color: templates[index].paper, blurRadius: 6)],
              ),
              const SizedBox(width: 12),
              Expanded(child: LocalizedText(templates[index].name)),
            ],
          ),
        ),
    ],
  ),
);

/// The message a host resends to invite their partner to a shared shoot.
String cloudBoothInviteText(BuildContext context, String session) =>
    '${context.miyoriLabel('Join our Miyori Photobooth shoot:')} '
    '${AppDestination(Destination.cloudBooth, target: session).link}';

String _stage(CloudBoothSession session) => switch (session.state) {
  CloudBoothState.invited =>
    session.host ? 'Waiting for your partner' : 'Invited to a shoot',
  CloudBoothState.shooting => 'Taking photos',
  CloudBoothState.review => 'Review the print',
  CloudBoothState.completed => 'Print ready',
  CloudBoothState.cancelled => 'Session cancelled',
  CloudBoothState.expired => 'Session expired',
};

class CloudBoothList extends StatelessWidget {
  const CloudBoothList({super.key});

  @override
  Widget build(BuildContext context) {
    final booth = CloudScope.maybeOf(context)?.booth;
    return booth?.available == true
        ? _BoothList(booth!, key: ValueKey(booth.generation))
        : const Frame(
            title: 'Shared Photobooth sessions',
            localizeTitle: true,
            children: [
              LocalizedText(
                'Connect with your partner to open a shared shoot.',
              ),
            ],
          );
  }
}

class _BoothList extends StatefulWidget {
  const _BoothList(this.booth, {super.key});
  final CloudBooth booth;
  @override
  State<_BoothList> createState() => _BoothListState();
}

class _BoothListState extends State<_BoothList> {
  late final StreamSubscription<void> _hints;
  final _sessions = <CloudBoothSession>[];
  bool _loading = false, _problem = false, _older = false;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    _hints = widget.booth.hints.listen((_) => unawaited(_load()));
    unawaited(_load());
  }

  @override
  void dispose() {
    unawaited(_hints.cancel());
    super.dispose();
  }

  Future<void> _load({bool older = false}) async {
    final marker = ++_request;
    setState(() => _loading = true);
    try {
      final items = await widget.booth.list(
        older ? _sessions.lastOrNull : null,
      );
      if (!mounted || marker != _request) return;
      setState(() {
        if (!older) _sessions.clear();
        _sessions.addAll(items);
        _older = items.length == 24;
        _problem = false;
      });
    } catch (_) {
      if (mounted && marker == _request) setState(() => _problem = true);
    } finally {
      if (mounted && marker == _request) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => Frame(
    title: 'Shared Photobooth sessions',
    localizeTitle: true,
    actions: [
      IconButton(
        tooltip: context.miyoriLabel('Refresh'),
        onPressed: _loading ? null : _load,
        icon: const Icon(Icons.refresh),
      ),
    ],
    children: [
      if (_loading) const LinearProgressIndicator(),
      if (_problem)
        const LocalizedText('Photobooth sessions could not be refreshed.'),
      if (!_loading && !_problem && _sessions.isEmpty)
        const Empty(
          'Your shoots will appear here',
          'Invite your partner from Photobooth to start a shoot.',
          Icons.camera_alt_outlined,
          localize: true,
          art: 'nopartner',
        ),
      for (final session in _sessions)
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(
            session.state == CloudBoothState.completed
                ? Icons.photo_outlined
                : Icons.camera_alt_outlined,
          ),
          title: LocalizedText(session.mode),
          subtitle: Text(
            '${context.miyoriLabel(_stage(session))}\n${displayDate(context, dayKey(session.created.toLocal()))}',
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => page(context, CloudBoothPage(widget.booth, session.id)),
        ),
      if (_older)
        TextButton(
          onPressed: _loading ? null : () => _load(older: true),
          child: const LocalizedText('Show earlier sessions'),
        ),
    ],
  );
}

class CloudBoothLinkPage extends StatelessWidget {
  const CloudBoothLinkPage(this.id, {super.key});
  final String id;

  @override
  Widget build(BuildContext context) {
    final booth = CloudScope.maybeOf(context)?.booth;
    return booth?.available == true
        ? CloudBoothPage(booth!, id, key: ValueKey(booth.generation))
        : const Frame(
            title: 'Photobooth',
            localizeTitle: true,
            children: [
              LocalizedText(
                'Connect with your partner to open a shared shoot.',
              ),
            ],
          );
  }
}

class CloudBoothPage extends StatefulWidget {
  const CloudBoothPage(this.booth, this.id, {super.key});
  final CloudBooth booth;
  final String id;
  @override
  State<CloudBoothPage> createState() => _CloudBoothPageState();
}

class _CloudBoothPageState extends State<CloudBoothPage> {
  final _images = <String, Future<Uint8List>>{};
  late final StreamSubscription<void> _hints;
  late final int _generation;
  CloudBoothSession? _session;
  Timer? _expiry;
  int _request = 0;
  bool _busy = false, _loading = false, _problem = false;

  CloudBooth get _booth => widget.booth;
  bool get _sameSession =>
      mounted && _booth.available && _booth.generation == _generation;

  @override
  void initState() {
    super.initState();
    _generation = _booth.generation;
    _hints = _booth.hints.listen((_) => unawaited(_load()));
    unawaited(_load());
  }

  @override
  void dispose() {
    _expiry?.cancel();
    unawaited(_hints.cancel());
    super.dispose();
  }

  Future<void> _load() async {
    if (!_sameSession) return;
    final request = ++_request;
    setState(() => _loading = true);
    try {
      final session = await _booth.read(widget.id);
      if (!_sameSession || request != _request) return;
      final kept = session.assets.map((asset) => asset.id).toSet();
      _images.removeWhere((key, _) => !kept.contains(key));
      _expiry?.cancel();
      if (!session.terminal) {
        final remaining = session.expires.difference(DateTime.now());
        if (!remaining.isNegative) {
          _expiry = Timer(remaining, () => unawaited(_load()));
        }
      }
      setState(() {
        _session = session;
        _problem = false;
      });
    } catch (_) {
      if (_sameSession && request == _request) {
        _images.clear();
        setState(() {
          _session = null;
          _problem = true;
        });
      }
    } finally {
      if (mounted && request == _request) setState(() => _loading = false);
    }
  }

  Future<void> _run(Future<void> Function() task) async {
    if (!_sameSession || _busy) return;
    setState(() => _busy = true);
    await protect(context, task);
    if (mounted) setState(() => _busy = false);
  }

  Future<Uint8List> _image(CloudBoothAsset asset) =>
      _images.putIfAbsent(asset.id, () => _booth.download(asset));

  String _pose(CloudBoothSession session, int slot) {
    if (session.instruction.isNotEmpty) return session.instruction;
    final poses = boothModes[session.mode] ?? boothModes['Free Style']!;
    return context.miyoriLabel(poses[slot % poses.length]);
  }

  Future<void> _capture(
    CloudBoothSession session,
    int slot, {
    required bool camera,
  }) async {
    final root = await getTemporaryDirectory();
    final temp = await root.createTemp('miyori-shoot-');
    File? capture;
    try {
      String? path;
      if (camera) {
        File? reference;
        final asset = session.host ? null : session.frame(slot, fromHost: true);
        if (asset != null) {
          reference = await File('${temp.path}/pose.jpg')
              .writeAsBytes(await _image(asset));
        }
        if (!mounted || !_sameSession) return;
        path = await page<String>(
          context,
          CameraFrame(
            instruction: _pose(session, slot),
            reference: reference,
            mirror: session.mode == 'Mirror Pose',
            partnerSide: session.host ? PartnerSide.right : PartnerSide.left,
            returnTemporary: true,
          ),
        );
        if (path != null) capture = File(path);
      } else {
        path = (await photoPicker().pickImage(
          source: ImageSource.gallery,
          requestFullMetadata: false,
        ))?.path;
      }
      if (path == null || !_sameSession) return;
      final photo = await prepareCloudPhoto(path);
      if (!_sameSession) return;
      if (mounted && capture != null) photoMoment(context, File(path));
      await _booth.enqueue(session, slot, photo);
    } finally {
      if (capture != null && await capture.exists()) await capture.delete();
      await temp.delete(recursive: true);
    }
  }

  Future<void> _studio(CloudBoothSession session) async {
    final root = await getTemporaryDirectory();
    final temporary = await root.createTemp('miyori-cloud-print-');
    try {
      final first = <String>[];
      final second = <String>[];
      final sources = <String, File>{};
      for (final host in [true, false]) {
        for (var slot = 0; slot < session.frames ~/ 2; slot++) {
          final asset = session.frame(slot, fromHost: host);
          if (asset == null) {
            throw const FormatException(
              'Add every frame before sending your set.',
            );
          }
          final name = '${asset.id}.jpg';
          sources[name] = await File('${temporary.path}/$name')
              .writeAsBytes(await _image(asset));
          (host ? first : second).add(name);
        }
      }
      if (!mounted || !_sameSession) return;
      final item = Entry(
        id: session.id,
        kind: 'booth',
        owner: WorldScope.of(context).me,
        operation: [...first, ...second].join('/'),
        updated: session.created,
        data: {
          'first': first,
          'second': second,
          'printRecipe': {'template': templates[session.template].name},
        },
      );
      await page(
        context,
        ListenableBuilder(
          listenable: _booth,
          builder: (context, _) => _sameSession
              ? PrintEditor(
                  item,
                  sourceFiles: sources,
                  onPublish: (file) async {
                    if (!_sameSession) {
                      throw const FormatException(
                        'This Photobooth session is unavailable.',
                      );
                    }
                    final bytes = await prepareCloudPhoto(
                      file.path,
                      print: true,
                    );
                    if (!_sameSession) {
                      throw const FormatException(
                        'This Photobooth session is unavailable.',
                      );
                    }
                    await _booth.enqueue(session, -1, bytes);
                  },
                )
              : const Frame(
                  title: 'Print studio',
                  localizeTitle: true,
                  children: [
                    LocalizedText('This Photobooth session is unavailable.'),
                  ],
                ),
        ),
      );
    } finally {
      await temporary.delete(recursive: true);
    }
  }

  Future<void> _openOrSaveMemory(
    CloudBoothSession session,
    CloudBoothAsset asset,
  ) async {
    final world = WorldScope.of(context);
    final id = world.singleton('cloud-booth-memory', session.id);
    var entry = world.entry(id);
    if (entry == null) {
      final root = await getTemporaryDirectory();
      final temporary = await root.createTemp('miyori-memory-print-');
      try {
        final image = await File('${temporary.path}/print.jpg')
            .writeAsBytes(await _booth.download(asset));
        if (!_sameSession) return;
        final media = await world.vault.importFile(image.path);
        var kept = false;
        try {
          if (!_sameSession) return;
          entry = await world.save(
            'memory',
            {
              'title': session.mode,
              'date': dayKey((session.finished ?? session.created).toLocal()),
              'category': 'Photobooth',
              'booth': session.id,
              'media': [media],
            },
            id: id,
            personal: true,
            createOnly: true,
          );
          kept = entry.media.contains(media);
        } finally {
          if (!kept) {
            final file = world.vault.file(media);
            if (await file.exists()) await file.delete();
          }
        }
      } finally {
        await temporary.delete(recursive: true);
      }
    }
    if (!mounted || !_sameSession) return;
    if (entry.deleted) {
      note(context, 'This print was already saved to Memories.');
    } else {
      await page(context, MemoryDetail(id));
    }
  }

  /// Writes the shared print to a temporary file for [use], then removes it.
  Future<void> _withPrintFile(
    CloudBoothAsset print,
    Future<void> Function(String path) use,
  ) async {
    final bytes = await _booth.download(print);
    final root = await getTemporaryDirectory();
    final directory = await root.createTemp('miyori-share-print-');
    try {
      final file = await File('${directory.path}/miyori-photobooth.jpg')
          .writeAsBytes(bytes);
      if (mounted && _sameSession) await use(file.path);
    } finally {
      await directory.delete(recursive: true);
    }
  }

  Future<void> _confirm(
    CloudBoothSession session,
    String action,
    String title,
    String body,
    String label,
  ) async {
    if (await confirm(context, title, body, label) && _sameSession) {
      await _run(() => _booth.act(session, action));
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _booth,
    builder: (context, _) {
      final session = _sameSession ? _session : null;
      return Frame(
        title: 'Photobooth',
        localizeTitle: true,
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: context.miyoriLabel('Refresh'),
            onPressed: _sameSession && !_loading ? _load : null,
          ),
        ],
        children: [
          if (_loading || _busy) const LinearProgressIndicator(),
          if (!_sameSession)
            const LocalizedText('This Photobooth session is unavailable.')
          else if (_problem)
            const LocalizedText(
              'This Photobooth session could not be refreshed.',
            )
          else if (session != null && !session.supported)
            const LocalizedText(
              'Update Miyori to open this Photobooth template.',
            )
          else if (session != null)
            ..._sessionContent(context, session),
        ],
      );
    },
  );

  List<Widget> _sessionContent(
    BuildContext context,
    CloudBoothSession session,
  ) {
    final pending = _booth.queueFor(session.id).toList();
    final print = session.assets
        .where((asset) => asset.id == session.printId)
        .firstOrNull;
    final canShoot = session.host || session.hostReady;
    final world = WorldScope.of(context);
    final saved = world.entry(
      world.singleton('cloud-booth-memory', session.id),
    );
    final showFrames =
        session.state == CloudBoothState.shooting ||
        session.state == CloudBoothState.review;
    return [
      Scene(
        height: 155,
        artwork: SceneArtwork.photobooth,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            LocalizedText(
              session.mode,
              style: Theme.of(context).textTheme.headlineLarge
                  ?.copyWith(color: paper),
            ),
            LocalizedText(
              _stage(session),
              style: const TextStyle(color: paper),
            ),
          ],
        ),
      ),
      const SizedBox(height: 12),
      if (session.shootAt case final time?)
        Text(
          '${context.miyoriLabel('Shoot time')} · ${displayLocalMoment(context, time)}',
        ),
      if (session.state == CloudBoothState.invited && !session.host)
        FilledButton.icon(
          icon: const Icon(Icons.camera_alt_outlined),
          label: const LocalizedText('Join this session'),
          onPressed: _busy
              ? null
              : () => _run(() => _booth.act(session, 'join')),
        ),
      if (session.state == CloudBoothState.invited && session.host)
        const LocalizedText(
          'Your partner can join from Activity or Shared Photobooth sessions.',
        ),
      if (session.state == CloudBoothState.invited && session.host)
        // There is no "notify again" RPC: the creator resends the session
        // link, which opens this shoot for the paired partner only.
        OutlinedButton.icon(
          icon: const Icon(Icons.send_outlined),
          label: const LocalizedText('Resend invite'),
          onPressed: _busy
              ? null
              : () => protect(
                  context,
                  () => shareText(
                    context,
                    cloudBoothInviteText(context, session.id),
                  ),
                ),
        ),
      if (showFrames) ...[
        if (!canShoot)
          const LocalizedText(
            'Your partner is getting the pose references ready.',
          ),
        for (final item in pending)
          ListTile(
            leading: _booth.uploading(item)
                ? const Skeleton.circle(24)
                : const Icon(Icons.cloud_upload_outlined),
            title: LocalizedText(
              item.slot == -1 ? 'Print upload' : 'Frame upload',
            ),
            subtitle: LocalizedText(item.problem ?? 'Queued for upload'),
            trailing: _booth.uploading(item)
                ? null
                : PopupMenuButton<bool>(
                    itemBuilder: (_) => [
                      if (item.problem != null &&
                          item.retryAt == null &&
                          !item.invalidPhoto)
                        const PopupMenuItem(
                          value: true,
                          child: LocalizedText('Try again'),
                        ),
                      const PopupMenuItem(
                        value: false,
                        child: LocalizedText('Remove queued upload'),
                      ),
                    ],
                    onSelected: (retry) => _run(() async {
                      if (retry) {
                        if (await confirm(
                              context,
                              'Send this photo again?',
                              'Miyori will use this photo with the latest version of the shoot.',
                              'Try again',
                            ) &&
                            _sameSession) {
                          await _booth.retry(
                            item,
                            await _booth.read(session.id),
                          );
                        }
                      } else {
                        await _booth.discard(item);
                      }
                    }),
                  ),
          ),
        if (print != null) ...[
          const Section('Proof for approval', localize: true),
          _preview(print, print: true),
          LocalizedText(
            session.approved
                ? 'You approved this print'
                : 'Check the print before approving',
          ),
          if (session.otherApproved)
            const LocalizedText('Your partner approved this print'),
          FilledButton.icon(
            icon: const Icon(Icons.check_circle_outline),
            label: const LocalizedText('Approve this print'),
            onPressed: _busy || session.approved
                ? null
                : () => _run(() => _booth.act(session, 'approve')),
          ),
        ],
        if (session.state == CloudBoothState.review && session.host)
          OutlinedButton.icon(
            icon: const Icon(Icons.tune),
            label: const LocalizedText('Open print editor'),
            onPressed: _busy || pending.isNotEmpty
                ? null
                : () => _run(() => _studio(session)),
          ),
        const Section('Your frames', localize: true),
        for (var slot = 0; slot < session.frames ~/ 2; slot++)
          _frame(context, session, slot, canShoot && pending.isEmpty),
        if (canShoot && !session.myReady)
          FilledButton.icon(
            icon: const Icon(Icons.send_outlined),
            label: const LocalizedText('Send my set'),
            onPressed:
                _busy ||
                    pending.isNotEmpty ||
                    session.assets
                            .where((asset) => asset.slot >= 0 && asset.mine)
                            .length <
                        session.frames ~/ 2
                ? null
                : () => _run(() => _booth.act(session, 'submit')),
          ),
        if (session.myReady)
          const LocalizedText('Your frames are ready for your partner.'),
        if (canShoot &&
            session.assets.any((asset) => asset.mine && asset.slot >= 0))
          TextButton(
            onPressed: _busy || pending.isNotEmpty
                ? null
                : () => _confirm(
                    session,
                    'reset_frames',
                    'Retake your whole set?',
                    'Miyori will remove your frames and clear any print approvals.',
                    'Retake my set',
                  ),
            child: const LocalizedText('Retake my set'),
          ),
      ],
      if (session.state == CloudBoothState.completed && print != null) ...[
        _preview(print, print: true),
        FilledButton.icon(
          icon: const Icon(Icons.photo_library_outlined),
          label: LocalizedText(
            saved == null ? 'Keep in Memories' : 'Open saved memory',
          ),
          onPressed: _busy
              ? null
              : () => _run(() => _openOrSaveMemory(session, print)),
        ),
        _SharePrintAsMemory(session),
        OutlinedButton.icon(
          icon: const Icon(Icons.ios_share),
          label: const LocalizedText('Share print'),
          onPressed: _busy
              ? null
              : () => _run(
                  () =>
                      _withPrintFile(print, (path) => shareFile(context, path)),
                ),
        ),
        OutlinedButton.icon(
          icon: const Icon(Icons.download_outlined),
          label: const LocalizedText('Save to gallery'),
          onPressed: _busy
              ? null
              : () => _run(
                  () => _withPrintFile(
                    print,
                    (path) => savePrintToGallery(context, path),
                  ),
                ),
        ),
        if (session.host)
          TextButton(
            onPressed: _busy
                ? null
                : () => _confirm(
                    session,
                    'remove_print',
                    'Remove the shared print?',
                    'Both of you will lose access to this print in Photobooth. Saved copies remain available.',
                    'Remove print',
                  ),
            child: const LocalizedText('Remove print'),
          ),
      ],
      if (!session.terminal)
        TextButton(
          onPressed: _busy
              ? null
              : () => _confirm(
                  session,
                  'cancel',
                  'Cancel the shared shoot?',
                  'Miyori will close this shoot for both of you and remove its uploaded photos.',
                  'Cancel shoot',
                ),
          child: const LocalizedText('Cancel shoot'),
        ),
      if (session.terminal && pending.isNotEmpty)
        TextButton(
          onPressed: _busy
              ? null
              : () => _run(() async {
                  for (final item in pending) {
                    await _booth.discard(item);
                  }
                }),
          child: const LocalizedText('Remove queued uploads'),
        ),
    ];
  }

  Widget _frame(
    BuildContext context,
    CloudBoothSession session,
    int slot,
    bool enabled,
  ) {
    final mine = session.frame(slot, fromHost: session.host);
    final theirs = session.frame(slot, fromHost: !session.host);
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${context.miyoriLabel('Frame')} ${slot + 1}',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          Text(_pose(session, slot)),
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: _tile(mine, 'Your frame')),
              const SizedBox(width: 8),
              Expanded(child: _tile(theirs, 'Partner frame')),
            ],
          ),
          Wrap(
            spacing: 8,
            children: [
              TextButton.icon(
                icon: const Icon(Icons.camera_alt_outlined),
                label: LocalizedText(
                  mine == null ? 'Take photo' : 'Retake photo',
                ),
                onPressed: _busy || !enabled
                    ? null
                    : () => _run(() => _capture(session, slot, camera: true)),
              ),
              TextButton.icon(
                icon: const Icon(Icons.photo_outlined),
                label: const LocalizedText('Choose photo'),
                onPressed: _busy || !enabled
                    ? null
                    : () => _run(() => _capture(session, slot, camera: false)),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _tile(CloudBoothAsset? asset, String label) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      AspectRatio(
        aspectRatio: 1.1,
        child: asset == null
            ? DecoratedBox(
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(Icons.photo_outlined),
              )
            : _preview(asset),
      ),
      const SizedBox(height: 4),
      LocalizedText(label),
    ],
  );

  Widget _preview(CloudBoothAsset asset, {bool print = false}) =>
      FutureBuilder<Uint8List>(
        future: _image(asset),
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return TextButton(
              onPressed: () => setState(() => _images.remove(asset.id)),
              child: const LocalizedText('Try again'),
            );
          }
          final bytes = snapshot.data;
          return bytes == null
              ? Skeleton(height: print ? 220 : double.infinity, radius: 12)
              : ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Image.memory(
                    bytes,
                    fit: print ? BoxFit.contain : BoxFit.cover,
                    cacheWidth: print ? 1100 : 448,
                    semanticLabel: context.miyoriLabel(
                      print
                          ? 'Shared print'
                          : asset.mine
                          ? 'Your frame'
                          : 'Partner frame',
                    ),
                  ),
                );
        },
      );
}

/// Saves the approved print as one shared memory of the couple. The memory
/// references the canonical print instead of copying it, and its record id
/// is the session id, so it exists at most once.
class _SharePrintAsMemory extends StatefulWidget {
  const _SharePrintAsMemory(this.session);
  final CloudBoothSession session;
  @override
  State<_SharePrintAsMemory> createState() => _SharePrintAsMemoryState();
}

class _SharePrintAsMemoryState extends State<_SharePrintAsMemory> {
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    unawaited(
      CloudMemoryHub.prepare().then((_) {
        if (mounted) setState(() {});
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final account = CloudScope.maybeOf(context);
    final hub = account == null ? null : CloudMemoryHub.of(account);
    final print = widget.session.printId;
    if (account == null || hub == null || print == null) {
      return const SizedBox.shrink();
    }
    final shared = account.plans?.row(widget.session.id) != null;
    return OutlinedButton.icon(
      icon: Icon(
        shared ? Icons.cloud_done_outlined : Icons.cloud_upload_outlined,
      ),
      label: LocalizedText(
        shared ? 'Open shared memory' : 'Save as shared memory',
      ),
      onPressed: _busy || !hub.memories.available
          ? null
          : () async {
              if (shared) {
                await page(context, MemoryDetail(widget.session.id));
                return;
              }
              setState(() => _busy = true);
              await protect(context, () async {
                final session = widget.session;
                await hub.memories.publishBoothPrint(
                  session: session.id,
                  print: print,
                  title: session.mode,
                  date: dayKey((session.finished ?? session.created).toLocal()),
                  me: WorldScope.of(context).me,
                );
                if (context.mounted) {
                  note(
                    context,
                    'Saved to your shared Memories. It uses the shared print, so it takes no extra storage.',
                  );
                }
              });
              if (mounted) setState(() => _busy = false);
            },
    );
  }
}
