import 'dart:async';
import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/desk.dart';
import 'design.dart';
import 'haptics.dart';

/// Miyori in a PC window: tabs down the side and pages in two columns when
/// there is room, and the keys and mouse buttons people expect. A phone and a
/// narrow PC window keep the phone's layout. docs/windows.md has the contract.

/// The width from which a window gets the side tabs.
const deskWidth = 900.0;

bool deskWide(BuildContext context) =>
    onPc && MediaQuery.sizeOf(context).width >= deskWidth;

/// Rows of chips and pictures scroll sideways by dragging, with a mouse too.
class DeskScroll extends MaterialScrollBehavior {
  const DeskScroll();
  @override
  Set<PointerDeviceKind> get dragDevices => PointerDeviceKind.values.toSet();
}

/// Goes back with Escape, Alt+Left or the mouse's back button.
class DeskBack extends StatelessWidget {
  const DeskBack({super.key, required this.navigator, required this.child});
  final GlobalKey<NavigatorState> navigator;
  final Widget child;

  void _back() => navigator.currentState?.maybePop();

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: {
      const SingleActivator(LogicalKeyboardKey.escape): _back,
      const SingleActivator(LogicalKeyboardKey.arrowLeft, alt: true): _back,
      const SingleActivator(LogicalKeyboardKey.goBack): _back,
    },
    child: Listener(
      onPointerDown: (event) {
        if (event.buttons & kBackMouseButton != 0) _back();
      },
      child: child,
    ),
  );
}

/// A mouse's own pinch: over [child] the wheel makes things larger or smaller,
/// with Shift it turns them. It calls the same handlers two fingers do; one go
/// of the wheel is one gesture. Only on a PC.
class WheelPinch extends StatefulWidget {
  const WheelPinch({
    super.key,
    this.onScaleStart,
    this.onScaleUpdate,
    this.onScaleEnd,
    required this.child,
  });
  final void Function(ScaleStartDetails)? onScaleStart;
  final void Function(ScaleUpdateDetails)? onScaleUpdate;
  final void Function(ScaleEndDetails)? onScaleEnd;
  final Widget child;

  @override
  State<WheelPinch> createState() => _WheelPinchState();
}

class _WheelPinchState extends State<WheelPinch> {
  Timer? _rest;
  Offset _at = Offset.zero;
  double _scale = 1, _turn = 0;

  void _wheel(PointerScrollEvent event) {
    // Windows sends a Shift wheel sideways.
    final delta = event.scrollDelta;
    final by = delta.dy != 0 ? delta.dy : delta.dx;
    if (by == 0 || !mounted) return;
    if (_rest == null) {
      _scale = 1;
      _turn = 0;
      _at = event.localPosition;
      widget.onScaleStart?.call(
        ScaleStartDetails(focalPoint: event.position, localFocalPoint: _at),
      );
    }
    if (HardwareKeyboard.instance.isShiftPressed) {
      _turn += by.sign * 5 * pi / 180;
    } else {
      _scale *= exp(-by / 900);
    }
    widget.onScaleUpdate?.call(
      ScaleUpdateDetails(
        focalPoint: event.position,
        localFocalPoint: _at,
        scale: _scale,
        rotation: _turn,
      ),
    );
    _rest?.cancel();
    _rest = Timer(const Duration(milliseconds: 350), () {
      _rest = null;
      if (mounted) widget.onScaleEnd?.call(ScaleEndDetails());
    });
  }

  @override
  void dispose() {
    _rest?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => !onPc || widget.onScaleUpdate == null
      ? widget.child
      : Listener(
          onPointerSignal: (event) {
            if (event is! PointerScrollEvent) return;
            GestureBinding.instance.pointerSignalResolver.register(
              event,
              (event) => _wheel(event as PointerScrollEvent),
            );
          },
          child: widget.child,
        );
}

/// The four tabs down the side of a wide window: the same candy panel as
/// [FloatingNavBar], with the two of you on top.
class CandyRail extends StatelessWidget {
  const CandyRail({
    super.key,
    required this.items,
    required this.selected,
    required this.onSelected,
    required this.couple,
    required this.names,
  });
  final List<FloatingNavItem> items;
  final int selected;
  final ValueChanged<int> onSelected;
  final List<Widget> couple;
  final String names;

  static const width = 216.0;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    return SizedBox(
      width: width,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 0, 16),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: dark
                ? Color.lerp(scheme.surface, Colors.white, .06)
                : Colors.white,
            borderRadius: BorderRadius.circular(28),
            border: Border.all(
              color: dark ? scheme.outlineVariant : Colors.white,
              width: 2,
            ),
            boxShadow: [
              BoxShadow(
                color: (dark ? Colors.black : scheme.primary).withValues(
                  alpha: dark ? .4 : .16,
                ),
                blurRadius: 30,
                offset: const Offset(0, 12),
              ),
            ],
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(12, 20, 12, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ExcludeSemantics(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: couple,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  names,
                  maxLines: 2,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 18),
                for (final (i, item) in items.indexed)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: _RailTab(
                      item: item,
                      on: i == selected,
                      onTap: () {
                        MiyoriFeedback.selection(context);
                        onSelected(i);
                      },
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RailTab extends StatelessWidget {
  const _RailTab({required this.item, required this.on, required this.onTap});
  final FloatingNavItem item;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    return Semantics(
      selected: on,
      button: true,
      child: Material(
        color: on
            ? (dark
                  ? scheme.primaryContainer
                  : scheme.primaryContainer.withValues(alpha: .7))
            : Colors.transparent,
        borderRadius: BorderRadius.circular(22),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  alignment: Alignment.center,
                  decoration: on
                      ? BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 3),
                          gradient: const LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [Color(0xffee628a), KeoBong.candyBottom],
                          ),
                        )
                      : null,
                  child: Icon(
                    on ? item.selectedIcon : item.icon,
                    size: 24,
                    color: on ? Colors.white : scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    item.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: KeoBong.body,
                      fontWeight: FontWeight.w900,
                      fontSize: 15,
                      color: on
                          ? scheme.onPrimaryContainer
                          : scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// An editor's page and its tools: the tools under the page on a phone, beside
/// it in a wide PC window, where the page then gets the window's full height.
class DeskEditor extends StatelessWidget {
  const DeskEditor({
    super.key,
    required this.height,
    required this.page,
    required this.tools,
    this.top = 0,
  });

  /// The page's height when the tools are under it.
  final double height;
  final double top;
  final Widget page;
  final Widget tools;

  @override
  Widget build(BuildContext context) => deskWide(context)
      ? Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Padding(padding: const EdgeInsets.all(24), child: page),
            ),
            SizedBox(width: 460, child: tools),
          ],
        )
      : Column(
          children: [
            SizedBox(height: top),
            SizedBox(height: height, child: page),
            Expanded(child: tools),
          ],
        );
}
