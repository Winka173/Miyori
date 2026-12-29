import 'package:material_ui/material_ui.dart';

import '../core/backup.dart' show canTransfer;
import '../core/domain.dart';
import '../core/shared_notes.dart';
import 'cloud_space.dart';
import 'design.dart';
import 'forms.dart';
import 'kept.dart';
import 'strings.dart';
import 'trash.dart';
import 'transfer.dart';

List<NoteTask> _tasks(Entry? note) =>
    parseNoteTasks(note?.data['tasks']) ?? const [];

Widget _editNote({Entry? note, bool shared = false}) => EntryEditor(
  title: note == null ? 'New note' : 'Edit note',
  kind: 'notes',
  existing: note,
  visibility: !shared,
  personal: note?.isPrivate ?? false,
  initial: {'checklistDraft': _tasks(note).map((item) => item.text).join('\n')},
  fields: const [
    Field('title', 'Note title', required: true),
    Field('body', 'Notes', lines: 4),
    Field('checklistDraft', 'Checklist, one step per line', lines: 5),
  ],
  normalize: (data) {
    if ((data['title'] as String).length > 170 ||
        (data['body'] as String).length > 12000) {
      throw const FormatException('Shorten the note title or text.');
    }
    final tasks = editNoteTasks(_tasks(note), data['checklistDraft'] as String);
    return {...data, 'tasks': tasks.map((item) => item.encode()).toList()}
      ..remove('checklistDraft');
  },
);

class SharedNotes extends StatefulWidget {
  const SharedNotes({super.key});

  @override
  State<SharedNotes> createState() => _SharedNotesState();
}

class _SharedNotesState extends State<SharedNotes> {
  String _query = '';
  bool _archived = false;

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final records = world.list('notes');
    bool pinned(Entry item) => world.preferences['favorite/${item.id}'] == true;
    final shown =
        records.where((item) {
          if ((item.data['archived'] == true) != _archived) return false;
          final content = [
            item.title,
            item.body,
            ..._tasks(item).map((task) => task.text),
          ];
          return content.join('\n').toLowerCase().contains(_query);
        }).toList()..sort((a, b) {
          if (pinned(a) != pinned(b)) return pinned(a) ? -1 : 1;
          return b.updated.compareTo(a.updated);
        });

    return Frame(
      localizeTitle: true,
      title: 'Shared notes',
      fab: FloatingActionButton.extended(
        icon: const Icon(Icons.add),
        label: const LocalizedText('New note'),
        onPressed: () => page(context, _editNote()),
      ),
      children: [
        if (records.isNotEmpty) ...[
          TextField(
            textInputAction: TextInputAction.search,
            onChanged: (value) =>
                setState(() => _query = value.trim().toLowerCase()),
            decoration: InputDecoration(
              labelText: context.miyoriLabel('Find a note'),
              prefixIcon: const Icon(Icons.search),
            ),
          ),
          const SizedBox(height: 10),
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: false, label: LocalizedText('Notes')),
              ButtonSegment(value: true, label: LocalizedText('Archived')),
            ],
            selected: {_archived},
            onSelectionChanged: (value) =>
                setState(() => _archived = value.single),
          ),
        ],
        if (shown.isEmpty)
          Empty(
            records.isEmpty ? 'A page for your plans' : 'No notes here',
            records.isEmpty
                ? 'Write something down or make a checklist together.'
                : 'Try a different search or open the other note view.',
            Icons.sticky_note_2_outlined,
            localize: true,
          ),
        for (final item in shown)
          Kept(
            id: item.id,
            view: (_query, _archived),
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                item.isPrivate
                    ? Icons.lock_outline
                    : Icons.sticky_note_2_outlined,
              ),
              title: Text(item.title),
              subtitle: item.body.isEmpty
                  ? null
                  : Text(
                      item.body,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
              trailing: Icon(
                pinned(item) ? Icons.push_pin_outlined : Icons.chevron_right,
              ),
              onTap: () => page(context, SharedNoteDetail(item.id)),
            ),
          ),
      ],
    );
  }
}

class SharedNoteDetail extends StatelessWidget {
  const SharedNoteDetail(this.id, {super.key});
  final String id;

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final account = CloudScope.maybeOf(context);
    final ledger = account?.plans;
    final item = world.entry(id);
    if (item == null || item.deleted) {
      return const Frame(
        localizeTitle: true,
        title: 'Shared notes',
        children: [
          Empty(
            'This item is unavailable',
            'It may have been removed or stored on another device.',
            Icons.link_off,
            localize: true,
            art: 'error',
          ),
        ],
      );
    }
    final cloudRow = ledger?.row(id);
    final tasks = _tasks(item);
    final pinned = world.preferences['favorite/$id'] == true;
    final archived = item.data['archived'] == true;
    final publishable =
        account?.publishable.any((entry) => entry.id == id) == true;

