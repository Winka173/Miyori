import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import '../core/composition.dart';
import '../core/domain.dart';
import '../core/model.dart';
import '../core/print_layers.dart';
import 'avatar_art.dart';
import 'design.dart';
import 'strings.dart';
import 'forms.dart';
import 'paywall.dart';
import 'print_frame_crop.dart';
import 'print_layers_editor.dart';
import '../core/cloud_avatar.dart';

const _knobs = {
  'Brightness': (-60.0, 60.0, 0.0),
  'Contrast': (.55, 1.65, 1.0),
  'Saturation': (0.0, 2.0, 1.0),
  'Warmth': (-50.0, 50.0, 0.0),
  'Border': (11.0, 30.0, 18.0),
  'Grain': (0.0, 1.0, 0.0),
  'Blur': (0.0, 5.0, 0.0),
  'Vignette': (0.0, .8, 0.0),
};
const _advanced = {'Grain', 'Blur', 'Vignette'};
const _filters = ['Original', 'Monochrome', 'Honey', 'Faded', 'Cool blue'];
const _decorations = {
  '': 'None',
  '✿': 'Flower',
  '✦': 'Sparkle',
  '☾': 'Moon',
  '♡': 'Heart',
  '❄': 'Snowflake',
  'Our avatars': 'Our avatars',
};

class PrintEditor extends StatefulWidget {
  const PrintEditor(this.item, {super.key, this.sourceFiles, this.onPublish});
  final Entry item;
  final Map<String, File>? sourceFiles;
  final Future<void> Function(File print)? onPublish;
  @override
  State<PrintEditor> createState() => _PrintEditorState();
}

class _PrintEditorState extends State<PrintEditor> with WidgetsBindingObserver {
  final _undo = <Json>[], _redo = <Json>[];
  final _caption = TextEditingController();
  final _values = {for (final item in _knobs.entries) item.key: item.value.$3};
  final _frames = <int, PrintFrameEdit>{};
  List<PrintLayer> _layers = [];
  PrintTemplate _template = templates.first;
  String _filter = 'Original', _decoration = '';
  bool _stamp = false, _busy = false, _loading = true, _saved = false;
  bool _dirty = false, _previewCurrent = false, _draftError = false;
  Color? _background;
  Uint8List? _preview;
  int _selected = 0;
  World? _world;
  late final String _owner;
  Timer? _timer;
  Json? _captionStart;

