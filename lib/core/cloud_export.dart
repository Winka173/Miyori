import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive_io.dart';
import 'package:path/path.dart' as p;

import 'backup.dart' show isRecordId;
import 'domain.dart';

typedef CloudExportRequest = Future<dynamic> Function(String name, Json args);

class CloudExport {
  const CloudExport({
    required this.room,
    required this.account,
    required this.request,
    required this.download,
    required this.active,
  });

  final String room, account;
  final CloudExportRequest request;
  final Future<Uint8List> Function(String id) download;
  final bool Function() active;

  Future<dynamic> _read(String name, [Json args = const {}]) async {
    _checkAccess();
    final response = await request(name, args);
    _checkAccess();
    return response;
  }

  void _checkAccess() {
    if (!active()) {
      throw const FormatException(
        'Your cloud space changed. Start the export again.',
      );
    }
  }

  Future<void> _verifyMembership() async {
    final membership = await _read('membership') as Map?;
    if (membership?['id'] != room || membership?['paired'] != true) {
      throw const FormatException(
        'Your cloud space changed. Start the export again.',
      );
    }
  }

  Future<File> write(
    Directory working, {
    required String password,
    required bool includePhotos,
  }) async {
    if (password.runes.length < 12 || utf8.encode(password).length > 1024) {
      throw const FormatException(
        'Use a passphrase of at least 12 characters.',
      );
    }
    await _verifyMembership();
    final began = DateTime.now().toUtc();
    final file = File(
      p.join(working.path, 'miyori-cloud-${dayKey(began)}.zip'),
    );
    final archive = ZipFileEncoder(password: password)..create(file.path);
    final counts = <String, int>{};
    var closed = false;
    var complete = false;
    var bytesWritten = 0;

    void add(ArchiveFile member) {
      _checkAccess();
      bytesWritten += member.size;
      if (bytesWritten > 512 * 1024 * 1024) {
        throw const FormatException(
          'This export is too large. Try exporting without photos.',
        );
      }
      archive.addArchiveFile(member);
    }

    void jsonFile(String path, Object? value) {
      add(
        ArchiveFile.string(
          path,
          const JsonEncoder.withIndent('  ').convert(value),
        ),
      );
    }

    void section(String name, int page, List<Json> rows) {
      counts.update(
        name,
        (count) => count + rows.length,
        ifAbsent: () => rows.length,
      );
      if (rows.isNotEmpty) jsonFile('$name/$page.json', rows);
    }

    Future<String> addPhoto(String id, {int? expectedSize}) async {
      _checkAccess();
      if (!isRecordId(id)) {
        throw const FormatException(
          'A shared photo has an invalid identifier.',
        );
      }
      final image = await download(id);
      if (expectedSize != null && image.length != expectedSize) {
        throw const FormatException(
          'A shared photo changed. Try exporting again.',
        );
      }
      final path = 'media/$id.jpg';
      add(ArchiveFile.bytes(path, image)..compression = CompressionType.none);
      return path;
    }

    try {
      var planCursor = 0;
      for (var page = 1; ; page++) {
        final result = await _read('pull_plans', {
          'room': room,
          'after_cursor': planCursor,
          'page_limit': 100,
        }) as Map;
        section('plans', page, [
          for (final item in _rows(result['records']))
            if (item['deleted'] != true)
              {
                'id': item['id'],
                'kind': item['kind'],
                'author': item['account_id'] == account ? 'you' : 'partner',
                'revision': item['revision'],
                'updated_at': item['updated_at'],
                'data': item['payload'],
              },
        ]);
        if (result['hasMore'] != true) break;
        final next = result['cursor'] as int;
        if (next <= planCursor) {
          throw const FormatException(
            'Cloud space returned an invalid cursor.',
          );
        }
        planCursor = next;
      }

      String? zone;
      for (final (name, route) in [
        ('questions', 'question_list'),
        ('checkins', 'checkin_list'),
      ]) {
        Json cursor = {};
        for (var page = 1; ; page++) {
          final result = await _read(route, {'room': room, ...cursor}) as Map;
          zone ??= result['timezone'] as String;
          final rows = _rows(result['days']);
          section(name, page, rows);
          if (rows.length < 30) break;
          cursor = _advance(cursor, {'before_day': rows.last['day']});
        }
      }

      Json cursor = {};
      for (var page = 1; ; page++) {
        final result = await _read('ping_list', {
          'room': room,
          'presets': 2,
          ...cursor,
        }) as Map;
        if (page == 1) {
          section('scheduled-pings', page, _rows(result['scheduled']));
        }
        final rows = _rows(result['recent']);
        section('love-pings', page, rows);
        if (rows.length < 30) break;
        cursor = _advance(cursor, _timeCursor(rows.last, 'released_at'));
      }

      cursor = {};
      for (var page = 1; ; page++) {
        final rows = _rows(await _read('inbox', {'room': room, ...cursor}));
        section('activity', page, rows);
        if (rows.length < 30) break;
        cursor = _advance(cursor, _timeCursor(rows.last, 'created_at'));
      }

      cursor = {};
      for (var page = 1; ; page++) {
        final rows = _rows(
          await _read('booth_list', {'room': room, ...cursor}),
        );
        for (final session in rows) {
          if (session['state'] == 'completed') {
            final print = session['print'] as String?;
            if (includePhotos && print != null) {
              session['file'] = await addPhoto(print);
            }
          } else {
            session.remove('print');
          }
        }
        section('photobooth', page, rows);
        if (rows.length < 24) break;
        cursor = _advance(cursor, _timeCursor(rows.last, 'created_at'));
      }

      if (includePhotos) {
        cursor = {};
        for (var page = 1; ; page++) {
          final result =
              await _read('photo_list', {'room': room, ...cursor}) as Map;
          final rows = _rows(result['photos']);
          for (final photo in rows) {
            photo['file'] = await addPhoto(
              photo['id'] as String,
              expectedSize: photo['size_bytes'] as int,
            );
          }
          section('photos', page, rows);
          if (rows.length < 25) break;
          cursor = _advance(cursor, _timeCursor(rows.last, 'published_at'));
        }
      }

      final preferences = await _read('push_preferences');
      jsonFile('manifest.json', {
        'format': 'miyori-cloud-export',
        'version': 1,
        'started_at': began.toIso8601String(),
        'finished_at': DateTime.now().toUtc().toIso8601String(),
        'couple_id': room,
        'question_timezone': zone,
        'notification_preferences': preferences,
        'includes_photos': includePhotos,
        'counts': counts,
      });
      closed = true;
      archive.closeSync();
      await _verifyMembership();
      complete = true;
      return file;
    } finally {
      try {
        if (!closed) archive.closeSync();
      } finally {
        if (!complete && await file.exists()) await file.delete();
      }
    }
  }
}

List<Json> _rows(dynamic value) =>
    (value as List).map((item) => Json.from(item as Map)).toList();

Json _timeCursor(Json row, String date) => {
  'before_time': row[date],
  'before_id': row['id'],
};

Json _advance(Json previous, Json next) {
  if (next.values.any((value) => value == null) ||
      next.entries.every((entry) => previous[entry.key] == entry.value)) {
    throw const FormatException('Cloud space returned an invalid cursor.');
  }
  return next;
}
