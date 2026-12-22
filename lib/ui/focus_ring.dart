import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Whether the keyboard (Tab, arrows, Enter) was the last thing used, rather
/// than a touch. Flutter's own highlight mode ignores keys that arrive with
/// Android's virtual keyboard id (adb, remotes, some Bluetooth keyboards), so
/// the focus moved and nothing was drawn.
class KeyboardUse extends ChangeNotifier {
  KeyboardUse._();
  static final instance = KeyboardUse._();

  bool _active = false;
  bool get active => _active;

  static final _navigation = {
    LogicalKeyboardKey.tab,
    LogicalKeyboardKey.arrowUp,
    LogicalKeyboardKey.arrowDown,
    LogicalKeyboardKey.arrowLeft,
    LogicalKeyboardKey.arrowRight,
    LogicalKeyboardKey.enter,
    LogicalKeyboardKey.numpadEnter,
  };

  /// Listens to every key while a [FocusRing] is mounted; never takes one.
  bool onKey(KeyEvent event) {
    // An arrow or Enter inside a text field edits it: that is no sign of a
    // hardware keyboard, and must not open the next step's field.
    if (event is KeyDownEvent &&
        (event.logicalKey == LogicalKeyboardKey.tab ||
            _navigation.contains(event.logicalKey) &&
                FocusManager.instance.primaryFocus?.context
                        ?.findAncestorWidgetOfExactType<EditableText>() ==
                    null)) {
      _set(true);
    }
    return false;
  }

  /// A touch or a click: the ring goes away.
  void pointer() => _set(false);

  void _set(bool value) {
    if (_active == value) return;
    _active = value;
    notifyListeners();
  }
}

/// Draws one ring around whatever holds the keyboard focus, over the whole
/// app (pages, sheets, dialogs and tabs alike). A text field keeps its own
/// thicker border instead. Never shown for a touch.
class FocusRing extends StatefulWidget {
  const FocusRing({super.key, required this.child});
  final Widget child;
  @override
  State<FocusRing> createState() => _FocusRingState();
}

class _FocusRingState extends State<FocusRing> {
  final _tick = ValueNotifier(0);

  /// Frames still to repaint after a change, so the ring follows a page or a
  /// sheet sliding in. It ends, so nothing runs while idle.
  int _follow = 0;

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addListener(_changed);
    KeyboardUse.instance.addListener(_changed);
    HardwareKeyboard.instance.addHandler(KeyboardUse.instance.onKey);
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_changed);
    KeyboardUse.instance.removeListener(_changed);
    HardwareKeyboard.instance.removeHandler(KeyboardUse.instance.onKey);
    _tick.dispose();
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    _tick.value++;
    if (!KeyboardUse.instance.active) return;
    final start = _follow == 0;
    _follow = 24;
    if (start) _next();
  }

  void _next() {
    SchedulerBinding.instance.scheduleFrameCallback((_) {
      if (!mounted) return;
      _tick.value++;
      if (--_follow > 0) _next();
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => KeyboardUse.instance.pointer(),
      child: NotificationListener<ScrollNotification>(
        onNotification: (_) {
          // The focused control moves with its list.
          if (KeyboardUse.instance.active) _tick.value++;
          return false;
        },
        child: CustomPaint(
          foregroundPainter: _RingPainter(
            repaint: _tick,
            host: context,
            line: scheme.primary,
            halo: scheme.surface,
          ),
          child: RepaintBoundary(child: widget.child),
        ),
      ),
    );
  }
}

/// The rectangle the ring goes around, in global coordinates, or null when
/// nothing should be ringed.
Rect? focusRingRect(Size screen) {
  if (!KeyboardUse.instance.active) return null;
  final node = FocusManager.instance.primaryFocus;
  final context = node?.context;
  if (node == null ||
      context == null ||
      !context.mounted ||
      node is FocusScopeNode ||
      node.skipTraversal) {
    return null;
  }
  if (context.widget is EditableText ||
      context.findAncestorWidgetOfExactType<EditableText>() != null) {
    return null;
  }
  final box = context.findRenderObject();
  if (box is! RenderBox || !box.attached || !box.hasSize) return null;
  final rect = node.rect;
  // A page's own focus spans the screen: not a control.
  if (rect.isEmpty ||
      rect.width >= screen.width * .9 && rect.height >= screen.height * .6) {
    return null;
  }
  return rect;
}

class _RingPainter extends CustomPainter {
  _RingPainter({
    required Listenable repaint,
    required this.host,
    required this.line,
    required this.halo,
  }) : super(repaint: repaint);
  final BuildContext host;
  final Color line, halo;

  @override
  void paint(Canvas canvas, Size size) {
    final global = focusRingRect(size);
    final self = host.findRenderObject();
    if (global == null || self is! RenderBox || !self.attached) return;
    final rect = (self.globalToLocal(global.topLeft) & global.size)
        .inflate(3)
        .intersect((Offset.zero & size).deflate(2));
    if (rect.isEmpty) return;
    final short = rect.shortestSide;
    final shape = RRect.fromRectAndRadius(
      rect,
      Radius.circular(short <= 66 ? short / 2 : 20),
    );
    Paint stroke(Color color, double width) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..color = color;
    // The pale line on both sides parts the ring from the pink buttons.
    canvas.drawRRect(shape, stroke(halo, 7));
    canvas.drawRRect(shape, stroke(line, 3));
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.line != line || old.halo != halo || old.host != host;
}
