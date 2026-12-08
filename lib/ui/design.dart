import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:video_player/video_player.dart';

import '../core/domain.dart';
import '../core/model.dart';
import '../core/storage.dart';
import 'strings.dart';

const ink = Color(0xff391c2e);
const dusk = Color(0xff873653);
const petal = Color(0xfff4bfd3);
const lavender = Color(0xffd7c7f1);
const paper = Color(0xfffff6ef);
const apricot = Color(0xffffcead);
const mint = Color(0xffb7d7bb);

abstract final class SweetheartPop {
  static const candyPink = Color(0xffff4d8d);
  static const loveRed = Color(0xffff365e);
  static const cherryPink = Color(0xffe82b75);
  static const tangerine = Color(0xffff8645);
  static const sunshine = Color(0xffffd447);
  static const grape = Color(0xff9561f5);
  static const bubbleBlue = Color(0xff459eff);
  static const freshMint = Color(0xff2dcea0);
  static const orchid = Color(0xffe66ce8);
  static const milkWhite = Color(0xfffffcf8);
  static const pinkMilk = Color(0xfffff0f6);
  static const cream = Color(0xfffff5db);
  static const darkPlum = Color(0xff38243d);
  static const cocoa = Color(0xff52343f);
  static const midnight = Color(0xff211b36);
}

enum MiyoriPalette {
  rose(
    'Strawberry Love',
    Color(0xff9d1651),
    SweetheartPop.candyPink,
    Color(0xffffd8e7),
    SweetheartPop.milkWhite,
    Color(0xff2b1423),
    Color(0xfff3a8c6),
    Color(0xff69334e),
  ),
  violet(
    'Lavender Dream',
    Color(0xff604399),
    SweetheartPop.grape,
    Color(0xffece2ff),
    Color(0xfff9f4ff),
    Color(0xff21182f),
    Color(0xffd8bbff),
    Color(0xff513b73),
  ),
  peach(
    'Peach Sunset',
    Color(0xff9a402e),
    SweetheartPop.tangerine,
    Color(0xffffddcc),
    Color(0xfffff5ed),
    Color(0xff2d1b20),
    Color(0xffffbfa5),
    Color(0xff693d33),
  ),
  matcha(
    'Matcha Together',
    Color(0xff006348),
    SweetheartPop.freshMint,
    Color(0xffc7f5e3),
    Color(0xfff5fff9),
    Color(0xff142820),
    Color(0xff83edc9),
    Color(0xff1a5542),
  ),
  cloud(
    'Cloud Nine',
    Color(0xff18548d),
    SweetheartPop.bubbleBlue,
    Color(0xffd4eaff),
    Color(0xfff5fbff),
    Color(0xff14263a),
    Color(0xffa3d3ff),
    Color(0xff294d73),
  ),
  midnight(
    'Midnight Love',
    Color(0xff492478),
    SweetheartPop.orchid,
    Color(0xffead7ff),
    Color(0xfff8f3ff),
    SweetheartPop.midnight,
    Color(0xffe3b7ff),
    Color(0xff523572),
  ),
  teddy(
    'Teddy Cafe',
    Color(0xff774121),
    SweetheartPop.sunshine,
    Color(0xffffe3b9),
    SweetheartPop.cream,
    Color(0xff2c2019),
    Color(0xffffcfa6),
    Color(0xff64412b),
  ),
  candy(
    'Candy Rainbow',
    Color(0xff76277b),
    SweetheartPop.orchid,
    Color(0xffffd8fa),
    SweetheartPop.pinkMilk,
    Color(0xff291b38),
    Color(0xffffb5ef),
    Color(0xff5e3567),
  );

  const MiyoriPalette(
    this.label,
    this.primary,
    this.accent,
    this.tint,
    this.surface,
    this.night,
    this.nightPrimary,
    this.nightTint,
  );
  final String label;
  final Color primary, accent, tint, surface, night, nightPrimary, nightTint;

  static MiyoriPalette parse(Object? value) =>
      values.where((palette) => palette.name == value).firstOrNull ?? rose;
}

