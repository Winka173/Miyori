import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show Uint8List;
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../core/cloud_account.dart';
import '../core/cloud_photos.dart';
import 'design.dart';
import 'forms.dart';
import 'strings.dart';

/// Shared by a gallery thumbnail and its full photo viewer.
String galleryHeroTag(String photoId) => 'shared-gallery/$photoId';

class CloudPhotoGallery extends StatefulWidget {
  const CloudPhotoGallery(this.account, {super.key});
  final CloudAccount account;

  @override
  State<CloudPhotoGallery> createState() => _CloudPhotoGalleryState();
}

class _CloudPhotoGalleryState extends State<CloudPhotoGallery> {
  CloudPhotos get photos => widget.account.photos;
  bool _choosing = false;

  @override
  void initState() {
    super.initState();
    photos.viewers++;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(widget.account.refresh());
    });
  }

  @override
  void dispose() {
    photos.viewers--;
    super.dispose();
  }

  Future<void> _pick() async {
    if (_choosing) return;
    final couple = photos.coupleId;
    if (couple == null) return;
    setState(() => _choosing = true);
    await protect(context, () async {
      final file = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        requestFullMetadata: false,
      );
      if (file == null || !mounted) return;
      final bytes = await prepareCloudPhoto(file.path);
      if (!mounted || photos.coupleId != couple) return;
      final caption = await showDialog<String>(
        context: context,
        builder: (_) => _ApprovePhoto(bytes),
      );
      if (!mounted || caption == null || photos.coupleId != couple) return;
      await photos.enqueue(bytes, caption);
    });
    if (mounted) setState(() => _choosing = false);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: photos,
    builder: (context, _) {
      final scheme = Theme.of(context).colorScheme;
      final local = MaterialLocalizations.of(context);
      final total = photos.limit;
      final used = photos.used;
      String megabytes(int input) =>
          local.formatDecimal((input / 1000000).ceil());
      return Frame(
        title: 'Shared photos',
        localizeTitle: true,
        actions: [
          IconButton(
            tooltip: context.miyoriLabel('Sync shared photos'),
            onPressed: photos.available ? widget.account.refresh : null,
            icon: const Icon(Icons.refresh_outlined),
          ),
        ],
        children: [
          if (!photos.available)
            const Empty(
              'Shared photos are unavailable',
              'Pair with your partner to open your shared gallery.',
              Icons.cloud_off_outlined,
              localize: true,
              art: 'nopartner',
            )
          else ...[
            Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const LocalizedText(
                    'Only the two of you can open shared photos in Miyori.',
                  ),
                  if (total != null && used != null) ...[
                    const SizedBox(height: 12),
                    Text('${megabytes(used)} / ${megabytes(total)} MB'),
                    const SizedBox(height: 6),
                    LinearProgressIndicator(
                      value: total == 0 ? 1 : (used / total).clamp(0, 1),
                      semanticsLabel: context.miyoriLabel(
                        'Shared storage used',
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  FilledButton.icon(
                    onPressed: _choosing ? null : _pick,
                    icon: const Icon(Icons.add_photo_alternate_outlined),
                    label: LocalizedText(
                      _choosing ? 'Preparing photo…' : 'Choose a photo',
                    ),
                  ),
                ],
              ),
            ),
            if (photos.loading)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  spacing: 8,
                  children: [
                    for (var i = 0; i < 3; i++)
                      const Expanded(
                        child: AspectRatio(
                          aspectRatio: 1,
                          child: Skeleton(height: double.infinity, radius: 14),
                        ),
                      ),
                  ],
                ),
              ),
            if (photos.problem case final problem?)
              Semantics(
                liveRegion: true,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: LocalizedText(
                    problem,
                    style: TextStyle(color: scheme.error),
                  ),
                ),
              ),
            if (photos.queue.isNotEmpty) ...[
              const Section('Your uploads', localize: true),
              for (final upload in photos.queue) _UploadRow(photos, upload),
            ],
            if (photos.gallery.isEmpty &&
                photos.problem == null &&
                !photos.loading)
              const Empty(
                'A gallery for two',
                'The photos you share with each other will appear here.',
                Icons.photo_album_outlined,
                localize: true,
              ),
            for (final photo in photos.gallery)
              Padding(
                key: ValueKey(photo.id),
                padding: const EdgeInsets.only(top: 12),
                child: _PhotoCard(photos, photo),
              ),
            if (photos.hasOlder)
              TextButton(
                onPressed: photos.loading ? null : photos.older,
                child: const LocalizedText('Older photos'),
              ),
          ],
        ],
      );
    },
  );
}

