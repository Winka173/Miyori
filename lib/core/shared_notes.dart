import 'backup.dart' show isRecordId;
import 'domain.dart';

class NoteTask {
  const NoteTask({required this.id, required this.text, this.done = false});

  final String id, text;
  final bool done;

  Json encode() => {'id': id, 'text': text, 'done': done};

  NoteTask change({String? text, bool? done}) =>
      NoteTask(id: id, text: text ?? this.text, done: done ?? this.done);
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

List<NoteTask> editNoteTasks(List<NoteTask> previous, String lines) {
  final labels = lines
      .split('\n')
      .map((line) => line.trim())
      .where((line) => line.isNotEmpty)
      .toList();
  if (labels.length > 60 || labels.any((line) => line.length > 260)) {
    throw const FormatException(
      'Use up to 60 checklist items with 260 characters each.',
    );
  }
  final matched = List<NoteTask?>.filled(labels.length, null);
  final unmatched = [...previous];
  for (var index = 0; index < labels.length; index++) {
    final same = unmatched.indexWhere((item) => item.text == labels[index]);
    if (same != -1) matched[index] = unmatched.removeAt(same);
  }
  final available = unmatched.iterator;
  return [
    for (var index = 0; index < labels.length; index++)
      matched[index] ??
          (available.moveNext()
              ? available.current.change(text: labels[index])
              : NoteTask(id: uuid.v4(), text: labels[index])),
  ];
}
