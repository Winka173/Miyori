import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/gestures.dart' show Drag, GestureBinding;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:video_player/video_player.dart';

import '../core/desk.dart';
import '../core/diagnostics.dart';
import '../core/domain.dart';
import '../core/model.dart';
import '../core/storage.dart';
import '../core/voice.dart';
import 'duo_scene.dart';
import 'haptics.dart';
import 'icon_motion.dart';
import 'kept.dart';
import 'keobong.dart';
import 'keobong_icons.dart';
import 'media_focus.dart';
import 'motion.dart';
import 'booth.dart' show CameraFrame;
import 'desk.dart' show deskWide;
import 'photo_picker.dart';
import 'strings.dart';
import '../core/cloud_avatar.dart';

export 'keobong.dart';
export 'keobong_icons.dart';
export 'motion.dart';
export 'treasure.dart';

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
    KeoBong.keyword,
    KeoBong.strawberry,
    KeoBong.blush,
    KeoBong.cream,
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
  const display = KeoBong.display;
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: colors,
    fontFamily: KeoBong.body,
    // Routes paint the Kẹo bông backdrop behind every page; see
    // [KeoBongPageTransitions].
    scaffoldBackgroundColor: Colors.transparent,
  );
  const heading = TextStyle(fontFamily: display, fontWeight: FontWeight.w800);
  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(99));
  const label = TextStyle(
    fontFamily: KeoBong.body,
    fontWeight: FontWeight.w800,
    fontSize: 15,
  );
  return base.copyWith(
    pageTransitionsTheme: PageTransitionsTheme(
      builders: {
        for (final entry in const PageTransitionsTheme().builders.entries)
          entry.key: KeoBongPageTransitions(entry.value),
      },
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
      titleTextStyle: heading.copyWith(color: colors.onSurface, fontSize: 25),
      // A transparent bar counts as a black one, so the clock and icons were
      // white on the pale page (MINH33-miyori-06).
      systemOverlayStyle:
          (dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark)
              .copyWith(statusBarColor: Colors.transparent),
    ),
    textTheme: base.textTheme
        .copyWith(
          displayLarge: heading.copyWith(fontSize: 60, height: 1.0),
          displayMedium: heading.copyWith(fontSize: 44, height: 1.05),
          headlineLarge: heading.copyWith(fontSize: 32, height: 1.12),
          headlineMedium: heading.copyWith(fontSize: 26, height: 1.15),
          headlineSmall: heading.copyWith(fontSize: 22, height: 1.18),
          titleLarge: heading.copyWith(fontSize: 20, height: 1.2),
          titleMedium: base.textTheme.titleMedium!.copyWith(
            fontWeight: FontWeight.w800,
          ),
          titleSmall: base.textTheme.titleSmall!.copyWith(
            fontWeight: FontWeight.w800,
          ),
          bodyLarge: base.textTheme.bodyLarge!.copyWith(
            fontSize: 16,
            height: 1.48,
            fontWeight: FontWeight.w600,
          ),
          bodyMedium: base.textTheme.bodyMedium!.copyWith(
            fontSize: 14,
            height: 1.45,
            fontWeight: FontWeight.w600,
          ),
          labelLarge: base.textTheme.labelLarge!.copyWith(
            fontWeight: FontWeight.w800,
          ),
        )
        .apply(bodyColor: colors.onSurface, displayColor: colors.onSurface),
    cardTheme: CardThemeData(
      color: dark ? colors.surfaceContainerLow : Colors.white,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(KeoBong.cardRadius),
        side: BorderSide(
          color: colors.outlineVariant.withValues(alpha: .55),
          width: 2,
        ),
      ),
    ),
    listTileTheme: ListTileThemeData(
      iconColor: colors.primary,
      titleTextStyle: TextStyle(
        fontFamily: KeoBong.body,
        fontWeight: FontWeight.w800,
        fontSize: 15,
        color: colors.onSurface,
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: dark ? colors.surfaceContainerLow : Colors.white,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(18),
        borderSide: BorderSide(color: colors.outlineVariant, width: 2),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(18),
        borderSide: BorderSide(
          color: colors.outlineVariant.withValues(alpha: .7),
          width: 2,
        ),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(18),
        borderSide: BorderSide(color: colors.primary, width: 2.5),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, 52),
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
        shape: shape,
        textStyle: label,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(48, 48),
        shape: shape,
        textStyle: label,
        backgroundColor: dark ? null : Colors.white,
        side: BorderSide(color: colors.outlineVariant, width: 2),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(textStyle: label, shape: shape),
    ),
    chipTheme: ChipThemeData(
      shape: shape,
      labelStyle: label.copyWith(fontSize: 13, color: colors.onSurface),
      side: BorderSide(color: colors.outlineVariant, width: 1.5),
    ),
    dialogTheme: DialogThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      titleTextStyle: heading.copyWith(fontSize: 22, color: colors.onSurface),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: colors.primary,
      foregroundColor: colors.onPrimary,
      shape: const StadiumBorder(),
      focusElevation: 6,
      hoverElevation: 6,
      extendedTextStyle: label.copyWith(
        fontSize: 16,
        fontWeight: FontWeight.w900,
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: colors.surfaceContainerLow,
      indicatorColor: colors.primaryContainer,
      elevation: 0,
    ),
  );
}

/// Wraps the platform page transition so every page route draws the
/// Kẹo bông backdrop behind its (transparent) scaffold and stays opaque.
class KeoBongPageTransitions extends PageTransitionsBuilder {
  const KeoBongPageTransitions(this.inner);
  final PageTransitionsBuilder inner;
  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => inner.buildTransitions(
    route,
    context,
    animation,
    secondaryAnimation,
    KeoBongBackdrop(child: jellyTransition(context, animation, child)),
  );
}

