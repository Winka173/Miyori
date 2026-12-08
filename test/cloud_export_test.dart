import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:miyori/core/cloud_export.dart';
import 'package:miyori/core/domain.dart';

const _room = '10000000-0000-4000-8000-000000000001';
const _account = '10000000-0000-4000-8000-000000000002';
const _photo = '10000000-0000-4000-8000-000000000003';
const _print = '10000000-0000-4000-8000-000000000004';
const _unapproved = '10000000-0000-4000-8000-000000000005';
const _password = 'a synthetic passphrase for QA';

void main() {
  test(
    'the portable ZIP encrypts paged records and authenticated photos',
    () async {
      final cache = await Directory.systemTemp.createTemp(
        'miyori-export-test-',
      );
      addTearDown(() => cache.delete(recursive: true));
      final image = Uint8List.fromList([0xff, 0xd8, 0xff, 0xd9]);
      final pages = <int>[];
      final export = CloudExport(
        room: _room,
        account: _account,
        active: () => true,
        request: (name, args) async {
          if (name == 'booth_list') {
            return [
              {'state': 'completed', 'print': _print},
              {'state': 'review', 'print': _unapproved},
            ];
          }
          if (name == 'pull_plans') {
            final cursor = args['after_cursor'] as int;
            pages.add(cursor);
            return {
              'records': [
                {
                  'id': 'record-$cursor',
                  'account_id': _account,
                  'kind': 'goal',
                  'payload': {'title': 'A private holiday'},
                  'deleted': cursor != 0,
                },
              ],
              'hasMore': cursor == 0,
              'cursor': 1,
            };
          }
          return _api(name);
        },
        download: (id) async {
          expect(id, anyOf(_photo, _print));
          return image;
        },
      );
      final file = await export.write(
        cache,
        password: _password,
        includePhotos: true,
      );
      expect(pages, [0, 1]);
      final bytes = await file.readAsBytes();
      expect(latin1.decode(bytes), isNot(contains('A private holiday')));
      expect(
        () => ZipDecoder()
            .decodeBytes(bytes, password: 'wrong secret', verify: true)
            .findFile('manifest.json')!
            .content,
        throwsA(isA<ArchivePasswordException>()),
      );
      final zip = ZipDecoder().decodeBytes(
        bytes,
        password: _password,
        verify: true,
      );
      final manifest = jsonDecode(
        utf8.decode(zip.findFile('manifest.json')!.content),
      ) as Json;
      expect(manifest['counts']['plans'], 1);
      expect(manifest['counts']['photos'], 1);
      expect(manifest['counts']['photobooth'], 2);
      expect(zip.findFile('plans/2.json'), isNull);
      expect(zip.findFile('media/$_photo.jpg')!.content, image);
      expect(zip.findFile('media/$_print.jpg')!.content, image);
      expect(zip.findFile('media/$_unapproved.jpg'), isNull);
      expect(
        utf8.decode(zip.findFile('photobooth/1.json')!.content),
        isNot(contains(_unapproved)),
      );
      zip.clearSync();
    },
  );

  test('revocation before completion removes the partial archive', () async {
    final cache = await Directory.systemTemp.createTemp('miyori-export-test-');
    addTearDown(() => cache.delete(recursive: true));
    var memberships = 0;
    final export = CloudExport(
      room: _room,
      account: _account,
      active: () => true,
      request: (name, args) async {
        if (name == 'membership' && ++memberships == 2) return null;
        if (name == 'photo_list') throw StateError('Photos were excluded');
        return _api(name);
      },
      download: (_) async => throw StateError('Photos were excluded'),
    );
    await expectLater(
      export.write(cache, password: _password, includePhotos: false),
      throwsFormatException,
    );
    expect(await cache.list().toList(), isEmpty);
  });
}

Object? _api(String name) => switch (name) {
  'membership' => {'id': _room, 'paired': true},
  'pull_plans' => {'records': [], 'hasMore': false},
  'question_list' => {'timezone': 'UTC', 'days': []},
  'checkin_list' => {'timezone': 'UTC', 'days': []},
  'ping_list' => {'recent': [], 'scheduled': []},
  'inbox' => [],
  'booth_list' => [],
  'photo_list' => {
    'photos': [
      {'id': _photo, 'size_bytes': 4},
    ],
  },
  'push_preferences' => null,
  _ => throw StateError('Unexpected API call $name'),
};
