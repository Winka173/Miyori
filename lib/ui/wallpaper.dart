import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../core/domain.dart';
import '../core/model.dart';
import '../core/wallpaper.dart';
import 'booth.dart' show savePrintToGallery;
import 'design.dart';
import 'desk.dart';
import 'field_dialog.dart';
import 'forms.dart';
import 'photo_picker.dart';
import 'strings.dart';
import '../core/cloud_avatar.dart';

const _wallpaperChannel = MethodChannel('miyori/wallpaper');

/// Everything a wallpaper template draws. Built from the World by the page
/// and passed in directly by tests.
class WallpaperContent {
  const WallpaperContent({
    this.myName = 'You',
    this.partnerName = 'Partner',
    this.me,
    this.partner,
    this.start,
    this.today,
    this.quote = '',
    this.photo,
    this.photoDate,
  });
  final String myName, partnerName, quote;
  final Json? me, partner;
  final DateTime? start, today;
  final File? photo;
  final String? photoDate;

  int? get days =>
      start == null || today == null ? null : Together(start!, today!).days;
}

/// One wallpaper canvas at its logical size (see [wallpaperLogicalSize]).
/// Static art only: no animation, so it renders the same in a preview, an
/// export and a test.
class WallpaperArt extends StatelessWidget {
  const WallpaperArt({
    super.key,
    required this.template,
    required this.palette,
    required this.target,
    required this.content,
  });
  final WallpaperTemplate template;
  final MiyoriPalette palette;
  final WallpaperTarget target;
  final WallpaperContent content;

  @override
  Widget build(BuildContext context) {
    final size = wallpaperLogicalSize(template, target);
    return MediaQuery(
      // Text scale is fixed so the export matches the preview exactly.
      data: MediaQuery.of(context)
          .copyWith(textScaler: TextScaler.noScaling, disableAnimations: true),
      child: SizedBox.fromSize(
        size: size,
        child: ClipRect(
          child: switch (template) {
            WallpaperTemplate.counter => _counter(context, size),
            WallpaperTemplate.hill => _hill(context, size),
            WallpaperTemplate.photo => _photo(context, size),
            WallpaperTemplate.pair => _pair(context, size),
            WallpaperTemplate.quote => _quote(context, size),
          },
        ),
      ),
    );
  }

  Color get _ink => palette.primary;

  TextStyle _display(double size, {Color? color}) => TextStyle(
    fontFamily: KeoBong.display,
    fontSize: size,
    height: 1.05,
    fontWeight: FontWeight.w800,
    color: color ?? _ink,
  );

  TextStyle _body(double size, {Color? color}) => TextStyle(
    fontFamily: KeoBong.body,
    fontSize: size,
    fontWeight: FontWeight.w700,
    color: color ?? _ink,
  );