class WorldScope extends InheritedNotifier<World> {
  const WorldScope({super.key, required World world, required super.child})
    : super(notifier: world);
  static World of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<WorldScope>()!.notifier!;
}

/// A page Android may take down with the whole screen while it is in use (a
/// new wallpaper changes the system colours). It is opened by a restorable
/// route, so it comes back; its State restores its own choices.
abstract interface class KeptPage {
  /// A top-level function, marked as an entry point, that returns [keptPageRoute] for this page.
  RestorableRouteBuilder<void> get keptRoute;
}

/// The route of a [KeptPage]. [origin] is where it grows from, as sent by
/// [page] and [pageFrom], or null.
Route<void> keptPageRoute(Object? origin, Widget view) =>
    origin is List && origin.length == 4
    ? _growRoute<void>(
        Rect.fromLTWH(
          (origin[0] as num).toDouble(),
          (origin[1] as num).toDouble(),
          (origin[2] as num).toDouble(),
          (origin[3] as num).toDouble(),
        ),
        view,
      )
    : MaterialPageRoute<void>(builder: (_) => view);

/// Puts the keyboard away before a page or picker opens, so a text field
/// does not take it back afterwards. Focus on a button or tile stays.
void leaveField() {
  final focus = FocusManager.instance.primaryFocus;
  if (focus?.context?.findAncestorStateOfType<EditableTextState>() != null) {
    focus!.unfocus();
  }
}

Future<T?> page<T>(BuildContext context, Widget view) {
  leaveField();
  // A page opened by a tap grows out of the spot that was tapped.
  final tap = _recentTap();
  if (tap != null && !KeoBong.still(context)) {
    return _grow<T>(
      context,
      Rect.fromCenter(center: tap, width: 96, height: 96),
      view,
    );
  }
  if (view case final KeptPage kept) {
    Navigator.of(context).restorablePush(kept.keptRoute);
    return Future.value();
  }
  return Navigator.of(context).push<T>(MaterialPageRoute(builder: (_) => view));
}

Offset? _lastTap;
DateTime? _lastTapAt;
bool _tracking = false;

/// Remembers where the screen was last touched, so [page] can open a page
/// from there. Called once at startup.
void trackTaps() {
  if (_tracking) return;
  _tracking = true;
  GestureBinding.instance.pointerRouter.addGlobalRoute((event) {
    if (event is PointerUpEvent) {
      _lastTap = event.position;
      _lastTapAt = DateTime.now();
    }
  });
}

Offset? _recentTap() {
  final at = _lastTapAt;
  if (at == null || DateTime.now().difference(at).inMilliseconds > 700) {
    return null;
  }
  return _lastTap;
}

/// Opens [view] growing out of the widget at [from] (a tile): the page is
/// revealed through a rounded window that expands from the tile's rectangle
/// to the whole screen, and shrinks back into it on the way out.
Future<T?> pageFrom<T>(
  BuildContext from,
  Widget view, {
  (IconData, Object)? mark,
}) {
  leaveField();
  // The tile's icon flies into the page's title (see [Frame]).
  if (mark != null && view is! KeptPage) {
    view = FeatureMark(icon: mark.$1, tag: mark.$2, child: view);
  }
  final box = from.findRenderObject();
  if (KeoBong.still(from) || box is! RenderBox || !box.hasSize) {
    return page<T>(from, view);
  }
  return _grow<T>(from, box.localToGlobal(Offset.zero) & box.size, view);
}

Future<T?> _grow<T>(BuildContext from, Rect origin, Widget view) {
  if (view case final KeptPage kept) {
    Navigator.of(from).restorablePush(
      kept.keptRoute,
      arguments: [origin.left, origin.top, origin.width, origin.height],
    );
    return Future.value();
  }
  return Navigator.of(from).push<T>(_growRoute<T>(origin, view));
}

Route<T> _growRoute<T>(Rect origin, Widget view) => PageRouteBuilder<T>(
  transitionDuration: const Duration(milliseconds: 460),
  reverseTransitionDuration: const Duration(milliseconds: 340),
  // The theme's transition draws the backdrop for MaterialPageRoute;
  // this route bypasses it, so it paints the backdrop itself.
  pageBuilder: (_, _, _) => KeoBongBackdrop(child: view),
  transitionsBuilder: (context, animation, _, child) {
    final t = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    return AnimatedBuilder(
      animation: t,
      child: child,
      builder: (context, child) {
        final screen = Offset.zero & MediaQuery.sizeOf(context);
        final rect = Rect.lerp(origin, screen, t.value)!;
        final radius = 22 * (1 - t.value);
        return ClipPath(
          clipper: _RevealClip(rect, radius),
          child: Opacity(
            opacity: (t.value * 2.2).clamp(0.0, 1.0),
            child: child,
          ),
        );
      },
    );
  },
);

class _RevealClip extends CustomClipper<Path> {
  const _RevealClip(this.rect, this.radius);
  final Rect rect;
  final double radius;
  @override
  Path getClip(Size size) =>
      Path()..addRRect(RRect.fromRectAndRadius(rect, Radius.circular(radius)));
  @override
  bool shouldReclip(_RevealClip old) =>
      old.rect != rect || old.radius != radius;
}

void note(BuildContext context, String message) => ScaffoldMessenger.of(context)
  ..hideCurrentSnackBar()
  ..showSnackBar(
    SnackBar(
      content: LocalizedText(message),
      // Not a bar across a whole PC window.
      behavior: deskWide(context) ? SnackBarBehavior.floating : null,
      width: deskWide(context) ? 480 : null,
    ),
  );