ThemeData miyoriTheme(
  Brightness brightness, {
  MiyoriPalette palette = MiyoriPalette.rose,
}) {
  final dark = brightness == Brightness.dark;
  final colors =
      ColorScheme.fromSeed(
        seedColor: palette.primary,
        brightness: brightness,
      ).copyWith(
        surface: dark ? palette.night : palette.surface,
        onSurface: dark ? const Color(0xffffe9f2) : SweetheartPop.darkPlum,
        primary: dark ? palette.nightPrimary : palette.primary,
        onPrimary: dark ? ink : Colors.white,
        primaryContainer: dark ? palette.nightTint : palette.tint,
        onPrimaryContainer: dark ? Colors.white : ink,
        surfaceContainerLow: dark
            ? Color.alphaBlend(
                palette.nightPrimary.withValues(alpha: .07),
                palette.night,
              )
            : Color.lerp(palette.surface, Colors.white, .7),
        surfaceContainerHighest: dark
            ? Color.lerp(palette.night, palette.nightTint, .6)
            : palette.tint,
        onSurfaceVariant: dark
            ? const Color(0xffebcbdc)
            : const Color(0xff604355),
        outlineVariant: dark
            ? Color.lerp(palette.nightTint, palette.nightPrimary, .42)
            : Color.lerp(palette.tint, palette.primary, .34),
      );
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: colors,
    fontFamily: 'Jakarta',
    scaffoldBackgroundColor: colors.surface,
  );
  return base.copyWith(
    appBarTheme: AppBarTheme(
      backgroundColor: colors.surface,
      scrolledUnderElevation: 0,
      titleTextStyle: TextStyle(
        fontFamily: 'Fraunces',
        color: colors.onSurface,
        fontSize: 23,
      ),
    ),
    textTheme: base.textTheme
        .copyWith(
          displayLarge: const TextStyle(
            fontFamily: 'Fraunces',
            fontSize: 58,
            height: 1.01,
          ),
          displayMedium: const TextStyle(
            fontFamily: 'Fraunces',
            fontSize: 44,
            height: 1.04,
          ),
          headlineLarge: const TextStyle(
            fontFamily: 'Fraunces',
            fontSize: 34,
            height: 1.12,
          ),
          headlineMedium: const TextStyle(
            fontFamily: 'Fraunces',
            fontSize: 27,
            height: 1.15,
          ),
          titleLarge: const TextStyle(fontFamily: 'Fraunces', fontSize: 22),
          bodyLarge: const TextStyle(fontSize: 16, height: 1.48),
          bodyMedium: const TextStyle(fontSize: 14, height: 1.45),
        )
        .apply(bodyColor: colors.onSurface, displayColor: colors.onSurface),
    cardTheme: CardThemeData(
      color: colors.surfaceContainerLow,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: BorderSide(color: colors.outlineVariant.withValues(alpha: .45)),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: colors.surfaceContainerLow,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, 52),
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: colors.surfaceContainerLow,
      indicatorColor: colors.primaryContainer,
      elevation: 0,
    ),
  );
}

class WorldScope extends InheritedNotifier<World> {
  const WorldScope({super.key, required World world, required super.child})
    : super(notifier: world);
  static World of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<WorldScope>()!.notifier!;
}

Future<T?> page<T>(BuildContext context, Widget view) =>
    Navigator.of(context).push<T>(MaterialPageRoute(builder: (_) => view));

void note(BuildContext context, String message) => ScaffoldMessenger.of(context)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: LocalizedText(message)));

Future<void> protect(
  BuildContext context,
  Future<void> Function() action,
) async {
  try {
    await action();
  } on FormatException catch (error) {
    if (context.mounted) note(context, error.message);
  } catch (_) {
    if (context.mounted) {
      note(context, 'This could not be completed. Try again when ready.');
    }
  }
}

class Panel extends StatelessWidget {
  const Panel({
    super.key,
    required this.child,
    this.onTap,
    this.padding = const EdgeInsets.all(18),
    this.color,
  });
  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsets padding;
  final Color? color;
  @override
  Widget build(BuildContext context) => Card(
    clipBehavior: Clip.antiAlias,
    color: color,
    child: InkWell(
      onTap: onTap,
      child: Padding(padding: padding, child: child),
    ),
  );
}