class _ApprovePhoto extends StatefulWidget {
  const _ApprovePhoto(this.bytes);
  final Uint8List bytes;

  @override
  State<_ApprovePhoto> createState() => _ApprovePhotoState();
}

class _ApprovePhotoState extends State<_ApprovePhoto> {
  final _caption = TextEditingController();

  @override
  void dispose() {
    _caption.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const LocalizedText('Share this photo?'),
    content: SizedBox(
      width: 340,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: Image.memory(
                widget.bytes,
                height: 180,
                fit: BoxFit.contain,
                cacheWidth: 560,
              ),
            ),
            const SizedBox(height: 12),
            const LocalizedText(
              'Your partner can save a copy. Photo location and camera metadata are removed before upload.',
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _caption,
              maxLength: 160,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                labelText: context.miyoriLabel('Caption (optional)'),
              ),
            ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const LocalizedText('Cancel'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, _caption.text.trim()),
        child: const LocalizedText('Share photo'),
      ),
    ],
  );
}

class _UploadRow extends StatelessWidget {
  const _UploadRow(this.photos, this.upload);
  final CloudPhotos photos;
  final PhotoUpload upload;

  @override
  Widget build(BuildContext context) {
    final active = photos.activeId == upload.id;
    final blocked = upload.problem != null && upload.retryAt == null;
    final status = active
        ? photos.activeStatus ?? 'Preparing upload…'
        : upload.problem ?? 'Waiting to upload';
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: active
          ? const Skeleton.circle(24)
          : Icon(
              blocked ? Icons.cloud_off_outlined : Icons.cloud_upload_outlined,
            ),
      title: upload.caption.isEmpty
          ? const LocalizedText('Photo')
          : Text(upload.caption),
      subtitle: Semantics(liveRegion: true, child: LocalizedText(status)),
      trailing: PopupMenuButton<String>(
        tooltip: context.miyoriLabel('Upload options'),
        onSelected: (action) => protect(context, () async {
          if (action == 'retry') {
            await photos.retry(upload);
          } else if (await confirm(
            context,
            'Discard this upload?',
            'This clears the queued photo from this device.',
            'Discard upload',
          )) {
            await photos.discard(upload);
          }
        }),
        itemBuilder: (_) => [
          if (!active)
            const PopupMenuItem(value: 'retry', child: LocalizedText('Retry')),
          const PopupMenuItem(
            value: 'discard',
            child: LocalizedText('Discard upload'),
          ),
        ],
      ),
    );
  }
}

class _PhotoCard extends StatefulWidget {
  const _PhotoCard(this.photos, this.photo);
  final CloudPhotos photos;
  final CloudPhoto photo;

  @override
  State<_PhotoCard> createState() => _PhotoCardState();
}

class _PhotoCardState extends State<_PhotoCard> {
  late Future<Uint8List> _preview = widget.photos.image(
    widget.photo,
    thumbnail: true,
  );