Future<void> protect(
  BuildContext context,
  Future<void> Function() action,
) async {
  try {
    await action();
  } on FormatException catch (error) {
    if (context.mounted) note(context, error.message);
  } catch (error) {
    Diagnostics.record(error, where: 'protect');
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
    this.tone = CandyTone.primary,
    this.stitched = false,
  });
  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsets padding;
  final Color? color;
  final CandyTone tone;
  final bool stitched;
  @override
  Widget build(BuildContext context) => CandyCard(
    onTap: onTap,
    padding: padding,
    color: color,
    tone: tone,
    stitched: stitched,
    child: child,
  );
}

class Frame extends StatelessWidget {
  const Frame({
    super.key,
    required this.title,
    required this.children,
    this.beside = const [],
    this.pinned = false,
    this.preview,
    this.actions = const [],
    this.fab,
    this.localizeTitle = true,
    this.leading,
  });
  final String title;
  final bool localizeTitle;
  final Widget? leading;
  final List<Widget> children;

  /// The second column of a wide PC window; below [children] elsewhere.
  final List<Widget> beside;

  /// The first column stays in view while [beside] scrolls.
  final bool pinned;

  /// See [Content.preview].
  final PreviewCard? preview;
  final List<Widget> actions;
  final Widget? fab;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      // Long titles shrink to fit rather than lose their ending.
      title: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: AlignmentDirectional.centerStart,
        child: switch (FeatureMark.maybeOf(context)) {
          final mark? => Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Hero(tag: mark.tag, child: CandyIcon(mark.icon, size: 34)),
              const SizedBox(width: 8),
              KineticText(
                localizeTitle ? context.miyoriLabel(title) : title,
                maxLines: 1,
              ),
            ],
          ),
          null => KineticText(
            localizeTitle ? context.miyoriLabel(title) : title,
            maxLines: 1,
          ),
        },
      ),
      leading: leading,
      actions: actions,
    ),
    bottomNavigationBar: FabDock.of(fab),
    body: fab == null
        ? Content(
            beside: beside,
            pinned: pinned,
            preview: preview,
            children: children,
          )
        : FabDock.fade(
            Content(
              bottomInset: FabDock.contentInset,
              beside: beside,
              pinned: pinned,
              preview: preview,
              children: children,
            ),
          ),
  );
}

/// The page's main action in its own strip above the system bar, so it never
/// covers list content, empty states or the last card.
class FabDock extends StatelessWidget {
  const FabDock(this.child, {super.key});
  final Widget child;

  static const contentInset = 32.0;

  static Widget? of(Widget? fab) => fab == null ? null : FabDock(fab);

  /// Softens the edge where scrolling content meets the dock.
  static Widget fade(Widget scrollable) => ShaderMask(
    blendMode: BlendMode.dstIn,
    shaderCallback: (bounds) => LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: const [Colors.black, Colors.black, Colors.transparent],
      stops: [0, 1 - 28 / max(bounds.height, 56), 1],
    ).createShader(bounds),
    child: scrollable,
  );

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: LayoutBuilder(
      builder: (context, constraints) {
        final gutter = Content._gutter(constraints.maxWidth);
        return Padding(
          padding: EdgeInsets.fromLTRB(gutter, 4, gutter, 12),
          child: Align(
            alignment: AlignmentDirectional.centerEnd,
            heightFactor: 1,
            child: child,
          ),
        );
      },
    ),
  );
}

/// What a page is changing, shown at the top in a card of its own. [child] is
/// laid out at [height] and only scaled when the card gets smaller.
class PreviewCard {
  const PreviewCard({
    required this.child,
    required this.height,
    required this.least,
  });
  final Widget child;
  final double height, least;
}

/// How wide the page itself must be for two columns.
const deskColumnsWidth = 820.0;

class Content extends StatefulWidget {
  const Content({
    super.key,
    required this.children,
    this.beside = const [],
    this.pinned = false,
    this.preview,
    this.bottomInset = 96,
  }) : _slivers = null,
       _controller = null,
       _semanticChildCount = null,
       _keyboardDismissBehavior = ScrollViewKeyboardDismissBehavior.manual;

  /// Gives lazy lists and grids the same outer padding as regular content.
  const Content.slivers({
    super.key,
    required List<Widget> this._slivers,
    this._controller,
    this._semanticChildCount,
    this._keyboardDismissBehavior = ScrollViewKeyboardDismissBehavior.manual,
    this.bottomInset = 96,
  }) : children = const [],
       beside = const [],
       preview = null,
       pinned = false;

  final List<Widget> children;

  /// The second column of a wide PC window; below [children] elsewhere.
  final List<Widget> beside;

  /// The first column stays in view while [beside] scrolls.
  final bool pinned;

  /// Stands above [children]. On a tall enough phone it stays in view and gets
  /// smaller while the rest scrolls under it, so a choice made further down is
  /// seen at once.
  final PreviewCard? preview;
  final double bottomInset;
  final List<Widget>? _slivers;
  final ScrollController? _controller;
  final int? _semanticChildCount;
  final ScrollViewKeyboardDismissBehavior _keyboardDismissBehavior;

  static const blockSpacing = 14.0;

  static double _gutter(double width, [double most = 740]) =>
      max(20.0, (width - most) / 2);

  @override
  State<Content> createState() => _ContentState();

  /// Stand-alone blocks get a shared 14 px rhythm between them; text, spacers
  /// and section headers keep the spacing their page gives them.
  static bool _block(Widget child) =>
      child is Kept && _block(child.child) ||
      child is CandyCard ||
      child is Panel ||
      child is Empty ||
      child is Scene ||
      child is FeatureGrid ||
      child is Wrap ||
      child is ButtonStyleButton;
}

class _ContentState extends State<Content> {
  final _scroll = ScrollController();
  Drag? _drag;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Widget _preview(PreviewCard card) => Panel(
    child: SizedBox(height: card.height, child: card.child),
  );

