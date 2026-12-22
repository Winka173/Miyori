import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../core/domain.dart';
import '../core/print_layers.dart';
import 'design.dart';
import 'field_dialog.dart';
import 'strings.dart';

class PrintLayersEditor extends StatefulWidget {
  const PrintLayersEditor({
    super.key,
    required this.backdrop,
    required this.printSize,
    required this.layers,
    required this.onChange,
  });

  final Uint8List backdrop;
  final Size printSize;
  final List<PrintLayer> layers;
  final void Function(List<PrintLayer> layers, bool checkpoint) onChange;

  @override
  State<PrintLayersEditor> createState() => _PrintLayersEditorState();
}

class _PrintLayersEditorState extends State<PrintLayersEditor> {
  late final _layers = [...widget.layers];
  late int? _selected = _layers.isEmpty ? null : _layers.length - 1;
  PrintLayer? _gestureOriginal;
  Offset? _gestureAnchor;
  bool _firstUpdate = true;
  Map<String, ui.Image> _art = const {};
  bool _drawing = false;
  Color _brush = ink;
  double _brushWidth = .01;
  int? _stroking;
  Offset? _lastPoint;

  @override
  void initState() {
    super.initState();
    _loadArt();
  }

  void _loadArt() {
    final layers = List.of(_layers);
    loadPrintStickers(layers).then((art) {
      if (mounted) setState(() => _art = art);
    });
  }

  void _replace(PrintLayer layer, {bool checkpoint = true}) {
    final index = _selected!;
    setState(() => _layers[index] = layer);
    widget.onChange(List.of(_layers), checkpoint);
  }

  void _append(PrintLayer layer) {
    if (_layers.length >= maxPrintLayers) return;
    setState(() {
      _layers.add(layer);
      _selected = _layers.length - 1;
    });
    widget.onChange(List.of(_layers), true);
    if (layer.art != null) _loadArt();
  }

  void _reorder(int direction) {
    final from = _selected!;
    final to = from + direction;
    setState(() {
      _layers.insert(to, _layers.removeAt(from));
      _selected = to;
    });
    widget.onChange(List.of(_layers), true);
  }

  void _remove() {
    final index = _selected!;
    setState(() {
      _layers.removeAt(index);
      _selected = _layers.isEmpty ? null : min(index, _layers.length - 1);
    });
    widget.onChange(List.of(_layers), true);
  }