    Future<Entry> save(Json patch, {bool deleted = false}) => world.save(
      item.kind,
      patch,
      id: id,
      merge: true,
      deleted: deleted,
      expectedOperation: item.operation,
    );

    Future<void> saveTasks(List<NoteTask> changed) =>
        protect(context, () async {
          await save({'tasks': changed.map((task) => task.encode()).toList()});
          // The last open step was just ticked off: a small celebration.
          if (context.mounted &&
              tasks.any((task) => !task.done) &&
              changed.every((task) => task.done)) {
            flyHearts(context, count: 6);
          }
        });

    return Frame(
      title: 'Shared notes',
      localizeTitle: true,
      actions: [
        IconButton(
          icon: Icon(pinned ? Icons.push_pin : Icons.push_pin_outlined),
          tooltip: context.miyoriLabel(pinned ? 'Unpin note' : 'Pin note'),
          onPressed: () =>
              protect(context, () => world.setting('favorite/$id', !pinned)),
        ),
        IconButton(
          icon: const Icon(Icons.edit_outlined),
          tooltip: context.miyoriLabel('Edit note'),
          onPressed: () =>
              page(context, _editNote(note: item, shared: cloudRow != null)),
        ),
        PopupMenuButton<String>(
          itemBuilder: (_) => [
            PopupMenuItem(
              value: 'archive',
              child: LocalizedText(
                archived ? 'Unarchive note' : 'Archive note',
              ),
            ),
            const PopupMenuItem(
              value: 'remove',
              child: LocalizedText('Remove note'),
            ),
          ],
          onSelected: (action) => protect(context, () async {
            if (action == 'archive') {
              await save({'archived': !archived});
            } else if (await confirm(
              context,
              'Remove note?',
              'This note and its checklist will be removed.',
              'Remove',
            )) {
              final gone = await save({}, deleted: true);
              if (!context.mounted) return;
              offerUndo(context, 'Removed.', before: item, after: gone);
              Navigator.pop(context);
            }
          }),
        ),
      ],
      children: [
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                item.title,
                style: Theme.of(context).textTheme.headlineMedium,
              ),
              if (item.isPrivate) const LocalizedText('Private'),
              if (archived) const LocalizedText('Archived'),
              if (item.body.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: SelectableText(item.body),
                ),
            ],
          ),
        ),
        if (tasks.isNotEmpty) ...[
          const Section('Checklist', localize: true),
          for (final (index, task) in tasks.indexed)
            Row(
              key: ValueKey(task.id),
              children: [
                Expanded(
                  child: CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    value: task.done,
                    title: Text(task.text),
                    onChanged: (value) => saveTasks([
                      ...tasks.take(index),
                      task.change(done: value),
                      ...tasks.skip(index + 1),
                    ]),
                  ),
                ),
                PopupMenuButton<int>(
                  tooltip: context.miyoriLabel('Move checklist item'),
                  enabled: tasks.length > 1,
                  itemBuilder: (_) => [
                    if (index > 0)
                      const PopupMenuItem(
                        value: -1,
                        child: LocalizedText('Move up'),
                      ),
                    if (index + 1 < tasks.length)
                      const PopupMenuItem(
                        value: 1,
                        child: LocalizedText('Move down'),
                      ),
                  ],
                  onSelected: (offset) async {
                    final reordered = [...tasks]..removeAt(index);
                    reordered.insert(index + offset, task);
                    await saveTasks(reordered);
                  },
                ),
              ],
            ),
        ],
        if (publishable)
          FilledButton.tonalIcon(
            icon: const Icon(Icons.cloud_upload_outlined),
            label: const LocalizedText('Share note to cloud'),
            onPressed: () => protect(context, () async {
              if (await confirm(
                context,
                'Share this note?',
                'Your partner will be able to read and edit this note and its checklist.',
                'Share',
              )) {
                if (!identical(account!.plans, ledger)) {
                  throw const FormatException('Cloud space is unavailable.');
                }
                await account.publish(id, item.operation);
              }
            }),
          )
        else if (cloudRow != null)
          LocalizedText(
            cloudRow.failed
                ? 'Review your change in Cloud space.'
                : cloudRow.queue.isNotEmpty
                ? 'Waiting to sync'
                : 'Synced with your partner',
          ),
        if (cloudRow == null && canTransfer(item))
          OutlinedButton.icon(
            icon: const Icon(Icons.ios_share),
            label: const LocalizedText('Share selected items'),
            onPressed: () => page(context, TransferView(selection: [item])),
          ),
      ],
    );
  }
}
