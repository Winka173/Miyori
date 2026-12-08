import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:miyori/core/calendar.dart';
import 'package:miyori/core/cloud_love.dart';
import 'package:miyori/core/domain.dart';
import 'package:miyori/core/storage.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _account = '20000000-0000-4000-8000-000000000001';
const _partner = '20000000-0000-4000-8000-000000000002';
const _room = '20000000-0000-4000-8000-000000000003';

void main() {
  sqfliteFfiInit();

  test(
    'scheduled wall time rejects spring gaps and uses the earlier fall overlap',
    () {
      expect(
        () => calendarInstant(DateTime(2026, 3, 8), 150, 'America/New_York'),
        throwsFormatException,
      );
      expect(
        calendarInstant(DateTime(2026, 11, 1), 90, 'America/New_York'),
        DateTime.utc(2026, 11, 1, 5, 30),
      );
    },
  );

  test('Love Ping outbox restores, retries with a stable ID and stays within its couple', () async {
    final directory = await Directory.systemTemp.createTemp(
      'miyori-love-queue',
    );
    final vault = await Vault.open(
      databaseFactoryFfi,
      directory.path,
      SecretKey(newKey()),
    );
    final operations = <String>[];
    String status = 'rate';
    DateTime? delivery;
    String? zone;
    Future<Json> request(String action, Json data) async {
      if (action == 'ping_send') {
        operations.add(data['operation'] as String);
        delivery = DateTime.tryParse(data['delivery_time'] as String? ?? '');
        zone = data['zone'] as String?;
        return {'status': status};
      }
      return {'recent': [], 'scheduled': []};
    }

    CloudLove open() => CloudLove(vault: vault, request: request, wake: (_) {});
    final initial = open();
    final restored = open();
    addTearDown(() async {
      initial.dispose();
      restored.dispose();
      await vault.db.close();
      await directory.delete(recursive: true);
    });
    final when = DateTime.now().toUtc().add(const Duration(hours: 3));
    initial.scope(_account, _room);
    await initial.add(
      LoveSignal.thinking,
      deliverAt: when,
      zone: 'Asia/Ho_Chi_Minh',
    );
    final operation = initial.pending.single.id;
    final raw = await vault.db.query('settings');
    expect(raw.single['envelope'].toString(), isNot(contains('Ho_Chi_Minh')));
    restored.scope(_partner, _room);
    await restored.refresh();
    expect(restored.pending, isEmpty);
    expect(operations, isEmpty);
    restored.scope(_account, _room);
    await restored.refresh();
    expect(restored.pending.single.problem, isNotNull);
    expect(operations, [operation]);
    status = 'scheduled';
    await restored.retry(restored.pending.single);
    await restored.refresh();
    expect(operations, [operation, operation]);
    expect(delivery, when);
    expect(zone, 'Asia/Ho_Chi_Minh');
    expect(restored.pending, isEmpty);
  });
}
