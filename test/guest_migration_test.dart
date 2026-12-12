import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:miyori/core/cloud_plans.dart';
import 'package:miyori/core/cloud_sealed.dart';
import 'package:miyori/core/domain.dart';
import 'package:miyori/core/e2ee.dart';
import 'package:miyori/core/guest_migration.dart';
import 'package:miyori/core/model.dart';
import 'package:miyori/core/storage.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _account = '10000000-0000-4000-8000-000000000001';
const _partner = '10000000-0000-4000-8000-000000000002';
const _couple = '10000000-0000-4000-8000-000000000003';

Future<World> _open(Directory dir, SecretKey key) async {
  final vault = await Vault.open(databaseFactoryFfi, dir.path, key);
  final world = World(vault);
  await world.initialize(tick: false);
  return world;
}

CloudPlans _ledger(World world) => CloudPlans(
  vault: world.vault,
  account: _account,
  couple: _couple,
  localOwner: world.me,
  onChanged: () {},
);

/// A fake server: applies new records once, pages them back on pull.
class _Server {
  final records = <String, Json>{};
  final operations = <String>{};
  var cursor = 0;
  var creates = 0;

  Future<Json> push(CloudPlanAction action) async {
    final entry = action.entry;
    if (operations.contains(entry.operation)) {
      return {'status': 'duplicate', 'revision': action.base + 1};
    }
    final existing = records[entry.id];
    if ((existing?['revision'] as int? ?? 0) != action.base) {
      return {'status': 'conflict', 'record': existing};
    }
    if (existing == null) creates++;
    operations.add(entry.operation);
    cursor++;
    final record = {
      'id': entry.id,
      'kind': entry.kind,
      'account_id': _account,
      'payload': entry.data,
      'revision': action.base + 1,
      'operation_id': entry.operation,
      'updated_at': DateTime.utc(2026, 12, 11).toIso8601String(),
      'deleted': entry.deleted,
      'cursor': cursor,
    };
    records[entry.id] = record;
    return {'status': 'applied', 'revision': action.base + 1, 'record': record};
  }

  Future<Json> pull(int after) async {
    final page = records.values.where((r) => (r['cursor'] as int) > after);
    return {'cursor': cursor, 'records': page.toList(), 'hasMore': false};
  }

  Future<Json> status(List<String> ids) async => {
    'records': records.length,
    'recordLimit': 10000,
    'confirmed': ids.where(records.containsKey).length,
  };
}

