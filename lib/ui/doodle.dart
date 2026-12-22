import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../core/doodle.dart';
import '../core/domain.dart';
import '../core/model.dart';
import '../core/print_layers.dart';
import '../core/scrapbook.dart' show decodeImageFile, renderPng;
import 'design.dart';
import 'scrapbook.dart'
    show
        askLayerText,
        pickMemoryPhoto,
        pickPaintedSticker,
        storeRenderedPng,
        stickerLayer,
        textLayer,
        withTemporaryPng;
import 'strings.dart';

const _papers = [
  Color(0xfffffcf8),
  Color(0xffffe1ed),
  Color(0xffffecc7),
  Color(0xffe1f7eb),
];
const _pens = [
  Color(0xff38243d),
  Color(0xffdf2366),
  Color(0xff6c43bd),
  Color(0xff007a60),
  Color(0xffac4c1b),
];
const _paperNames = ['Milk White', 'Pink paper', 'Cream', 'Mint paper'];
const _penNames = [
  'Dark Plum',
  'Cherry Pink',
  'Grape Purple',
  'Fresh Mint',
  'Tangerine',
];
const _maxStrokes = maxDoodleStrokeCount, _maxPoints = maxDoodleStrokeLength;

/// Rendered drawings are square: 1440 × 1440 pixels.
const _pixels = 1440;

class _Stroke {
  const _Stroke(this.color, this.width, this.points);
  final Color? color;
  final double width;
  final List<Offset> points;

  Json encode() => {
    'color': color?.toARGB32(),
    'width': width,
    'points': [
      for (final point in points) [point.dx, point.dy],
    ],
  };

  static _Stroke? decode(Object? data) {
    if (data is! Map || data['points'] is! List || data['width'] is! num) {
      return null;
    }
    final width = (data['width'] as num).toDouble();
    final color = data['color'];
    if (!width.isFinite ||
        width <= 0 ||
        width > .12 ||
        color != null && color is! int) {
      return null;
    }
    final points = <Offset>[];
    for (final point in (data['points'] as List).take(_maxPoints)) {
      if (point is! List ||
          point.length != 2 ||
          point.any(
            (axis) => axis is! num || axis < 0 || axis > 1 || !axis.isFinite,
          )) {
        return null;
      }
      points.add(
        Offset((point[0] as num).toDouble(), (point[1] as num).toDouble()),
      );
    }
    return points.isEmpty
        ? null
        : _Stroke(color == null ? null : Color(color as int), width, points);
  }
}

/// One undo step: the strokes, the layers above them and the photo.
typedef _Snapshot = ({
  List<_Stroke> strokes,
  List<PrintLayer> layers,
  String? photo,
});

class DoodleEditor extends StatefulWidget {
  const DoodleEditor({super.key, this.existing});
  final Entry? existing;
  @override
  State<DoodleEditor> createState() => _DoodleEditorState();
}