  Future<String?> _editText([String initial = '']) async {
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

  Future<void> _add(String kind) async {
    if (kind == 'Doodle') {
      final current = _selected == null ? null : _layers[_selected!];
      setState(() {
        _drawing = true;
        if (current != null && !current.doodle) _selected = null;
      });
      return;
    }
    final text = switch (kind) {
      'Sticker' => await showDialog<String>(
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
                        borderRadius: BorderRadius.circular(12),
                        onTap: () => Navigator.pop(context, 'art:$id'),
                        child: Padding(
                          padding: const EdgeInsets.all(4),
                          child: Image.asset(
                            'assets/illustrations/keobong/stickers/sticker-$id.webp',
                            width: 52,
                            height: 52,
                            cacheWidth: 156,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            for (final entry in const {
              '✦': 'Sparkle',
              '✿': 'Flower',
              '☾': 'Moon',
              '♡': 'Heart',
              '❄': 'Snowflake',
              '⌁': 'Ribbon',
            }.entries)
              SimpleDialogOption(
                onPressed: () => Navigator.pop(context, entry.key),
                child: Text(
                  '${entry.key}   ${context.miyoriLabel(entry.value)}',
                ),
              ),
          ],
        ),
      ),
      'Date stamp' => dayKey(DateTime.now()),
      _ => await _editText(),
    };
    if (!mounted || text == null || text.isEmpty) return;
    if (text.startsWith('art:')) {
      final id = text.substring(4);
      _append(PrintLayer(printStickers[id]!.$1, art: id, scale: .12));
      return;
    }
    _append(PrintLayer(text, scale: kind == 'Sticker' ? .12 : .065));
  }

  void _start(ScaleStartDetails details, Size viewport) {
    final size = widget.printSize;
    final point = Offset(
      details.localFocalPoint.dx * size.width / viewport.width,
      details.localFocalPoint.dy * size.height / viewport.height,
    );
    final hit = hitPrintLayer(point, size, _layers);
    setState(() => _selected = hit);
    if (hit == null || _layers[hit].locked) {
      _gestureOriginal = null;
      return;
    }
    _gestureOriginal = _layers[hit];
    _gestureAnchor = details.localFocalPoint;
    _firstUpdate = true;
  }

  void _transform(ScaleUpdateDetails details, Size viewport) {
    final start = _gestureOriginal;
    final anchor = _gestureAnchor;
    if (start == null || anchor == null) return;
    final delta = details.localFocalPoint - anchor;
    double snap(double value) =>
        (value - .5).abs() < .016 ? .5 : value.clamp(.03, .97);
    final rotation = (start.rotation + details.rotation + pi) % (2 * pi) - pi;
    _replace(
      start.copyWith(
        x: snap(start.x + delta.dx / viewport.width),
        y: snap(start.y + delta.dy / viewport.height),
        scale: (start.scale * details.scale).clamp(.025, .23),
        rotation: rotation,
      ),
      checkpoint: _firstUpdate,
    );
    _firstUpdate = false;
  }

  Widget _control(
    String name,
    double value,
    double low,
    double high,
    ValueChanged<double> change,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(context.miyoriLabel(name)),
        Slider(
          value: value,
          min: low,
          max: high,
          divisions: 40,
          semanticFormatterCallback: (value) => MiyoriStrings.of(context)
              .percent(
                context.miyoriLabel(name),
                ((value - low) * 100 / (high - low)).round(),
              ),
          onChangeStart: (_) {
            _activeSlider = name;
            _sliderCheckpoint = true;
          },
          onChanged: (value) {
            if (_activeSlider != name) _sliderCheckpoint = true;
            change(value);
          },
          onChangeEnd: (_) => _activeSlider = null,
        ),
      ],
    );
  }

  String? _activeSlider;
  bool _sliderCheckpoint = true;

  void _slide(PrintLayer layer) {
    _replace(layer, checkpoint: _sliderCheckpoint);
    _sliderCheckpoint = false;
  }

  void _moveFromTap(TapUpDetails details, Size viewport) {
    final size = widget.printSize;
    setState(
      () => _selected = hitPrintLayer(
        Offset(
          details.localPosition.dx * size.width / viewport.width,
          details.localPosition.dy * size.height / viewport.height,
        ),
        size,
        _layers,
      ),
    );
  }

  static const _palette = {
    'White': Colors.white,
    'Ink': ink,
    'Apricot': apricot,
    'Mint': mint,
    'Lavender': lavender,
  };

  Offset _printPoint(Offset local, Size viewport) => Offset(
    local.dx * widget.printSize.width / viewport.width,
    local.dy * widget.printSize.height / viewport.height,
  );

  static int _points(PrintLayer layer) =>
      layer.strokes.fold(0, (total, stroke) => total + stroke.points.length);

  void _strokeStart(DragStartDetails details, Size viewport) {
    final size = widget.printSize;
    final point = _printPoint(details.localPosition, viewport);
    final current = _selected == null ? null : _layers[_selected!];
    _stroking = null;
    if (current != null &&
        current.doodle &&
        !current.locked &&
        current.strokes.length < maxDoodleStrokes &&
        _points(current) < maxDoodlePoints) {
      final stroke = PrintStroke(
        [doodlePoint(current, point, size)],
        color: _brush,
        width: _brushWidth,
      );
      _replace(current.copyWith(strokes: [...current.strokes, stroke]));
    } else if (_layers.length < maxPrintLayers) {
      _append(
        PrintLayer.doodle([
          PrintStroke(
            [Offset(point.dx / size.width, point.dy / size.height)],
            color: _brush,
            width: _brushWidth,
          ),
        ]),
      );
    } else {
      return;
    }
    _stroking = _selected;
    _lastPoint = point;
  }

  void _strokeUpdate(DragUpdateDetails details, Size viewport) {
    final index = _stroking;
    final last = _lastPoint;
    if (index == null || last == null || index >= _layers.length) return;
    final size = widget.printSize;
    final point = _printPoint(details.localPosition, viewport);
    if ((point - last).distance < size.width * .004) return;
    final layer = _layers[index];
    final stroke = layer.strokes.last;
    if (stroke.points.length >= maxStrokePoints ||
        _points(layer) >= maxDoodlePoints) {
      return;
    }
    _lastPoint = point;
    setState(
      () => _layers[index] = layer.copyWith(
        strokes: [
          ...layer.strokes.take(layer.strokes.length - 1),
          stroke.add(doodlePoint(layer, point, size)),
        ],
      ),
    );
    widget.onChange(List.of(_layers), false);
  }

  void _undoStroke() {
    final index = _selected;
    if (index == null) return;
    final layer = _layers[index];
    if (!layer.doodle || layer.locked) return;
    if (layer.strokes.length == 1) {
      _remove();
    } else {
      _replace(
        layer.copyWith(
          strokes: layer.strokes.take(layer.strokes.length - 1).toList(),
        ),
      );
    }
  }

  List<Widget> _drawControls(PrintLayer? layer) => [
    const LocalizedText(
      'Draw on the print with your finger. Your strokes form a doodle layer you can move, resize and rotate later.',
    ),
    const SizedBox(height: 8),
    Wrap(
      spacing: 8,
      children: [
        for (final color in _palette.entries)
          ChoiceChip(
            showCheckmark: false,
            avatar: ChipMark(
              selected: _brush == color.value,
              color: color.value,
            ),
            label: LocalizedText(color.key),
            selected: _brush == color.value,
            onSelected: (_) => setState(() => _brush = color.value),
          ),
      ],
    ),
    Text(context.miyoriLabel('Brush size')),
    Slider(
      value: _brushWidth,
      min: minDoodleWidth,
      max: maxDoodleWidth,
      divisions: 20,
      semanticFormatterCallback: (value) =>
          '${context.miyoriLabel('Brush size')} ${((value - minDoodleWidth) * 100 / (maxDoodleWidth - minDoodleWidth)).round()}%',
      onChanged: (value) => setState(() => _brushWidth = value),
    ),
    Wrap(
      spacing: 8,
      children: [
        OutlinedButton.icon(
          onPressed: layer != null && layer.doodle && !layer.locked
              ? _undoStroke
              : null,
          icon: const Icon(Icons.undo),
          label: const LocalizedText('Undo last stroke'),
        ),
        FilledButton.icon(
          onPressed: () => setState(() => _drawing = false),
          icon: const Icon(Icons.check),
          label: const LocalizedText('Done drawing'),
        ),
      ],
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final index = _selected;
    final layer = index == null ? null : _layers[index];
    final editable = layer != null && !layer.locked;
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const LocalizedText('Print layers'),
        actions: [
          PopupMenuButton<String>(
            tooltip: context.miyoriLabel('Add layer'),
            icon: const Icon(Icons.add),
            enabled: _layers.length < maxPrintLayers,
            onSelected: _add,
            itemBuilder: (_) => [
              for (final kind in ['Text', 'Sticker', 'Date stamp', 'Doodle'])
                PopupMenuItem(value: kind, child: LocalizedText(kind)),
            ],
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            SizedBox(
              height: min(MediaQuery.sizeOf(context).height * .4, 420),
              child: Center(
                child: AspectRatio(
                  aspectRatio: widget.printSize.aspectRatio,
                  child: LayoutBuilder(
                    builder: (context, bounds) {
                      final viewport = Size(bounds.maxWidth, bounds.maxHeight);
                      return GestureDetector(
                        key: const ValueKey('print-layer-canvas'),
                        behavior: HitTestBehavior.opaque,
                        onTapUp: _drawing
                            ? null
                            : (details) => _moveFromTap(details, viewport),
                        onPanStart: _drawing
                            ? (details) => _strokeStart(details, viewport)
                            : null,
                        onPanUpdate: _drawing
                            ? (details) => _strokeUpdate(details, viewport)
                            : null,
                        onPanEnd: _drawing ? (_) => _stroking = null : null,
                        onScaleStart: _drawing
                            ? null
                            : (details) => _start(details, viewport),
                        onScaleUpdate: _drawing
                            ? null
                            : (details) => _transform(details, viewport),
                        onScaleEnd: _drawing
                            ? null
                            : (_) => _gestureOriginal = null,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            Image.memory(
                              widget.backdrop,
                              fit: BoxFit.fill,
                              excludeFromSemantics: true,
                            ),
                            CustomPaint(
                              painter: _LayersPainter(
                                widget.printSize,
                                List.of(_layers),
                                index,
                                theme.colorScheme.primary,
                                _art,
                              ),
                            ),
                          ],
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
                  14,
                  20,
                  16 + MediaQuery.viewInsetsOf(context).bottom,
                ),
                children: [
                  if (_layers.isEmpty)
                    const LocalizedText(
                      'Add text, a sticker, a date stamp or a doodle.',
                    ),
                  if (_layers.isNotEmpty)
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        for (final i in List.generate(
                          _layers.length,
                          (i) => i,
                        ).reversed)
                          ChoiceChip(
                            selected: index == i,
                            showCheckmark: !_layers[i].locked,
                            avatar: _layers[i].locked
                                ? const Icon(Icons.lock_outline, size: 18)
                                : null,
                            label: Text(
                              _layers[i].doodle
                                  ? context.miyoriLabel('Doodle')
                                  : _layers[i].text,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            onSelected: (_) => setState(() => _selected = i),
                          ),
                      ],
                    ),
                  if (_drawing) ..._drawControls(layer),
                  if (layer != null && !_drawing) ...[
                    Wrap(
                      spacing: 4,
                      children: [
                        IconButton(
                          tooltip: context.miyoriLabel(
                            layer.locked ? 'Unlock layer' : 'Lock layer',
                          ),
                          onPressed: () =>
                              _replace(layer.copyWith(locked: !layer.locked)),
                          icon: Icon(
                            layer.locked ? Icons.lock_open : Icons.lock_outline,
                          ),
                        ),
                        IconButton(
                          tooltip: context.miyoriLabel('Bring layer forward'),
                          onPressed: editable && index! < _layers.length - 1
                              ? () => _reorder(1)
                              : null,
                          icon: const Icon(Icons.arrow_upward),
                        ),
                        IconButton(
                          tooltip: context.miyoriLabel('Send layer backward'),
                          onPressed: editable && index! > 0
                              ? () => _reorder(-1)
                              : null,
                          icon: const Icon(Icons.arrow_downward),
                        ),
                        IconButton(
                          tooltip: context.miyoriLabel('Duplicate layer'),
                          onPressed: _layers.length == maxPrintLayers
                              ? null
                              : () => _append(
                                  layer.copyWith(
                                    x: (layer.x + .036).clamp(.03, .97),
                                    y: (layer.y + .025).clamp(.03, .97),
                                    locked: false,
                                  ),
                                ),
                          icon: const Icon(Icons.copy_outlined),
                        ),
                        IconButton(
                          tooltip: context.miyoriLabel('Delete layer'),
                          onPressed: editable ? _remove : null,
                          icon: const Icon(Icons.delete_outline),
                        ),
                      ],
                    ),
                    if (editable && layer.doodle)
                      OutlinedButton.icon(
                        onPressed: () => setState(() => _drawing = true),
                        icon: const Icon(Icons.draw_outlined),
                        label: const LocalizedText('Draw more'),
                      ),
                    if (editable && !layer.doodle) ...[
                      OutlinedButton.icon(
                        onPressed: () async {
                          final text = await _editText(layer.text);
                          if (mounted && text != null && text.isNotEmpty) {
                            _replace(layer.copyWith(text: text));
                          }
                        },
                        icon: const Icon(Icons.edit_outlined),
                        label: const LocalizedText('Edit layer text'),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        children: [
                          for (final color in _palette.entries)
                            ChoiceChip(
                              showCheckmark: false,
                              avatar: ChipMark(
                                selected: layer.color == color.value,
                                color: color.value,
                              ),
                              label: LocalizedText(color.key),
                              selected: layer.color == color.value,
                              onSelected: (_) =>
                                  _replace(layer.copyWith(color: color.value)),
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        children: [
                          for (final font in printLayerFonts)
                            ChoiceChip(
                              label: Text(
                                font,
                                style: TextStyle(fontFamily: font),
                              ),
                              selected: layer.font == font,
                              onSelected: (_) =>
                                  _replace(layer.copyWith(font: font)),
                            ),
                        ],
                      ),
                      Wrap(
                        spacing: 8,
                        children: [
                          for (final align in const {
                            TextAlign.left: 'Left',
                            TextAlign.center: 'Center',
                            TextAlign.right: 'Right',
                          }.entries)
                            ChoiceChip(
                              label: LocalizedText(align.value),
                              selected: layer.align == align.key,
                              onSelected: (_) =>
                                  _replace(layer.copyWith(align: align.key)),
                            ),
                        ],
                      ),
                      SwitchListTile(
                        title: const LocalizedText('Text shadow'),
                        contentPadding: EdgeInsets.zero,
                        value: layer.shadow,
                        onChanged: (value) =>
                            _replace(layer.copyWith(shadow: value)),
                      ),
                    ],
                    if (editable) ...[
                      _control(
                        'Horizontal position',
                        layer.x,
                        .03,
                        .97,
                        (v) => _slide(layer.copyWith(x: v)),
                      ),
                      _control(
                        'Vertical position',
                        layer.y,
                        .03,
                        .97,
                        (v) => _slide(layer.copyWith(y: v)),
                      ),
                      _control(
                        'Size',
                        layer.scale,
                        .025,
                        .23,
                        (v) => _slide(layer.copyWith(scale: v)),
                      ),
                      _control(
                        'Rotation',
                        layer.rotation,
                        -pi,
                        pi,
                        (v) => _slide(layer.copyWith(rotation: v)),
                      ),
                      _control(
                        'Opacity',
                        layer.opacity,
                        .15,
                        1,
                        (v) => _slide(layer.copyWith(opacity: v)),
                      ),
                    ],
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LayersPainter extends CustomPainter {
  const _LayersPainter(
    this.printSize,
    this.layers,
    this.selected,
    this.guide,
    this.art,
  );
  final Size printSize;
  final List<PrintLayer> layers;
  final int? selected;
  final Color guide;
  final Map<String, ui.Image> art;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / printSize.width, size.height / printSize.height);
    paintPrintLayers(
      canvas,
      printSize,
      layers,
      selected: selected,
      guide: guide,
      art: art,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_LayersPainter old) =>
      old.layers != layers ||
      old.selected != selected ||
      old.guide != guide ||
      old.art != art ||
      old.printSize != printSize;
}
