import 'package:material_ui/material_ui.dart';

import 'strings.dart';

/// A dialog with something to type in. With the keyboard open on a phone held
/// sideways little more than one field's height is left, so the dialog gives
/// up its margins and puts the title and the buttons on one line above the
/// field. Where that line has no room (large text, a split screen) everything
/// scrolls together, so nothing is squashed and nothing hangs out.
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

  @override
  Widget build(BuildContext context) {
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
    return AlertDialog(
      clipBehavior: Clip.antiAlias,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
      constraints: const BoxConstraints(minWidth: 280, maxWidth: 640),
      titlePadding: const EdgeInsets.fromLTRB(20, 8, 12, 0),
      contentPadding: EdgeInsets.zero,
      title: oneLine
          ? Row(
              children: [
                Expanded(child: title),
                const SizedBox(width: 12),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 8,
                  children: widget.actions,
                ),
              ],
            )
          : null,
      content: SizedBox(
        width: 640,
        child: SingleChildScrollView(
          // In here, because a dialog shrinks its own padding for large text.
          // The top leaves room for a field's floating label.
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
          child: oneLine
              ? content
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(namesRoute: true, container: true, child: title),
                    const SizedBox(height: 12),
                    content,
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
                ),
        ),
      ),
    );
  }
}