void main() {
  sqfliteFfiInit();

  late Directory dir;
  late SecretKey key;
  late World world;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('miyori-migration');
    key = SecretKey(newKey());
    world = await _open(dir, key);
  });

  tearDown(() async {
    world.dispose();
    await world.vault.db.close();
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  Future<Map<String, Entry>> seed() async {
    final goal = await world.save('goal', {'title': 'Visit Hoi An'});
    final goal2 = await world.save('goal', {'title': 'Learn to bake'});
    final event = await world.save('event', {
      'title': 'Anniversary dinner',
      'date': '2026-12-24',
    });
    final secret = await world.save('goal', {
      'title': 'Secret surprise',
    }, personal: true);
    final journal = await world.save('journal', {
      'title': 'Our first trip',
      'body': 'Only on this device',
    });
    final partner = Entry(
      id: uuid.v4(),
      kind: 'goal',
      owner: _partner,
      data: {'title': 'Partner idea'},
      updated: DateTime.utc(2026),
      operation: uuid.v4(),
    );
    await world.vault.commit(entries: [partner]);
    return {
      'goal': goal,
      'goal2': goal2,
      'event': event,
      'secret': secret,
      'journal': journal,
      'partner': partner,
    };
  }

  test(
    'preview sorts entries and never offers private or partner entries',
    () async {
      await seed();
      final ledger = _ledger(world);
      final preview = await GuestMigration(
        world: world,
        plans: ledger,
      ).preview();
      expect(preview.kinds.keys, ['event', 'goal']);
      expect(preview.kinds['goal']!.ready.map((e) => e.title).toSet(), {
        'Visit Hoi An',
        'Learn to bake',
      });
      expect(preview.kinds['goal']!.private, 1);
      expect(preview.kinds['goal']!.partner, 1);
      expect(preview.kinds['event']!.ready.single.title, 'Anniversary dinner');
      expect(preview.privateCount, 1);
      expect(preview.localOnly['journal'], 1);
      expect(preview.ready, 3);
    },
  );

  test('encrypted kinds stay local with sync off', () async {
    final ledger = _ledger(world);
    final migration = GuestMigration(world: world, plans: ledger);
    final local = [
      for (final kind in e2eeKinds)
        await world.save(kind, {'title': 'Local $kind'}),
    ];
    final preview = await migration.preview();
    expect(preview.kinds, isEmpty);
    expect(preview.localOnly.keys, unorderedEquals(e2eeKinds));
    await expectLater(migration.run(e2eeKinds), throwsFormatException);
    final server = _Server();
    for (final kind in e2eeKinds) {
      final id = uuid.v4();
      server.records[id] = {
        'id': id,
        'kind': kind,
        'account_id': _account,
        'payload': {'title': 'Obsolete cloud row'},
        'revision': 1,
        'operation_id': uuid.v4(),
        'updated_at': DateTime.utc(2026).toIso8601String(),
        'cursor': ++server.cursor,
      };
    }
    await ledger.sync(push: server.push, pull: server.pull);
    expect(ledger.rows.length, e2eeKinds.length);
    final summary = restoreSummary(world, ledger, local: local);
    expect(summary.cloudByKind, isEmpty);
    expect(summary.localOnly.keys, unorderedEquals(e2eeKinds));
    expect(world.entry(local.first.id), isNotNull);
  }, skip: e2eeSyncEnabled);

  test(
    'runs with consent, resumes, never publishes twice and reconciles',
    () async {
      final seeded = await seed();
      final server = _Server();
      var ledger = _ledger(world);
      var migration = GuestMigration(
        world: world,
        plans: ledger,
        status: server.status,
      );
      expect(await migration.offer(), MigrationOffer.migrate);

      // Consent to goals only, then stop after the first entry.
      var calls = 0;
      var point = await migration.run(
        {'goal'},
        checkpointEvery: 1,
        canContinue: () => calls++ < 1,
      );
      expect(point.stagedAll, isFalse);
      expect(point.staged, hasLength(1));

      // Restart the app: the checkpoint and the ledger survive, encrypted.
      ledger.close();
      world.dispose();
      await world.vault.db.close();
      world = await _open(dir, key);
      ledger = _ledger(world);
      await ledger.load();
      migration = GuestMigration(
        world: world,
        plans: ledger,
        status: server.status,
      );
      final stored = await world.vault.db.query('settings');
      expect(stored.toString(), isNot(contains('Visit Hoi An')));
      expect((await migration.checkpoint())!.kinds, {'goal'});

      point = await migration.run({'goal'});
      expect(point.stagedAll, isTrue);
      expect(point.staged.toSet(), {seeded['goal']!.id, seeded['goal2']!.id});
      expect(ledger.row(seeded['secret']!.id), isNull);
      expect(ledger.row(seeded['partner']!.id), isNull);
      expect(ledger.row(seeded['event']!.id), isNull);

      // Re-running stages nothing new.
      final again = await migration.run({'goal'});
      expect(again.staged, point.staged);
      for (final id in point.staged) {
        expect(ledger.row(id)!.queue, hasLength(1));
      }

      // Before sync the reconciliation reports pending entries.
      var result = await migration.reconcile();
      expect(result.pending, 2);
      expect(result.complete, isFalse);

      await ledger.sync(push: server.push, pull: server.pull);
      result = await migration.reconcile();
      expect(result.synced, 2);
      expect(result.confirmed, 2);
      expect(result.localKept, 2);
      expect(result.complete, isTrue);
      expect((await migration.checkpoint())!.finished, isTrue);
      expect(server.creates, 2);

      // A second run after sync still publishes nothing twice.
      await migration.run({'goal'});
      await ledger.sync(push: server.push, pull: server.pull);
      expect(server.creates, 2);

      // Local data is kept intact, including the private entry.
      final local = {for (final e in await world.vault.readAll()) e.id: e};
      expect(local[seeded['goal']!.id]!.title, 'Visit Hoi An');
      expect(local[seeded['secret']!.id]!.isPrivate, isTrue);
      expect(local[seeded['journal']!.id], isNotNull);
      expect(await migration.offer(), MigrationOffer.none);
    },
  );

  test('respects the cloud allowance and reports a server mismatch', () async {
    await seed();
    final server = _Server();
    final ledger = _ledger(world);
    final migration = GuestMigration(
      world: world,
      plans: ledger,
      status: (ids) async => {'confirmed': 0},
    );
    final point = await migration.run({'goal', 'event'}, allowance: 2);
    expect(point.staged, hasLength(2));
    expect(point.overAllowance, 1);
    await ledger.sync(push: server.push, pull: server.pull);
    final result = await migration.reconcile();
    expect(result.synced, 2);
    expect(result.confirmed, 0);
    expect(result.complete, isFalse);
    expect(
      result.discrepancies,
      contains('The cloud count does not match this device yet.'),
    );
    expect(
      result.discrepancies,
      contains('The cloud space allowance was reached.'),
    );
    await expectLater(migration.run({'journal'}), throwsFormatException);
  });

  test('restore separates cloud records from local-only content', () async {
    final server = _Server();
    final source = _ledger(world);
    final original = await world.save('goal', {'title': 'Shared plan'});
    await source.stage(original, original.data, deleted: false);
    await source.sync(push: server.push, pull: server.pull);
    source.close();

    final otherDir = await Directory.systemTemp.createTemp('miyori-restore');
    final device = await _open(otherDir, SecretKey(newKey()));
    addTearDown(() async {
      device.dispose();
      await device.vault.db.close();
      await otherDir.delete(recursive: true);
    });
    await device.save('journal', {'title': 'Local diary', 'body': 'Here'});
    await device.save('goal', {'title': 'Private wish'}, personal: true);
    final ledger = _ledger(device);
    await ledger.sync(push: server.push, pull: server.pull);
    device.showCloudPlans(ledger);
    expect(device.list('goal').map((e) => e.title), contains('Shared plan'));
    final summary = restoreSummary(
      device,
      ledger,
      local: await device.vault.readAll(),
    );
    expect(summary.cloudByKind, {'goal': 1});
    expect(summary.localOnly, {'journal': 1});
    expect(summary.privateCount, 1);
    final migration = GuestMigration(world: device, plans: ledger);
    expect(await migration.offer(), MigrationOffer.restore);
    await migration.dismiss();
    expect(await migration.offer(), MigrationOffer.none);
  });
}