  @override
  Widget build(BuildContext context) {
    final photo = widget.photo;
    return Panel(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FutureBuilder<Uint8List>(
            future: _preview,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return SizedBox(
                  height: 144,
                  child: TextButton.icon(
                    onPressed: () => setState(
                      () => _preview = widget.photos.image(
                        photo,
                        thumbnail: true,
                      ),
                    ),
                    icon: const Icon(Icons.refresh),
                    label: const LocalizedText('Reload photo'),
                  ),
                );
              }
              final preview = snapshot.data;
              if (preview == null) {
                return const Skeleton(height: 222, radius: 0);
              }
              return InkWell(
                onTap: () =>
                    page(context, _OpenPhoto(widget.photos, photo, preview)),
                child: HeroMode(
                  enabled: !KeoBong.still(context),
                  child: Hero(
                    tag: galleryHeroTag(photo.id),
                    child: Image.memory(
                      preview,
                      height: 222,
                      width: double.infinity,
                      fit: BoxFit.cover,
                      semanticLabel: context.miyoriLabel('Open shared photo'),
                    ),
                  ),
                ),
              );
            },
          ),
          ListTile(
            title: photo.caption.isEmpty
                ? const LocalizedText('Photo')
                : Text(photo.caption),
            subtitle: Text(
              MaterialLocalizations.of(context)
                  .formatMediumDate(photo.published.toLocal()),
            ),
            trailing: photo.mine
                ? IconButton(
                    tooltip: context.miyoriLabel('Remove shared photo'),
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () => protect(context, () async {
                      if (await confirm(
                        context,
                        'Remove this shared photo?',
                        'It will disappear from the shared gallery. Saved copies stay on each device.',
                        'Remove photo',
                      )) {
                        await widget.photos.remove(photo);
                      }
                    }),
                  )
                : null,
          ),
        ],
      ),
    );
  }
}

class _OpenPhoto extends StatefulWidget {
  const _OpenPhoto(this.photos, this.photo, this.preview);
  final CloudPhotos photos;
  final CloudPhoto photo;
  final Uint8List preview;

  @override
  State<_OpenPhoto> createState() => _OpenPhotoState();
}

class _OpenPhotoState extends State<_OpenPhoto> {
  late Future<Uint8List> _image = widget.photos.image(widget.photo);

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.photos,
    builder: (context, _) {
      final available = widget.photos.gallery.any(
        (photo) => photo.id == widget.photo.id,
      );
      return FutureBuilder<Uint8List>(
        future: _image,
        builder: (context, snapshot) => Frame(
          title: 'Shared photo',
          localizeTitle: true,
          actions: [
            if (available && snapshot.hasData)
              IconButton(
                tooltip: context.miyoriLabel('Save photo copy'),
                icon: const Icon(Icons.download_outlined),
                onPressed: () => protect(context, () async {
                  final path = await FilePicker.saveFile(
                    fileName: 'Miyori-${widget.photo.id.substring(0, 8)}.jpg',
                    bytes: snapshot.data!,
                  );
                  if (path != null && context.mounted) {
                    note(context, 'Photo copy saved.');
                  }
                }),
              ),
          ],
          children: [
            if (!available)
              const LocalizedText('Shared photos are unavailable')
            else ...[
              HeroMode(
                enabled: !KeoBong.still(context),
                child: Hero(
                  tag: galleryHeroTag(widget.photo.id),
                  child: SizedBox(
                    height: MediaQuery.sizeOf(context).height * .7,
                    child: InteractiveViewer(
                      maxScale: 4,
                      child: Image.memory(
                        snapshot.data ?? widget.preview,
                        fit: BoxFit.contain,
                        gaplessPlayback: true,
                        semanticLabel: context.miyoriLabel('Shared photo'),
                      ),
                    ),
                  ),
                ),
              ),
              if (snapshot.hasError)
                TextButton.icon(
                  onPressed: () => setState(
                    () => _image = widget.photos.image(widget.photo),
                  ),
                  icon: const Icon(Icons.refresh),
                  label: const LocalizedText('Reload photo'),
                ),
            ],
          ],
        ),
      );
    },
  );
}
