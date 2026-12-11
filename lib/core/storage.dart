import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:archive/archive_io.dart';
import 'package:cryptography/cryptography.dart';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as im;
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'domain.dart';

typedef StorageUsage = ({
  int attachments,
  int attachmentBytes,
  int previewBytes,
  int databaseBytes,
});

class Vault {
  static const maxAttachmentBytes = 48 * 1024 * 1024;
  Vault(this.db, this.mediaRoot, this.key);
  final Database db;
  final Directory mediaRoot;
  final SecretKey key;
  final _cipher = AesGcm.with256bits();

  Future<void> clearCloudAccount(String account) async {
    final prefixes = [
      'v3-cloud/$account/',
      'v3-photos/$account/',
      'v3-booth/$account/',
      'v3-questions/$account/',
      'v3-love/$account/',
      'v3-media/$account/',
      'v3-memories/$account/',
    ];
    final batch = db.batch();
    for (final prefix in prefixes) {
      batch.delete(
        'settings',
        where: 'substr(key, 1, ?) = ?',
        whereArgs: [prefix.length, prefix],
      );
    }
    batch.delete('settings', where: 'key = ?', whereArgs: ['v3-push/$account']);
    await batch.commit(noResult: true);
  }

  static Future<Vault> open(
    DatabaseFactory factory,
    String root,
    SecretKey key,
  ) async {
    await Directory(root).create(recursive: true);
    final media = await Directory(p.join(root, 'media'))
        .create(recursive: true);
    final db = await factory.openDatabase(
      p.join(root, 'miyori.sqlite'),
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (db, _) async {
          await db.execute(
            'CREATE TABLE entries (id TEXT PRIMARY KEY, envelope TEXT NOT NULL)',
          );
          await db.execute(
            'CREATE TABLE settings (key TEXT PRIMARY KEY, envelope TEXT NOT NULL)',
          );
          await db.execute(
            'CREATE TABLE conflicts (id TEXT PRIMARY KEY, envelope TEXT NOT NULL)',
          );
        },
      ),
    );
    return Vault(db, media, key);
  }

  Future<String> encrypt(Object value, String purpose) async {
    final box = await _cipher.encrypt(
      utf8.encode(jsonEncode(value)),
      secretKey: key,
      aad: utf8.encode(purpose),
    );
    return base64Encode(box.concatenation());
  }

  Future<dynamic> decrypt(String value, String purpose) async {
    final box = SecretBox.fromConcatenation(
      base64Decode(value),
      nonceLength: 12,
      macLength: 16,
    );
    return jsonDecode(
      utf8.decode(
        await _cipher.decrypt(box, secretKey: key, aad: utf8.encode(purpose)),
      ),
    );
  }

  Future<List<Entry>> readAll([String table = 'entries']) async {
    final rows = await db.query(table);
    return Future.wait(
      rows.map(
        (row) async => Entry.fromJson(
          Json.from(
            await decrypt(row['envelope'] as String, '$table/${row['id']}')
                as Map,
          ),
        ),
      ),
    );
  }

  Future<void> commit({
    Iterable<Entry> entries = const [],
    Iterable<Entry> conflicts = const [],
    Map<String, Object> settings = const {},
    bool clearEntries = false,
    bool clearSettings = false,
    Iterable<String> deleteSettings = const [],
    Iterable<String> deleteEntries = const [],
    Iterable<String> clearConflicts = const [],
  }) async {
    final batch = db.batch();
    if (clearSettings) batch.delete('settings');
    for (final key in deleteSettings) {
      batch.delete('settings', where: 'key = ?', whereArgs: [key]);
    }
    if (clearEntries) {
      batch.delete('entries');
      batch.delete('conflicts');
    }
    for (final id in deleteEntries) {
      batch.delete('entries', where: 'id = ?', whereArgs: [id]);
    }
    for (final (table, values) in [
      ('entries', entries),
      ('conflicts', conflicts),
    ]) {
      for (final entry in values) {
        batch.insert(table, {
          'id': entry.id,
          'envelope': await encrypt(entry.toJson(), '$table/${entry.id}'),
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      }
    }
    for (final item in settings.entries) {
      batch.insert('settings', {
        'key': item.key,
        'envelope': await encrypt(item.value, 'settings/${item.key}'),
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    }
    for (final id in clearConflicts) {
      batch.delete('conflicts', where: 'id = ?', whereArgs: [id]);
    }
    await batch.commit(noResult: true);
  }

  Future<T> setting<T>(String name, T fallback) async {
    final rows = await db.query(
      'settings',
      where: 'key = ?',
      whereArgs: [name],
    );
    return rows.isEmpty
        ? fallback
        : await decrypt(rows.single['envelope'] as String, 'settings/$name')
              as T;
  }

  Future<Json> settingsWithPrefix(String prefix) async {
    if (!RegExp(r'^[a-z0-9/\-]+/$').hasMatch(prefix)) {
      throw const FormatException('Invalid settings namespace.');
    }
    final rows = await db.query(
      'settings',
      where: 'key LIKE ?',
      whereArgs: ['$prefix%'],
    );
    return {
      for (final row in rows)
        row['key'] as String: await decrypt(
          row['envelope'] as String,
          "settings/${row['key']}",
        ),
    };
  }

  Future<List<Json>> editorDrafts() async {
    final rows = await db.query('settings', where: "key LIKE 'draft/%'");
    return Future.wait(
      rows.map(
        (row) async => Json.from(
          await decrypt(row['envelope'] as String, "settings/${row['key']}")
              as Map,
        ),
      ),
    );
  }

  File file(String name) {
    if (!RegExp(r'^[a-f0-9-]{36}\.[a-z0-9]{1,8}$').hasMatch(name)) {
      throw const FormatException('Invalid attachment name.');
    }
    return File(p.join(mediaRoot.path, name));
  }

  File thumbnail(String name) => File('${file(name).path}.thumb.jpg');

  Future<String> importOptimizedVideo(String source) async {
    final name = '${uuid.v4()}.mp4';
    final target = file(name);
    try {
      final saved = await const MethodChannel('miyori/media')
          .invokeMethod<bool>('compressVideo', {
            'source': source,
            'target': target.path,
          });
      if (saved != true ||
          !await target.exists() ||
          await target.length() == 0) {
        throw const FormatException(
          'This video could not be optimized on this device.',
        );
      }
      if (await target.length() > maxAttachmentBytes) {
        throw const FormatException(
          'The optimized video is still over 48 MB. Choose a shorter clip.',
        );
      }
      await makeThumbnail(name);
      return name;
    } on PlatformException catch (error) {
      if (await target.exists()) await target.delete();
      throw FormatException(error.message ?? 'Video optimization failed.');
    } catch (_) {
      if (await target.exists()) await target.delete();
      rethrow;
    }
  }

  Future<String> importFile(String source, {bool compress = false}) async {
    final extension = p.extension(source).toLowerCase();
    if (!RegExp(r'^\.[a-z0-9]{1,8}$').hasMatch(extension)) {
      throw const FormatException('Choose a file with a supported extension.');
    }
    if (await File(source).length() > maxAttachmentBytes) {
      throw const FormatException('Choose an attachment under 48 MB.');
    }
    final name = '${uuid.v4()}${compress ? '.jpg' : extension}';
    final target = file(name);
    if (compress) {
      final output = target.path;
      await Isolate.run(() {
        final photo = im.decodeImage(File(source).readAsBytesSync());
        if (photo == null) {
          throw const FormatException('This image cannot be compressed.');
        }
        final oriented = im.bakeOrientation(photo);
        final size = max(oriented.width, oriented.height);
        final scaled = size <= 2048
            ? oriented
            : im.copyResize(
                oriented,
                width: (oriented.width * 2048 / size).round(),
                height: (oriented.height * 2048 / size).round(),
              );
        File(output)
            .writeAsBytesSync(im.encodeJpg(scaled, quality: 88), flush: true);
      });
    } else {
      await File(source).copy(target.path);
    }
    await makeThumbnail(name);
    return name;
  }

  Future<void> makeThumbnail(String name) async {
    final input = file(name).path;
    final output = thumbnail(name).path;
    if (isVideo(name)) {
      try {
        await const MethodChannel('miyori/media').invokeMethod<bool>(
          'videoThumbnail',
          {'source': input, 'target': output},
        );
      } on MissingPluginException {
        // Desktop tests do not have a mobile video decoder.
      } on PlatformException {
        // Unsupported video codecs retain the original file.
      }
      return;
    }
    try {
      await Isolate.run(() {
        final photo = im.decodeImage(File(input).readAsBytesSync());
        if (photo == null) return;
        final oriented = im.bakeOrientation(photo);
        final size = max(oriented.width, oriented.height);
        final scaled = size <= 480
            ? oriented
            : im.copyResize(
                oriented,
                width: (oriented.width * 480 / size).round(),
                height: (oriented.height * 480 / size).round(),
              );
        File(output).writeAsBytesSync(im.encodeJpg(scaled, quality: 79));
      });
    } catch (_) {
      // The original is retained for system codecs (for example HEIC).
    }
  }

  Future<void> cleanMedia(Set<String> keep) async {
    await for (final entity in mediaRoot.list()) {
      final name = p.basename(entity.path).replaceFirst('.thumb.jpg', '');
      if (entity is File && !keep.contains(name)) await entity.delete();
    }
  }

  Future<StorageUsage> storageUsage() async {
    var attachments = 0, attachmentBytes = 0, previewBytes = 0;
    await for (final file in mediaRoot.list(followLinks: false)) {
      if (file is! File) continue;
      final stat = await file.stat();
      if (stat.type != FileSystemEntityType.file) continue;
      if (file.path.endsWith('.thumb.jpg')) {
        previewBytes += stat.size;
      } else {
        attachments++;
        attachmentBytes += stat.size;
      }
    }
    var databaseBytes = 0;
    for (final suffix in ['', '-wal', '-shm', '-journal']) {
      final stat = await File('${db.path}$suffix').stat();
      if (stat.type == FileSystemEntityType.file) databaseBytes += stat.size;
    }
    return (
      attachments: attachments,
      attachmentBytes: attachmentBytes,
      previewBytes: previewBytes,
      databaseBytes: databaseBytes,
    );
  }

  Future<File> exportSnapshot(List<Entry> records, String target) async {
    final files = <String, String>{};
    for (final name in records.expand((item) => item.media).toSet()) {
      if (await file(name).exists()) files[name] = file(name).path;
    }
    final manifest = jsonEncode({
      'format': 1,
      'entries': records.map((e) => e.toJson()).toList(),
    });
    return Isolate.run(() {
      final writer = ZipFileEncoder()..create(target);
      try {
        writer.addArchiveFile(ArchiveFile.string('miyori.json', manifest));
        for (final item in files.entries) {
          writer.addFileSync(File(item.value), 'media/${item.key}');
        }
      } finally {
        writer.closeSync();
      }
      return File(target);
    });
  }

  Future<List<Entry>> readSnapshot(String source) async {
    if (await File(source).length() > 256 * 1024 * 1024) {
      throw const FormatException('This backup is too large to import.');
    }
    final root = mediaRoot.path;
    return Isolate.run(() {
      final stream = InputFileStream(source);
      try {
        final archive = ZipDecoder().decodeStream(stream);
        if (archive.files.fold<int>(0, (total, file) => total + file.size) >
            512 * 1024 * 1024) {
          throw const FormatException(
            'This backup expands beyond the import limit.',
          );
        }
        final manifest = archive.findFile('miyori.json');
        if (manifest == null || manifest.size > 12 * 1024 * 1024) {
          throw const FormatException('Invalid Miyori backup.');
        }
        final data = jsonDecode(utf8.decode(manifest.content)) as Map;
        if (data['format'] != 1) {
          throw const FormatException('Unsupported backup version.');
        }
        final records = (data['entries'] as List)
            .map((e) => Entry.fromJson(Json.from(e as Map)))
            .toList();
        for (final name in records.expand((record) => record.media).toSet()) {
          if (!RegExp(r'^[a-f0-9-]{36}\.[a-z0-9]{1,8}$').hasMatch(name)) {
            throw const FormatException('Invalid attachment in backup.');
          }
          final media = archive.findFile('media/$name');
          if (media == null) continue;
          final target = File(p.join(root, name));
          if (target.existsSync()) continue;
          final output = OutputFileStream(target.path);
          try {
            media.writeContent(output);
          } finally {
            output.closeSync();
          }
        }
        return records;
      } finally {
        stream.closeSync();
      }
    });
  }
}

bool isVideo(String name) => [
  '.mp4',
  '.mov',
  '.m4v',
  '.webm',
  '.3gp',
  '.avi',
  '.mkv',
].contains(p.extension(name).toLowerCase());

List<int> newKey() {
  final random = Random.secure();
  return List.generate(32, (_) => random.nextInt(256));
}