  Widget _sky(Size size, {List<Widget> children = const []}) => Stack(
    children: [
      Positioned.fill(
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [palette.tint, palette.surface],
            ),
          ),
        ),
      ),
      for (final (index, x, y, width) in const [
        (1, .06, .1, 120.0),
        (5, .62, .16, 130.0),
        (2, .3, .36, 90.0),
        (9, .72, .44, 100.0),
      ])
        for (var copy = 0; copy < size.width ~/ wallpaperDesignWidth; copy++)
          Positioned(
            left: wallpaperDesignWidth * (copy + x),
            top: size.height * y,
            width: width,
            child: _asset('keobong/scene/cloud-$index.webp'),
          ),
      ...children,
    ],
  );

  Widget _asset(String path, {BoxFit fit = BoxFit.contain}) => Image.asset(
    'assets/illustrations/$path',
    fit: fit,
    alignment: Alignment.topCenter,
    errorBuilder: (_, _, _) => const SizedBox.shrink(),
  );

  Widget _hillStrip(double height) => SizedBox(
    height: height,
    width: double.infinity,
    child: _asset('keobong/scene/hill.webp', fit: BoxFit.cover),
  );

  Widget _chibi(Json? avatar, {bool partner = false, double size = 150}) =>
      Chibi.of(
        avatar,
        partner: partner,
        full: true,
        size: size,
        mood: partner ? ChibiMood.love : ChibiMood.happy,
        pose: partner ? ChibiPose.heart : ChibiPose.wave,
      );

  String _names() => '${content.myName} & ${content.partnerName}';

  Widget _counter(BuildContext context, Size size) {
    final days = content.days;
    return _sky(
      size,
      children: [
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: _hillStrip(size.height * .24),
        ),
        Positioned(
          left: 24,
          right: 24,
          top: size.height * .38,
          child: Column(
            children: [
              Text(
                days == null ? '♥' : '$days',
                textAlign: TextAlign.center,
                style: _display(days != null && days > 9999 ? 92 : 112),
              ),
              Text(
                context.miyoriLabel(
                  days == null ? 'Our little world' : 'days together',
                ),
                textAlign: TextAlign.center,
                style: _display(30, color: palette.accent),
              ),
              const SizedBox(height: 14),
              Text(_names(), textAlign: TextAlign.center, style: _body(18)),
              if (content.start case final start?)
                Text(
                  displayDate(context, dayKey(start)),
                  textAlign: TextAlign.center,
                  style: _body(15),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _hill(BuildContext context, Size size) => _sky(
    size,
    children: [
      Positioned(
        left: 0,
        right: 0,
        bottom: 0,
        child: _hillStrip(size.height * .3),
      ),
      Positioned(
        left: 0,
        right: 0,
        bottom: size.height * .17,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            _chibi(content.me),
            const SizedBox(width: 4),
            _chibi(content.partner, partner: true),
          ],
        ),
      ),
      Positioned(
        left: 24,
        right: 24,
        top: size.height * .33,
        child: Column(
          children: [
            Text(_names(), textAlign: TextAlign.center, style: _display(34)),
            Text(
              context.miyoriLabel('Our little world'),
              textAlign: TextAlign.center,
              style: _body(17, color: palette.accent),
            ),
          ],
        ),
      ),
    ],
  );

  Widget _photo(BuildContext context, Size size) {
    final photo = content.photo;
    return Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(color: palette.tint),
        if (photo != null)
          Image.file(
            photo,
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => const SizedBox.shrink(),
          )
        else
          Center(
            child: Icon(
              Icons.add_photo_alternate_outlined,
              size: 72,
              color: _ink,
            ),
          ),
        // A soft shade keeps the stamp readable on any photo.
        const Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          height: 180,
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0x00000000), Color(0x8c000000)],
              ),
            ),
          ),
        ),
        if (content.photoDate case final date?)
          Positioned(
            right: 26,
            bottom: 90,
            child: Text(
              date.replaceAll('-', ' '),
              style: const TextStyle(
                fontFamily: 'monospace',
                fontSize: 24,
                letterSpacing: 2,
                fontWeight: FontWeight.w700,
                color: Color(0xffffa24a),
                shadows: [Shadow(color: Color(0xffff5a1f), blurRadius: 6)],
              ),
            ),
          ),
        Positioned(
          left: 26,
          bottom: 92,
          child: Text(
            _names(),
            style: _body(16, color: Colors.white).copyWith(
              shadows: const [Shadow(color: Color(0x99000000), blurRadius: 4)],
            ),
          ),
        ),
      ],
    );
  }

  Widget _pair(BuildContext context, Size size) {
    final half = size.width / 2;
    return _sky(
      size,
      children: [
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: _hillStrip(size.height * .3),
        ),
        // The heart sits on the seam: each phone shows one half of it.
        Positioned(
          left: half - 70,
          top: size.height * .4,
          width: 140,
          height: 140,
          child: Icon(Icons.favorite, size: 140, color: palette.accent),
        ),
        for (final (index, name, avatar, partner) in [
          (0, content.myName, content.me, false),
          (1, content.partnerName, content.partner, true),
        ]) ...[
          Positioned(
            left: half * index,
            width: half,
            bottom: size.height * .17,
            child: Center(child: _chibi(avatar, partner: partner, size: 170)),
          ),
          Positioned(
            left: half * index + 24,
            width: half - 48,
            top: size.height * .3,
            child: Text(
              name,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: _display(36),
            ),
          ),
        ],
      ],
    );
  }

  Widget _quote(BuildContext context, Size size) {
    final text = content.quote.isEmpty
        ? context.miyoriLabel(wallpaperQuotes.first)
        : content.quote;
    return _sky(
      size,
      children: [
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: _hillStrip(size.height * .16),
        ),
        Positioned(
          left: 34,
          right: 34,
          top: size.height * .34,
          child: Column(
            children: [
              Text('“', style: _display(96, color: palette.accent)),
              Text(text, textAlign: TextAlign.center, style: _display(32)),
              const SizedBox(height: 18),
              Text(
                '— ${_names()}',
                textAlign: TextAlign.center,
                style: _body(17),
              ),
            ],
          ),
        ),
        Positioned(
          left: 34,
          top: size.height * .27,
          width: 56,
          child: _asset('keobong/stickers/sticker-heart.webp'),
        ),
        Positioned(
          right: 34,
          bottom: size.height * .2,
          width: 52,
          child: _asset('keobong/stickers/sticker-sparkle.webp'),
        ),
      ],
    );
  }
}

