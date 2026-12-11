import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as im;
import 'package:miyori/core/cloud_media.dart';
import 'package:miyori/core/cloud_memories.dart';
import 'package:miyori/core/domain.dart';
import 'package:miyori/core/storage.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const account = '20000000-0000-4000-8000-0000000000aa';
const room = '20000000-0000-4000-8000-0000000000bb';
const assetId = '20000000-0000-4000-8000-0000000000cc';

Uint8List box(String type, List<int> body) {
  final size = 8 + body.length;
  return Uint8List.fromList([
    (size >> 24) & 255,
    (size >> 16) & 255,
    (size >> 8) & 255,
    size & 255,
    ...type.codeUnits,
    ...body,
  ]);
}

Uint8List u32(int value) => Uint8List.fromList([
  (value >> 24) & 255,
  (value >> 16) & 255,
  (value >> 8) & 255,
  value & 255,
]);

/// A minimal m4a/mp4 container: ftyp, moov (mvhd, one track with a
/// handler, optional location metadata) and mdat.
Uint8List movie({
  String brand = 'M4A ',
  String handler = 'soun',
  int durationMs = 5000,
  bool metadata = true,
}) {
  final mvhd = box('mvhd', [
    0, 0, 0, 0, // version and flags
    ...u32(0), ...u32(0), // creation, modification
    ...u32(1000), ...u32(durationMs), // timescale, duration
    ...List.filled(80, 0),
  ]);
  final hdlr = box('hdlr', [
    0,
    0,
    0,
    0,
    ...u32(0),
    ...handler.codeUnits,
    ...List.filled(12, 0),
  ]);
  final trak = box('trak', box('mdia', hdlr));
  final udta = box('udta', box('©xyz', '+10.7626+106.6602/'.codeUnits));
  return Uint8List.fromList([
    ...box('ftyp', [...brand.codeUnits, ...u32(0), ...brand.codeUnits]),
    ...box('moov', [...mvhd, ...trak, if (metadata) ...udta]),
    ...box('mdat', List.filled(64, 7)),
  ]);
}

class FakeTransport implements MediaTransport {
  final calls = <String>[];
  final rpcs = <String, List<Json>>{};
  Object? Function(String name, Json params)? answer;
  int failChunks = 0;
  int offset = 0;
  final uploaded = <String, Uint8List>{};
  MediaVerdict verdict = MediaVerdict.ready;

  @override
  Future<dynamic> rpc(String name, Json params) async {
    calls.add('rpc:$name');
    (rpcs[name] ??= []).add(params);
    return answer?.call(name, params);
  }

  @override
  Future<String?> startUpload(String path, int size, String mime) async {
    calls.add('start:$path:$mime');
    offset = 0;
    return 'https://example.test/storage/v1/upload/resumable/x';
  }

  @override
  Future<int?> uploadOffset(String location) async {
    calls.add('head');
    return offset;
  }

  @override
  Future<int> sendChunk(String location, int at, Uint8List chunk) async {
    if (failChunks > 0) {
      failChunks--;
      throw const HttpException('offline');
    }
    calls.add('patch:$at:${chunk.length}');
    expect(at, offset);
    offset += chunk.length;
    return offset;
  }

  @override
  Future<void> abandonUpload(String location) async => calls.add('abandon');

  @override
  Future<void> putSmall(String path, Uint8List bytes, String mime) async {
    calls.add('put:$path');
    uploaded[path] = bytes;
  }

  @override
  Future<MediaVerdict> finalize(String room, String asset) async {
    calls.add('finalize:$asset');
    return verdict;
  }

  @override
  Future<Uint8List> download(String path, int maxBytes) async =>
      Uint8List.fromList([1, 2, 3]);

  @override
  Future<Uint8List> downloadPhoto(String path) async => Uint8List(0);
}

