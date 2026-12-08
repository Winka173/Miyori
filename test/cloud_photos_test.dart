import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as im;
import 'package:miyori/core/cloud_photos.dart';
import 'package:miyori/core/domain.dart';
import 'package:miyori/core/storage.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _account = '10000000-0000-4000-8000-000000000001';
const _other = '10000000-0000-4000-8000-000000000002';
const _room = '10000000-0000-4000-8000-000000000003';

void main() {
  sqfliteFfiInit();

  test(
    'creates a small device preview from downloaded bytes and caches it',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'miyori-photo-preview',
      );
      final vault = await Vault.open(
        databaseFactoryFfi,
        directory.path,
        SecretKey(newKey()),
      );
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final sdk = SupabaseClient(
        'http://127.0.0.1:${server.port}',
        'fixture-key',
      );
      final image = im.Image(width: 240, height: 800);
      im.fill(image, color: im.ColorRgb8(224, 104, 136));
      final source = im.encodeJpg(image);
      var downloads = 0;
      server.listen((request) async {
        downloads++;
        request.response.headers.contentType = ContentType('image', 'jpeg');
        request.response.add(source);
        await request.response.close();
      });
      final photos = CloudPhotos(
        vault: vault,
        client: sdk,
        wake: (_) {},
        request: (name, params) async => {
          'photos': [
            {
              'id': '10000000-0000-4000-8000-000000000010',
              'published_at': '2026-12-08T12:00:00Z',
              'caption': 'A shared photo',
              'mine': false,
              'size_bytes': source.length,
            },
          ],
          'used': source.length,
          'limit': 100000000,
        },
      );
      addTearDown(() async {
        photos.dispose();
        await sdk.dispose();
        await server.close(force: true);
        await vault.db.close();
        await directory.delete(recursive: true);
      });
      photos.viewers = 1;
      photos.scope(_account, _room);
      await photos.refresh();
      final photo = photos.gallery.single;
      final bytes = await photos.image(photo, thumbnail: true);
      final preview = im.decodeJpg(bytes)!;
      expect(preview.height, 400);
      expect(preview.width, 120);
      expect(await photos.image(photo, thumbnail: true), bytes);
      expect(downloads, 1);
      photos.scope(null, null);
      await expectLater(
        photos.image(photo, thumbnail: true),
        throwsFormatException,
      );
    },
  );

  test('prepares upright bounded JPEG pixels without source EXIF', () async {
    final directory = await Directory.systemTemp.createTemp(
      'miyori-photo-prepare',
    );
    addTearDown(() => directory.delete(recursive: true));
    final source = im.Image(width: 2304, height: 64);
    source.exif.imageIfd['Orientation'] = 6;
    source.exif.imageIfd['ImageDescription'] = 'Private camera note';
    im.fill(source, color: im.ColorRgb8(221, 111, 144));
    final input = await File('${directory.path}/original.jpg')
        .writeAsBytes(im.encodeJpg(source));
    final original = await input.readAsBytes();
    expect(im.decodeJpgExif(original)?.imageIfd.orientation, 6);

    final safe = await prepareCloudPhoto(input.path);
    final decoded = im.decodeJpg(safe)!;
    expect(decoded.height, 2048);
    expect(decoded.width, 57);
    expect(decoded.exif.imageIfd['ImageDescription'], isNull);
    expect(decoded.exif.imageIfd['Orientation'], isNull);
    expect(await input.readAsBytes(), original);
  });

  test('photo queue persists encrypted chunks and hides them when switching accounts', () async {
    final directory = await Directory.systemTemp.createTemp(
      'miyori-photo-queue',
    );
    final vault = await Vault.open(
      databaseFactoryFfi,
      directory.path,
      SecretKey(newKey()),
    );
    final sdk = SupabaseClient('http://127.0.0.1:54321', 'fixture-key');
    final operations = <String>[];
    Future<Json> quota(String name, Json input) async {
      if (name == 'photo_prepare') operations.add(input['operation'] as String);
      return {'status': 'quota'};
    }

    CloudPhotos gallery() =>
        CloudPhotos(vault: vault, client: sdk, request: quota, wake: (_) {});
    final photos = gallery();
    final restored = gallery();
    addTearDown(() async {
      photos.dispose();
      restored.dispose();
      await sdk.dispose();
      await vault.db.close();
      await directory.delete(recursive: true);
    });
    final pixels = im.Image(width: 32, height: 24);
    im.fill(pixels, color: im.ColorRgb8(228, 117, 161));
    final bytes = im.encodeJpg(pixels);
    photos.scope(_account, _room);
    await photos.enqueue(bytes, 'Picnic caption');
    final first = photos.queue.single;
    expect(
      (await vault.db.query('settings')).toString(),
      isNot(contains('Picnic caption')),
    );
    await expectLater(
      photos.enqueue(bytes, 'Duplicate'),
      throwsFormatException,
    );
    restored.scope(_other, _room);
    await restored.refresh();
    expect(restored.queue, isEmpty);
    restored.scope(_account, _room);
    await restored.refresh();
    expect(operations, [first.operation]);
    expect(restored.queue.single.problem, 'Your shared photo storage is full.');
    await restored.retry(restored.queue.single);
    await restored.refresh();
    expect(operations, [first.operation, first.operation]);
    await restored.discard(restored.queue.single);
    expect(restored.queue, isEmpty);
    expect(
      await vault.settingsWithPrefix('v3-photos/$_account/$_room/'),
      isEmpty,
    );
  });
}