/// Renders [boundary] at the target resolution and returns one image per
/// phone (two for a matching pair).
Future<List<ui.Image>> renderWallpapers(
  RenderRepaintBoundary boundary,
  WallpaperTemplate template,
  WallpaperTarget target,
) async {
  final canvas = await boundary.toImage(
    pixelRatio: wallpaperPixelRatio(target),
  );
  try {
    return await wallpaperImages(template, target, canvas);
  } finally {
    canvas.dispose();
  }
}

/// Found again by name when the screen comes back, so it has to be a top-level
/// function that the compiler keeps.
@pragma('vm:entry-point')
Route<void> _wallpaperRoute(BuildContext context, Object? origin) =>
    keptPageRoute(origin, const CoupleWallpapers());

class CoupleWallpapers extends StatefulWidget implements KeptPage {
  const CoupleWallpapers({super.key});

  @override
  RestorableRouteBuilder<void> get keptRoute => _wallpaperRoute;

  @override
  State<CoupleWallpapers> createState() => _CoupleWallpapersState();
}

const _wallpaperSet =
    'Wallpaper set. Your launcher may take a moment to show it.';

class _CoupleWallpapersState extends State<CoupleWallpapers>
    with RestorationMixin {
  final _canvas = GlobalKey();
  WallpaperTemplate template = WallpaperTemplate.counter;
  MiyoriPalette palette = MiyoriPalette.rose;
  WallpaperTarget? target;
  int quote = 0;
  String? customQuote;
  String? photoPath;
  String? photoDate;
  WallpaperSide side = WallpaperSide.left;
  bool clockGuide = true;
  bool busy = false;
  bool _restored = false;

  // Setting a wallpaper can change the system colours; Android then rebuilds
  // the whole screen and only what is kept here comes back.
  final _kept = RestorableStringN(null);

  /// When the wallpaper was handed to Android, so the page that comes back
  /// can still say it was set.
  DateTime? _setAt;

  @override
  String get restorationId => 'couple_wallpapers';

  @override
  void restoreState(RestorationBucket? oldBucket, bool initialRestore) {
    registerForRestoration(_kept, 'choices');
    final saved = _kept.value;
    if (saved == null) return;
    final json = Json.from(jsonDecode(saved) as Map);
    _restored = true;
    template = WallpaperTemplate.parse(json['template']);
    palette = MiyoriPalette.parse(json['palette']);
    quote = json['quote'] as int;
    customQuote = json['customQuote'] as String?;
    final path = json['photo'] as String?;
    photoPath = path != null && File(path).existsSync() ? path : null;
    photoDate = json['photoDate'] as String?;
    side = WallpaperSide.values.byName(json['side'] as String);
    clockGuide = json['clock'] as bool;
    target = commonWallpaperTargets
        .where((item) => '${item.width}x${item.height}' == json['target'])
        .firstOrNull;
    final set = DateTime.tryParse(json['setAt'] as String? ?? '');
    if (set != null && DateTime.now().difference(set).inSeconds < 30) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) note(context, _wallpaperSet);
      });
    }
  }

  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    _keep();
  }

  void _keep() => _kept.value = jsonEncode({
    'template': template.name,
    'palette': palette.name,
    'quote': quote,
    'customQuote': customQuote,
    'photo': photoPath,
    'photoDate': photoDate,
    'side': side.name,
    'clock': clockGuide,
    'target': target == null ? null : '${target!.width}x${target!.height}',
    'setAt': _setAt?.toIso8601String(),
  });

  @override
  void dispose() {
    _kept.dispose();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_restored) return;
    _restored = true;
    final saved = WorldScope.of(context).preferences[wallpaperDesignKey];
    if (validWallpaperDesign(saved)) {
      final design = saved as Map;
      template = WallpaperTemplate.parse(design['template']);
      palette = MiyoriPalette.parse(design['palette']);
      quote = design['quote'] as int;
    }
  }

  WallpaperTarget _screen(BuildContext context) {
    final view = View.of(context);
    var physical = view.physicalSize;
    try {
      physical = view.display.size;
    } catch (_) {
      // Some embedders have no display information; the window size works.
    }
    return WallpaperTarget.screen(physical);
  }

  Future<void> _remember(World world) => world.setting(
    wallpaperDesignKey,
    wallpaperDesign(template: template, palette: palette.name, quote: quote),
  );

  Future<List<String>> _export() async {
    final world = WorldScope.of(context);
    final size = target ?? _screen(context);
    await WidgetsBinding.instance.endOfFrame;
    final boundary =
        _canvas.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final images = await renderWallpapers(boundary, template, size);
    final root = await getTemporaryDirectory();
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final paths = <String>[];
    try {
      for (final (index, image) in images.indexed) {
        final suffix = images.length == 1
            ? ''
            : index == 0
            ? '-left'
            : '-right';
        final file = File('${root.path}/miyori-wallpaper-$stamp$suffix.png');
        await file.writeAsBytes(await wallpaperPng(image));
        paths.add(file.path);
      }
    } finally {
      for (final image in images) {
        image.dispose();
      }
    }
    await _remember(world);
    return paths;
  }

  Future<void> _run(Future<void> Function() action) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await protect(context, action);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void _share() => _run(() async {
    final paths = await _export();
    if (!mounted) return;
    await SharePlus.instance.share(
      ShareParams(
        files: [for (final path in paths) XFile(path, mimeType: 'image/png')],
        sharePositionOrigin: shareOrigin(context),
      ),
    );
  });

  void _save() => _run(() async {
    final paths = await _export();
    for (final path in paths) {
      if (!mounted) return;
      await savePrintToGallery(context, path);
    }
  });

  void _setWallpaper() => _run(() async {
    final screen = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const LocalizedText('Set as wallpaper'),
        children: [
          for (final (value, label) in const [
            ('home', 'Home screen'),
            ('lock', 'Lock screen'),
            ('both', 'Home and lock screens'),
          ])
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, value),
              child: LocalizedText(label),
            ),
        ],
      ),
    );
    if (screen == null || !mounted) return;
    final paths = await _export();
    final path = paths.length == 2 && side == WallpaperSide.right
        ? paths.last
        : paths.first;
    bool done;
    _setAt = DateTime.now();
    _keep();
    ServicesBinding.instance.restorationManager.flushData();
    try {
      done =
          await _wallpaperChannel.invokeMethod<bool>('set', {
            'path': path,
            'target': screen,
          }) ==
          true;
    } on MissingPluginException {
      done = false;
    } on PlatformException {
      done = false;
    }
    if (!done) _setAt = null;
    if (!mounted) return;
    note(
      context,
      done ? _wallpaperSet : 'This phone did not allow Miyori to set the wallpaper. Save it to your gallery, open it and choose Set as wallpaper.',
    );
  });

  Future<void> _pickDevicePhoto() async {
    try {
      final picked = await photoPicker().pickImage(
        source: ImageSource.gallery,
        requestFullMetadata: false,
      );
      if (picked == null || !mounted) return;
      setState(() {
        photoPath = picked.path;
        photoDate ??= dayKey(DateTime.now());
      });
    } catch (_) {
      if (mounted) note(context, 'Could not open that photo. Try another one.');
    }
  }

  Future<void> _pickMemoryPhoto(World world) async {
    final memories = [
      for (final entry in world.list('memory'))
        for (final name in entry.media.take(1))
          if (wallpaperImageName(name)) (entry, name),
    ];
    if (memories.isEmpty) {
      note(context, 'No memory photos yet. Choose one from your phone.');
      return;
    }
    final chosen = await showModalBottomSheet<(Entry, String)>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: GridView.count(
          crossAxisCount: 3,
          padding: const EdgeInsets.all(12),
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
          children: [
            for (final item in memories.take(60))
              Semantics(
                button: true,
                label: item.$1.title,
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => Navigator.pop(context, item),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: Image.file(
                      world.vault.thumbnail(item.$2),
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) =>
                          const Icon(Icons.photo_outlined),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
    if (chosen == null || !mounted) return;
    setState(() {
      photoPath = world.vault.file(chosen.$2).path;
      photoDate = chosen.$1.date;
    });
  }

  Future<void> _pickDate() async {
    final current = DateTime.tryParse(photoDate ?? '') ?? DateTime.now();
    final picked = await showDatePicker(
      context: context,
      builder: pickerRoom,
      initialDate: current,
      firstDate: DateTime(1950),
      lastDate: DateTime(2100),
    );
    if (picked != null && mounted) {
      setState(() => photoDate = dayKey(picked));
    }
  }

  Future<void> _customQuote() async {
    final value = await askText(
      context,
      'Your own words',
      'Quote',
      initial: customQuote,
    );
    if (value == null || !mounted) return;
    final text = wallpaperText(value, wallpaperQuoteLimit);
    setState(() => customQuote = text.isEmpty ? null : text);
  }

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final size = target ?? _screen(context);
    final screen = _screen(context);
    final start = DateTime.tryParse(world.space?.date ?? '');
    final content = WallpaperContent(
      myName: world.myName,
      partnerName: world.partnerName,
      me: myAvatar(world),
      partner: partnerAvatar(world),
      start: start,
      today: DateTime.now(),
      quote: customQuote ?? context.miyoriLabel(wallpaperQuotes[quote]),
      photo: photoPath == null ? null : File(photoPath!),
      photoDate: photoDate,
    );
    final logical = wallpaperLogicalSize(template, size);
    final android = Theme.of(context).platform == TargetPlatform.android;
    final canExport = template != WallpaperTemplate.photo || photoPath != null;
    final pixels = wallpaperCanvas(template, size);
    return Scaffold(
      appBar: AppBar(title: LocalizedText('Couple Wallpapers')),
      body: SafeArea(
        top: false,
        // Not a lazy list: the canvas must stay built while exporting.
        child: _WallpaperColumns(
          choices: [
            const HelpLine(
              'Make a wallpaper from your days together.',
              'Make a wallpaper for your phone from your days together, your chibis or a photo. Everything is made on this phone.',
            ),
            Section(context.miyoriLabel('Template')),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final item in WallpaperTemplate.values)
                  ChoiceChip(
                    label: LocalizedText(item.label),
                    selected: template == item,
                    onSelected: (_) => setState(() => template = item),
                  ),
              ],
            ),
            Section(context.miyoriLabel('Colours')),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final item in MiyoriPalette.values)
                  ChoiceChip(
                    showCheckmark: false,
                    avatar: ChipMark(
                      selected: palette == item,
                      color: item.accent,
                    ),
                    label: LocalizedText(item.label),
                    selected: palette == item,
                    onSelected: (_) => setState(() => palette = item),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<WallpaperTarget>(
              isExpanded: true,
              initialValue: size,
              decoration: InputDecoration(
                labelText: context.miyoriLabel('Screen size'),
              ),
              items: [
                for (final item in {screen, ...commonWallpaperTargets})
                  DropdownMenuItem(
                    value: item,
                    child: Text(
                      item == screen
                          ? '${context.miyoriLabel('This phone')} · ${item.width} × ${item.height}'
                          : item.label,
                    ),
                  ),
              ],
              onChanged: (value) =>
                  setState(() => target = value == screen ? null : value),
            ),
            if (template == WallpaperTemplate.photo) ...[
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    icon: const Icon(Icons.photo_library_outlined),
                    label: const LocalizedText('From our memories'),
                    onPressed: () => _pickMemoryPhoto(world),
                  ),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.add_photo_alternate_outlined),
                    label: const LocalizedText('From this phone'),
                    onPressed: _pickDevicePhoto,
                  ),
                  if (photoPath != null)
                    OutlinedButton.icon(
                      icon: const Icon(Icons.event_outlined),
                      label: Text(
                        photoDate == null
                            ? context.miyoriLabel('Date stamp')
                            : displayDate(context, photoDate!),
                      ),
                      onPressed: _pickDate,
                    ),
                ],
              ),
            ],
            if (template == WallpaperTemplate.quote) ...[
              const SizedBox(height: 12),
              DropdownButtonFormField<int>(
                isExpanded: true,
                initialValue: customQuote == null ? quote : -1,
                decoration: InputDecoration(
                  labelText: context.miyoriLabel('Quote'),
                ),
                items: [
                  for (final (index, text) in wallpaperQuotes.indexed)
                    DropdownMenuItem(
                      value: index,
                      child: Text(
                        context.miyoriLabel(text),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  const DropdownMenuItem(
                    value: -1,
                    child: LocalizedText('Your own words…'),
                  ),
                ],
                onChanged: (value) {
                  if (value == -1) {
                    _customQuote();
                  } else if (value != null) {
                    setState(() {
                      quote = value;
                      customQuote = null;
                    });
                  }
                },
              ),
            ],
            if (template == WallpaperTemplate.pair) ...[
              const SizedBox(height: 12),
              const LocalizedText(
                'A matching pair is one picture split in two. Set the left half on one phone and send the right half to your partner.',
              ),
              const SizedBox(height: 8),
              SegmentedButton<WallpaperSide>(
                segments: const [
                  ButtonSegment(
                    value: WallpaperSide.left,
                    label: LocalizedText('Left half'),
                  ),
                  ButtonSegment(
                    value: WallpaperSide.right,
                    label: LocalizedText('Right half'),
                  ),
                ],
                selected: {side},
                onSelectionChanged: (value) =>
                    setState(() => side = value.first),
              ),
            ],
          ],
          preview: [
            Section(context.miyoriLabel('Preview')),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const LocalizedText('Show the clock area'),
              subtitle: const LocalizedText(
                'A guide for where the lock-screen clock usually sits. It is not saved in the image.',
              ),
              value: clockGuide,
              onChanged: (value) => setState(() => clockGuide = value),
            ),
            Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: 460,
                  maxWidth: template == WallpaperTemplate.pair ? 440 : 240,
                ),
                child: AspectRatio(
                  aspectRatio: logical.width / logical.height,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(18),
                    child: FittedBox(
                      child: Stack(
                        children: [
                          RepaintBoundary(
                            key: _canvas,
                            child: WallpaperArt(
                              template: template,
                              palette: palette,
                              target: size,
                              content: content,
                            ),
                          ),
                          if (clockGuide)
                            for (
                              var phone = 0;
                              phone < wallpaperPhones(template);
                              phone++
                            )
                              Positioned(
                                left: phone * wallpaperDesignWidth + 40,
                                width: wallpaperDesignWidth - 80,
                                top: logical.height * .08,
                                height: logical.height * .18,
                                child: _ClockGuide(),
                              ),
                          if (template == WallpaperTemplate.pair)
                            Positioned(
                              left: wallpaperDesignWidth - 1,
                              top: 0,
                              bottom: 0,
                              width: 2,
                              child: const ColoredBox(color: Color(0x88ffffff)),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              [
                if (template == WallpaperTemplate.pair)
                  '2 × ${size.width} × ${size.height}'
                else
                  '${pixels.width} × ${pixels.height}',
                'PNG',
              ].join(' · '),
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 16),
            CandyButton(
              icon: const Icon(Icons.ios_share),
              label: LocalizedText(
                template == WallpaperTemplate.pair
                    ? 'Share both halves'
                    : 'Share image',
              ),
              onPressed: busy || !canExport ? null : _share,
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              icon: const Icon(Icons.download_outlined),
              label: const LocalizedText('Save to gallery'),
              onPressed: busy || !canExport ? null : _save,
            ),
            if (android) ...[
              const SizedBox(height: 10),
              OutlinedButton.icon(
                icon: const Icon(Icons.wallpaper_outlined),
                label: LocalizedText(
                  template == WallpaperTemplate.pair
                      ? side == WallpaperSide.left
                            ? 'Set the left half as wallpaper'
                            : 'Set the right half as wallpaper'
                      : 'Set as wallpaper',
                ),
                onPressed: busy || !canExport ? null : _setWallpaper,
              ),
            ],
            const SizedBox(height: 14),
            LocalizedText(
              android
                  ? 'You can also open the saved image in your gallery and choose Set as wallpaper. Some launchers crop or zoom wallpapers a little.'
                  : 'To use it, save the image, open Photos, tap Share and choose Use as Wallpaper.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            if (!canExport) ...[
              const SizedBox(height: 8),
              const LocalizedText('Choose a photo to make this wallpaper.'),
            ],
          ],
        ),
      ),
    );
  }
}

/// The choices, then the picture they make; side by side in a wide PC window.
class _WallpaperColumns extends StatelessWidget {
  const _WallpaperColumns({required this.choices, required this.preview});
  final List<Widget> choices, preview;

  @override
  Widget build(BuildContext context) {
    Widget column(List<Widget> children, EdgeInsets padding) =>
        SingleChildScrollView(
          padding: padding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children,
          ),
        );
    if (!deskWide(context)) {
      return column([
        ...choices,
        ...preview,
      ], const EdgeInsets.fromLTRB(20, 12, 20, 40));
    }
    const padding = EdgeInsets.fromLTRB(20, 12, 20, 40);
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1180),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: column(choices, padding)),
            Expanded(child: column(preview, padding)),
          ],
        ),
      ),
    );
  }
}

class _ClockGuide extends StatelessWidget {
  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: const Color(0x33ffffff),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0x99ffffff), width: 2),
      ),
      child: const Center(
        child: Text(
          '12:30',
          style: TextStyle(
            fontSize: 64,
            fontWeight: FontWeight.w300,
            color: Color(0xccffffff),
          ),
        ),
      ),
    ),
  );
}