class Frame extends StatelessWidget {
  const Frame({
    super.key,
    required this.title,
    required this.children,
    this.actions = const [],
    this.fab,
    this.localizeTitle = false,
  });
  final String title;
  final bool localizeTitle;
  final List<Widget> children;
  final List<Widget> actions;
  final Widget? fab;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(localizeTitle ? context.miyoriLabel(title) : title),
      actions: actions,
    ),
    floatingActionButton: fab,
    body: Content(children: children),
  );
}

class Content extends StatelessWidget {
  const Content({super.key, required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final padding = max(20.0, (constraints.maxWidth - 740) / 2);
      return ListView(
        padding: EdgeInsets.fromLTRB(padding, 12, padding, 96),
        children: children,
      );
    },
  );
}

class Section extends StatelessWidget {
  const Section(
    this.title, {
    super.key,
    this.subtitle,
    this.action,
    this.localize = false,
  });
  final String title;
  final String? subtitle;
  final Widget? action;
  final bool localize;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 24, bottom: 12),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                localize ? context.miyoriLabel(title) : title,
                style: Theme.of(context).textTheme.headlineMedium,
              ),
              if (subtitle != null)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    localize ? context.miyoriLabel(subtitle!) : subtitle!,
                  ),
                ),
            ],
          ),
        ),
        ?action,
      ],
    ),
  );
}

class Empty extends StatelessWidget {
  const Empty(
    this.title,
    this.message,
    this.icon, {
    super.key,
    this.action,
    this.localize = false,
  });
  final String title, message;
  final IconData icon;
  final Widget? action;
  final bool localize;
  @override
  Widget build(BuildContext context) => Panel(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          Icon(icon, size: 38, color: Theme.of(context).colorScheme.primary),
          const SizedBox(height: 12),
          Text(
            localize ? context.miyoriLabel(title) : title,
            style: Theme.of(context).textTheme.titleLarge,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 6),
          Text(
            localize ? context.miyoriLabel(message) : message,
            textAlign: TextAlign.center,
          ),
          if (action != null)
            Padding(padding: const EdgeInsets.only(top: 12), child: action),
        ],
      ),
    ),
  );
}

enum SceneArtwork { garden, booth, galaxy, cameo, sweetheart }

class SceneImage extends StatelessWidget {
  const SceneImage(this.artwork, {super.key});
  final SceneArtwork artwork;
  @override
  Widget build(BuildContext context) => Image.asset(
    'assets/illustrations/${artwork.name}.webp',
    fit: BoxFit.cover,
    alignment:
        artwork == SceneArtwork.cameo || artwork == SceneArtwork.sweetheart
        ? const Alignment(.75, .65)
        : const Alignment(.76, .34),
    cacheWidth: 1280,
    excludeFromSemantics: true,
    errorBuilder: (_, _, _) => const SizedBox.shrink(),
  );
}

class Scene extends StatelessWidget {
  const Scene({
    super.key,
    this.height = 270,
    this.child,
    this.pair = true,
    this.artwork,
  });
  final double height;
  final bool pair;
  final SceneArtwork? artwork;
  final Widget? child;
  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(30),
    child: ConstrainedBox(
      constraints: BoxConstraints(minHeight: height),
      child: Stack(
        clipBehavior: Clip.antiAlias,
        children: [
          Positioned.fill(child: CustomPaint(painter: LanternScene(pair))),
          Positioned.fill(
            child: SceneImage(
              artwork ?? (pair ? SceneArtwork.garden : SceneArtwork.galaxy),
            ),
          ),
          if (child != null)
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: MediaQuery.textScalerOf(context).scale(16) >= 24
                        ? const [
                            Color(0xd622111e),
                            Color(0xb322111e),
                            Color(0xa622111e),
                          ]
                        : const [
                            Color(0xaa241222),
                            Color(0x49241222),
                            Color(0x00241222),
                          ],
                    stops: const [0, .54, 1],
                  ),
                ),
              ),
            ),
          if (child != null)
            Padding(padding: const EdgeInsets.all(24), child: child!),
        ],
      ),
    ),
  );
}