  Widget _underPreview(PreviewCard card, double gutter) {
    const top = 12.0;
    // The panel's own padding, above and below.
    const frame = 36.0;
    double height() {
      final gone = _scroll.hasClients ? max(0.0, _scroll.offset) : 0.0;
      return max(card.least, card.height - gone);
    }

    return Stack(
      children: [
        ClipRect(
          clipper: _BelowPreview(_scroll, () => top + frame + height() - 28),
          child: ListView(
            controller: _scroll,
            padding: EdgeInsets.fromLTRB(
              gutter,
              top + frame + card.height + Content.blockSpacing,
              gutter,
              widget.bottomInset,
            ),
            children: _rows([...widget.children, ...widget.beside]),
          ),
        ),
        Positioned(
          left: gutter,
          right: gutter,
          top: top,
          // A drag that starts on the card scrolls the page as well.
          child: GestureDetector(
            onVerticalDragStart: (details) =>
                _drag = _scroll.position.drag(details, () => _drag = null),
            onVerticalDragUpdate: (details) => _drag?.update(details),
            onVerticalDragEnd: (details) => _drag?.end(details),
            onVerticalDragCancel: () => _drag?.cancel(),
            child: StaggerIn(
              index: 0,
              child: LayoutBuilder(
                builder: (context, box) => AnimatedBuilder(
                  animation: _scroll,
                  builder: (context, child) => Panel(
                    child: SizedBox(
                      height: height(),
                      child: FittedBox(child: child),
                    ),
                  ),
                  child: SizedBox(
                    width: box.maxWidth - frame,
                    height: card.height,
                    child: card.child,
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  final _kept = KeptDiff<Kept>();

  /// The children, with the [Kept] one that is leaving still among them.
  List<Widget> _withLeaving(BuildContext context) {
    final all = [...widget.children, ...widget.beside];
    final mine = [
      for (final c in all)
        if (c is Kept) (c.id, c),
    ];
    final merged = _kept.merge(
      mine,
      view: mine.isEmpty ? _view : (_view = mine.first.$2.view),
      still: KeoBong.still(context),
    );
    if (_kept.leaving == null) return all;
    final at = merged.indexWhere((e) => e.$1 == _kept.leaving);
    final row = merged[at].$2;
    // Before the row it stood before, or after the one it stood after.
    final next = at + 1 < merged.length ? merged[at + 1].$2 : null;
    final last = at > 0 ? merged[at - 1].$2 : null;
    final place = next != null
        ? all.indexOf(next)
        : last != null
        ? all.indexOf(last) + 1
        : (_place ?? all.length).clamp(0, all.length);
    return [...all]..insert(place, row);
  }

  Object? _view;

  /// Where the first [Kept] stood, for when the last one leaves.
  int? _place;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final columns =
          widget.beside.isNotEmpty &&
          onPc &&
          constraints.maxWidth >= deskColumnsWidth;
      final gutter = Content._gutter(
        constraints.maxWidth,
        columns ? 1160 : 740,
      );
      final padding = EdgeInsets.fromLTRB(
        gutter,
        12,
        gutter,
        widget.bottomInset,
      );
      if (widget._slivers case final slivers?) {
        return CustomScrollView(
          controller: widget._controller,
          semanticChildCount: widget._semanticChildCount,
          keyboardDismissBehavior: widget._keyboardDismissBehavior,
          slivers: [
            SliverPadding(
              padding: padding,
              sliver: SliverMainAxisGroup(slivers: slivers),
            ),
          ],
        );
      }
      final preview = widget.preview;
      if (preview != null && !columns && constraints.maxHeight >= 560) {
        return _underPreview(preview, gutter);
      }
      final top = [if (preview != null) _preview(preview), ...widget.children];
      if (columns && widget.pinned) {
        Widget column(List<Widget> children) => Expanded(
          child: ListView(
            primary: false,
            padding: EdgeInsets.fromLTRB(0, 12, 0, widget.bottomInset),
            children: _rows(children),
          ),
        );
        return Padding(
          padding: EdgeInsets.symmetric(horizontal: gutter),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              column(top),
              const SizedBox(width: 32),
              column(widget.beside),
            ],
          ),
        );
      }
      if (columns) {
        return SingleChildScrollView(
          padding: padding,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final (i, column) in [top, widget.beside].indexed) ...[
                if (i > 0) const SizedBox(width: 32),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: _rows(column),
                  ),
                ),
              ],
            ],
          ),
        );
      }
      final children = _withLeaving(context);
      final first = [
        ...widget.children,
        ...widget.beside,
      ].indexWhere((c) => c is Kept);
      if (first >= 0) _place = first;
      return ListView(
        padding: padding,
        children: _rows([if (preview != null) _preview(preview), ...children]),
      );
    },
  );

  List<Widget> _rows(List<Widget> children) => [
    for (var i = 0; i < children.length; i++)
      StaggerIn(
        key: children[i].key == null ? null : ValueKey<Key>(children[i].key!),
        index: i,
        child: _moving(
          children[i],
          i > 0 &&
                  Content._block(children[i - 1]) &&
                  Content._block(children[i])
              ? Padding(
                  padding: const EdgeInsets.only(top: Content.blockSpacing),
                  child: children[i],
                )
              : children[i],
        ),
      ),
  ];

  Widget _moving(Widget child, Widget row) => child is! Kept
      ? row
      : KeptMotion(
          move: child.id == _kept.leaving
              ? KeptMove.leave
              : child.id == _kept.arriving
              ? KeptMove.arrive
              : KeptMove.rest,
          onDone: () => setState(() => _kept.done(child.id)),
          child: row,
        );
}

/// Hides what has scrolled behind the preview card.
class _BelowPreview extends CustomClipper<Rect> {
  _BelowPreview(Listenable scroll, this.top) : super(reclip: scroll);
  final double Function() top;
  @override
  Rect getClip(Size size) => Rect.fromLTRB(0, top(), size.width, size.height);
  @override
  bool shouldReclip(_BelowPreview old) => true;
}

