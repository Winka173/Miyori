import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:miyori/core/cloud_plans.dart';
import 'package:miyori/core/cloud_sky.dart';
import 'package:miyori/core/domain.dart';
import 'package:miyori/core/galaxy.dart';
import 'package:miyori/core/model.dart';
import 'package:miyori/core/storage.dart';
import 'package:miyori/core/tree_growth.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _a = '10000000-0000-4000-8000-0000000000a1';
const _b = '10000000-0000-4000-8000-0000000000b2';
const _couple = '10000000-0000-4000-8000-0000000000c3';
const _memory = '30000000-0000-4000-8000-000000000001';
const _other = '30000000-0000-4000-8000-000000000002';

/// In-memory stand-in for miyori_v3_push_plan / pull_plans: revision check,
/// one moment per member and source, append-only moments, no sky tombstones.
class _Server {
  final records = <String, Json>{};
  var cursor = 0;

  Json push(String actor, String id, int base, String kind, Json data) {
    if (cloudPlanPayload(kind, data) == null) return {'status': 'rejected'};
    final old = records[id];
    if ((old?['revision'] as int? ?? 0) != base ||
        old != null && old['kind'] != kind) {
      return {'status': 'conflict', 'record': old};
    }
    if (kind == skyMomentKind &&
        (old != null ||
            id != skyRecordId(_couple, kind, '$actor:${data['source']}') ||
            records[data['source']]?['kind'] != data['kind'])) {
      return {'status': 'rejected'};
    }
    final record = {
      'id': id,
      'kind': kind,
      'account_id': old?['account_id'] ?? actor,
      'operation_id': uuid.v4(),
      'revision': base + 1,
      'cursor': ++cursor,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
      'deleted': false,
      'payload': data,
    };
    records[id] = record;
    return {'status': 'applied', 'revision': base + 1, 'record': record};
  }

  Json pull(int after) {
    final rows =
        records.values.where((r) => (r['cursor'] as int) > after).toList()
          ..sort((x, y) => (x['cursor'] as int).compareTo(y['cursor'] as int));
    return {
      'records': rows,
      'cursor': rows.isEmpty ? after : rows.last['cursor'],
      'hasMore': false,
    };
  }
}

class _Device {
  _Device(this.world, this.plans, this.account, this.server);
  final World world;
  final CloudPlans plans;
  final String account;
  final _Server server;

  Future<void> pull() => plans.sync(
    push: (_) => throw StateError('nothing is queued'),
    pull: (cursor) async => server.pull(cursor),
  );

  /// Reconcile, upload and pull until nothing is left to send.
  Future<void> sync() async {
    await pull();
    for (var pass = 0; pass < 6; pass++) {
      final sent = await reconcileSky(
        world,
        plans,
        upload: (id, kind, data) async {
          final base = plans.row(id)?.entry.revision ?? 0;
          return server.push(account, id, base, kind, data)['status'] ==
              'applied';
        },
      );
      await pull();
      if (sent == 0) return;
    }
    fail('The sky did not settle.');
  }

  Json? get galaxy => galaxyOf(world)?.data;
  Set<String> get ledger => {
    for (final mark in readGrowth(world.preferences['treeGrowth'])) mark.source,
  };
}

Future<_Device> _device(String account, _Server server, DateTime start) async {
  final dir = await Directory.systemTemp.createTemp('miyori-sky');
  final vault = await Vault.open(
    databaseFactoryFfi,
    dir.path,
    SecretKey(newKey()),
  );
  final world = World(vault);
  await world.initialize(tick: false);
  await world.localSpace('Me', 'You', start);
  final plans = CloudPlans(
    vault: vault,
    account: account,
    couple: _couple,
    localOwner: world.me,
    onChanged: () {},
  );
  await plans.load();
  world.showCloudPlans(plans);
  addTearDown(() async {
    plans.close();
    world.dispose();
    await vault.db.close();
    await dir.delete(recursive: true);
  });
  return _Device(world, plans, account, server);
}

Future<void> _approveAll(World world) =>
    acceptMoments(world, pendingMoments(world, DateTime.now()));