class LanternScene extends CustomPainter {
  LanternScene(this.pair);
  final bool pair;
  @override
  void paint(Canvas c, Size s) {
    final area = Offset.zero & s;
    final paint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xff201731), Color(0xff554270), Color(0xff8e647d)],
      ).createShader(area);
    c.drawRect(area, paint);
    paint.shader = null;
    final random = Random(83);
    for (var i = 0; i < 130; i++) {
      final at = Offset(
        random.nextDouble() * s.width,
        random.nextDouble() * s.height,
      );
      paint.color = lavender.withValues(alpha: .10 + random.nextDouble() * .45);
      c.drawCircle(at, .35 + random.nextDouble() * 1.35, paint);
    }
    final center = Offset(s.width * .79, s.height * .30);
    paint.shader = RadialGradient(
      colors: [apricot.withValues(alpha: .36), apricot.withValues(alpha: 0)],
    ).createShader(Rect.fromCircle(center: center, radius: 84));
    c.drawCircle(center, 84, paint);
    paint.shader = null;
    paint.color = apricot;
    c.drawCircle(center, min(25, s.width * .07), paint);
    paint.color = apricot.withValues(alpha: .23);
    paint.style = PaintingStyle.stroke;
    c.drawOval(Rect.fromCenter(center: center, width: 82, height: 62), paint);
    paint.style = PaintingStyle.fill;
    c.drawPath(
      Path()
        ..moveTo(0, s.height * .94)
        ..quadraticBezierTo(
          s.width * .36,
          s.height * .72,
          s.width,
          s.height * .81,
        )
        ..lineTo(s.width, s.height)
        ..lineTo(0, s.height)
        ..close(),
      paint..color = const Color(0xff332845),
    );
    c.drawPath(
      Path()
        ..moveTo(0, s.height)
        ..quadraticBezierTo(
          s.width * .60,
          s.height * .74,
          s.width,
          s.height * .91,
        )
        ..lineTo(s.width, s.height)
        ..close(),
      paint..color = const Color(0xff463759),
    );
    if (pair) {
      final scale = min(s.width * .20, 78.0);
      paintLantern(
        c,
        Offset(s.width * .74, s.height * .74),
        scale,
        lavender,
        mirror: true,
      );
      paintLantern(
        c,
        Offset(s.width * .89, s.height * .78),
        scale * .78,
        apricot,
      );
    }
  }

  @override
  bool shouldRepaint(covariant LanternScene oldDelegate) =>
      pair != oldDelegate.pair;
}

void paintLantern(
  Canvas canvas,
  Offset center,
  double size,
  Color coat, {
  bool mirror = false,
}) {
  canvas.save();
  canvas.translate(center.dx, center.dy);
  canvas.scale(mirror ? -size : size, size);
  final paint = Paint()..color = coat.withValues(alpha: .20);
  canvas.drawOval(const Rect.fromLTWH(-.39, .17, .78, .16), paint);
  paint.color = coat;
  canvas.drawPath(
    Path()
      ..moveTo(-.35, .10)
      ..quadraticBezierTo(-.43, -.32, -.06, -.37)
      ..quadraticBezierTo(.25, -.41, .32, -.16)
      ..quadraticBezierTo(.51, .23, .16, .24)
      ..quadraticBezierTo(-.02, .30, -.23, .22)
      ..quadraticBezierTo(-.42, .21, -.35, .10)
      ..close(),
    paint,
  );
  canvas.drawOval(const Rect.fromLTWH(-.23, -.46, .14, .22), paint);
  canvas.drawOval(const Rect.fromLTWH(.05, -.49, .12, .24), paint);
  paint.color = ink;
  canvas.drawCircle(const Offset(-.10, -.08), .028, paint);
  canvas.drawCircle(const Offset(.10, -.08), .028, paint);
  paint
    ..style = PaintingStyle.stroke
    ..strokeWidth = .015
    ..strokeCap = StrokeCap.round;
  canvas.drawArc(
    const Rect.fromLTWH(-.04, -.07, .08, .08),
    .2,
    2.7,
    false,
    paint,
  );
  paint
    ..style = PaintingStyle.fill
    ..color = const Color(0xffee8c92).withValues(alpha: .7);
  canvas.drawOval(const Rect.fromLTWH(-.23, -.035, .10, .05), paint);
  canvas.drawOval(const Rect.fromLTWH(.14, -.035, .10, .05), paint);
  canvas.restore();
}

