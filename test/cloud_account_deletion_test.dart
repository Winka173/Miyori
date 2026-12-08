import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:miyori/core/storage.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();

  test(
    'clearing an account removes only its downloaded cloud data and queues',
    () async {
      final directory = await Directory.systemTemp.createTemp('miyori-delete-');
      final vault = await Vault.open(
        databaseFactoryFfi,
        directory.path,
        SecretKey(newKey()),
      );
      addTearDown(() async {
        await vault.db.close();
        await directory.delete(recursive: true);
      });
      await vault.commit(
        settings: const {
          'v3-cloud/owner/room/row/a': 'download',
          'v3-photos/owner/room/jobs/a': 'upload',
          'v3-booth/owner/room/bytes/a': 'photo',
          'v3-love/owner/room/a': 'ping',
          'v3-questions/owner/room/a': 'answer',
          'v3-push/owner': true,
          'v3-booth/owner-other/room/a': 'unrelated account',
          'v3-push/partner': true,
          'theme': 'Light',
        },
      );

      await vault.clearCloudAccount('owner');
      await vault.clearCloudAccount('owner');
      expect(await vault.settingsWithPrefix('v3-booth/'), {
        'v3-booth/owner-other/room/a': 'unrelated account',
      });
      expect(await vault.settingsWithPrefix('v3-push/'), {
        'v3-push/partner': true,
      });
      for (final module in ['cloud', 'photos', 'love', 'questions']) {
        expect(await vault.settingsWithPrefix('v3-$module/owner/'), isEmpty);
      }
      expect(await vault.setting('theme', ''), 'Light');
    },
  );
}