  String get _key => 'draft/print/${widget.item.id}';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_world != null) return;
    final world = WorldScope.of(context);
    _world = world;
    _owner = world.me;
    unawaited(_restore(world));
  }

  Future<void> _restore(World world) async {
    Json? recipe;
    var failed = false;
    try {
      final local = await world.vault.setting(_key, <String, dynamic>{});
      final stored = local['base'] == widget.item.operation
          ? local['recipe']
          : widget.item.data['printRecipe'];
      if (stored is Map<String, dynamic>) recipe = stored;
    } catch (_) {
      failed = true;
    }
    if (!mounted) return;
    setState(() {
      if (recipe != null) _load(recipe);
      _draftError = failed;
      _loading = false;
    });
  }

  Json _recipe({bool includeFrames = true}) => {
    'template': _template.name,
    'caption': _caption.text,
    'values': {..._values},
    'filter': _filter,
    'sticker': _decoration,
    'stamp': _stamp,
    'background': _background?.toARGB32(),
    if (includeFrames)
      'frames': {
        for (final frame in _frames.entries)
          '${frame.key}': frame.value.toJson(),
      },
    if (includeFrames)
      'layers': _layers.map((layer) => layer.toJson()).toList(),
  };

  void _load(Json recipe, {bool includeFrames = true}) {
    _template =
        templates.where((e) => e.name == recipe['template']).firstOrNull ??
        templates.first;
    final caption = recipe['caption'];
    _caption.text = caption is String
        ? caption.characters.take(100).toString()
        : '';
    final values = recipe['values'];
    for (final item in _knobs.entries) {
      final value = values is Map ? values[item.key] : null;
      final (low, high, initial) = item.value;
      _values[item.key] = value is num && value.isFinite
          ? value.toDouble().clamp(low, high)
          : initial;
    }
    final filter = recipe['filter'], sticker = recipe['sticker'];
    _filter = filter is String && _filters.contains(filter)
        ? filter
        : 'Original';
    _decoration = sticker is String && _decorations.containsKey(sticker)
        ? sticker
        : '';
    _stamp = recipe['stamp'] == true;
    final background = recipe['background'];
    _background =
        background is int && background >= 0 && background <= 0xffffffff
        ? Color(background)
        : null;
    if (!includeFrames) return;
    _layers = PrintLayer.read(recipe['layers']);
    _frames.clear();
    final frames = recipe['frames'];
    if (frames is Map) {
      for (var index = 0; index < 8; index++) {
        final data = frames['$index'];
        if (data != null) _frames[index] = PrintFrameEdit.fromJson(data);
      }
    }
  }

  void _remember(Json previous) {
    _undo.add(previous);
    if (_undo.length > 24) _undo.removeAt(0);
    _redo.clear();
  }

  void _finishCaption() {
    final previous = _captionStart;
    _captionStart = null;
    if (previous != null && previous['caption'] != _caption.text) {
      _remember(previous);
    }
  }

  void _checkpoint() {
    _finishCaption();
    _remember(_recipe());
  }

  void _change(VoidCallback change, {bool checkpoint = true}) {
    if (_loading || _busy) return;
    setState(() {
      if (checkpoint) _checkpoint();
      change();
      _changed();
    });
  }

  void _history({required bool redo}) {
    if (_busy) return;
    _finishCaption();
    final from = redo ? _redo : _undo, to = redo ? _undo : _redo;
    if (from.isEmpty) return;
    setState(() {
      to.add(_recipe());
      _load(from.removeLast());
      _changed();
    });
  }

  void _changed() {
    _previewCurrent = false;
    _dirty = true;
    _timer?.cancel();
    _timer = Timer(
      const Duration(milliseconds: 400),
      () => unawaited(_saveDraft()),
    );
  }

  Future<void> _saveDraft() async {
    _timer?.cancel();
    if (_saved || !_dirty) return;
    _dirty = false;
    try {
      await _world!.writeDraft(_key, _owner, {
        'base': widget.item.operation,
        'recipe': _recipe(),
      });
      if (mounted && _draftError) setState(() => _draftError = false);
    } catch (_) {
      _dirty = true;
      if (mounted) setState(() => _draftError = true);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      unawaited(_saveDraft());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_saveDraft());
    _caption.dispose();
    super.dispose();
  }

  List<String> _sources() {
    final item = widget.item;
    final first = List<String>.from(item.data['first'] as List? ?? const []);
    final second = List<String>.from(item.data['second'] as List? ?? const []);
    if (second.isEmpty) return first;
    if (first.length != second.length) return [];
    return [
      for (var i = 0; i < first.length; i++) ...[first[i], second[i]],
    ];
  }

  bool _unlocked(PrintTemplate template, bool premium) => templateUnlocked(
    template,
    premium: premium,
    start: _world!.relationshipStart,
  );

  PrintTemplate _availableTemplate(bool premium) =>
      _unlocked(_template, premium) ? _template : templates.first;

  File _sourceFile(String name) =>
      widget.sourceFiles?[name] ?? _world!.vault.file(name);

  Future<Uint8List> _compose(
    List<String> sources, {
    required bool premium,
    required int width,
    bool includeLayers = true,
  }) async {
    final world = _world!;
    final item = widget.item;
    for (final name in sources) {
      final exists = widget.sourceFiles != null
          ? await _sourceFile(name).exists()
          : await world.getMedia(item, name);
      if (!exists) {
        throw const FormatException(
          'A source frame is missing. Import the original session package before rendering.',
        );
      }
    }
    final filter = !premium && _filters.indexOf(_filter) >= 3
        ? 'Original'
        : _filter;
    final decoration = _decoration == 'Our avatars'
        ? await renderAvatarImage(
            Json.from(myAvatar(world) ?? const {}),
            Json.from(partnerAvatar(world) ?? {'clothes': 1, 'skin': 2}),
            'Hugging',
            size: 256,
          )
        : null;
    try {
      return await composePrint(
        sources.map(_sourceFile).toList(),
        PrintStyle(
          _availableTemplate(premium),
          caption: _caption.text,
          sticker: _decoration,
          date: _stamp ? dayKey(DateTime.now()) : '',
          filter: filter,
          background: _background,
          frames: Map.of(_frames),
          layers: includeLayers ? _layers : const [],
          brightness: _values['Brightness']!,
          contrast: _values['Contrast']!,
          saturation: _values['Saturation']!,
          warmth: _values['Warmth']!,
          grain: premium ? _values['Grain']! : 0,
          blur: premium ? _values['Blur']! : 0,
          vignette: premium ? _values['Vignette']! : 0,
          border: _values['Border']!,
        ),
        width: width,
        decoration: decoration,
      );
    } finally {
      decoration?.dispose();
    }
  }

  Future<void> _render(List<String> sources, {required bool finalize}) async {
    if (_busy) return;
    final world = _world!;
    final premium = PremiumScope.of(context).active;
    _finishCaption();
    setState(() => _busy = true);
    await protect(context, () async {
      final bytes = await _compose(
        sources,
        premium: premium,
        width: finalize ? (premium ? 2000 : 1200) : 480,
      );
      if (!mounted) return;
      if (finalize) {
        await _export(world, widget.item, sources, bytes);
      } else {
        setState(() {
          _preview = bytes;
          _previewCurrent = true;
        });
      }
    });
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _openLayers(List<String> sources, bool premium) async {
    _finishCaption();
    setState(() => _busy = true);
    await protect(context, () async {
      final backdrop = await _compose(
        sources,
        premium: premium,
        width: 680,
        includeLayers: false,
      );
      if (!mounted) return;
      final geometry = PrintGeometry(
        _availableTemplate(premium).layout,
        sources.length,
        _values['Border']!,
      );
      setState(() => _busy = false);
      await page(
        context,
        PrintLayersEditor(
          backdrop: backdrop,
          printSize: geometry.size,
          layers: _layers,
          onChange: (layers, checkpoint) =>
              _change(() => _layers = layers, checkpoint: checkpoint),
        ),
      );
    });
    if (mounted && _busy) setState(() => _busy = false);
  }

  Future<void> _cropFrame(
    List<String> sources,
    bool premium,
    PrintFrameEdit edit,
  ) async {
    final index = _selected;
    final geometry = PrintGeometry(
      _availableTemplate(premium).layout,
      sources.length,
      _values['Border']!,
    );
    final cropped = await showDialog<PrintFrameEdit>(
      context: context,
      builder: (_) => PrintFrameCrop(
        file: _sourceFile(sources[index]),
        frameSize: geometry.frame(index).size,
        initial: edit,
        mirrored: geometry.mirrored(index),
      ),
    );
    if (mounted && cropped != null && cropped != edit) {
      _change(() => _frames[index] = cropped);
    }
  }

  Future<void> _export(
    World world,
    Entry item,
    List<String> sources,
    Uint8List bytes,
  ) async {
    final directory = await getTemporaryDirectory();
    final temporary = File('${directory.path}/miyori-print-${uuid.v4()}.png');
    String? imported;
    var committed = false;
    try {
      await temporary.writeAsBytes(bytes, flush: true);
      if (widget.onPublish case final publish?) {
        await _saveDraft();
        await publish(temporary);
        if (mounted) Navigator.pop(context);
        return;
      }
      final name = imported = await world.vault.importFile(temporary.path);
      final oldResult = item.data['result'];
      await world.save(
        item.kind,
        {
          'phase': SessionPhase.completed.name,
          'result': name,
          'media': {
            ...item.media.where((e) => e != oldResult || sources.contains(e)),
            name,
          }.toList(),
          'printRecipe': _recipe(),
        },
        id: item.id,
        merge: true,
        expectedOperation: item.operation,
      );
      _saved = committed = true;
      await world.writeDraft(_key, _owner, null).catchError((Object _) {});
      if (mounted) Navigator.pop(context);
    } finally {
      await _deleteFile(temporary);
      if (!committed && imported != null) {
        await _deleteFile(world.vault.file(imported));
        await _deleteFile(world.vault.thumbnail(imported));
      }
    }
  }

  Future<void> _deleteFile(File file) async {
    try {
      await file.delete();
    } on FileSystemException {
      // Temporary files can be reclaimed by the system.
    }
  }

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final premium = PremiumScope.of(context).active;
    final strings = MiyoriStrings.of(context);
    if (_loading) {
      return Frame(
        title: context.miyoriLabel('Print studio'),
        children: const [Skeleton(height: 240, radius: 16)],
      );
    }
    final sources = _sources();
    if (![2, 4, 6, 8].contains(sources.length)) {
      return Frame(
        title: context.miyoriLabel('Print studio'),
        children: const [
          LocalizedText('The session needs matching source frames.'),
        ],
      );
    }
    final edit = _frames[_selected] ?? const PrintFrameEdit();
    final favorites = List<String>.from(
      world.preferences['printFavorites'] as List? ?? const [],
    );
    final saved = world.list('booth_template');
    final advancedLocked = !premium && _filters.indexOf(_filter) >= 3;

    return PopScope(
      canPop: !_busy,
      child: Frame(
        title: context.miyoriLabel('Print studio'),
        actions: [
          IconButton(
            tooltip: context.miyoriLabel('Undo'),
            icon: const Icon(Icons.undo),
            onPressed: _busy || (_undo.isEmpty && _captionStart == null)
                ? null
                : () => _history(redo: false),
          ),
          IconButton(
            tooltip: context.miyoriLabel('Redo'),
            icon: const Icon(Icons.redo),
            onPressed: _busy || _redo.isEmpty
                ? null
                : () => _history(redo: true),
          ),
        ],
        children: [
          if (_preview != null)
            Image.memory(
              _preview!,
              height: 300,
              fit: BoxFit.contain,
              gaplessPlayback: true,
              semanticLabel: context.miyoriLabel('Photobooth print preview'),
            ),
          if (_preview != null && !_previewCurrent)
            const LocalizedText('Render again to see the latest edits.'),
          OutlinedButton.icon(
            onPressed: _busy ? null : () => _render(sources, finalize: false),
            icon: const Icon(Icons.visibility_outlined),
            label: LocalizedText(
              _preview == null ? 'Render preview' : 'Refresh preview',
            ),
          ),
          if (_draftError)
            const LocalizedText(
              'Draft storage needs attention. Keep this editor open until your changes save.',
            ),
          Section(context.miyoriLabel('Frames')),
          Wrap(
            spacing: 8,
            children: [
              for (var i = 0; i < sources.length; i++)
                ChoiceChip(
                  label: Text(strings.printFrame(i + 1)),
                  selected: _selected == i,
                  onSelected: _busy
                      ? null
                      : (_) => setState(() => _selected = i),
                ),
            ],
          ),
          Text(strings.frameRotation(_selected + 1, edit.turns * 90)),
          OutlinedButton.icon(
            onPressed: _busy ? null : () => _cropFrame(sources, premium, edit),
            icon: const Icon(Icons.crop),
            label: const LocalizedText('Crop selected frame'),
          ),
          Wrap(
            spacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: _busy
                    ? null
                    : () => _change(
                        () => _frames[_selected] = edit.copyWith(
                          turns: (edit.turns + 1) % 4,
                        ),
                      ),
                icon: const Icon(Icons.rotate_right),
                label: const LocalizedText('Rotate'),
              ),
              FilterChip(
                label: const LocalizedText('Flip'),
                selected: edit.flip,
                onSelected: _busy
                    ? null
                    : (value) => _change(
                        () => _frames[_selected] = edit.copyWith(flip: value),
                      ),
              ),
              FilterChip(
                label: const LocalizedText('Fit inside frame'),
                selected: edit.fit,
                onSelected: _busy
                    ? null
                    : (value) => _change(
                        () => _frames[_selected] = edit.copyWith(fit: value),
                      ),
              ),
              TextButton(
                onPressed: _busy
                    ? null
                    : () => _change(() => _frames.remove(_selected)),
                child: const LocalizedText('Reset frame'),
              ),
            ],
          ),
          _slider(
            'Zoom',
            edit.zoom,
            1,
            3,
            (value) => _frames[_selected] = edit.copyWith(zoom: value),
          ),
          _slider(
            'Horizontal framing',
            edit.x,
            -1,
            1,
            (value) => _frames[_selected] = edit.copyWith(x: value),
          ),
          _slider(
            'Vertical framing',
            edit.y,
            -1,
            1,
            (value) => _frames[_selected] = edit.copyWith(y: value),
          ),
          Section(context.miyoriLabel('Designs')),
          if (!premium &&
              nearAnniversary(world.relationshipStart, DateTime.now()))
            const LocalizedText(
              'Happy anniversary! Anniversary Edition is free around your special day.',
            ),
          Wrap(
            spacing: 8,
            children: [
              for (final layout in [
                ...templates.where((e) => favorites.contains(e.name)),
                ...templates.where((e) => !favorites.contains(e.name)),
              ])
                ChoiceChip(
                  selected: layout == _template,
                  showCheckmark: false,
                  avatar: !_unlocked(layout, premium)
                      ? const Icon(Icons.lock_outline, size: 15)
                      : ChipMark(
                          selected: layout == _template,
                          color: layout.paper,
                        ),
                  label: LocalizedText(layout.name),
                  onSelected: _busy
                      ? null
                      : (_) {
                          if (!_unlocked(layout, premium)) {
                            page(context, const Paywall());
                          } else {
                            _change(() => _template = layout);
                          }
                        },
                ),
            ],
          ),
          Wrap(
            spacing: 8,
            children: [
              TextButton.icon(
                icon: Icon(
                  favorites.contains(_template.name)
                      ? Icons.star
                      : Icons.star_border,
                ),
                label: LocalizedText(
                  favorites.contains(_template.name)
                      ? 'Remove favorite'
                      : 'Favorite design',
                ),
                onPressed: _busy
                    ? null
                    : () => protect(
                        context,
                        () => world.setting(
                          'printFavorites',
                          favorites.contains(_template.name)
                              ? favorites
                                    .where((name) => name != _template.name)
                                    .toList()
                              : [...favorites, _template.name],
                        ),
                      ),
              ),
              TextButton(
                onPressed: _busy
                    ? null
                    : () async {
                        final title = await askText(
                          context,
                          'Save personal design',
                          'Template name',
                        );
                        if (title == null ||
                            title.isEmpty ||
                            !context.mounted) {
                          return;
                        }
                        await protect(context, () async {
                          final values = _recipe(includeFrames: false)
                            ..remove('caption');
                          await world.save('booth_template', {
                            'title': title,
                            ...values,
                          }, personal: true);
                        });
                      },
                child: const LocalizedText('Save custom design'),
              ),
            ],
          ),
          if (saved.isNotEmpty)
            Wrap(
              spacing: 8,
              children: [
                for (final recipe in saved)
                  ActionChip(
                    label: Text(recipe.title),
                    onPressed: _busy
                        ? null
                        : () {
                            final template = templates
                                .where((e) => e.name == recipe.data['template'])
                                .firstOrNull;
                            if (template != null &&
                                !_unlocked(template, premium)) {
                              page(context, const Paywall());
                            } else {
                              _change(
                                () => _load({
                                  ...recipe.data,
                                  'caption': _caption.text,
                                }, includeFrames: false),
                              );
                            }
                          },
                  ),
              ],
            ),
          Section(context.miyoriLabel('Finishing touches')),
          OutlinedButton.icon(
            onPressed: _busy ? null : () => _openLayers(sources, premium),
            icon: const Icon(Icons.layers_outlined),
            label: Text(
              [
                context.miyoriLabel('Edit print layers'),
                if (_layers.isNotEmpty) '(${_layers.length})',
              ].join(' '),
            ),
          ),
          Focus(
            onFocusChange: (focused) {
              if (focused) {
                _captionStart = _recipe();
              } else if (_captionStart != null) {
                setState(_finishCaption);
              }
            },
            child: TextField(
              controller: _caption,
              enabled: !_busy,
              maxLength: 100,
              decoration: InputDecoration(
                labelText: context.miyoriLabel('Caption'),
              ),
              onChanged: (_) => _change(() {}, checkpoint: false),
            ),
          ),
          SwitchListTile(
            title: const LocalizedText('Date stamp'),
            value: _stamp,
            onChanged: _busy ? null : (value) => _change(() => _stamp = value),
          ),
          DropdownButtonFormField<String>(
            key: ValueKey((_filter, premium)),
            initialValue: advancedLocked ? 'Original' : _filter,
            decoration: InputDecoration(
              labelText: context.miyoriLabel('Filter'),
            ),
            items: _filters
                .take(premium ? 5 : 3)
                .map((e) => DropdownMenuItem(value: e, child: LocalizedText(e)))
                .toList(),
            onChanged: _busy
                ? null
                : (value) => _change(() => _filter = value ?? 'Original'),
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            key: ValueKey(_decoration),
            initialValue: _decoration,
            decoration: InputDecoration(
              labelText: context.miyoriLabel('Decoration'),
            ),
            items: [
              for (final entry in _decorations.entries)
                DropdownMenuItem(
                  value: entry.key,
                  child: LocalizedText(entry.value),
                ),
            ],
            onChanged: _busy
                ? null
                : (value) => _change(() => _decoration = value ?? ''),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              ChoiceChip(
                label: const LocalizedText('Template paper'),
                selected: _background == null,
                onSelected: _busy
                    ? null
                    : (_) => _change(() => _background = null),
              ),
              for (final option in {
                'Ivory': paper,
                'Lavender': lavender,
                'Apricot': apricot,
                'Ink': ink,
                'Mint': mint,
              }.entries)
                ChoiceChip(
                  label: LocalizedText(option.key),
                  showCheckmark: false,
                  avatar: ChipMark(
                    selected: _background == option.value,
                    color: option.value,
                  ),
                  selected: _background == option.value,
                  onSelected: _busy
                      ? null
                      : (_) => _change(() => _background = option.value),
                ),
            ],
          ),
          for (final knob in _knobs.entries)
            if (premium || !_advanced.contains(knob.key))
              _slider(
                knob.key,
                _values[knob.key]!,
                knob.value.$1,
                knob.value.$2,
                (value) => _values[knob.key] = value,
              ),
          if (!_unlocked(_template, premium) || advancedLocked)
            const LocalizedText(
              'This draft includes Plus choices. Its preview and export use the available design and filter.',
            ),
          if (!premium)
            TextButton(
              onPressed: _busy ? null : () => page(context, const Paywall()),
              child: const LocalizedText(
                'Advanced editing and full resolution',
              ),
            ),
          TextButton(
            onPressed: _busy
                ? null
                : () async {
                    if (await confirm(
                          context,
                          'Reset the print?',
                          'This resets framing and design. You can undo the reset.',
                          'Reset print',
                        ) &&
                        mounted) {
                      _change(() => _load({}));
                    }
                  },
            child: const LocalizedText('Reset print'),
          ),
          if (_busy)
            LinearProgressIndicator(
              semanticsLabel: context.miyoriLabel('Rendering print'),
            ),
          FilledButton(
            onPressed: _busy ? null : () => _render(sources, finalize: true),
            child: LocalizedText(
              _busy
                  ? 'Rendering…'
                  : widget.onPublish == null
                  ? 'Save print'
                  : 'Send print for approval',
            ),
          ),
        ],
      ),
    );
  }

  Widget _slider(
    String label,
    double value,
    double low,
    double high,
    ValueChanged<double> change,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(context.miyoriLabel(label)),
      Slider(
        value: value,
        min: low,
        max: high,
        divisions: 20,
        label: value.toStringAsFixed(1),
        semanticFormatterCallback: (value) =>
            '${context.miyoriLabel(label)} ${value.toStringAsFixed(1)}',
        onChangeStart: _busy ? null : (_) => _checkpoint(),
        onChanged: _busy
            ? null
            : (value) => _change(() => change(value), checkpoint: false),
      ),
    ],
  );
}