Future<String?> pickMedia(
  BuildContext context, {
  bool video = false,
  bool camera = false,
  bool compress = false,
}) async {
  final vault = WorldScope.of(context).vault;
  final picker = ImagePicker();
  final file = video
      ? await picker.pickVideo(
          source: camera ? ImageSource.camera : ImageSource.gallery,
          maxDuration: camera ? const Duration(minutes: 1) : null,
        )
      : await picker.pickImage(
          source: camera ? ImageSource.camera : ImageSource.gallery,
          requestFullMetadata: false,
        );
  if (file == null) return null;
  if (!video) return vault.importFile(file.path, compress: compress);
  final fits = await file.length() <= Vault.maxAttachmentBytes;
  if (!context.mounted) return null;
  final optimize = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const LocalizedText('Add a video'),
      content: LocalizedText(
        fits
            ? 'Keep the original quality or save a smaller copy for backup and sharing.'
            : 'This video is over 48 MB. Try an optimized copy or select a shorter clip.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const LocalizedText('Cancel'),
        ),
        if (fits)
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const LocalizedText('Keep original'),
          ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: const LocalizedText('Optimize video'),
        ),
      ],
    ),
  );
  if (optimize == null) return null;
  return optimize
      ? vault.importOptimizedVideo(file.path)
      : vault.importFile(file.path);
}

class MediaTile extends StatelessWidget {
  const MediaTile(
    this.entry,
    this.name, {
    super.key,
    this.fit = BoxFit.cover,
    this.full = false,
  });
  final Entry entry;
  final String name;
  final BoxFit fit;
  final bool full;
  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final file = world.vault.file(name);
    final thumb = world.vault.thumbnail(name);
    if (!file.existsSync()) {
      return const Center(
        child: LocalizedText('Attachment unavailable on this device.'),
      );
    }
    if (isVideo(name) && !full && thumb.existsSync()) {
      return Stack(
        fit: StackFit.expand,
        children: [
          Image.file(
            thumb,
            fit: fit,
            cacheWidth: 480,
            excludeFromSemantics: true,
            errorBuilder: (_, _, _) => ColoredBox(
              color: Theme.of(context).colorScheme.primaryContainer,
            ),
          ),
          const Center(
            child: CircleAvatar(
              backgroundColor: ink,
              child: Icon(Icons.play_arrow, color: paper),
            ),
          ),
        ],
      );
    }
    if (isVideo(name)) {
      return full
          ? VideoView(file)
          : const ColoredBox(
              color: ink,
              child: Center(
                child: Icon(
                  Icons.play_circle_outline,
                  color: Colors.white,
                  size: 40,
                ),
              ),
            );
    }
    return Image.file(
      !full && thumb.existsSync() ? thumb : file,
      fit: fit,
      width: double.infinity,
      height: double.infinity,
      cacheWidth: full ? 1600 : 600,
      errorBuilder: (_, _, _) =>
          const Center(child: LocalizedText('Image preview unavailable')),
    );
  }
}

class VideoView extends StatefulWidget {
  const VideoView(this.file, {super.key});
  final File file;
  @override
  State<VideoView> createState() => _VideoViewState();
}