class Section extends StatelessWidget {
  const Section(
    this.title, {
    super.key,
    this.subtitle,
    this.action,
    this.localize = true,
  });
  final String title;
  final String? subtitle;
  final Widget? action;
  final bool localize;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 26, bottom: 12),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                header: true,
                child: Ribbon(localize ? context.miyoriLabel(title) : title),
              ),
              if (subtitle != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8, left: 4),
                  child: Text(
                    localize ? context.miyoriLabel(subtitle!) : subtitle!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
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

/// One entry in a [FeatureGrid].
typedef Feature = (String title, IconData icon, Widget screen, CandyTone tone);

/// Three-column grid of candy tiles opening feature screens.
class FeatureGrid extends StatelessWidget {
  const FeatureGrid(this.features, {super.key, this.largeTextColumns = 3});
  final List<Feature> features;
  final int largeTextColumns;

  static const _label = TextStyle(
    fontWeight: FontWeight.w900,
    fontSize: 13,
    height: 1.15,
  );

  /// The label size at which every word of this grid fits in [width].
  double _wordFit(BuildContext context, double width) {
    final style = DefaultTextStyle.of(context).style.merge(_label);
    final painter = TextPainter(
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    );
    var widest = 0.0;
    for (final (title, _, _, _) in features) {
      for (final word in context.miyoriLabel(title).split(RegExp(r'\s+'))) {
        painter
          ..text = TextSpan(text: word, style: style)
          ..layout();
        widest = max(widest, painter.width);
      }
    }
    painter.dispose();
    return widest <= width ? 13 : 13 * width / widest;
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final largeText = MediaQuery.textScalerOf(context).scale(16) > 24;
      final columns = box.maxWidth > 560
          ? 4
          : (largeText ? largeTextColumns : 3);
      // Large text shrinks until the longest word fits its tile: "Distance"
      // broke into "Distanc / e" (MINH33-miyori-05).
      final fontSize = _wordFit(
        context,
        (box.maxWidth - 10 * (columns - 1)) / columns - 18,
      );
      Widget tile(Feature feature, int index) {
        final (title, icon, screen, tone) = feature;
        final c = CandyColors.of(context, tone: tone);
        // Tiles pop in one after another; a tap pops the icon out of the
        // tile, then the page opens from the tile.
        return StaggerIn(
          index: index % 12,
          child: _FeatureTile(
            icon: icon,
            screen: screen,
            builder: (pop) => CandyCard(
              tone: tone,
              radius: 22,
              padding: const EdgeInsets.fromLTRB(6, 12, 6, 10),
              onTap: pop.open,
              child: SizedBox(
                width: double.infinity,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      width: 52,
                      height: 52,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Theme.of(context).brightness == Brightness.dark
                            ? Color.alphaBlend(
                                c.edge.withValues(alpha: .3),
                                c.top,
                              )
                            : Colors.white.withValues(alpha: .82),
                      ),
                      child: Hero(
                        tag: pop.tag,
                        child: PopIcon(
                          icon,
                          size: 42,
                          color: candyInk(context, tone),
                          trigger: pop.trigger,
                          pressed: pop.pressed,
                          tilt: pop.tilt,
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      context.miyoriLabel(title),
                      textAlign: TextAlign.center,
                      style: _label.copyWith(fontSize: fontSize),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      }

      return Column(
        children: [
          for (var i = 0; i < features.length; i += columns)
            Padding(
              padding: EdgeInsets.only(top: i == 0 ? 0 : 10),
              child: IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var j = i; j < i + columns; j++) ...[
                      if (j > i) const SizedBox(width: 10),
                      Expanded(
                        child: j < features.length
                            ? tile(features[j], j)
                            : const SizedBox.shrink(),
                      ),
                    ],
                  ],
                ),
              ),
            ),
        ],
      );
    },
  );
}

/// The tile icon pops, then flies into the page title after 240 ms.
class _FeatureTile extends StatefulWidget {
  const _FeatureTile({
    required this.icon,
    required this.screen,
    required this.builder,
  });
  final IconData icon;
  final Widget screen;
  final Widget Function(_FeatureTileState pop) builder;
  @override
  State<_FeatureTile> createState() => _FeatureTileState();
}

class _FeatureTileState extends State<_FeatureTile> {
  final tag = Object();
  int trigger = 0;
  bool pressed = false;
  double tilt = 0;
  Timer? _opening;

  void open() {
    if (_opening != null) return;
    flyHearts(context, count: 3);
    final mark = featureArt.containsKey(widget.icon);
    void go() {
      _opening = null;
      if (!mounted) return;
      pageFrom(context, widget.screen, mark: mark ? (widget.icon, tag) : null);
    }

    if (KeoBong.still(context)) return go();
    setState(() => trigger++);
    _opening = Timer(const Duration(milliseconds: 240), go);
  }

  void _press(bool down, [Offset? at]) {
    final box = context.findRenderObject();
    setState(() {
      pressed = down;
      if (at != null && box is RenderBox && box.hasSize) {
        tilt = (at.dx / box.size.width * 2 - 1).clamp(-1.0, 1.0);
      }
    });
  }

  @override
  void dispose() {
    _opening?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (event) => _press(true, event.localPosition),
      onPointerUp: (_) => _press(false),
      onPointerCancel: (_) => _press(false),
      child: widget.builder(this),
    );
  }
}

/// Empty-state still lifes (`assets/illustrations/empty/empty-<name>.webp`),
/// keyed by the icon each empty state passes.
final _emptyProps = <IconData, String>{
  Icons.photo_album_outlined: 'memories',
  Icons.auto_stories_outlined: 'journal',
  Icons.markunread_mailbox_outlined: 'letters',
  Icons.public_outlined: 'letters',
  Icons.timeline_outlined: 'plans',
  Icons.event_outlined: 'plans',
  Icons.flag_rounded: 'goals',
  Icons.music_note_outlined: 'music',
  Icons.camera_outlined: 'photobooth',
  Icons.camera_alt_outlined: 'photobooth',
  Icons.notifications_none: 'inbox',
};

