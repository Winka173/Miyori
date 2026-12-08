import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import '../core/domain.dart';
import '../core/model.dart';
import 'design.dart';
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
const _maxStrokes = 72, _maxPoints = 280;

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

class DoodleEditor extends StatefulWidget {
  const DoodleEditor({super.key, this.existing});
  final Entry? existing;
  @override
  State<DoodleEditor> createState() => _DoodleEditorState();
}

class _DoodleEditorState extends State<DoodleEditor>
    with WidgetsBindingObserver {
  final title = TextEditingController();
  final strokes = <_Stroke>[], redo = <_Stroke>[];
  _Stroke? current;
  int? pointer;
  int paperIndex = 0, penIndex = 0;
  double width = .012;
  var erase = false,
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
    setState(() => loaded = true);
  }

  Json get drawing => {
    'paper': paperIndex,
    'strokes': [for (final stroke in strokes) stroke.encode()],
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
      strokes.add(stroke);
      redo.clear();
      changed();
    }
    setState(() {
      current = null;
      pointer = null;
    });
  }

  Future<void> _save() async {
    final caption = title.text.trim();
    if (caption.isEmpty || strokes.isEmpty) {
      note(context, 'Give your drawing a title and add a mark.');
      return;
    }
    final active = world!;
    setState(() => busy = true);
    await protect(context, () async {
      final folder = await (await getTemporaryDirectory()).createTemp(
        'miyori-doodle-',
      );
      String? attachment;
      try {
        final recorder = ui.PictureRecorder();
        const pixels = 1440;
        _DoodlePainter(
          _papers[paperIndex],
          strokes,
        ).paint(Canvas(recorder), const Size.square(1440));
        final picture = recorder.endRecording();
        try {
          final image = await picture.toImage(pixels, pixels);
          try {
            final bytes = await image.toByteData(
              format: ui.ImageByteFormat.png,
            );
            if (bytes == null) throw StateError('Doodle encoding failed');
            final file = File('${folder.path}/drawing.png');
            await file.writeAsBytes(
              bytes.buffer.asUint8List(
                bytes.offsetInBytes,
                bytes.lengthInBytes,
              ),
            );
            attachment = await active.vault.importFile(file.path);
          } finally {
            image.dispose();
          }
        } finally {
          picture.dispose();
        }
        final existing = widget.existing;
        final now = DateTime.now();
        await active.save(
          'journal',
          {
            ...drawing,
            'entryType': 'doodle',
            'title': caption,
            'media': [attachment],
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
        if (!saved && attachment != null) {
          for (final file in [
            active.vault.file(attachment),
            active.vault.thumbnail(attachment),
          ]) {
            if (await file.exists()) await file.delete();
          }
        }
        await folder.delete(recursive: true);
      }
    });
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) => Frame(
    title: 'Love Doodle',
    localizeTitle: true,
    children: [
      if (!loaded)
        const LinearProgressIndicator()
      else ...[
        TextField(
          controller: title,
          maxLength: 170,
          onChanged: (_) => changed(),
          enabled: !busy,
          decoration: InputDecoration(labelText: context.miyoriLabel('Title')),
        ),
        LayoutBuilder(
          builder: (context, limits) {
            final edge = limits.maxWidth.clamp(0.0, 510.0);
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
                    child: Listener(
                      behavior: HitTestBehavior.opaque,
                      onPointerDown: (event) {
                        if (busy ||
                            pointer != null ||
                            strokes.length >= _maxStrokes ||
                            edge <= 0) {
                          return;
                        }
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
                        final stroke = current;
                        if (event.pointer != pointer ||
                            stroke == null ||
                            stroke.points.length >= _maxPoints) {
                          return;
                        }
                        final point = _point(event.localPosition, edge);
                        if ((point - stroke.points.last).distanceSquared >=
                            .00001) {
                          setState(() => stroke.points.add(point));
                        }
                      },
                      onPointerUp: (event) {
                        if (event.pointer == pointer) _finish();
                      },
                      onPointerCancel: (event) {
                        if (event.pointer == pointer) _finish();
                      },
                      child: Semantics(
                        label: context.miyoriLabel('Drawing canvas'),
                        child: CustomPaint(
                          painter: _DoodlePainter(_papers[paperIndex], [
                            ...strokes,
                            ?current,
                          ]),
                          size: Size.square(edge),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          children: [
            IconButton(
              tooltip: context.miyoriLabel('Undo'),
              icon: const Icon(Icons.undo),
              onPressed: busy || strokes.isEmpty
                  ? null
                  : () {
                      setState(() => redo.add(strokes.removeLast()));
                      changed();
                    },
            ),
            IconButton(
              tooltip: context.miyoriLabel('Redo'),
              icon: const Icon(Icons.redo),
              onPressed: busy || redo.isEmpty
                  ? null
                  : () {
                      setState(() => strokes.add(redo.removeLast()));
                      changed();
                    },
            ),
            FilterChip(
              label: const LocalizedText('Eraser'),
              selected: erase,
              onSelected: busy
                  ? null
                  : (value) => setState(() => erase = value),
            ),
            ActionChip(
              label: const LocalizedText('Add a sparkle'),
              onPressed: busy || strokes.length >= _maxStrokes
                  ? null
                  : () {
                      const center = Offset(.5, .5);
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
                        redo.clear();
                      });
                      changed();
                    },
            ),
          ],
        ),
        const Section('Pen color', localize: true),
        Wrap(
          spacing: 8,
          children: [
            for (var index = 0; index < _pens.length; index++)
              ChoiceChip(
                avatar: Icon(Icons.circle, color: _pens[index], size: 17),
                label: LocalizedText(_penNames[index]),
                selected: !erase && index == penIndex,
                onSelected: busy
                    ? null
                    : (_) => setState(() {
                        penIndex = index;
                        erase = false;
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
          children: [
            for (var index = 0; index < _papers.length; index++)
              ChoiceChip(
                label: LocalizedText(_paperNames[index]),
                selected: index == paperIndex,
                onSelected: busy
                    ? null
                    : (_) {
                        setState(() => paperIndex = index);
                        changed();
                      },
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

class _DoodlePainter extends CustomPainter {
  const _DoodlePainter(this.background, this.strokes);
  final Color background;
  final List<_Stroke> strokes;

  @override
  void paint(Canvas canvas, Size size) {
    final bounds = Offset.zero & size;
    canvas.drawRect(bounds, Paint()..color = background);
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
  }

  @override
  bool shouldRepaint(_DoodlePainter oldDelegate) => true;
}