class _DoodleEditorState extends State<DoodleEditor>
    with WidgetsBindingObserver {
  final title = TextEditingController();
  final strokes = <_Stroke>[];
  final undo = <_Snapshot>[], redo = <_Snapshot>[];
  List<PrintLayer> layers = const [];
  String? photo;
  ui.Image? photoImage;
  Map<String, ui.Image> art = const {};
  _Stroke? current;
  int? pointer;
  int? selected;
  int paperIndex = 0, penIndex = 0;
  double width = .012;
  var erase = false,
      arrange = false,
      personal = true,
      loaded = false,
      busy = false,
      saved = false,
      dirty = false;
  World? world;
  Timer? timer;
  late final String owner;
  late String id = widget.existing?.id ?? uuid.v4();
  String get draftKey => 'draft/doodle/${widget.existing?.id ?? 'new'}';

  // Arrange mode: pointers on the canvas and the gesture's starting state.
  final _touches = <int, Offset>{};
  PrintLayer? _layerStart;
  Offset? _focusStart;
  Offset? _spanStart;
  var _moved = false;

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
      // Unavailable drafts do not block editing the saved drawing.
    }
    if (!mounted) return;
    title.text = data['title'] as String? ?? '';
    personal = data['personal'] as bool? ?? existing?.isPrivate ?? true;
    final value = data['paper'];
    if (value is int && value >= 0 && value < _papers.length) {
      paperIndex = value;
    }
    if (data['strokes'] case final List rows) {
      strokes.addAll([
        for (final row in rows.take(_maxStrokes)) ?_Stroke.decode(row),
      ]);
    }
    layers = [
      for (final layer in PrintLayer.read(data['layers']).take(maxDoodleLayers))
        if (!layer.doodle) layer,
    ];
    final background = data['photo'];
    if (background is String) await _usePhoto(background, record: false);
    if (!mounted) return;
    setState(() => loaded = true);
    _loadArt();
  }

  void _loadArt() {
    final ids = {for (final layer in layers) ?layer.art};
    if (ids.difference(art.keys.toSet()).isEmpty) return;
    unawaited(
      loadStickerArt(ids).then((loaded) {
        if (mounted) setState(() => art = loaded);
      }),
    );
  }

  Future<void> _usePhoto(String? name, {bool record = true}) async {
    ui.Image? image;
    if (name != null) {
      try {
        image = await decodeImageFile(world!.vault.file(name).path);
      } on FormatException {
        image = null;
      }
      if (image == null) {
        if (record && mounted) note(context, 'This image cannot be opened.');
        return;
      }
    }
    if (!mounted) {
      image?.dispose();
      return;
    }
    if (record) _checkpoint();
    final old = photoImage;
    setState(() {
      photo = name;
      photoImage = image;
    });
    old?.dispose();
    if (record) changed();
  }

  _Snapshot get _snapshot =>
      (strokes: List.of(strokes), layers: layers, photo: photo);

  void _checkpoint() {
    undo.add(_snapshot);
    if (undo.length > 80) undo.removeAt(0);
    redo.clear();
  }

  Future<void> _restore(_Snapshot state) async {
    final photoChanged = state.photo != photo;
    setState(() {
      strokes
        ..clear()
        ..addAll(state.strokes);
      layers = state.layers;
      if (selected != null && selected! >= layers.length) selected = null;
    });
    if (photoChanged) await _usePhoto(state.photo, record: false);
    changed();
  }

  void _undo() {
    if (undo.isEmpty) {
      // Strokes of a reopened drawing can still be taken back one by one.
      if (strokes.isEmpty) return;
      redo.add(_snapshot);
      setState(strokes.removeLast);
      changed();
      return;
    }
    redo.add(_snapshot);
    unawaited(_restore(undo.removeLast()));
  }

  void _redo() {
    if (redo.isEmpty) return;
    undo.add(_snapshot);
    unawaited(_restore(redo.removeLast()));
  }

  Json get drawing => {
    'paper': paperIndex,
    'strokes': [for (final stroke in strokes) stroke.encode()],
    if (layers.isNotEmpty)
      'layers': [for (final layer in layers) layer.toJson()],
    'photo': ?photo,
  };

  void changed() {
    if (!loaded || saved) return;
    dirty = true;
    timer?.cancel();
    timer = Timer(const Duration(milliseconds: 350), flush);
  }

  void flush() {
    if (!dirty || saved || world == null) return;
    unawaited(
      world!
          .writeDraft(draftKey, owner, {
            ...drawing,
            'id': id,
            'base': widget.existing?.operation,
            'title': title.text,
            'personal': personal,
            // Keeps the background photo when unused attachments are cleared.
            'media': [?photo],
          })
          .catchError((Object _) {}),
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
    photoImage?.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Offset _point(Offset position, double edge) => Offset(
    (position.dx / edge).clamp(0.0, 1.0),
    (position.dy / edge).clamp(0.0, 1.0),
  );

  void _finish() {
    final stroke = current;
    if (stroke != null && stroke.points.isNotEmpty) {
      _checkpoint();
      strokes.add(stroke);
      changed();
    }
    setState(() {
      current = null;
      pointer = null;
    });
  }

  // ----- Text and sticker layers -----

  void _setLayers(List<PrintLayer> next, {bool checkpoint = true}) {
    if (checkpoint) _checkpoint();
    setState(() => layers = next);
    changed();
  }

  void _addLayer(PrintLayer layer) {
    if (layers.length >= maxDoodleLayers) {
      note(context, 'This drawing has the most layers it can hold.');
      return;
    }
    _setLayers([...layers, layer]);
    setState(() {
      selected = layers.length - 1;
      arrange = true;
    });
    _loadArt();
  }

  void _replaceLayer(PrintLayer layer, {bool checkpoint = true}) {
    final index = selected;
    if (index == null) return;
    _setLayers([...layers]..[index] = layer, checkpoint: checkpoint);
  }

  Future<void> _addText() async {
    final text = await askLayerText(context);
    if (!mounted || text == null || text.isEmpty) return;
    _addLayer(textLayer(text));
  }

  Future<void> _addSticker() async {
    final sticker = await pickPaintedSticker(context);
    if (!mounted || sticker == null) return;
    _addLayer(stickerLayer(sticker));
  }

  Future<void> _choosePhoto({required bool memory}) async {
    await protect(context, () async {
      final name = memory
          ? await pickMemoryPhoto(context)
          : await pickMedia(context, compress: true);
      if (name != null && mounted) await _usePhoto(name);
    });
  }

  Size _canvas(double edge) => Size.square(edge);

  void _arrangeDown(PointerDownEvent event, double edge) {
    _touches[event.pointer] = event.localPosition;
    if (_touches.length == 1) {
      final hit = hitPrintLayer(event.localPosition, _canvas(edge), layers);
      setState(() => selected = hit);
    }
    _beginArrange();
  }

  void _beginArrange() {
    final index = selected;
    _moved = false;
    if (index == null || layers[index].locked || _touches.isEmpty) {
      _layerStart = null;
      return;
    }
    _layerStart = layers[index];
    final points = _touches.values.toList();
    _focusStart = points.length == 1
        ? points.first
        : (points[0] + points[1]) / 2;
    _spanStart = points.length >= 2 ? points[1] - points[0] : null;
  }

  void _arrangeMove(PointerMoveEvent event, double edge) {
    if (!_touches.containsKey(event.pointer)) return;
    _touches[event.pointer] = event.localPosition;
    final start = _layerStart, focus = _focusStart;
    if (start == null || focus == null || edge <= 0) return;
    final points = _touches.values.toList();
    final now = points.length == 1 ? points.first : (points[0] + points[1]) / 2;
    final delta = now - focus;
    var scale = start.scale, rotation = start.rotation;
    final span = _spanStart;
    if (span != null && points.length >= 2 && span.distance > 0) {
      final current = points[1] - points[0];
      scale = start.scale * current.distance / span.distance;
      rotation = start.rotation + current.direction - span.direction;
    }
    _replaceLayer(
      start.copyWith(
        x: (start.x + delta.dx / edge).clamp(.03, .97),
        y: (start.y + delta.dy / edge).clamp(.03, .97),
        scale: scale.clamp(.025, .23),
        rotation: (rotation + pi) % (2 * pi) - pi,
      ),
      checkpoint: !_moved,
    );
    _moved = true;
  }

  void _arrangeUp(PointerEvent event) {
    _touches.remove(event.pointer);
    _beginArrange();
  }

  // ----- Rendering, sharing and saving -----

  Future<List<int>> _render() async {
    final background = photoImage;
    final paper = _papers[paperIndex];
    final drawn = List.of(strokes);
    final above = List.of(layers);
    final stickers = await loadStickerArt({
      for (final layer in above) ?layer.art,
    });
    return renderPng(
      _pixels,
      _pixels,
      (canvas) => _DoodlePainter(
        paper,
        drawn,
        photo: background,
        layers: above,
        art: stickers,
      ).paint(canvas, const Size.square(1440)),
    );
  }

  bool get _hasMarks => strokes.isNotEmpty || layers.isNotEmpty;

  Future<void> _share() async {
    if (!_hasMarks) {
      note(context, 'Add a mark before sharing.');
      return;
    }
    setState(() => busy = true);
    await protect(context, () async {
      final png = await _render();
      if (!mounted) return;
      await withTemporaryPng(png, 'love-doodle', (path) async {
        if (mounted) await shareFile(context, path, text: title.text.trim());
      });
    });
    if (mounted) setState(() => busy = false);
  }

  Future<void> _save() async {
    final caption = title.text.trim();
    if (caption.isEmpty || !_hasMarks) {
      note(context, 'Give your drawing a title and add a mark.');
      return;
    }
    final active = world!;
    setState(() => busy = true);
    await protect(context, () async {
      String? attachment;
      try {
        final png = await _render();
        attachment = await storeRenderedPng(active.vault, png);
        final existing = widget.existing;
        final now = DateTime.now();
        await active.save(
          'journal',
          {
            ...drawing,
            // Older drawings never had these keys; clear them when removed.
            if (layers.isEmpty) 'layers': null,
            if (photo == null) 'photo': null,
            'entryType': 'doodle',
            'title': caption,
            'media': [attachment, ?photo],
            'date': existing?.date ?? dayKey(now),
            'timeZone': existing?.data['timeZone'] ?? now.timeZoneName,
            'createdAt':
                existing?.data['createdAt'] ?? now.toUtc().toIso8601String(),
          },
          id: id,
          personal: personal,
          merge: existing != null,
          expectedOperation: existing?.operation,
        );
        saved = true;
        await active
            .writeDraft(draftKey, owner, null)
            .catchError((Object _) {});
        if (mounted) Navigator.pop(context, active.entry(id));
      } finally {
        final file = attachment;
        if (!saved && file != null) {
          for (final item in [
            active.vault.file(file),
            active.vault.thumbnail(file),
          ]) {
            if (await item.exists()) await item.delete();
          }
        }
      }
    });
    if (mounted) setState(() => busy = false);
  }

  List<Widget> _layerControls(PrintLayer layer) {
    final editable = !busy && !layer.locked;
    return [
      Wrap(
        spacing: 4,
        children: [
          if (layer.art == null)
            OutlinedButton.icon(
              onPressed: editable
                  ? () async {
                      final text = await askLayerText(context, layer.text);
                      if (mounted && text != null && text.isNotEmpty) {
                        _replaceLayer(layer.copyWith(text: text));
                      }
                    }
                  : null,
              icon: const Icon(Icons.edit_outlined),
              label: const LocalizedText('Edit layer text'),
            ),
          IconButton(
            tooltip: context.miyoriLabel('Delete layer'),
            onPressed: editable
                ? () {
                    _setLayers([...layers]..removeAt(selected!));
                    setState(() => selected = null);
                  }
                : null,
            icon: const Icon(Icons.delete_outline),
          ),
        ],
      ),
      if (layer.art == null)
        Wrap(
          spacing: 8,
          children: [
            for (var index = 0; index < _pens.length; index++)
              ChoiceChip(
                showCheckmark: false,
                avatar: ChipMark(
                  selected: layer.color == _pens[index],
                  color: _pens[index],
                ),
                label: LocalizedText(_penNames[index]),
                selected: layer.color == _pens[index],
                onSelected: editable
                    ? (_) => _replaceLayer(layer.copyWith(color: _pens[index]))
                    : null,
              ),
          ],
        ),
      const LocalizedText('Size'),
      Slider(
        min: .025,
        max: .23,
        value: layer.scale.clamp(.025, .23),
        semanticFormatterCallback: (value) =>
            '${context.miyoriLabel('Size')} ${((value - .025) * 100 / .205).round()}%',
        onChangeStart: editable ? (_) => _checkpoint() : null,
        onChanged: editable
            ? (value) =>
                  _replaceLayer(layer.copyWith(scale: value), checkpoint: false)
            : null,
      ),
      const LocalizedText('Rotation'),
      Slider(
        min: -pi,
        max: pi,
        value: layer.rotation.clamp(-pi, pi),
        semanticFormatterCallback: (value) =>
            '${context.miyoriLabel('Rotation')} ${(value * 180 / pi).round()}°',
        onChangeStart: editable ? (_) => _checkpoint() : null,
        onChanged: editable
            ? (value) => _replaceLayer(
                layer.copyWith(rotation: value),
                checkpoint: false,
              )
            : null,
      ),
    ];
  }

  Widget _canvasArea(double edge) => Listener(
    behavior: HitTestBehavior.opaque,
    onPointerDown: (event) {
      if (busy || edge <= 0) return;
      if (arrange) {
        _arrangeDown(event, edge);
        return;
      }
      if (pointer != null || strokes.length >= _maxStrokes) return;
      setState(() {
        pointer = event.pointer;
        current = _Stroke(
          erase ? null : _pens[penIndex],
          erase ? width * 3 : width,
          [_point(event.localPosition, edge)],
        );
      });
    },
    onPointerMove: (event) {
      if (arrange) {
        _arrangeMove(event, edge);
        return;
      }
      final stroke = current;
      if (event.pointer != pointer ||
          stroke == null ||
          stroke.points.length >= _maxPoints) {
        return;
      }
      final point = _point(event.localPosition, edge);
      if ((point - stroke.points.last).distanceSquared >= .00001) {
        setState(() => stroke.points.add(point));
      }
    },
    onPointerUp: (event) {
      if (arrange) return _arrangeUp(event);
      if (event.pointer == pointer) _finish();
    },
    onPointerCancel: (event) {
      if (arrange) return _arrangeUp(event);
      if (event.pointer == pointer) _finish();
    },
    child: Semantics(
      label: context.miyoriLabel('Drawing canvas'),
      child: CustomPaint(
        painter: _DoodlePainter(
          _papers[paperIndex],
          [...strokes, ?current],
          photo: photoImage,
          layers: layers,
          art: art,
          selected: arrange ? selected : null,
          guide: Theme.of(context).colorScheme.primary,
        ),
        size: Size.square(edge),
      ),
    ),
  );

  Future<void> _leave() async {
    if (busy) return;
    if (!dirty || saved) {
      Navigator.of(context).pop();
      return;
    }
    // Strokes are never dropped without a say, like the diary and letters.
    final choice = await showDialog<String>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const LocalizedText('Keep your doodle draft?'),
        content: const LocalizedText(
          'Your drawing is not saved as an entry yet.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, 'edit'),
            child: const LocalizedText('Keep editing'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialog, 'discard'),
            child: const LocalizedText('Discard draft'),
          ),
          FilledButton(
            autofocus: true,
            onPressed: () => Navigator.pop(dialog, 'keep'),
            child: const LocalizedText('Save draft'),
          ),
        ],
      ),
    );
    if (!mounted || choice == null || choice == 'edit') return;
    timer?.cancel();
    if (choice == 'discard') {
      dirty = false;
      saved = true;
      try {
        await world?.writeDraft(draftKey, owner, null);
      } catch (_) {
        // The drawing is still dropped from the screen.
      }
    } else {
      flush();
    }
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final layer = selected == null || selected! >= layers.length
        ? null
        : layers[selected!];
    return PopScope<Object?>(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_leave());
      },
      child: _page(layer),
    );
  }

  Widget _page(PrintLayer? layer) {
    return Frame(
      title: 'Love Doodle',
      localizeTitle: true,
      leading: BackButton(onPressed: _leave),
      actions: [
        IconButton(
          tooltip: context.miyoriLabel('Share image'),
          icon: const Icon(Icons.ios_share),
          onPressed: busy || !loaded ? null : _share,
        ),
      ],
      children: [
        if (!loaded)
          const LinearProgressIndicator()
        else ...[
          TextField(
            controller: title,
            maxLength: 170,
            onChanged: (_) => changed(),
            enabled: !busy,
            decoration: InputDecoration(
              labelText: context.miyoriLabel('Title'),
            ),
          ),
          LayoutBuilder(
            builder: (context, limits) {
              // On a phone on its side the whole canvas fits under the title
              // bar (MINH33-miyori-09).
              final screen = MediaQuery.sizeOf(context).height;
              final edge = min(
                limits.maxWidth.clamp(0.0, 510.0),
                screen < 480 ? max(200.0, screen - kToolbarHeight - 60) : 510.0,
              );
              return Center(
                child: SizedBox.square(
                  dimension: edge,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(20),
                    child: RawGestureDetector(
                      gestures: {
                        EagerGestureRecognizer:
                            GestureRecognizerFactoryWithHandlers<
                              EagerGestureRecognizer
                            >(EagerGestureRecognizer.new, (_) {}),
                      },
                      child: _canvasArea(edge),
                    ),
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              IconButton(
                tooltip: context.miyoriLabel('Undo'),
                icon: const Icon(Icons.undo),
                onPressed: busy || undo.isEmpty && strokes.isEmpty
                    ? null
                    : _undo,
              ),
              IconButton(
                tooltip: context.miyoriLabel('Redo'),
                icon: const Icon(Icons.redo),
                onPressed: busy || redo.isEmpty ? null : _redo,
              ),
              SegmentedButton<bool>(
                segments: [
                  ButtonSegment(
                    value: false,
                    icon: const Icon(Icons.brush_outlined),
                    label: const LocalizedText('Draw'),
                  ),
                  ButtonSegment(
                    value: true,
                    icon: const Icon(Icons.open_with),
                    label: const LocalizedText('Arrange'),
                  ),
                ],
                selected: {arrange},
                onSelectionChanged: busy
                    ? null
                    : (value) => setState(() => arrange = value.single),
              ),
            ],
          ),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              FilterChip(
                label: const LocalizedText('Eraser'),
                selected: erase,
                onSelected: busy
                    ? null
                    : (value) => setState(() {
                        erase = value;
                        arrange = false;
                      }),
              ),
              ActionChip(
                label: const LocalizedText('Add a sparkle'),
                onPressed: busy || strokes.length >= _maxStrokes
                    ? null
                    : () {
                        const center = Offset(.5, .5);
                        _checkpoint();
                        setState(() {
                          strokes.add(
                            _Stroke(_pens[penIndex], width, [
                              center.translate(0, -.15),
                              center.translate(.035, -.035),
                              center.translate(.15, 0),
                              center.translate(.035, .035),
                              center.translate(0, .15),
                              center.translate(-.035, .035),
                              center.translate(-.15, 0),
                              center.translate(-.035, -.035),
                              center.translate(0, -.15),
                            ]),
                          );
                        });
                        changed();
                      },
              ),
              ActionChip(
                avatar: const Icon(Icons.text_fields, size: 18),
                label: const LocalizedText('Text'),
                onPressed: busy || layers.length >= maxDoodleLayers
                    ? null
                    : _addText,
              ),
              ActionChip(
                avatar: const Icon(Icons.emoji_emotions_outlined, size: 18),
                label: const LocalizedText('Sticker'),
                onPressed: busy || layers.length >= maxDoodleLayers
                    ? null
                    : _addSticker,
              ),
            ],
          ),
          if (arrange && layer != null) ..._layerControls(layer),
          if (arrange && layer == null && layers.isNotEmpty)
            const LocalizedText(
              'Tap a text or sticker to move it. Pinch to resize and twist to rotate.',
            ),
          const Section('Pen color', localize: true),
          Wrap(
            spacing: 8,
            children: [
              for (var index = 0; index < _pens.length; index++)
                ChoiceChip(
                  showCheckmark: false,
                  avatar: ChipMark(
                    selected: !erase && index == penIndex,
                    color: _pens[index],
                  ),
                  label: LocalizedText(_penNames[index]),
                  selected: !erase && index == penIndex,
                  onSelected: busy
                      ? null
                      : (_) => setState(() {
                          penIndex = index;
                          erase = false;
                          arrange = false;
                        }),
                ),
            ],
          ),
          Slider(
            min: .005,
            max: .04,
            value: width,
            divisions: 7,
            label: context.miyoriLabel('Pen width'),
            onChanged: busy ? null : (value) => setState(() => width = value),
          ),
          const Section('Background', localize: true),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (var index = 0; index < _papers.length; index++)
                ChoiceChip(
                  label: LocalizedText(_paperNames[index]),
                  selected: photo == null && index == paperIndex,
                  onSelected: busy
                      ? null
                      : (_) {
                          setState(() => paperIndex = index);
                          if (photo != null) {
                            unawaited(_usePhoto(null));
                          } else {
                            changed();
                          }
                        },
                ),
            ],
          ),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              ActionChip(
                avatar: const Icon(Icons.add_photo_alternate_outlined),
                label: const LocalizedText('Draw on a photo'),
                onPressed: busy ? null : () => _choosePhoto(memory: false),
              ),
              ActionChip(
                avatar: const Icon(Icons.photo_album_outlined),
                label: const LocalizedText('From Memories'),
                onPressed: busy ? null : () => _choosePhoto(memory: true),
              ),
              if (photo != null)
                ActionChip(
                  avatar: const Icon(Icons.hide_image_outlined),
                  label: const LocalizedText('Remove photo'),
                  onPressed: busy ? null : () => _usePhoto(null),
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
          FilledButton(
            onPressed: busy ? null : _save,
            child: LocalizedText(busy ? 'Rendering drawing…' : 'Save'),
          ),
        ],
      ],
    );
  }
}

