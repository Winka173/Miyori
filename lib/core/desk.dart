import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

/// Miyori on a Windows PC. Tests run as a phone unless they set
/// `debugDefaultTargetPlatformOverride`, on every computer.
bool get onPc => defaultTargetPlatform == TargetPlatform.windows;

/// A name in [folder] no file has yet: `print.png`, then `print (2).png`.
File freeFile(Directory folder, String name) {
  final stem = p.basenameWithoutExtension(name), end = p.extension(name);
  var file = File(p.join(folder.path, name));
  for (var i = 2; file.existsSync(); i++) {
    file = File(p.join(folder.path, '$stem ($i)$end'));
  }
  return file;
}

/// Copies a finished picture into Pictures\Miyori, where Android puts it.
Future<File> saveToPictures(String path) async {
  final pictures = await const MethodChannel('miyori/media')
      .invokeMethod<String>('picturesFolder');
  if (pictures == null) throw const FormatException('No Pictures folder.');
  final folder = await Directory(p.join(pictures, 'Miyori')).create();
  final now = DateTime.now();
  String two(int value) => '$value'.padLeft(2, '0');
  final stamp =
      '${now.year}-${two(now.month)}-${two(now.day)} '
      '${two(now.hour)}.${two(now.minute)}.${two(now.second)}';
  return File(path)
      .copy(freeFile(folder, 'Miyori $stamp${p.extension(path)}').path);
}

/// Asks where to put a copy of [path] and writes it there. False when the
/// person closed the dialog.
Future<bool> saveCopyAs(String path) async {
  final saved = await FilePicker.saveFile(
    fileName: p.basename(path),
    bytes: await File(path).readAsBytes(),
  );
  return saved != null;
}
