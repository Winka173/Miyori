/// Shape of the notes of earlier versions, kept so that stored records,
/// backups and the cloud mirror still read them.
library;

import 'backup.dart' show isRecordId;
import 'domain.dart';

class NoteTask {
  const NoteTask({required this.id, required this.text, this.done = false});

  final String id, text;
  final bool done;

  Json encode() => {'id': id, 'text': text, 'done': done};
}

List<NoteTask>? parseNoteTasks(Object? value) {
  if (value is! List || value.length > 60) return null;
  final tasks = <NoteTask>[];
  final ids = <String>{};
  for (final row in value) {
    if (row is! Map || row.length != 3) return null;
    final id = row['id'];
    final text = row['text'];
    final done = row['done'];
    if (id is! String ||
        !isRecordId(id) ||
        !ids.add(id) ||
        text is! String ||
        text.trim().isEmpty ||
        text.length > 260 ||
        text.contains('\n') ||
        done is! bool) {
      return null;
    }
    tasks.add(NoteTask(id: id, text: text, done: done));
  }
  return tasks;
}
