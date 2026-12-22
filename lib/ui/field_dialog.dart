import 'dart:math' show max;

import 'package:material_ui/material_ui.dart';

import 'strings.dart';

/// A dialog with something to type in. With the keyboard open on a phone held
/// sideways little more than one field's height is left, so the dialog gives
/// up its margins and puts the title and the buttons on one line above the
/// field, or, with a tall keyboard, the buttons beside the field. Where a line
/// has no room (large text, a split screen) everything scrolls together, so
/// nothing is squashed and nothing hangs out. The field being typed in is
/// always scrolled into view.
class FieldDialog extends StatefulWidget {
  const FieldDialog({
    super.key,
    required this.title,
    required this.content,
    required this.actions,
  });

  /// English title, localised on display.
  final String title;
  final Widget content;
  final List<Widget> actions;

  @override
  State<FieldDialog> createState() => _FieldDialogState();
}

class _FieldDialogState extends State<FieldDialog> {
  // The field keeps its text and focus when the layout changes around it.
  final _content = GlobalKey();
  bool _revealing = false;

  /// The keyboard and the dialog's own shrinking are both animated, so the
  /// field is looked up again after every change of the scrolling area.
  bool _resized(ScrollMetricsNotification _) {
    if (_revealing) return false;
    _revealing = true;
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        _revealing = false;
        if (mounted) _reveal();
      })
      ..ensureVisualUpdate();
    return false;
  }

  void _reveal() {
    if (MediaQuery.viewInsetsOf(context).bottom == 0) return;
    final input = FocusManager.instance.primaryFocus?.context
        ?.findAncestorStateOfType<EditableTextState>();
    if (input == null ||
        input.context.findAncestorStateOfType<_FieldDialogState>() != this) {
      return;
    }
    final field = input.context.findAncestorStateOfType<State<TextField>>();
    final room = field == null
        ? null
        : Scrollable.maybeOf(field.context)?.position.viewportDimension;
    if (field == null || room == null) return;
    final box = field.context.findRenderObject()! as RenderBox;
    final line = input.context.findRenderObject()! as RenderBox;
    // The floating label stands a little above the field's own box.
    const label = 8.0;
    final text = line.localToGlobal(Offset(0, line.size.height), ancestor: box);
    for (final bottom in [box.size.height, text.dy + 12, text.dy]) {
      if (bottom + label <= room) {
        box.showOnScreen(
          rect: Rect.fromLTRB(0, -label, box.size.width, bottom),
        );
        return;
      }
    }
    // Several lines of text: at least the one with the cursor.
    input.bringIntoView(input.textEditingValue.selection.extent);
  }

  @override
  Widget build(BuildContext context) =>
      NotificationListener<ScrollMetricsNotification>(
        onNotification: _resized,
        child: _dialog(context),
      );

  Widget _dialog(BuildContext context) {
    final media = MediaQuery.of(context);
    final free =
        media.size.height - media.viewInsets.bottom - media.viewPadding.top;
    final scale = media.textScaler.scale(16) / 16;
    final content = KeyedSubtree(key: _content, child: widget.content);
    if (free >= 340 * scale.clamp(1, 1.4)) {
      return AlertDialog(
        scrollable: true,
        title: LocalizedText(widget.title),
        content: content,
        actions: widget.actions,
      );
    }
    final theme = Theme.of(context);
    final title = LocalizedText(
      widget.title,
      style: theme.textTheme.titleLarge?.copyWith(
        color: theme.colorScheme.onSurface,
      ),
    );
    final oneLine = scale <= 1.3 && media.size.width >= 560;
    final beside = oneLine && free < 200;
    final actions = Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 8,
      children: widget.actions,
    );
    final body = SingleChildScrollView(
      // In here, because a dialog shrinks its own padding for large text.
      // The top leaves room for a field's floating label.
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
      child: oneLine && !beside
          ? content
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(namesRoute: true, container: true, child: title),
                const SizedBox(height: 12),
                content,
                if (!beside) ...[
                  const SizedBox(height: 8),
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: OverflowBar(
                      alignment: MainAxisAlignment.end,
                      overflowAlignment: OverflowBarAlignment.end,
                      spacing: 8,
                      overflowSpacing: 4,
                      children: widget.actions,
                    ),
                  ),
                ],
              ],
            ),
    );
    return AlertDialog(
      clipBehavior: Clip.antiAlias,
      insetPadding: EdgeInsets.symmetric(
        horizontal: 24,
        vertical: free < 200 ? 4 : 8,
      ),
      constraints: BoxConstraints(minWidth: 280, maxWidth: beside ? 720 : 640),
      titlePadding: const EdgeInsets.fromLTRB(20, 8, 12, 0),
      contentPadding: EdgeInsets.zero,
      title: oneLine && !beside
          ? Row(
              children: [
                Expanded(child: title),
                const SizedBox(width: 12),
                actions,
              ],
            )
          : null,
      content: SizedBox(
        width: beside ? 720 : 640,
        child: beside
            ? Row(
                children: [
                  Expanded(child: body),
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: 12),
                    child: actions,
                  ),
                ],
              )
            : body,
      ),
    );
  }
}

/// `builder` for the system date and time pickers. Typing a date on a phone
/// held sideways leaves less height than the picker needs: it keeps its size
/// there and scrolls above the keyboard instead of being squashed.
Widget pickerRoom(BuildContext context, Widget? child) {
  final media = MediaQuery.of(context);
  final keyboard = media.viewInsets.bottom;
  return Padding(
    padding: EdgeInsets.only(bottom: keyboard),
    child: LayoutBuilder(
      builder: (context, box) => SingleChildScrollView(
        // A tap beside the picker still closes it.
        hitTestBehavior: HitTestBehavior.deferToChild,
        child: SizedBox(
          height: keyboard == 0 ? box.maxHeight : max(box.maxHeight, 320),
          child: MediaQuery(
            data: media.removeViewInsets(removeBottom: true),
            child: child!,
          ),
        ),
      ),
    ),
  );
}
