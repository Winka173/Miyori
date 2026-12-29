import 'package:material_ui/material_ui.dart';

import '../core/diagnostics.dart';
import '../core/domain.dart';
import 'design.dart';
import 'forms.dart';
import 'kept.dart';
import 'strings.dart';

/// Shows [message] with an Undo action that puts [before] back.
///
/// Call it before popping a detail page: the messenger outlives the route.
void offerUndo(
  BuildContext context,
  String message, {
  required Entry before,
  required Entry after,
}) {
  final messenger = ScaffoldMessenger.of(context);
  final world = WorldScope.of(context);
  final undone = context.miyoriLabel('Change undone.');
  final failed = context.miyoriLabel(
    'This could not be undone. It may have changed since.',
  );
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        // One with an action would otherwise stay up for good, over every page.
        persist: false,
        duration: const Duration(seconds: 6),
        content: Text(context.miyoriLabel(message)),
        action: SnackBarAction(
          label: context.miyoriLabel('Undo'),
          onPressed: () async {
            try {
              await world.revert(before, after: after);
              messenger.showSnackBar(SnackBar(content: Text(undone)));
            } catch (error) {
              Diagnostics.record(error, where: 'undo/${before.kind}');
              messenger.showSnackBar(SnackBar(content: Text(failed)));
            }
          },
        ),
      ),
    );
}

/// Removes the thing a page is about. The page closes first, so that it is
/// never seen as an empty one and the thing leaves from its place in the list
/// below; then [remove] runs and Undo is offered. A failed save says so there,
/// with the thing still in its place.
Future<Entry?> removeAndLeave(
  BuildContext context,
  Entry item,
  Future<Entry> Function() remove, {
  String message = 'Removed.',
}) async {
  final navigator = Navigator.of(context);
  final still = KeoBong.still(context);
  if (navigator.canPop()) {
    navigator.pop();
    if (!still) await Future<void>.delayed(KeptMotion.uncover);
  }
  final below = navigator.context;
  Entry? removed;
  if (!below.mounted) return null;
  await protect(below, () async => removed = await remove());
  final tombstone = removed;
  if (tombstone != null && below.mounted) {
    offerUndo(below, message, before: item, after: tombstone);
  }
  return tombstone;
}

/// Moves [item] to trash from its own page (see [removeAndLeave]).
Future<Entry?> moveToTrash(BuildContext context, Entry item, String message) {
  final world = WorldScope.of(context);
  return removeAndLeave(
    context,
    item,
    () => world.save(
      item.kind,
      item.data,
      id: item.id,
      deleted: true,
      expectedOperation: item.operation,
    ),
    message: message,
  );
}

/// Trash button for list app bars.
class TrashButton extends StatelessWidget {
  const TrashButton({super.key, required this.kind, required this.title});
  final String kind, title;

  @override
  Widget build(BuildContext context) {
    final count = WorldScope.of(context).trashed(kind).length;
    return IconButton(
      tooltip: context.miyoriLabel('Trash'),
      icon: Badge(
        isLabelVisible: count > 0,
        // A bare number would replace the button's name for screen readers.
        label: ExcludeSemantics(child: Text('$count')),
        child: const Icon(Icons.delete_outline),
      ),
      onPressed: () => page(context, TrashView(kind: kind, title: title)),
    );
  }
}

/// Recoverable trash for one kind (goals, events, check-ins, milestones).
class TrashView extends StatelessWidget {
  const TrashView({
    super.key,
    required this.kind,
    required this.title,
    this.label,
  });
  final String kind;

  /// English page title, localised on display.
  final String title;
  final String Function(BuildContext context, Entry entry)? label;

  static bool _canManage(String kind, Entry entry, String me) =>
      entry.owner == me || kind == 'goal' || kind == 'milestone';

  String _name(BuildContext context, Entry entry) {
    final custom = label?.call(context, entry);
    if (custom != null && custom.trim().isNotEmpty) return custom;
    if (entry.title.trim().isNotEmpty) {
      return kind == 'checkin' ? context.miyoriLabel(entry.title) : entry.title;
    }
    return context.miyoriLabel('Untitled');
  }

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final items = world.trashed(kind);
    return Frame(
      title: context.miyoriLabel(title),
      children: [
        const LocalizedText(
          'Restore an item, or delete it forever. Deleting forever also removes it from your partner’s copy after they import your changes.',
        ),
        const SizedBox(height: 12),
        if (items.isEmpty)
          const Empty(
            'Trash is empty',
            'Deleted items wait here until you restore them or delete them forever.',
            Icons.delete_outline,
            localize: true,
            art: 'pet/pet-nap',
          ),
        for (final item in items)
          Kept(
            id: item.id,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Panel(
                padding: const EdgeInsets.fromLTRB(16, 10, 6, 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _name(context, item),
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          if (item.data['date'] case final String date
                              when date.isNotEmpty)
                            Text(displayDate(context, date)),
                        ],
                      ),
                    ),
                    if (_canManage(kind, item, world.me)) ...[
                      IconButton(
                        tooltip: context.miyoriLabel('Restore'),
                        icon: const Icon(Icons.restore),
                        onPressed: () => protect(context, () async {
                          await world.restoreFromTrash(item);
                          if (context.mounted) note(context, 'Restored.');
                        }),
                      ),
                      IconButton(
                        tooltip: context.miyoriLabel('Delete forever'),
                        icon: const Icon(Icons.delete_forever_outlined),
                        onPressed: () async {
                          final approved = await confirm(
                            context,
                            'Delete forever?',
                            'This cannot be undone. Existing backups keep their copy.',
                            'Delete forever',
                          );
                          if (!approved || !context.mounted) return;
                          await protect(context, () => world.purge(item));
                        },
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}