class Empty extends StatelessWidget {
  const Empty(
    this.title,
    this.message,
    this.icon, {
    super.key,
    this.action,
    this.localize = true,
    this.art,
    this.artHeight = 150,
  });
  final String title, message;
  final IconData icon;
  final Widget? action;
  final bool localize;

  /// A painted vignette (`keobong/illus/<art>.webp`: journal, nopartner,
  /// offline, error; or a painting by its folder, such as `pet/pet-nap` or
  /// `./chibi-an-teddy`) shown instead of the user's chibi and [icon]. A
  /// scene of the two (`duo/`) only when it can stand for this couple.
  final String? art;
  final double artHeight;
  @override
  Widget build(BuildContext context) {
    final world = context
        .dependOnInheritedWidgetOfExactType<WorldScope>()
        ?.notifier;
    // Both of you, with the feature's object between you; poses change
    // from page to page so empty screens don't all look the same.
    const poses = [ChibiPose.wave, ChibiPose.none, ChibiPose.cheer];
    const moods = [ChibiMood.wink, ChibiMood.happy, ChibiMood.smile];
    final seed = icon.codePoint;
    final vignette = _emptyProps[icon];
    final fallback = featureArt.containsKey(icon)
        ? CandyIcon(icon, size: 50)
        : CircleAvatar(
            radius: 22,
            backgroundColor: Theme.of(context).colorScheme.surface,
            child: Icon(
              icon,
              size: 24,
              color: Theme.of(context).colorScheme.primary,
            ),
          );
    // A painted still life of the feature's object when one exists.
    final prop = vignette == null
        ? fallback
        : Image.asset(
            'assets/illustrations/empty/empty-$vignette.webp',
            height: 96,
            cacheHeight: 288,
            errorBuilder: (_, _, _) => fallback,
          );
    final chibi = FittedBox(
      fit: BoxFit.scaleDown,
      child: ChibiCouple(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            LivelyChibi(
              Chibi.of(
                (world == null ? null : myAvatar(world)),
                mood: moods[seed % 3],
                pose: poses[seed % 3],
                size: vignette == null ? 84 : 72,
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 22),
              child: Wiggle(trigger: seed, child: prop),
            ),
            LivelyChibi(
              Chibi.of(
                world == null ? null : partnerAvatar(world),
                partner: true,
                mood: ChibiMood.happy,
                pose: poses[(seed + 1) % 3],
                size: vignette == null ? 84 : 72,
              ),
              delay: const Duration(milliseconds: 900),
            ),
          ],
        ),
      ),
    );
    final pair = art?.startsWith('duo/') ?? false;
    final side = pair && world != null
        ? duoFlip(myAvatar(world), partnerAvatar(world))
        : null;
    return Panel(
      stitched: true,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
        child: Column(
          children: [
            if (art case final art? when !pair || side != null)
              ExcludeSemantics(
                child: Transform.flip(
                  flipX: side ?? false,
                  child: Image.asset(
                    art.contains('/')
                        ? 'assets/illustrations/keobong/'
                              '${art.replaceFirst('./', '')}.webp'
                        : 'assets/illustrations/keobong/illus/$art.webp',
                    height: artHeight,
                    cacheHeight: 450,
                    errorBuilder: (_, _, _) => chibi,
                  ),
                ),
              )
            else
              chibi,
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
}

enum SceneArtwork {
  garden,
  booth,
  night,
  cameo,
  sweetheart,
  // Painted backgrounds (the couple's own chibis still stand on top).
  ping,
  photobooth,
  firsts,
  capsule,
  timeline,
  distance;

  /// The painted plate behind the chibis, or null for the drawn candy sky.
  String? get plate => switch (this) {
    ping => 'assets/illustrations/heroes/hero-ping.webp',
    photobooth => 'assets/illustrations/heroes/hero-booth.webp',
    firsts => 'assets/illustrations/heroes/hero-firsts.webp',
    capsule => 'assets/illustrations/heroes/hero-capsule.webp',
    timeline => 'assets/illustrations/heroes/hero-timeline.webp',
    distance => 'assets/illustrations/heroes/hero-distance.webp',
    _ => null,
  };
}

/// Kẹo bông scene art: an evening candy sky (or a night sky for the questions
/// and for spaces without a pair) with both chibis standing bottom-right.
class SceneImage extends StatelessWidget {
  const SceneImage(this.artwork, {super.key, this.characters = true});
  final SceneArtwork artwork;
  final bool characters;
  @override
  Widget build(BuildContext context) {
    final world = context
        .dependOnInheritedWidgetOfExactType<WorldScope>()
        ?.notifier;
    final night = artwork == SceneArtwork.night || !characters;
    final (ChibiPose mePose, ChibiPose partnerPose) = switch (artwork) {
      SceneArtwork.booth ||
      SceneArtwork.photobooth ||
      SceneArtwork.cameo => (ChibiPose.camera, ChibiPose.wave),
      // The heart (and its heart eyes) only where love is the point.
      SceneArtwork.ping => (ChibiPose.wave, ChibiPose.heart),
      SceneArtwork.distance => (ChibiPose.wave, ChibiPose.wave),
      SceneArtwork.garden => (ChibiPose.wave, ChibiPose.heart),
      _ => (ChibiPose.none, ChibiPose.wave),
    };
    return ExcludeSemantics(
      child: LayoutBuilder(
        builder: (context, box) {
          final height = box.maxHeight.isFinite ? box.maxHeight : 170.0;
          final chibi = (height * .62).clamp(84.0, 150.0) * .72;
          final me = Chibi.of(
            world == null ? null : myAvatar(world),
            mood: ChibiMood.happy,
            pose: mePose,
            full: true,
            size: chibi,
          );
          return Stack(
            fit: StackFit.expand,
            clipBehavior: Clip.hardEdge,
            children: [
              if (artwork.plate case final plate?)
                // A slow drift keeps the painted scene alive.
                AmbientPulse(
                  every: const Duration(milliseconds: 6000),
                  length: const Duration(milliseconds: 6000),
                  builder: (context, t, child) => Transform.scale(
                    scale: 1.04 + .02 * sin(t * pi),
                    alignment: Alignment.centerRight,
                    child: child,
                  ),
                  child: Image.asset(
                    plate,
                    fit: BoxFit.cover,
                    alignment: Alignment.centerRight,
                    errorBuilder: (_, _, _) =>
                        CustomPaint(painter: CandySkyScene(night: night, t: 0)),
                  ),
                )
              else
                AmbientPulse(
                  every: const Duration(milliseconds: 3200),
                  length: const Duration(milliseconds: 1800),
                  builder: (context, t, _) => CustomPaint(
                    painter: CandySkyScene(night: night, t: t),
                  ),
                ),
              if (!night)
                Positioned(
                  right: 6,
                  bottom: -chibi * .08,
                  child: ChibiCouple(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Stack(
                          clipBehavior: Clip.none,
                          children: [
                            LivelyChibi(me),
                            // The camera sits at (60, 110) of the 120×170 art.
                            if (mePose == ChibiPose.camera &&
                                me.costume == null)
                              Positioned(
                                left: chibi * .5 - chibi * .3,
                                top: chibi * 110 / 120 - chibi * .3,
                                child: FlashPop(size: chibi * .6),
                              ),
                          ],
                        ),
                        LivelyChibi(
                          Chibi.of(
                            (world == null ? null : partnerAvatar(world)),
                            partner: true,
                            mood: ChibiMood.happy,
                            pose: partnerPose,
                            full: true,
                            size: chibi,
                          ),
                          delay: const Duration(milliseconds: 1700),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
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
        children: [
          Positioned.fill(
            child: SceneImage(
              artwork ?? SceneArtwork.sweetheart,
              characters: pair,
            ),
          ),
          if (child != null)
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: MediaQuery.textScalerOf(context).scale(16) >= 24
                        ? const [
                            Color(0xd6371426),
                            Color(0xb3371426),
                            Color(0xa6371426),
                          ]
                        : const [
                            Color(0x99371426),
                            Color(0x40371426),
                            Color(0x00371426),
                          ],
                    stops: const [0, .54, 1],
                  ),
                ),
              ),
            ),
          if (child != null)
            LayoutBuilder(
              // Text keeps to the darker left side so it never runs over the
              // painted couple; large text gets the full, darkened width.
              builder: (context, constraints) => Padding(
                padding: EdgeInsetsDirectional.fromSTEB(
                  24,
                  24,
                  pair && MediaQuery.textScalerOf(context).scale(16) < 24
                      ? max(24, constraints.maxWidth * .4)
                      : 24,
                  24,
                ),
                child: child!,
              ),
            ),
        ],
      ),
    ),
  );
}

/// Evening cotton-candy sky used behind hero text: dark enough on the left
/// for cream text, with clouds, sparkles and a hill on the right.
class CandySkyScene extends CustomPainter {
  CandySkyScene({this.night = false, this.t = 0});
  final bool night;

  /// Twinkle phase from [AmbientPulse] (0 = resting).
  final double t;
  @override
  void paint(Canvas c, Size s) {
    final area = Offset.zero & s;
    c.drawRect(
      area,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: night
              ? const [Color(0xff241532), Color(0xff4a2a5e), Color(0xff8a4a78)]
              : const [Color(0xff5a1e3c), Color(0xff9c3a5e), Color(0xffe47a98)],
        ).createShader(area),
    );
    final random = Random(29);
    final star = Paint();
    for (var i = 0; i < (night ? 90 : 36); i++) {
      final glint = i % 5 == 0 ? sin(pi * t) * .45 : 0.0;
      star.color = Colors.white.withValues(
        alpha: (.15 + random.nextDouble() * .5 + glint).clamp(0.0, 1.0),
      );
      c.drawCircle(
        Offset(
          random.nextDouble() * s.width,
          random.nextDouble() * s.height * .8,
        ),
        .5 + random.nextDouble() * 1.3,
        star,
      );
    }
    final glow = Offset(s.width * .8, s.height * .28);
    c.drawCircle(
      glow,
      90,
      Paint()
        ..shader = RadialGradient(
          colors: [
            const Color(0xffffd6b8).withValues(alpha: .5),
            const Color(0xffffd6b8).withValues(alpha: 0),
          ],
        ).createShader(Rect.fromCircle(center: glow, radius: 90)),
    );
    final cloud = Paint()
      ..color = Colors.white.withValues(alpha: night ? .1 : .22);
    for (final (x, y, r) in const [
      (.62, .2, 1.0),
      (.9, .42, .8),
      (.48, .55, .6),
    ]) {
      final at = Offset(s.width * x, s.height * y);
      for (final (dx, dy, k) in const [
        (-22.0, 6.0, 14.0),
        (0.0, 0.0, 20.0),
        (24.0, 6.0, 15.0),
      ]) {
        c.drawCircle(at + Offset(dx * r, dy * r), k * r, cloud);
      }
    }
    final spark = Paint()..color = KeoBong.sparkle;
    for (final (x, y, r0) in const [
      (.55, .14, 7.0),
      (.93, .16, 5.0),
      (.7, .62, 4.0),
    ]) {
      final o = Offset(s.width * x, s.height * y);
      final r = r0 * (1 + .5 * sin(pi * t));
      c.drawPath(
        Path()
          ..moveTo(o.dx, o.dy - r)
          ..quadraticBezierTo(o.dx, o.dy, o.dx + r, o.dy)
          ..quadraticBezierTo(o.dx, o.dy, o.dx, o.dy + r)
          ..quadraticBezierTo(o.dx, o.dy, o.dx - r, o.dy)
          ..quadraticBezierTo(o.dx, o.dy, o.dx, o.dy - r)
          ..close(),
        spark,
      );
    }
    c.drawPath(
      Path()
        ..moveTo(s.width * .35, s.height)
        ..quadraticBezierTo(s.width * .7, s.height * .7, s.width, s.height * .8)
        ..lineTo(s.width, s.height)
        ..close(),
      Paint()
        ..color = night
            ? const Color(0xff3a2550)
            : const Color(0xffb4dfaa).withValues(alpha: .55),
    );
  }

  @override
  bool shouldRepaint(covariant CandySkyScene old) =>
      old.night != night || old.t != t;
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
  if (camera && onPc) {
    // Windows has no camera sheet to borrow; the booth's viewfinder does it.
    final shot = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) =>
            const CameraFrame(instruction: 'Take photo', returnTemporary: true),
      ),
    );
    if (shot == null) return null;
    try {
      return await vault.importFile(shot, compress: compress);
    } finally {
      await File(shot).delete().catchError((Object _) => File(shot));
    }
  }
  final picker = photoPicker();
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

/// Shows a [Skeleton] while a photo decodes, then fades the photo in. Cached
/// photos appear at once.
Widget _fadeInOverSkeleton(
  BuildContext context,
  Widget child,
  int? frame,
  bool synchronous,
) {
  if (synchronous) return child;
  return Stack(
    fit: StackFit.expand,
    children: [
      if (frame == null) const Skeleton(height: double.infinity, radius: 0),
      AnimatedOpacity(
        opacity: frame == null ? 0 : 1,
        duration: KeoBong.still(context)
            ? Duration.zero
            : const Duration(milliseconds: 220),
        curve: Curves.easeOut,
        child: child,
      ),
    ],
  );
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
            frameBuilder: _fadeInOverSkeleton,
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
    if (isAudio(name)) {
      return ColoredBox(
        color: Theme.of(context).colorScheme.primaryContainer,
        child: Center(
          child: Icon(
            Icons.graphic_eq,
            size: 40,
            semanticLabel: context.miyoriLabel('Voice recording'),
          ),
        ),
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
      frameBuilder: _fadeInOverSkeleton,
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
  // The plugin would take the audio for good, so MediaFocus borrows it.
  late final player = VideoPlayerController.file(
    widget.file,
    videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
  );
  late final initialized = player.initialize();
  double? seeking;
  bool audible = false;

  @override
  void initState() {
    super.initState();
    player.addListener(_audioChanged);
  }

  /// Other apps pause only while this video can be heard.
  void _audioChanged() {
    final now = player.value.isPlaying && player.value.volume > 0;
    if (now == audible) return;
    audible = now;
    unawaited(
      now ? MediaFocus.take(this, player.pause) : MediaFocus.give(this),
    );
  }

  @override
  void dispose() {
    player.removeListener(_audioChanged);
    unawaited(player.dispose().whenComplete(() => MediaFocus.give(this)));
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
        return const Skeleton(height: double.infinity, radius: 0);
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
    localizeTitle: true,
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
        label: const LocalizedText('Share image'),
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

/// Selection tick that respects the Haptics preference.
void tapFeedback([BuildContext? context]) => MiyoriFeedback.selection(context);

/// The file-sharing way of doing something, folded away for couples who are
/// paired through the cloud (where it happens on its own).
class OfflineRoute extends StatelessWidget {
  const OfflineRoute({super.key, required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Theme(
    data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
    child: ExpansionTile(
      tilePadding: EdgeInsets.zero,
      childrenPadding: EdgeInsets.zero,
      expandedCrossAxisAlignment: CrossAxisAlignment.start,
      leading: const Icon(Icons.folder_zip_outlined),
      title: const LocalizedText('Without the cloud'),
      subtitle: const LocalizedText('Share a file by hand instead'),
      children: children,
    ),
  );
}

/// A small "?" that opens the longer explanation in a sheet, so pages keep
/// to one line of text.
class HelpButton extends StatelessWidget {
  const HelpButton(this.more, {super.key});
  final String more;
  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: context.miyoriLabel('More about this'),
    icon: const Icon(Icons.help_outline_rounded),
    onPressed: () => showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 32),
        child: LocalizedText(more),
      ),
    ),
  );
}

/// One short line with a [HelpButton] for the rest.
class HelpLine extends StatelessWidget {
  const HelpLine(this.short, this.more, {super.key});
  final String short, more;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(child: LocalizedText(short)),
      HelpButton(more),
    ],
  );
}

/// The mark at the front of a chip that has an icon or a colour of its own.
/// Material lays a grey disc and a tick over it once the chip is chosen; here
/// the tick takes the icon's place, or sits on the colour in a clear ink. Use
/// it with `showCheckmark: false`.
class ChipMark extends StatelessWidget {
  const ChipMark({
    super.key,
    required this.selected,
    this.icon,
    this.color,
    this.ink,
  });
  final bool selected;
  final IconData? icon;
  final Color? color, ink;

  @override
  Widget build(BuildContext context) {
    final mark = selected ? Icons.check : icon;
    if (color case final ground?) {
      return CircleAvatar(
        backgroundColor: ground,
        child: mark == null
            ? null
            : Icon(
                mark,
                size: selected ? 16 : 12,
                color:
                    ink ??
                    (ground.computeLuminance() > .3
                        ? Colors.black87
                        : Colors.white),
              ),
      );
    }
    return Icon(mark, size: 18);
  }
}