Future<void> _star(World world, String key, Json changes) =>
    saveGalaxy(world, withStarPrefs(galaxyOf(world)?.data, key, changes));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  group('validators', () {
    test('moments are bounded and carry no score', () {
      final moment = skyMomentPayload(
        source: _memory,
        kind: 'memory',
        day: '2026-02-14',
        grow: true,
      );
      expect(validSkyMoment(moment), isTrue);
      expect(
        validSkyMoment(
          skyMomentPayload(
            source: 'anniversary/2025',
            kind: 'anniversary',
            day: '2025-06-01',
            grow: true,
          ),
        ),
        isTrue,
      );
      for (final bad in <Json>[
        {...moment, 'points': 3},
        {...moment, 'kind': 'streak'},
        {...moment, 'kind': 'capsule'},
        {...moment, 'day': '2026-02-30'},
        {...moment, 'source': 'anniversary/2025'},
        {...moment, 'grow': 'yes'},
      ]) {
        expect(validSkyMoment(bad), isFalse, reason: '$bad');
      }
    });

    test('stars and the galaxy accept only known choices', () {
      final star = {
        'title': skyStarTitle,
        'key': _memory,
        'color': 'Pink',
        'style': 'Moon',
        'pinned': true,
        'note': 'Our trip',
        'date': '2026-02-14',
        'name': 'Da Lat',
      };
      expect(validSkyStar(star), isTrue);
      expect(validSkyStar({...star, 'key': 'anniversary-2025'}), isTrue);
      expect(validSkyStar({...star, 'pinned': false}), isFalse);
      expect(validSkyStar({...star, 'color': 'Ultraviolet'}), isFalse);
      expect(validSkyStar({...star, 'note': 'x' * 2001}), isFalse);
      expect(validSkyStar({...star, 'key': 'anniversary/2025'}), isFalse);
      final edge = skyEdge([_memory, _other]);
      final galaxy = {
        'title': galaxyCloudTitle,
        'sky': 'Aurora',
        'color': 'Gold',
        'edges': [edge],
        'constellations': {
          _memory: {'name': 'Summer'},
        },
      };
      expect(validGalaxyCloud(galaxy), isTrue);
      expect(validGalaxyCloud({...galaxy, 'accepted': []}), isFalse);
      expect(
        validGalaxyCloud({
          ...galaxy,
          'edges': ['$_other/$_memory'],
        }),
        isFalse,
      );
      expect(
        validGalaxyCloud({
          ...galaxy,
          'edges': [edge, edge],
        }),
        isFalse,
      );
      // Device-only keys and broken links never reach the cloud payload.
      expect(
        galaxyCloudPayload({
          'sky': 'Aurora',
          'accepted': [_memory],
          'stars': {
            _memory: {'color': 'Pink'},
          },
          'edges': ['$_other/$_memory', 'broken'],
        }),
        {
          'title': galaxyCloudTitle,
          'sky': 'Aurora',
          'edges': [edge],
        },
      );
    });
  });

  test('record ids match the server rule (uuid v5 of couple, kind, key)', () {
    // Same value as miyori_cloud.uuid5 in migration 0032 (checked in
    // tool/v3_sql/500_avatar_sky.mjs with node:crypto).
    expect(
      skyRecordId(_couple, skyStarKind, startStarKey),
      '7284af98-da78-5e3e-97ed-e78f6f06db20',
    );
  });

  group('merge', () {
    test('three-way: one-sided edits win, removals stick', () {
      final base = {
        'title': 'x',
        'sky': 'Twilight',
        'edges': ['a', 'b'],
        'constellations': {
          'a': {'name': 'One'},
        },
      };
      final mine = {
        ...base,
        'sky': 'Aurora',
        'edges': ['a'],
      };
      final theirs = {
        ...base,
        'edges': ['a', 'b', 'c'],
        'constellations': {
          'a': {'name': 'One'},
          'c': {'name': 'Three'},
        },
      };
      final merged = mergeSky(base, mine, theirs);
      expect(merged['sky'], 'Aurora');
      expect((merged['edges'] as List).toSet(), {'a', 'c'});
      expect((merged['constellations'] as Map).keys.toSet(), {'a', 'c'});
      // Both changed the same field: this device's later write wins.
      expect(
        mergeSky({'note': 'a'}, {'note': 'mine'}, {'note': 'theirs'})['note'],
        'mine',
      );
      // First join: the shared copy wins, links are united.
      final joined = mergeSky(
        null,
        {
          'sky': 'Aurora',
          'edges': ['a'],
        },
        {
          'sky': 'Twilight',
          'edges': ['b'],
        },
      );
      expect(joined['sky'], 'Twilight');
      expect((joined['edges'] as List).toSet(), {'a', 'b'});
    });

    test('steps follow the last agreed copy', () {
      const empty = <String, dynamic>{};
      final a = {'x': 1}, b = {'x': 2}, c = {'x': 3};
      SkyStep step(Json local, Json? cloud, int? rev, (int, Json)? base) =>
          skyStep(
            local: local,
            cloud: cloud,
            cloudRevision: rev,
            base: base,
            localEmpty: local.isEmpty,
          );
      expect(step(a, null, null, null), SkyStep.push);
      expect(step(empty, null, null, null), SkyStep.none);
      expect(step(a, a, 1, null), SkyStep.mirror);
      expect(step(empty, a, 1, null), SkyStep.pull);
      expect(step(a, b, 1, null), SkyStep.merge);
      expect(step(b, a, 1, (1, a)), SkyStep.push);
      expect(step(a, b, 2, (1, a)), SkyStep.pull);
      expect(step(c, b, 2, (1, a)), SkyStep.merge);
    });
  });

  group('two devices', () {
    test('render the same sky and tree from shared approvals', () async {
      final server = _Server();
      final start = DateTime.now().subtract(const Duration(days: 40));
      final a = await _device(_a, server, start);
      final b = await _device(_b, server, start);

      // A approves a memory; B has never seen it.
      await a.world.save('memory', {
        'title': 'Lantern night',
        'date': dayKey(DateTime.now()),
      }, id: _memory);
      await _approveAll(a.world);
      expect(a.ledger, {_memory});

      // Nothing leaves a device that has not chosen to share its sky.
      expect(await reconcileSky(a.world, a.plans), 0);
      await b.world.setting(skySyncKey, _couple);
      await b.sync();
      expect(server.records, isEmpty);

      await a.world.setting(skySyncKey, _couple);
      await a.sync();
      expect(a.ledger, {_memory});
      expect(server.records, isEmpty);

      final source = a.world.entry(_memory)!;
      expect(
        server.push(_a, source.id, 0, source.kind, source.data)['status'],
        'applied',
      );
      await a.sync();
      await b.sync();
      expect(b.ledger, a.ledger);
      expect(
        server.records.values.where((r) => r['kind'] == skyMomentKind),
        hasLength(1),
      );

      // Star choices travel both ways.
      await _star(a.world, _memory, {'color': 'Pink'});
      await a.sync();
      await b.sync();
      expect(starPrefs(b.galaxy, _memory).color, 'Pink');

      // Concurrent edits of one star merge field by field.
      await _star(a.world, _memory, {'style': 'Heart'});
      await _star(b.world, _memory, {'note': 'Our first lanterns'});
      await a.sync();
      await b.sync();
      await a.sync();
      for (final device in [a, b]) {
        final prefs = starPrefs(device.galaxy, _memory);
        expect(prefs.color, 'Pink');
        expect(prefs.style, 'Heart');
        expect(prefs.note, 'Our first lanterns');
      }

      // Constellation links: a removal on one side sticks while the other
      // side adds a link.
      final link = skyEdge([startStarKey, _memory]);
      await saveGalaxy(a.world, {
        ...?a.galaxy,
        'edges': [link],
        'constellations': {
          _memory: {'name': 'Lanterns', 'description': ''},
        },
      });
      await a.sync();
      await b.sync();
      expect(b.galaxy?['edges'], [link]);
      expect(
        ((b.galaxy?['constellations'] as Map)[_memory] as Map)['name'],
        'Lanterns',
      );
      final later = skyEdge([_memory, _other]);
      await saveGalaxy(a.world, {...?a.galaxy, 'edges': <String>[]});
      await saveGalaxy(b.world, {
        ...?b.galaxy,
        'edges': [link, later],
      });
      await a.sync();
      await b.sync();
      await a.sync();
      expect(a.galaxy?['edges'], [later]);
      expect(b.galaxy?['edges'], [later]);
      expect(
        galaxyCloudPayload(a.galaxy),
        galaxyCloudPayload(b.galaxy),
        reason: 'both phones draw the same sky',
      );

      // Unpairing hides the cloud but keeps every star and growth step.
      a.plans.close();
      a.world.showCloudPlans(null);
      expect(shareSky(a.world, a.plans), isFalse);
      expect(a.ledger, {_memory});
      expect(starPrefs(a.galaxy, _memory).style, 'Heart');
    });

    test('both partners approving one event make one star', () async {
      final server = _Server();
      final start = DateTime.now().subtract(const Duration(days: 40));
      final a = await _device(_a, server, start);
      final b = await _device(_b, server, start);
      for (final device in [a, b]) {
        await device.world.save('memory', {
          'title': 'Shared picnic',
          'date': dayKey(DateTime.now()),
        }, id: _other);
        await _approveAll(device.world);
        await device.world.setting(skySyncKey, _couple);
      }
      final source = a.world.entry(_other)!;
      expect(
        server.push(_a, source.id, 0, source.kind, source.data)['status'],
        'applied',
      );
      await a.sync();
      await b.sync();
      await a.sync();
      final moments = server.records.values
          .where((r) => r['kind'] == skyMomentKind)
          .toList();
      expect(moments, hasLength(1));
      expect(a.ledger, {_other});
      expect(b.ledger, {_other});
      // The first approval keeps its account; no moment is rewritten.
      expect(moments.single['account_id'], _a);
      expect(moments.single['revision'], 1);
    });
  });
}
