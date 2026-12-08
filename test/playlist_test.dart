import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:miyori/core/backup.dart';
import 'package:miyori/core/cloud_plans.dart';
import 'package:miyori/core/domain.dart';
import 'package:miyori/core/model.dart';
import 'package:miyori/core/playlist.dart';
import 'package:miyori/core/storage.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();

  final first = PlaylistTrack(
    id: uuid.v4(),
    title: 'Đêm đầu tiên',
    artist: 'June',
    notes: 'Chuyến đi Đà Lạt',
    link: 'https://example.com/song',
  ).encode();
  final second = PlaylistTrack(id: uuid.v4(), title: 'Slow sunrise').encode();
  final values = {
    'title': 'Nhạc của hai ta',
    'tracks': [first, second],
  };

  test(
    'track validation shares only bounded records and explicit HTTPS links',
    () {
      expect(cloudPlanPayload('playlist', values), values);
      expect(
        cloudPlanPayload('playlist', {
          ...values,
          'tracks': [first, first],
        }),
        isNull,
      );
      for (final link in [
        'https://name:password@example.com/song',
        'http://example.com/song',
        'javascript:alert(0)',
      ]) {
        expect(
          cloudPlanPayload('playlist', {
            ...values,
            'tracks': [
              {...first, 'link': link},
            ],
          }),
          isNull,
        );
      }
      expect(
        cloudPlanPayload('playlist', {...values, 'unapproved': 'data'}),
        isNull,
      );
    },
  );

  test('playlist track order persists and partner exports respect local visibility', () async {
    final directory = await Directory.systemTemp.createTemp('miyori-playlist-');
    final vault = await Vault.open(
      databaseFactoryFfi,
      directory.path,
      SecretKey(newKey()),
    );
    final world = World(vault);
    await world.initialize(tick: false);
    addTearDown(() async {
      world.dispose();
      await vault.db.close();
      await directory.delete(recursive: true);
    });
    final initial = await world.save('playlist', values, personal: true);
    expect(canTransfer(initial), isFalse);
    final reordered = await world.save(
      'playlist',
      {
        'tracks': [second, first],
      },
      id: initial.id,
      merge: true,
      expectedOperation: initial.operation,
    );
    await expectLater(
      world.save(
        'playlist',
        values,
        id: initial.id,
        expectedOperation: initial.operation,
      ),
      throwsFormatException,
    );
    final saved = (await vault.readAll()).singleWhere(
      (entry) => entry.id == reordered.id,
    );
    expect(saved.data['tracks'], [second, first]);
    expect(canTransfer(saved), isFalse);
    final shared = await world.save(
      'playlist',
      {},
      id: saved.id,
      merge: true,
      personal: false,
      expectedOperation: saved.operation,
    );
    expect(canTransfer(shared), isTrue);
    expect(shared.data['tracks'], [second, first]);
  });
}
