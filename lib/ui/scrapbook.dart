import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/services.dart' show MissingPluginException;
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import '../core/domain.dart';
import '../core/model.dart';
import '../core/print_layers.dart';
import '../core/scrapbook.dart';
import '../core/storage.dart';
import 'booth.dart' show savePrintToGallery;
import 'design.dart';
import 'field_dialog.dart';
import 'forms.dart' show confirm;
import 'scrapbook_crop.dart';
import 'strings.dart';

// ---------------------------------------------------------------------------
// Shared layer helpers (also used by the Love Doodle editor).

/// Asks for a text layer's text. Returns null when cancelled.
Future<String?> askLayerText(BuildContext context, [String initial = '']) {
  var value = initial;
  return showDialog<String>(
    context: context,
    builder: (context) => FieldDialog(
      title: initial.isEmpty ? 'Add a text layer' : 'Edit layer text',
      content: TextFormField(
        initialValue: initial,
        maxLength: 100,
        maxLines: 3,
        autofocus: true,
        decoration: InputDecoration(labelText: context.miyoriLabel('Text')),
        onChanged: (text) => value = text,
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const LocalizedText('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, value.trim()),
          child: const LocalizedText('Save'),
        ),
      ],
    ),
  );
}

/// Lets the user choose one of the painted [printStickers].
Future<String?> pickPaintedSticker(BuildContext context) => showDialog<String>(
  context: context,
  builder: (context) => SimpleDialog(
    title: const LocalizedText('Choose a sticker'),
    children: [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final MapEntry(key: id, value: (_, label))
                in printStickers.entries)
              Semantics(
                button: true,
                label: context.miyoriLabel(label),
                excludeSemantics: true,
                child: InkWell(
                  key: ValueKey('sticker-$id'),
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => Navigator.pop(context, id),
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: Image.asset(
                      'assets/illustrations/keobong/stickers/sticker-$id.webp',
                      width: 52,
                      height: 52,
                      cacheWidth: 156,
                      errorBuilder: (_, _, _) => SizedBox.square(
                        dimension: 52,
                        child: Center(child: Text(printStickers[id]!.$1)),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    ],
  ),
);

/// A new sticker layer for the painted sticker [id].
PrintLayer stickerLayer(String id) =>
    PrintLayer(printStickers[id]!.$1, art: id, scale: .12, shadow: false);

/// A new text layer in a readable ink on light paper.
PrintLayer textLayer(String text) => PrintLayer(
  text,
  scale: .065,
  color: KeoBong.ink,
  shadow: false,
  font: printLayerFonts.first,
);

const layerInks = {
  'Ink': KeoBong.ink,
  'Strawberry': KeoBong.strawberry,
  'White': Color(0xffffffff),
  'Grape Purple': Color(0xff6c43bd),
  'Fresh Mint': Color(0xff007a60),
};

/// Lets the user choose a photo from their saved memories. The scrapbook
/// keeps a reference to the memory's private file instead of a copy.
Future<String?> pickMemoryPhoto(BuildContext context) {
  final world = WorldScope.of(context);
  final photos = [
    for (final memory in world.list('memory'))
      for (final name in memory.media)
        if (!isVideo(name) && world.vault.file(name).existsSync())
          (memory, name),
  ];
  return showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: const LocalizedText('Choose a photo from Memories'),
      content: SizedBox(
        width: 360,
        child: photos.isEmpty
            ? const LocalizedText('No memory photos yet.')
            : GridView.count(
                shrinkWrap: true,
                crossAxisCount: 3,
                mainAxisSpacing: 6,
                crossAxisSpacing: 6,
                children: [
                  for (final (memory, name) in photos.take(60))
                    Semantics(
                      button: true,
                      label: memory.title,
                      excludeSemantics: true,
                      child: InkWell(
                        onTap: () => Navigator.pop(context, name),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: Image.file(
                            world.vault.thumbnail(name).existsSync()
                                ? world.vault.thumbnail(name)
                                : world.vault.file(name),
                            fit: BoxFit.cover,
                            cacheWidth: 240,
                            errorBuilder: (_, _, _) =>
                                const Icon(Icons.broken_image_outlined),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const LocalizedText('Cancel'),
        ),
      ],
    ),
  );
}

/// Writes [bytes] to a temporary PNG, runs [use] and removes it again.
Future<void> withTemporaryPng(
  List<int> bytes,
  String name,
  Future<void> Function(String path) use,
) async {
  Directory base;
  try {
    base = await getTemporaryDirectory();
  } on MissingPluginException {
    base = Directory.systemTemp;
  }
  final folder = await base.createTemp('miyori-');
  try {
    final file = File('${folder.path}/$name.png');
    await file.writeAsBytes(bytes, flush: true);
    await use(file.path);
  } finally {
    await folder.delete(recursive: true);
  }
}

/// Stores a rendered PNG as a new app-private attachment and returns its
/// name.
Future<String> storeRenderedPng(Vault vault, List<int> bytes) async {
  if (bytes.length > Vault.maxAttachmentBytes) {
    throw const FormatException('Choose an attachment under 48 MB.');
  }
  final name = '${uuid.v4()}.png';
  final file = vault.file(name);
  try {
    await file.writeAsBytes(bytes, flush: true);
    await vault.makeThumbnail(name);
  } catch (_) {
    await _deleteMedia(vault, name);
    rethrow;
  }
  return name;
}

// ---------------------------------------------------------------------------
// Export actions on a saved scrapbook.

Future<void> shareScrapbook(BuildContext context, Entry entry) async {
  final preview = entry.data['preview'];
  final world = WorldScope.of(context);
  if (preview is! String || !world.vault.file(preview).existsSync()) {
    note(context, 'Save the scrapbook first to export it.');
    return;
  }
  await protect(
    context,
    () => shareFile(context, world.vault.file(preview).path, text: entry.title),
  );
}

Future<void> saveScrapbookToGallery(BuildContext context, Entry entry) async {
  final preview = entry.data['preview'];
  final world = WorldScope.of(context);
  if (preview is! String || !world.vault.file(preview).existsSync()) {
    note(context, 'Save the scrapbook first to export it.');
    return;
  }
  await protect(
    context,
    () => savePrintToGallery(context, world.vault.file(preview).path),
  );
}

/// Adds (or refreshes) a Photo Scrapbook journal entry holding a copy of
/// the rendered page. The journal entry links back with `scrapbook`.
Future<Entry?> addScrapbookToJournal(BuildContext context, Entry entry) async {
  final world = WorldScope.of(context);
  final preview = entry.data['preview'];
  if (preview is! String || !world.vault.file(preview).existsSync()) {
    note(context, 'Save the scrapbook first to export it.');
    return null;
  }
  Entry? result;
  await protect(context, () async {
    final linked = entry.data['journal'];
    final current = linked is String ? world.entry(linked) : null;
    final id = current != null && !current.deleted ? current.id : uuid.v4();
    final copy = await world.vault.importFile(world.vault.file(preview).path);
    try {
      final now = DateTime.now();
      result = await world.save(
        'journal',
        {
          'entryType': 'scrapbook',
          'title': entry.title,
          'body': current?.body ?? '',
          'date': entry.date,
          'timeZone': current?.data['timeZone'] ?? now.timeZoneName,
          'createdAt':
              current?.data['createdAt'] ?? now.toUtc().toIso8601String(),
          'media': [copy],
          'scrapbook': entry.id,
        },
        id: id,
        personal: entry.isPrivate,
        merge: current != null,
        expectedOperation: current?.operation,
      );
    } catch (_) {
      await _deleteMedia(world.vault, copy);
      rethrow;
    }
    if (current != null) {
      for (final old in current.media) {
        await _deleteMedia(world.vault, old);
      }
    }
    if (linked != id) {
      await world.save(
        scrapbookKind,
        {'journal': id},
        id: entry.id,
        merge: true,
        expectedOperation: entry.operation,
      );
    }
    if (context.mounted) note(context, 'Added to your journal.');
  });
  return result;
}

/// Attaches a copy of the rendered page to a memory the user picks.
Future<Entry?> attachScrapbookToMemory(
  BuildContext context,
  Entry entry,
) async {
  final world = WorldScope.of(context);
  final preview = entry.data['preview'];
  if (preview is! String || !world.vault.file(preview).existsSync()) {
    note(context, 'Save the scrapbook first to export it.');
    return null;
  }
  final memories = world.list('memory');
  final memory = await showDialog<Entry>(
    context: context,
    builder: (context) => SimpleDialog(
      title: const LocalizedText('Attach to a memory'),
      children: [
        if (memories.isEmpty)
          const Padding(
            padding: EdgeInsets.all(20),
            child: LocalizedText('No memories yet.'),
          ),
        for (final item in memories.take(80))
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, item),
            child: Row(
              children: [
                Icon(
                  item.isPrivate ? Icons.lock_outline : Icons.favorite_border,
                  size: 18,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    item.title.isEmpty ? item.date : item.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
      ],
    ),
  );
  if (memory == null || !context.mounted) return null;
  if (memory.media.length >= 8) {
    note(context, 'This memory already has 8 attachments.');
    return null;
  }
  Entry? result;
  await protect(context, () async {
    final copy = await world.vault.importFile(world.vault.file(preview).path);
    try {
      result = await world.save(
        'memory',
        {
          'media': [...memory.media, copy],
        },
        id: memory.id,
        merge: true,
        expectedOperation: memory.operation,
      );
    } catch (_) {
      await _deleteMedia(world.vault, copy);
      rethrow;
    }
    if (context.mounted) note(context, 'Attached to the memory.');
  });
  return result;
}

Future<void> _deleteMedia(Vault vault, String name) async {
  try {
    for (final file in [vault.file(name), vault.thumbnail(name)]) {
      if (await file.exists()) await file.delete();
    }
  } catch (_) {
    // A missing or invalid attachment needs no cleanup.
  }
}

/// Offers the export actions for a saved page and runs the chosen one.
Future<void> exportScrapbook(BuildContext context, Entry entry) async {
  final choice = await showModalBottomSheet<String>(
    context: context,
    builder: (sheet) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(Icons.ios_share),
            title: const LocalizedText('Share image'),
            onTap: () {
              Navigator.pop(sheet, 'share');
            },
          ),
          ListTile(
            leading: const Icon(Icons.download_outlined),
            title: const LocalizedText('Save to gallery'),
            onTap: () {
              Navigator.pop(sheet, 'gallery');
            },
          ),
          ListTile(
            leading: const Icon(Icons.menu_book_outlined),
            title: const LocalizedText('Add to journal'),
            onTap: () {
              Navigator.pop(sheet, 'journal');
            },
          ),
          ListTile(
            leading: const Icon(Icons.photo_album_outlined),
            title: const LocalizedText('Attach to a memory'),
            onTap: () {
              Navigator.pop(sheet, 'memory');
            },
          ),
        ],
      ),
    ),
  );
  if (!context.mounted) return;
  final latest = WorldScope.of(context).entry(entry.id) ?? entry;
  switch (choice) {
    case 'share':
      await shareScrapbook(context, latest);
    case 'gallery':
      await saveScrapbookToGallery(context, latest);
    case 'journal':
      await addScrapbookToJournal(context, latest);
    case 'memory':
      await attachScrapbookToMemory(context, latest);
  }
}

// ---------------------------------------------------------------------------
// Library.

class ScrapbookLibrary extends StatelessWidget {
  const ScrapbookLibrary({super.key});

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final pages = world.list(scrapbookKind);
    return Frame(
      title: 'Photo Scrapbook',
      localizeTitle: true,
      fab: FloatingActionButton.extended(
        heroTag: 'new-scrapbook',
        onPressed: () => page(context, const ScrapbookEditor()),
        icon: const Icon(Icons.add),
        label: const LocalizedText('New page'),
      ),
      children: [
        if (pages.isEmpty)
          const Empty(
            'Your first scrapbook page',
            'Arrange photos, stickers, washi tape and little notes on a page of your own.',
            Icons.photo_album_outlined,
            localize: true,
            art: 'journal',
          )
        else
          GridView.count(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            crossAxisCount: 2,
            childAspectRatio: .7,
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
            children: [for (final item in pages) _PageCard(item)],
          ),
      ],
    );
  }
}

class _PageCard extends StatelessWidget {
  const _PageCard(this.entry);
  final Entry entry;

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final preview = entry.data['preview'];
    final file = preview is String ? world.vault.file(preview) : null;
    return CandyCard(
      padding: const EdgeInsets.all(8),
      onTap: () => page(context, ScrapbookEditor(existing: entry)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: file != null && file.existsSync()
                  ? Image.file(
                      file,
                      fit: BoxFit.cover,
                      cacheWidth: 420,
                      semanticLabel: entry.title,
                    )
                  : ColoredBox(
                      color: ScrapbookDoc.read(entry.data).paperColor,
                      child: const Icon(Icons.photo_album_outlined),
                    ),
            ),
          ),
          Row(
            children: [
              if (entry.isPrivate)
                const Padding(
                  padding: EdgeInsets.only(right: 4),
                  child: Icon(Icons.lock_outline, size: 16),
                ),
              Expanded(
                child: Text(
                  entry.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              IconButton(
                tooltip: context.miyoriLabel('Export'),
                icon: const Icon(Icons.ios_share, size: 20),
                onPressed: () => exportScrapbook(context, entry),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Editor.

class ScrapbookEditor extends StatefulWidget {
  const ScrapbookEditor({super.key, this.existing});
  final Entry? existing;

  @override
  State<ScrapbookEditor> createState() => _ScrapbookEditorState();
}

class _ScrapbookEditorState extends State<ScrapbookEditor>
    with WidgetsBindingObserver {
  final title = TextEditingController();
  ScrapbookDoc doc = const ScrapbookDoc();
  final undo = <ScrapbookDoc>[], redo = <ScrapbookDoc>[];
  int? selected;
  var personal = true, loaded = false, busy = false, saved = false;
  var dirty = false;
  World? world;
  Timer? timer;
  late final String owner;
  late String id = widget.existing?.id ?? uuid.v4();
  String get draftKey => 'draft/scrapbook/${widget.existing?.id ?? 'new'}';

  final photos = <String, ui.Image>{};
  final _loading = <String>{};
  Map<String, ui.Image> art = const {};

  ScrapLayer? _gestureStart;
  Offset? _gestureAnchor;
  var _firstUpdate = true;
  var _sliderCheckpoint = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (world != null) return;
    final active = world = WorldScope.of(context);
    owner = active.me;
    WidgetsBinding.instance.addObserver(this);
    unawaited(_load(active));
  }

  Future<void> _load(World active) async {
    final existing = widget.existing;
    Json data = existing?.data ?? {};
    try {
      final draft = await active.vault.setting(draftKey, <String, dynamic>{});
      final restored = draft['id'];
      if (restored is String &&
          draft['base'] == existing?.operation &&
          (existing != null || active.entry(restored) == null)) {
        id = restored;
        data = draft;
      }
    } catch (_) {
      // An unreadable draft does not block editing the saved page.
    }
    if (!mounted) return;
    title.text = data['title'] as String? ?? '';
    personal = data['personal'] as bool? ?? existing?.isPrivate ?? true;
    doc = ScrapbookDoc.read(data);
    setState(() => loaded = true);
    _loadImages();
  }

  void _loadImages() {
    for (final name in doc.photos) {
      if (photos.containsKey(name) || !_loading.add(name)) continue;
      unawaited(
        decodeImageFile(world!.vault.file(name).path).then((image) {
          _loading.remove(name);
          if (image == null) return;
          if (!mounted) {
            image.dispose();
            return;
          }
          setState(() => photos[name] = image);
        }),
      );
    }
    final stickers = {for (final layer in doc.layers) ?layer.print?.art}
        .difference(art.keys.toSet());
    if (stickers.isNotEmpty) {
      unawaited(
        loadStickerArt({...art.keys, ...stickers}).then((loaded) {
          if (mounted) setState(() => art = loaded);
        }),
      );
    }
  }

  Json get _draft => {
    ...doc.toJson(),
    'id': id,
    'base': widget.existing?.operation,
    'title': title.text,
    'personal': personal,
    // Keeps referenced photos when unused attachments are cleared.
    'media': doc.photos,
  };

  void changed() {
    if (!loaded || saved) return;
    dirty = true;
    timer?.cancel();
    timer = Timer(const Duration(milliseconds: 400), flush);
  }

  void flush() {
    if (!dirty || saved || world == null) return;
    dirty = false;
    unawaited(
      world!.writeDraft(draftKey, owner, _draft).catchError((Object _) {}),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) flush();
  }

  @override
  void dispose() {
    timer?.cancel();
    flush();
    title.dispose();
    WidgetsBinding.instance.removeObserver(this);
    for (final image in photos.values) {
      image.dispose();
    }
    super.dispose();
  }

  void _commit(ScrapbookDoc next, {bool checkpoint = true}) {
    setState(() {
      if (checkpoint) {
        undo.add(doc);
        if (undo.length > 60) undo.removeAt(0);
        redo.clear();
      }
      doc = next;
      if (selected != null && selected! >= doc.layers.length) {
        selected = doc.layers.isEmpty ? null : doc.layers.length - 1;
      }
    });
    changed();
  }

  void _undo() {
    if (undo.isEmpty) return;
    setState(() {
      redo.add(doc);
      doc = undo.removeLast();
      if (selected != null && selected! >= doc.layers.length) selected = null;
    });
    changed();
  }

  void _redo() {
    if (redo.isEmpty) return;
    setState(() {
      undo.add(doc);
      doc = redo.removeLast();
      if (selected != null && selected! >= doc.layers.length) selected = null;
    });
    changed();
  }

  bool get _full => doc.layers.length >= maxScrapbookLayers;

  void _append(ScrapLayer layer) {
    if (_full) {
      note(context, 'This page has the most layers it can hold.');
      return;
    }
    _commit(doc.copyWith(layers: [...doc.layers, layer]));
    setState(() => selected = doc.layers.length - 1);
    _loadImages();
  }

  void _replace(ScrapLayer layer, {bool checkpoint = true}) {
    final index = selected;
    if (index == null) return;
    _commit(
      doc.copyWith(layers: [...doc.layers]..[index] = layer),
      checkpoint: checkpoint,
    );
  }

  void _reorder(int direction) {
    final from = selected!, to = from + direction;
    final layers = [...doc.layers];
    layers.insert(to, layers.removeAt(from));
    _commit(doc.copyWith(layers: layers));
    setState(() => selected = to);
  }

  void _remove() {
    final index = selected!;
    _commit(doc.copyWith(layers: [...doc.layers]..removeAt(index)));
    setState(
      () => selected = doc.layers.isEmpty
          ? null
          : min(index, doc.layers.length - 1),
    );
  }

  void _duplicate(ScrapLayer layer) {
    if (layer.kind == ScrapLayerKind.photo &&
        doc.photos.length >= maxScrapbookPhotos) {
      note(context, 'A page can hold up to 8 photos.');
      return;
    }
    _append(layer.copyWith(x: layer.x + .04, y: layer.y + .03, locked: false));
  }

  Future<void> _addPhoto({required bool memory}) async {
    if (doc.photos.length >= maxScrapbookPhotos) {
      note(context, 'A page can hold up to 8 photos.');
      return;
    }
    final active = world!;
    await protect(context, () async {
      final name = memory
          ? await pickMemoryPhoto(context)
          : await pickMedia(context, compress: true);
      if (name == null || !mounted) return;
      final image = await decodeImageFile(active.vault.file(name).path);
      if (image == null) {
        throw const FormatException('This image cannot be opened.');
      }
      if (!mounted) {
        image.dispose();
        return;
      }
      if (photos.containsKey(name)) {
        image.dispose();
      } else {
        setState(() => photos[name] = image);
      }
      final shape = photos[name]!;
      final turn = (Random().nextDouble() - .5) * .16;
      _append(
        ScrapLayer.photo(
          name,
          aspect: (shape.width / shape.height).clamp(.2, 5.0),
          scale: .55,
          rotation: turn,
          y: .45,
        ),
      );
    });
  }

  Future<void> _addText() async {
    final text = await askLayerText(context);
    if (!mounted || text == null || text.isEmpty) return;
    _append(ScrapLayer.print(textLayer(text)));
  }

  Future<void> _addSticker() async {
    final sticker = await pickPaintedSticker(context);
    if (!mounted || sticker == null) return;
    _append(ScrapLayer.print(stickerLayer(sticker)));
  }

  Offset _pagePoint(Offset local, Size viewport) => Offset(
    local.dx * scrapbookPage.width / viewport.width,
    local.dy * scrapbookPage.height / viewport.height,
  );

  void _tap(TapUpDetails details, Size viewport) => setState(
    () => selected = hitScrapLayer(
      _pagePoint(details.localPosition, viewport),
      scrapbookPage,
      doc.layers,
    ),
  );

  void _gestureBegin(ScaleStartDetails details, Size viewport) {
    final hit = hitScrapLayer(
      _pagePoint(details.localFocalPoint, viewport),
      scrapbookPage,
      doc.layers,
    );
    setState(() => selected = hit);
    if (hit == null || doc.layers[hit].locked || busy) {
      _gestureStart = null;
      return;
    }
    _gestureStart = doc.layers[hit];
    _gestureAnchor = details.localFocalPoint;
    _firstUpdate = true;
  }

  void _gestureUpdate(ScaleUpdateDetails details, Size viewport) {
    final start = _gestureStart, anchor = _gestureAnchor;
    if (start == null || anchor == null) return;
    final delta = details.localFocalPoint - anchor;
    double snap(double value) => (value - .5).abs() < .012 ? .5 : value;
    _replace(
      start.copyWith(
        x: snap(start.x + delta.dx / viewport.width),
        y: snap(start.y + delta.dy / viewport.height),
        scale: start.scale * details.scale,
        rotation: (start.rotation + details.rotation + pi) % (2 * pi) - pi,
      ),
      checkpoint: _firstUpdate,
    );
    _firstUpdate = false;
  }

  Future<void> _save() async {
    final caption = title.text.trim();
    if (caption.isEmpty || doc.layers.isEmpty) {
      note(context, 'Give your page a title and add a layer.');
      return;
    }
    final active = world!;
    setState(() => busy = true);
    Entry? result;
    await protect(context, () async {
      final missing = doc.photos.where((name) => !photos.containsKey(name));
      for (final name in missing.toList()) {
        final image = await decodeImageFile(active.vault.file(name).path);
        if (image != null) photos[name] = image;
      }
      final stickers = await loadStickerArt({
        for (final layer in doc.layers) ?layer.print?.art,
      });
      final png = await renderScrapbookPng(doc, photos: photos, art: stickers);
      final preview = await storeRenderedPng(active.vault, png);
      final existing = active.entry(id) ?? widget.existing;
      final now = DateTime.now();
      final data = scrapbookData(
        doc,
        title: caption,
        date: existing?.date ?? dayKey(now),
        preview: preview,
        journal: existing?.data['journal'] as String?,
        createdAt:
            existing?.data['createdAt'] as String? ??
            now.toUtc().toIso8601String(),
      );
      try {
        if (!validScrapbook(data)) {
          throw const FormatException('This page could not be saved.');
        }
        result = await active.save(
          scrapbookKind,
          data,
          id: id,
          personal: personal,
          expectedOperation: existing?.operation,
        );
      } catch (_) {
        await _deleteMedia(active.vault, preview);
        rethrow;
      }
      final old = existing?.data['preview'];
      if (old is String &&
          old != preview &&
          !active.conflicts.values.any((e) => e.media.contains(old))) {
        await _deleteMedia(active.vault, old);
      }
      saved = true;
      timer?.cancel();
      await active.writeDraft(draftKey, owner, null).catchError((Object _) {});
    });
    if (!mounted) return;
    setState(() => busy = false);
    if (result != null) {
      await exportScrapbook(context, result!);
      if (mounted) Navigator.pop(context, result);
    }
  }

  Future<void> _delete() async {
    final existing = world!.entry(id);
    if (existing == null) return;
    if (!await confirm(
      context,
      'Delete this page?',
      'The page moves to the trash. Photos stay in your memories.',
      'Delete',
    )) {
      return;
    }
    if (!mounted) return;
    await protect(context, () async {
      saved = true;
      timer?.cancel();
      await world!.save(
        scrapbookKind,
        existing.data,
        id: existing.id,
        deleted: true,
        expectedOperation: existing.operation,
      );
      await world!.writeDraft(draftKey, owner, null).catchError((Object _) {});
      if (mounted) Navigator.pop(context);
    });
  }

  Widget _slider(
    String name,
    double value,
    double low,
    double high,
    ValueChanged<double> change,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      LocalizedText(name),
      Slider(
        value: value.clamp(low, high),
        min: low,
        max: high,
        semanticFormatterCallback: (value) =>
            '${context.miyoriLabel(name)} ${((value - low) * 100 / (high - low)).round()}%',
        onChangeStart: (_) => _sliderCheckpoint = true,
        onChanged: busy
            ? null
            : (value) {
                change(value);
                _sliderCheckpoint = false;
              },
      ),
    ],
  );

  List<Widget> _layerControls(ScrapLayer layer, int index) {
    final editable = !layer.locked && !busy;
    final print = layer.print;
    return [
      Wrap(
        spacing: 2,
        children: [
          IconButton(
            tooltip: context.miyoriLabel(
              layer.locked ? 'Unlock layer' : 'Lock layer',
            ),
            onPressed: busy
                ? null
                : () => _replace(layer.copyWith(locked: !layer.locked)),
            icon: Icon(layer.locked ? Icons.lock_open : Icons.lock_outline),
          ),
          IconButton(
            tooltip: context.miyoriLabel('Bring layer forward'),
            onPressed: editable && index < doc.layers.length - 1
                ? () => _reorder(1)
                : null,
            icon: const Icon(Icons.flip_to_front),
          ),
          IconButton(
            tooltip: context.miyoriLabel('Send layer backward'),
            onPressed: editable && index > 0 ? () => _reorder(-1) : null,
            icon: const Icon(Icons.flip_to_back),
          ),
          IconButton(
            tooltip: context.miyoriLabel('Duplicate layer'),
            onPressed: busy || _full ? null : () => _duplicate(layer),
            icon: const Icon(Icons.copy_outlined),
          ),
          IconButton(
            tooltip: context.miyoriLabel('Delete layer'),
            onPressed: editable ? _remove : null,
            icon: const Icon(Icons.delete_outline),
          ),
        ],
      ),
      if (editable && layer.kind == ScrapLayerKind.photo) ...[
        const Section('Frame', localize: true),
        Wrap(
          spacing: 8,
          children: [
            for (final MapEntry(key: frame, value: label)
                in scrapbookFrames.entries)
              ChoiceChip(
                label: LocalizedText(label),
                selected: layer.frame == frame,
                onSelected: (_) => _replace(layer.copyWith(frame: frame)),
              ),
          ],
        ),
        const Section('Crop', localize: true),
        Wrap(
          spacing: 8,
          children: [
            for (final MapEntry(key: label, value: shape)
                in scrapbookCrops.entries)
              ChoiceChip(
                label: LocalizedText(label),
                selected: shape == null
                    ? _originalAspect(layer) == layer.aspect
                    : (layer.aspect - shape).abs() < .001,
                onSelected: (_) {
                  final aspect = shape ?? _originalAspect(layer);
                  if (aspect != null) {
                    _replace(layer.copyWith(aspect: aspect));
                  }
                },
              ),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              onPressed: () => _cropFreely(index),
              icon: const Icon(Icons.crop_free),
              label: const LocalizedText('Crop freely'),
            ),
            if (layer.crop != null)
              TextButton.icon(
                onPressed: () => _replace(
                  layer.copyWith(
                    crop: ScrapCrop.full,
                    aspect: _originalAspect(layer, whole: true),
                  ),
                ),
                icon: const Icon(Icons.restart_alt),
                label: const LocalizedText('Reset crop'),
              ),
          ],
        ),
      ],
      if (editable && layer.kind == ScrapLayerKind.tape) ...[
        const Section('Washi tape', localize: true),
        Wrap(
          spacing: 8,
          children: [
            for (var style = 0; style < scrapbookTapes.length; style++)
              ChoiceChip(
                showCheckmark: false,
                avatar: ChipMark(
                  selected: layer.style == style,
                  color: scrapbookTapes[style].$1,
                ),
                label: LocalizedText(scrapbookTapes[style].$3),
                selected: layer.style == style,
                onSelected: (_) => _replace(layer.copyWith(style: style)),
              ),
          ],
        ),
      ],
      if (editable && print != null && print.art == null) ...[
        OutlinedButton.icon(
          onPressed: () async {
            final text = await askLayerText(context, print.text);
            if (mounted && text != null && text.isNotEmpty) {
              _replace(layer.copyWith(print: print.copyWith(text: text)));
            }
          },
          icon: const Icon(Icons.edit_outlined),
          label: const LocalizedText('Edit layer text'),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: [
            for (final MapEntry(key: name, value: color) in layerInks.entries)
              ChoiceChip(
                showCheckmark: false,
                avatar: ChipMark(selected: print.color == color, color: color),
                label: LocalizedText(name),
                selected: print.color == color,
                onSelected: (_) => _replace(
                  layer.copyWith(print: print.copyWith(color: color)),
                ),
              ),
          ],
        ),
        Wrap(
          spacing: 8,
          children: [
            for (final font in printLayerFonts)
              ChoiceChip(
                label: Text(font, style: TextStyle(fontFamily: font)),
                selected: print.font == font,
                onSelected: (_) =>
                    _replace(layer.copyWith(print: print.copyWith(font: font))),
              ),
            for (final MapEntry(key: align, value: label) in const {
              TextAlign.left: 'Left',
              TextAlign.center: 'Center',
              TextAlign.right: 'Right',
            }.entries)
              ChoiceChip(
                label: LocalizedText(label),
                selected: print.align == align,
                onSelected: (_) => _replace(
                  layer.copyWith(print: print.copyWith(align: align)),
                ),
              ),
          ],
        ),
      ],
      if (editable) ...[
        _slider(
          'Size',
          layer.scale,
          layer.scaleRange.$1,
          layer.scaleRange.$2,
          (value) => _replace(
            layer.copyWith(scale: value),
            checkpoint: _sliderCheckpoint,
          ),
        ),
        _slider(
          'Rotation',
          layer.rotation,
          -pi,
          pi,
          (value) => _replace(
            layer.copyWith(rotation: value),
            checkpoint: _sliderCheckpoint,
          ),
        ),
      ],
    ];
  }

  /// The shape of the photo's cropped part ([whole]: of the whole photo),
  /// or null while the photo is not decoded yet.
  double? _originalAspect(ScrapLayer layer, {bool whole = false}) {
    final image = photos[layer.media];
    if (image == null) return null;
    final crop = whole ? ScrapCrop.full : layer.crop ?? ScrapCrop.full;
    return crop.aspectOf(Size(image.width.toDouble(), image.height.toDouble()));
  }

  /// The decoded photo, decoding it now when it is not loaded yet.
  Future<ui.Image?> _decoded(String name) async {
    if (photos[name] case final image?) return image;
    final image = await decodeImageFile(world!.vault.file(name).path);
    if (image == null) return null;
    if (!mounted || photos.containsKey(name)) {
      image.dispose();
      return photos[name];
    }
    setState(() => photos[name] = image);
    return image;
  }

  /// Opens the free-form crop for the photo layer at [index]. The crop is
  /// stored in the layer; the photo file itself is never changed.
  Future<void> _cropFreely(int index) async {
    final layer = doc.layers[index];
    final name = layer.media;
    if (name == null) return;
    final crop = await page<ScrapCrop>(
      context,
      ScrapCropPage(image: _decoded(name), initial: layer.crop),
    );
    if (crop == null || !mounted || index >= doc.layers.length) return;
    final current = doc.layers[index];
    if (current.media != name || current.locked) return;
    final image = photos[name];
    setState(() => selected = index);
    _replace(
      current.copyWith(
        crop: crop,
        aspect: image == null
            ? null
            : crop.aspectOf(
                Size(image.width.toDouble(), image.height.toDouble()),
              ),
      ),
    );
  }

  String _layerName(ScrapLayer layer) => switch (layer.kind) {
    ScrapLayerKind.photo => context.miyoriLabel('Photo'),
    ScrapLayerKind.tape => context.miyoriLabel('Washi tape'),
    ScrapLayerKind.print =>
      layer.print!.art != null
          ? context.miyoriLabel(printStickers[layer.print!.art]!.$2)
          : layer.print!.text,
  };

  @override
  Widget build(BuildContext context) {
    final index = selected;
    final layer = index == null || index >= doc.layers.length
        ? null
        : doc.layers[index];
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: LocalizedText(
          widget.existing == null
              ? 'New scrapbook page'
              : 'Edit scrapbook page',
        ),
        actions: [
          IconButton(
            tooltip: context.miyoriLabel('Undo'),
            icon: const Icon(Icons.undo),
            onPressed: busy || undo.isEmpty ? null : _undo,
          ),
          IconButton(
            tooltip: context.miyoriLabel('Redo'),
            icon: const Icon(Icons.redo),
            onPressed: busy || redo.isEmpty ? null : _redo,
          ),
          if (widget.existing != null)
            IconButton(
              tooltip: context.miyoriLabel('Delete page'),
              icon: const Icon(Icons.delete_outline),
              onPressed: busy ? null : _delete,
            ),
        ],
      ),
      body: SafeArea(
        child: !loaded
            ? const Align(
                alignment: Alignment.topCenter,
                child: LinearProgressIndicator(),
              )
            : Column(
                children: [
                  const SizedBox(height: 8),
                  SizedBox(
                    height: min(MediaQuery.sizeOf(context).height * .45, 520),
                    child: Center(
                      child: AspectRatio(
                        aspectRatio: scrapbookPage.aspectRatio,
                        child: LayoutBuilder(
                          builder: (context, bounds) {
                            final viewport = Size(
                              bounds.maxWidth,
                              bounds.maxHeight,
                            );
                            return ClipRRect(
                              borderRadius: BorderRadius.circular(18),
                              child: GestureDetector(
                                key: const ValueKey('scrapbook-canvas'),
                                behavior: HitTestBehavior.opaque,
                                onTapUp: (details) => _tap(details, viewport),
                                onScaleStart: (details) =>
                                    _gestureBegin(details, viewport),
                                onScaleUpdate: (details) =>
                                    _gestureUpdate(details, viewport),
                                onScaleEnd: (_) => _gestureStart = null,
                                child: Semantics(
                                  label: context.miyoriLabel('Scrapbook page'),
                                  value: [
                                    for (final layer in doc.layers)
                                      _layerName(layer),
                                  ].join(', '),
                                  child: CustomPaint(
                                    size: viewport,
                                    painter: _PagePainter(
                                      doc,
                                      Map.of(photos),
                                      art,
                                      index,
                                      theme.colorScheme.primary,
                                    ),
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: ListView(
                      padding: EdgeInsets.fromLTRB(
                        20,
                        10,
                        20,
                        24 + MediaQuery.viewInsetsOf(context).bottom,
                      ),
                      children: [
                        TextField(
                          controller: title,
                          maxLength: 170,
                          enabled: !busy,
                          onChanged: (_) => changed(),
                          decoration: InputDecoration(
                            labelText: context.miyoriLabel('Title'),
                          ),
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          alignment: WrapAlignment.center,
                          children: [
                            ActionChip(
                              avatar: const Icon(Icons.photo_library_outlined),
                              label: const LocalizedText('Photo'),
                              onPressed: busy || _full
                                  ? null
                                  : () => _addPhoto(memory: false),
                            ),
                            ActionChip(
                              avatar: const Icon(Icons.photo_album_outlined),
                              label: const LocalizedText('From Memories'),
                              onPressed: busy || _full
                                  ? null
                                  : () => _addPhoto(memory: true),
                            ),
                            ActionChip(
                              avatar: const Icon(Icons.text_fields),
                              label: const LocalizedText('Text'),
                              onPressed: busy || _full ? null : _addText,
                            ),
                            ActionChip(
                              avatar: const Icon(Icons.emoji_emotions_outlined),
                              label: const LocalizedText('Sticker'),
                              onPressed: busy || _full ? null : _addSticker,
                            ),
                            ActionChip(
                              avatar: const Icon(Icons.event_outlined),
                              label: const LocalizedText('Date stamp'),
                              onPressed: busy || _full
                                  ? null
                                  : () => _append(
                                      ScrapLayer.print(
                                        textLayer(dayKey(DateTime.now()))
                                            .copyWith(y: .9, scale: .045),
                                      ),
                                    ),
                            ),
                            ActionChip(
                              avatar: const Icon(Icons.horizontal_rule),
                              label: const LocalizedText('Washi tape'),
                              onPressed: busy || _full
                                  ? null
                                  : () => _append(
                                      ScrapLayer.tape(
                                        doc.layers
                                                .where(
                                                  (l) =>
                                                      l.kind ==
                                                      ScrapLayerKind.tape,
                                                )
                                                .length %
                                            scrapbookTapes.length,
                                        y: .2,
                                      ),
                                    ),
                            ),
                          ],
                        ),
                        if (doc.layers.isEmpty)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            child: Text(
                              context.miyoriLabel(
                                'Add photos, text, stickers or washi tape. Drag to move, pinch to resize and twist to rotate.',
                              ),
                              textAlign: TextAlign.center,
                            ),
                          )
                        else ...[
                          const Section('Layers', localize: true),
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            children: [
                              for (final i in List.generate(
                                doc.layers.length,
                                (i) => i,
                              ).reversed)
                                ChoiceChip(
                                  selected: index == i,
                                  showCheckmark: !doc.layers[i].locked,
                                  avatar: doc.layers[i].locked
                                      ? const Icon(Icons.lock_outline, size: 18)
                                      : null,
                                  label: ConstrainedBox(
                                    constraints: const BoxConstraints(
                                      maxWidth: 140,
                                    ),
                                    child: Text(
                                      _layerName(doc.layers[i]),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  onSelected: (_) =>
                                      setState(() => selected = i),
                                ),
                            ],
                          ),
                        ],
                        if (layer != null) ..._layerControls(layer, index!),
                        const Section('Background', localize: true),
                        Wrap(
                          spacing: 8,
                          children: [
                            for (
                              var paper = 0;
                              paper < scrapbookPapers.length;
                              paper++
                            )
                              ChoiceChip(
                                showCheckmark: false,
                                avatar: ChipMark(
                                  selected: doc.paper == paper,
                                  color: scrapbookPapers[paper].$1,
                                ),
                                label: LocalizedText(scrapbookPapers[paper].$2),
                                selected: doc.paper == paper,
                                onSelected: busy
                                    ? null
                                    : (_) =>
                                          _commit(doc.copyWith(paper: paper)),
                              ),
                          ],
                        ),
                        Wrap(
                          spacing: 8,
                          children: [
                            for (final MapEntry(key: pattern, value: label)
                                in scrapbookPatterns.entries)
                              ChoiceChip(
                                label: LocalizedText(label),
                                selected: doc.pattern == pattern,
                                onSelected: busy
                                    ? null
                                    : (_) => _commit(
                                        doc.copyWith(pattern: pattern),
                                      ),
                              ),
                          ],
                        ),
                        SwitchListTile(
                          title: const LocalizedText('Only for me'),
                          value: personal,
                          onChanged: busy
                              ? null
                              : (value) {
                                  setState(() => personal = value);
                                  changed();
                                },
                        ),
                        CandyButton(
                          onPressed: busy ? null : _save,
                          icon: const Icon(Icons.check),
                          label: LocalizedText(
                            busy ? 'Rendering page…' : 'Save page',
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

class _PagePainter extends CustomPainter {
  const _PagePainter(
    this.doc,
    this.photos,
    this.art,
    this.selected,
    this.guide,
  );
  final ScrapbookDoc doc;
  final Map<String, ui.Image> photos, art;
  final int? selected;
  final Color guide;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / scrapbookPage.width);
    paintScrapbook(
      canvas,
      scrapbookPage,
      doc,
      photos: photos,
      art: art,
      selected: selected,
      guide: guide,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_PagePainter old) =>
      old.doc != doc ||
      old.selected != selected ||
      old.art != art ||
      old.photos.length != photos.length ||
      old.guide != guide;
}