void main() {
  sqfliteFfiInit();

  group('payloads', () {
    test(
      'a shared memory keeps only shared fields and refuses local files',
      () {
        final payload = cloudMemoryPayload({
          'title': 'Picnic',
          'date': '2026-12-10',
          'body': 'Strawberries',
          'location': '',
          'tags': 'park',
          'booth': 'local-link',
          'checkinSource': 'private',
          'sealed': false,
          'media': const [],
          'assets': [assetId],
        });
        expect(payload, {
          'title': 'Picnic',
          'body': 'Strawberries',
          'tags': 'park',
          'date': '2026-12-10',
          'assets': [assetId],
        });
        expect(
          cloudMemoryPayload({
            'title': 'A',
            'date': '2026-12-10',
            'media': ['a.jpg'],
          }),
          isNull,
        );
        expect(
          cloudMemoryPayload({'title': 'A', 'date': '2026-02-31'}),
          isNull,
        );
        expect(
          cloudMemoryPayload({'title': ' ', 'date': '2026-12-10'}),
          isNull,
        );
        expect(
          cloudMemoryPayload({
            'title': 'A',
            'date': '2026-12-10',
            'assets': [assetId, assetId],
          }),
          isNull,
        );
        expect(
          cloudMemoryPayload({
            'title': 'A',
            'date': '2026-12-10',
            'assets': List.generate(13, (i) => uuid.v4()),
          }),
          isNull,
        );
        expect(
          cloudMemoryPayload({
            'title': 'A',
            'date': '2026-12-10',
            'boothSession': assetId,
          }),
          isNull,
        );
        expect(
          cloudMemoryPayload({
            'title': 'A',
            'date': '2026-12-10',
            'body': 'x' * 12001,
          }),
          isNull,
        );
      },
    );

    test('albums and comments are bounded', () {
      expect(
        cloudAlbumPayload({
          'title': 'Summer',
          'members': [assetId],
          'coverMemory': null,
        }),
        {
          'title': 'Summer',
          'members': [assetId],
        },
      );
      expect(
        cloudAlbumPayload({
          'title': 'Summer',
          'members': ['nope'],
        }),
        isNull,
      );
      expect(cleanMemoryComment('  Best day  '), 'Best day');
      expect(cleanMemoryComment('Two\nlines'), 'Two\nlines');
      expect(cleanMemoryComment('x' * 501), isNull);
      expect(cleanMemoryComment('bidi \u202e trick'), isNull);
      expect(cleanMemoryComment('   '), isNull);
    });
  });

  group('MPEG-4 checks', () {
    test('metadata boxes are blanked without moving offsets', () {
      final raw = movie();
      expect(isoMediaDuration(raw, CloudMediaKind.audio), isNull);
      final clean = scrubIsoMedia(raw)!;
      expect(clean.length, raw.length);
      expect(String.fromCharCodes(clean).contains('106.66'), isFalse);
      expect(isoMediaDuration(clean, CloudMediaKind.audio), 5000);
      expect(isoMediaDuration(clean, CloudMediaKind.video), isNull);
    });

    test('video needs a video track and an allowed brand', () {
      final video = scrubIsoMedia(
        movie(brand: 'mp42', handler: 'vide', durationMs: 61000),
      )!;
      expect(isoMediaDuration(video, CloudMediaKind.video), 61000);
      expect(
        isoMediaDuration(
          scrubIsoMedia(movie(brand: 'qt  '))!,
          CloudMediaKind.audio,
        ),
        isNull,
      );
      final broken = Uint8List.fromList(movie(metadata: false).sublist(0, 40));
      expect(scrubIsoMedia(broken), isNull);
    });
  });

  group('uploads', () {
    late Directory root;
    late Vault vault;
    late FakeTransport transport;
    late CloudMedia media;

    setUp(() async {
      root = await Directory.systemTemp.createTemp('miyori-media-');
      vault = await Vault.open(
        databaseFactoryFfi,
        '${root.path}/vault',
        SecretKey(newKey()),
      );
      transport = FakeTransport();
      media = CloudMedia(
        vault: vault,
        transport: transport,
        staging: Directory('${root.path}/staging'),
        cache: Directory('${root.path}/cache'),
        wake: (_) {},
      );
      media.scope(account, room);
    });

    tearDown(() async {
      media.dispose();
      await vault.db.close();
      await root.delete(recursive: true);
    });

    PreparedMedia prepared(int size, {bool thumb = true}) => PreparedMedia(
      kind: CloudMediaKind.video,
      bytes: Uint8List(size),
      digest: 'a' * 64,
      thumb: thumb ? Uint8List(100) : null,
      thumbDigest: thumb ? 'b' * 64 : null,
      durationMs: 30000,
    );

    test('reserve, resumable chunks, thumbnail and finalize', () async {
      transport.answer = (name, params) => name == 'media_reserve'
          ? {
              'status': 'reserved',
              'id': assetId,
              'path': '$room/$assetId.mp4',
              'thumb_path': '$room/$assetId.thumb.jpg',
            }
          : null;
      final size = cloudMediaChunkBytes + 1000;
      final id = await media.enqueue(prepared(size), label: 'memory-1');
      transport.failChunks = 1;
      await media.refresh();
      final waiting = media.job(id)!;
      expect(waiting.done, isFalse);
      expect(waiting.location, isNotNull);
      expect(waiting.retryAt, isNotNull);
      // Resume: the confirmed offset is asked for, then the remaining chunks.
      await media.retry(id);
      await media.refresh();
      final done = media.job(id)!;
      expect(done.asset, assetId);
      expect(
        transport.calls,
        containsAllInOrder([
          'rpc:media_reserve',
          'start:$room/$assetId.mp4:video/mp4',
          'rpc:media_reserve',
          'head',
          'patch:0:$cloudMediaChunkBytes',
          'patch:$cloudMediaChunkBytes:1000',
          'put:$room/$assetId.thumb.jpg',
          'finalize:$assetId',
        ]),
      );
      final reserve = transport.rpcs['media_reserve']!.first;
      expect(reserve['media_kind'], 'video');
      expect(reserve['bytes'], size);
      expect(reserve['duration'], 30000);
      expect(
        Directory('${root.path}/staging/$account/$room').listSync(),
        isEmpty,
      );
      // The job survives a restart until the publisher forgets it.
      media.scope(null, null);
      media.scope(account, room);
      await media.restore();
      expect(media.job(id)?.asset, assetId);
      await media.forget(id);
      expect(media.job(id), isNull);
    });

    test('a full quota blocks the upload without retrying', () async {
      transport.answer = (name, _) => name == 'media_reserve'
          ? {'status': 'quota', 'used': 99000000, 'limit': 100000000}
          : null;
      final id = await media.enqueue(prepared(5000));
      await media.refresh();
      expect(media.job(id)!.blocked, 'quota');
      expect(media.quota!.full, isFalse);
      await media.refresh();
      expect(
        transport.calls.where((c) => c == 'rpc:media_reserve'),
        hasLength(1),
      );
      await expectLater(
        media.enqueue(prepared(2000000)),
        throwsA(isA<FormatException>()),
      );
    });

    test('deduplicated media completes without an upload', () async {
      transport.answer = (name, _) =>
          name == 'media_reserve' ? {'status': 'ready', 'id': assetId} : null;
      final id = await media.enqueue(prepared(5000, thumb: false));
      await media.refresh();
      expect(media.job(id)!.asset, assetId);
      expect(transport.calls.any((c) => c.startsWith('start:')), isFalse);
    });

    test('cancel releases the reservation and the staged copy', () async {
      final id = await media.enqueue(prepared(5000));
      await media.cancel(id);
      expect(media.job(id), isNull);
      expect(transport.rpcs['media_remove']!.single, {
        'room': room,
        'operation': id,
      });
    });

    test(
      'publishing a memory uploads its photo, then stages the record',
      () async {
        final photo = im.Image(width: 40, height: 30);
        im.fill(photo, color: im.ColorRgb8(200, 80, 120));
        final name = '${uuid.v4()}.jpg';
        await vault.file(name).writeAsBytes(im.encodeJpg(photo));
        final staged = <(Entry, Json)>[];
        final shared = <String>{};
        final memories = CloudMemories(
          vault: vault,
          media: media,
          rpc: (name, params) async => null,
          stage: (entry, payload) async {
            staged.add((entry, payload));
            shared.add(entry.id);
          },
          isShared: shared.contains,
        );
        addTearDown(memories.dispose);
        memories.scope(account, room);
        transport.answer = (rpc, params) => switch (rpc) {
          'media_quota' => {
            'plan': 'free',
            'used': 0,
            'limit': 100000000,
            'plans': {'free': 100000000},
          },
          'media_reserve' => {
            'status': 'reserved',
            'id': assetId,
            'path': '$room/$assetId.jpg',
            'thumb_path': '$room/$assetId.thumb.jpg',
          },
          _ => null,
        };
        Entry memory({String scope = 'shared', String owner = 'me'}) => Entry(
          id: uuid.v4(),
          kind: 'memory',
          owner: owner,
          scope: scope,
          data: {
            'title': 'Sunset',
            'date': '2026-12-09',
            'media': [name],
            'booth': 'local',
          },
          updated: DateTime.now().toUtc(),
          operation: uuid.v4(),
        );
        await expectLater(
          memories.publish(memory(scope: 'private'), me: 'me'),
          throwsA(isA<FormatException>()),
        );
        await expectLater(
          memories.publish(memory(owner: 'partner'), me: 'me'),
          throwsA(isA<FormatException>()),
        );
        expect(
          transport.calls,
          isEmpty,
          reason: 'private memories never upload',
        );
        final entry = memory();
        await memories.publish(entry, me: 'me');
        expect(memories.pending(entry.id), isNotNull);
        await media.refresh();
        await memories.drive();
        expect(staged.single.$1.id, entry.id);
        expect(staged.single.$2, {
          'title': 'Sunset',
          'date': '2026-12-09',
          'assets': [assetId],
        });
        expect(memories.pending(entry.id), isNull);
        expect(media.jobs, isEmpty);
        final reserve = transport.rpcs['media_reserve']!.single;
        expect(reserve['media_kind'], 'image');
        expect(reserve['duration'], isNull);
        final thumb = transport.uploaded['$room/$assetId.thumb.jpg']!;
        expect(thumb.sublist(0, 2), [0xff, 0xd8]);
      },
    );

    test('comments and reactions go through the couple RPCs', () async {
      final requests = <(String, Json)>[];
      final memories = CloudMemories(
        vault: vault,
        media: media,
        rpc: (name, params) async {
          requests.add((name, params));
          return switch (name) {
            'memory_comment' => {'status': 'rate'},
            'memory_feedback' => {
              'comments': [
                {
                  'id': 'c1',
                  'body': 'Hi',
                  'mine': false,
                  'created_at': '2026-12-10T10:00:00Z',
                  'edited_at': null,
                },
              ],
              'reactions': [
                {'reaction': 'hug', 'mine': true},
                {'reaction': 'heart', 'mine': false},
              ],
            },
            _ => true,
          };
        },
        stage: (_, _) async {},
        isShared: (_) => true,
      );
      addTearDown(memories.dispose);
      memories.scope(account, room);
      final feedback = await memories.feedback('m1');
      expect(feedback.mine, 'hug');
      expect(feedback.partner, 'heart');
      expect(feedback.comments.single.mine, isFalse);
      await expectLater(
        memories.comment('m1', ''),
        throwsA(isA<FormatException>()),
      );
      await expectLater(
        memories.comment('m1', 'Hello'),
        throwsA(isA<FormatException>()),
      );
      await expectLater(
        memories.react('m1', 'angry'),
        throwsA(isA<FormatException>()),
      );
      await memories.react('m1', null);
      await memories.editComment('m1', 'c1', 'Edited');
      expect(requests.map((r) => r.$1), [
        'memory_feedback',
        'memory_comment',
        'memory_react',
        'memory_comment_edit',
      ]);
      expect(requests.every((r) => r.$2['room'] == room), isTrue);
      expect(requests[2].$2, {'memory': 'm1', 'reaction': null, 'room': room});
    });
  });
}