class _VideoViewState extends State<VideoView> {
  late final player = VideoPlayerController.file(widget.file);
  late final initialized = player.initialize();
  double? seeking;
  @override
  void dispose() {
    player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<void>(
    future: initialized,
    builder: (_, snapshot) {
      if (snapshot.hasError) {
        return const Center(child: LocalizedText('Video playback unavailable'));
      }
      if (snapshot.connectionState != ConnectionState.done) {
        return const Center(child: CircularProgressIndicator());
      }
      return Column(
        children: [
          Expanded(
            child: Center(
              child: AspectRatio(
                aspectRatio: player.value.aspectRatio,
                child: VideoPlayer(player),
              ),
            ),
          ),
          ValueListenableBuilder<VideoPlayerValue>(
            valueListenable: player,
            builder: (context, value, _) {
              String clock(Duration duration) =>
                  '${duration.inMinutes}:${(duration.inSeconds % 60).toString().padLeft(2, '0')}';
              final duration = value.duration.inMilliseconds.toDouble();
              final position =
                  (seeking ?? value.position.inMilliseconds.toDouble()).clamp(
                    0.0,
                    duration,
                  );
              return Column(
                children: [
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      IconButton(
                        tooltip: context.miyoriLabel(
                          value.isPlaying ? 'Pause video' : 'Play video',
                        ),
                        icon: Icon(
                          value.isPlaying ? Icons.pause : Icons.play_arrow,
                        ),
                        onPressed: () =>
                            value.isPlaying ? player.pause() : player.play(),
                      ),
                      Text(
                        '${clock(Duration(milliseconds: position.round()))} / ${clock(value.duration)}',
                      ),
                      IconButton(
                        tooltip: context.miyoriLabel(
                          value.volume == 0 ? 'Unmute video' : 'Mute video',
                        ),
                        icon: Icon(
                          value.volume == 0
                              ? Icons.volume_off_outlined
                              : Icons.volume_up_outlined,
                        ),
                        onPressed: () =>
                            player.setVolume(value.volume == 0 ? 1 : 0),
                      ),
                    ],
                  ),
                  if (duration > 0)
                    SizedBox(
                      height: 48,
                      child: Semantics(
                        label: context.miyoriLabel('Seek video'),
                        child: Slider(
                          max: duration,
                          value: position,
                          semanticFormatterCallback: (value) =>
                              clock(Duration(milliseconds: value.round())),
                          onChanged: (value) => setState(() => seeking = value),
                          onChangeEnd: (value) async {
                            await protect(
                              context,
                              () => player.seekTo(
                                Duration(milliseconds: value.round()),
                              ),
                            );
                            if (mounted && seeking == value) {
                              setState(() => seeking = null);
                            }
                          },
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      );
    },
  );
}

Rect shareOrigin(BuildContext context) {
  final box = context.findRenderObject() as RenderBox?;
  return box == null
      ? const Rect.fromLTWH(0, 0, 1, 1)
      : box.localToGlobal(Offset.zero) & box.size;
}

Future<void> shareText(BuildContext context, String text) async => SharePlus
    .instance
    .share(ShareParams(text: text, sharePositionOrigin: shareOrigin(context)));

Future<void> shareFile(
  BuildContext context,
  String path, {
  String? text,
}) async => SharePlus.instance.share(
  ShareParams(
    files: [XFile(path)],
    text: text,
    sharePositionOrigin: shareOrigin(context),
  ),
);

class Keepsake extends StatelessWidget {
  Keepsake({super.key, required this.title, required this.subtitle, this.art});
  final String title, subtitle;
  final Widget? art;
  final GlobalKey capture = GlobalKey();
  @override
  Widget build(BuildContext context) => Frame(
    title: 'Share a keepsake',
    children: [
      RepaintBoundary(
        key: capture,
        child: Scene(
          height: 315,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (art != null) SizedBox(height: 160, child: art!),
              Text(
                title,
                style: const TextStyle(
                  fontFamily: 'Fraunces',
                  fontSize: 35,
                  color: Colors.white,
                ),
              ),
              const SizedBox(height: 8),
              Text(subtitle, style: const TextStyle(color: paper)),
              const SizedBox(height: 20),
              const Text(
                'Miyori',
                style: TextStyle(
                  fontFamily: 'Fraunces',
                  fontSize: 22,
                  color: apricot,
                ),
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 16),
      FilledButton.icon(
        icon: const Icon(Icons.ios_share),
        label: const Text('Share image'),
        onPressed: () => protect(context, () async {
          final boundary =
              capture.currentContext!.findRenderObject()!
                  as RenderRepaintBoundary;
          final image = await boundary.toImage(pixelRatio: 3);
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          image.dispose();
          final root = await getTemporaryDirectory();
          final file = await File('${root.path}/miyori-${uuid.v4()}.png')
              .writeAsBytes(bytes!.buffer.asUint8List());
          if (context.mounted) await shareFile(context, file.path);
        }),
      ),
    ],
  );
}

void tapFeedback() => HapticFeedback.selectionClick();