class _DoodlePainter extends CustomPainter {
  const _DoodlePainter(
    this.background,
    this.strokes, {
    this.photo,
    this.layers = const [],
    this.art = const {},
    this.selected,
    this.guide,
  });
  final Color background;
  final List<_Stroke> strokes;
  final ui.Image? photo;
  final List<PrintLayer> layers;
  final Map<String, ui.Image> art;
  final int? selected;
  final Color? guide;

  @override
  void paint(Canvas canvas, Size size) {
    final bounds = Offset.zero & size;
    canvas.drawRect(bounds, Paint()..color = background);
    final image = photo;
    if (image != null) {
      final source = Size(image.width.toDouble(), image.height.toDouble());
      final fitted = applyBoxFit(BoxFit.cover, source, size);
      canvas.drawImageRect(
        image,
        Alignment.center.inscribe(fitted.source, Offset.zero & source),
        bounds,
        Paint()..filterQuality = FilterQuality.medium,
      );
    }
    canvas.saveLayer(bounds, Paint());
    for (final stroke in strokes) {
      Offset at(Offset point) =>
          Offset(point.dx * size.width, point.dy * size.height);
      final color = stroke.color;
      final brush = Paint()
        ..color = color ?? const Color(0xff000000)
        ..strokeWidth = stroke.width * size.shortestSide
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..blendMode = color == null ? BlendMode.clear : BlendMode.srcOver;
      if (stroke.points.length == 1) {
        canvas.drawCircle(
          at(stroke.points.first),
          brush.strokeWidth / 2,
          brush,
        );
      } else {
        final path = Path()..addPolygon(stroke.points.map(at).toList(), false);
        brush.style = PaintingStyle.stroke;
        canvas.drawPath(path, brush);
      }
    }
    canvas.restore();
    if (layers.isNotEmpty) {
      paintPrintLayers(canvas, size, layers, art: art);
      final index = selected, color = guide;
      if (index != null && color != null && index < layers.length) {
        final layer = layers[index];
        canvas.save();
        canvas.translate(layer.x * size.width, layer.y * size.height);
        canvas.rotate(layer.rotation);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            printLayerBounds(layer, size).inflate(5),
            const Radius.circular(4),
          ),
          Paint()
            ..color = color
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2,
        );
        canvas.restore();
      }
    }
  }

  @override
  bool shouldRepaint(_DoodlePainter oldDelegate) => true;
}
