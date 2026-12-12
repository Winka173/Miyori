import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miyori/core/cloud_sealed.dart';
import 'package:miyori/core/domain.dart';
import 'package:miyori/core/e2ee.dart';
import 'package:miyori/core/letters_capsules.dart';
import 'package:miyori/core/model.dart';
import 'package:miyori/core/storage.dart';
import 'package:miyori/ui/e2ee_settings.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const room = '44444444-4444-4444-8444-444444444444';
const ana = '55555555-5555-4555-8555-555555555555';
const binh = '66666666-6666-4666-8666-666666666666';

/// A small in-memory stand-in for the migration 0028 RPCs. It mirrors the
/// server rules the client relies on: active-device envelope access, the
/// release gate, author-only writes and envelope top-up rules. The SQL
/// itself is tested in tool/v3_sql/100_e2ee.mjs.
class FakeServer {
  DateTime now = DateTime.utc(2026, 12, 11, 9);
  final identities = <String, Json>{};
  final devices = <String, Json>{};
  final enrollments = <String, Json>{};
  final recovery = <String, Json>{};
  final records = <String, Json>{};
  final envelopes = <String, Map<String, Json>>{};
  final objects = <String, Uint8List>{};
  final files = <String, Json>{};
  final jobs = <String, String>{};
  int head = 0;

  bool _gate(Json r) {
    if (r['kind'] == 'contribution') {
      final parent = records[r['parent_id']];
      return parent != null &&
          parent['deleted'] != true &&
          (parent['release_at'] == null ||
              !DateTime.parse(parent['release_at'] as String).isAfter(now));
    }
    return r['release_at'] == null ||
        !DateTime.parse(r['release_at'] as String).isAfter(now);
  }

  void _ownDevice(String actor, Object? id, {bool recovery = true}) {
    final d = devices[id];
    if (d == null ||
        d['account'] != actor ||
        d['status'] != 'active' ||
        (!recovery && d['role'] != 'device')) {
      throw StateError('42501');
    }
  }

  Object? _parentRelease(Json r) {
    final parent = records[r['parent_id']];
    return parent == null ? null : parent['release_at'];
  }

  Json _view(Json r, String? device, String actor) {
    final released = _gate(r) && r['deleted'] != true;
    final own = envelopes[r['id']] ?? {};
    return {
      'id': r['id'],
      'kind': r['kind'],
      'account_id': r['account_id'],
      'parent_id': r['parent_id'],
      'revision': r['revision'],
      'cursor': r['cursor'],
      'operation_id': r['operation_id'],
      'release_at': r['kind'] == 'contribution'
          ? _parentRelease(r)
          : r['release_at'],
      'deleted': r['deleted'],
      'updated_at': r['updated_at'],
      'released': released,
      if (released) ...{
        'body': r['body'],
        if (own[device] case final envelope?) ...{
          'envelope': envelope['data'],
          'sender_device': envelope['sender'],
        },
      },
      if (r['account_id'] == actor && r['deleted'] != true)
        'recipients': own.keys.toList()..sort(),
    };
  }

  Future<dynamic> call(String actor, String name, Json p) async {
    switch (name) {
      case 'e2ee_directory':
        final people = p['room'] == null ? [actor] : [ana, binh];
        if (!people.contains(actor)) throw StateError('42501');
        return {
          'now': now.toIso8601String(),
          'accounts': [
            for (final person in people)
              {
                'account': person,
                'mine': person == actor,
                'identity': identities[person],
                'devices': [
                  for (final d in devices.values)
                    if (d['account'] == person &&
                        (d['status'] == 'active' ||
                            person == actor && d['status'] != 'revoked'))
                      {...d},
                ],
              },
          ],
        };
      case 'e2ee_device_register':
        final existing = devices[p['device']];
        if (existing != null) {
          if (existing['account'] != actor) throw StateError('23505');
          return {'status': existing['status']};
        }
        devices[p['device'] as String] = {
          'id': p['device'],
          'account': actor,
          'role': p['device_role'],
          'enc_public': p['enc_public'],
          'label': p['label'],
          'status': 'pending',
          'certificate': null,
          'generation': null,
        };
        return {'status': 'pending'};
      case 'e2ee_identity_set':
        final known = identities[actor];
        final next = p['next_generation'] as int;
        if (next != ((known?['generation'] as int?) ?? 0) + 1) {
          return {'status': 'stale'};
        }
        final listed = <String>{};
        for (final c in p['certificates'] as List) {
          final d = devices[(c as Map)['device']]!;
          listed.add(d['id'] as String);
          d
            ..['status'] = 'active'
            ..['certificate'] = c['certificate']
            ..['generation'] = next;
        }
        identities[actor] = {
          'sign_public': p['sign_public'],
          'generation': next,
        };
        for (final d in devices.values) {
          if (d['account'] == actor &&
              d['status'] == 'active' &&
              !listed.contains(d['id'])) {
            d['status'] = 'revoked';
            for (final e in envelopes.values) {
              e.remove(d['id']);
            }
          }
        }
        return {'status': 'applied', 'generation': next};
      case 'e2ee_device_certify':
        final d = devices[p['device']]!;
        if (d['account'] != actor ||
            p['identity_generation'] != identities[actor]!['generation']) {
          throw StateError('22023');
        }
        d
          ..['status'] = 'active'
          ..['certificate'] = p['certificate']
          ..['generation'] = p['identity_generation'];
        return true;
      case 'e2ee_device_revoke':
        final d = devices[p['device']]!;
        if (d['account'] != actor) return false;
        d['status'] = 'revoked';
        for (final e in envelopes.values) {
          e.remove(d['id']);
        }
        return true;
      case 'e2ee_enroll':
        _ownDevice(actor, p['sender'], recovery: false);
        enrollments[p['device'] as String] = {
          'sender': p['sender'],
          'payload': p['payload'],
        };
        return true;
      case 'e2ee_enrollment':
        final e = enrollments[p['device']];
        if (e == null || devices[p['device']]!['account'] != actor) return null;
        final sender = devices[e['sender']]!;
        return {
          ...e,
          'sender_public': sender['enc_public'],
          'sender_certificate': sender['certificate'],
        };
      case 'e2ee_enrollment_clear':
        return enrollments.remove(p['device']) != null;
      case 'e2ee_recovery_set':
        _ownDevice(actor, p['device']);
        recovery[actor] = {...p};
        return true;
      case 'e2ee_recovery_get':
        final r = recovery[actor];
        if (r == null) return null;
        return {
          ...r,
          'enc_public': devices[r['device']]!['enc_public'],
          'generation': identities[actor]!['generation'],
        };
      case 'sealed_file_prepare':
        files[p['file'] as String] = {'status': 'reserved', 'actor': actor};
        return {'status': 'reserved', 'path': '$room/${p['file']}.bin'};
      case 'sealed_file_finish':
        final ok = objects.containsKey('$room/${p['file']}.bin');
        if (ok) files[p['file']]!['status'] = 'ready';
        return {'status': ok ? 'ready' : 'missing'};
      case 'sealed_push':
        _ownDevice(actor, p['sender'], recovery: false);
        final id = p['record'] as String;
        final old = records[id];
        if (old != null && old['account_id'] != actor) {
          throw StateError('42501');
        }
        if (old != null && old['operation_id'] == p['operation']) {
          return {'status': 'duplicate', 'revision': old['revision']};
        }
        if ((old?['revision'] ?? 0) != p['base']) {
          return {
            'status': 'conflict',
            'record': old == null ? null : _view(old, null, actor),
          };
        }
        final removed = p['removed'] == true;
        final row = records[id] = {
          'id': id,
          'kind': p['record_kind'],
          'account_id': actor,
          'parent_id': p['parent'],
          'revision': (p['base'] as int) + 1,
          'cursor': ++head,
          'operation_id': p['operation'],
          'release_at': removed ? null : p['release_time'],
          'deleted': removed,
          'updated_at': now.toIso8601String(),
          'sender_device': p['sender'],
          'body': p['body'],
        };
        envelopes[id] = {
          for (final e in p['envelopes'] as List)
            (e as Map)['device'] as String: {
              'data': e['data'],
              'sender': p['sender'],
            },
        };
        final release = p['release_time'] as String?;
        if (!removed &&
            release != null &&
            DateTime.parse(release).isAfter(now)) {
          jobs[id] = 'pending';
        } else if (jobs.containsKey(id)) {
          jobs[id] = 'cancelled';
        }
        return {
          'status': 'applied',
          'revision': row['revision'],
          'record': _view(row, null, actor),
        };
      case 'sealed_pull':
        _ownDevice(actor, p['device']);
        final after = p['after_cursor'] as int;
        final page =
            records.values.where((r) => (r['cursor'] as int) > after).toList()
              ..sort((a, b) => (a['cursor'] as int) - (b['cursor'] as int));
        final last = page.isEmpty ? after : page.last['cursor'] as int;
        return {
          'records': [
            for (final r in page) _view(r, p['device'] as String, actor),
          ],
          'cursor': last,
          'hasMore': false,
          'now': now.toIso8601String(),
        };
      case 'sealed_open':
        _ownDevice(actor, p['device']);
        return {
          'now': now.toIso8601String(),
          'records': [
            for (final id in p['records'] as List)
              if (records[id] case final r?)
                _view(r, p['device'] as String, actor),
          ],
        };
      case 'sealed_rewrap':
        _ownDevice(actor, p['sender'], recovery: false);
        var added = 0;
        for (final e in p['envelopes'] as List) {
          final r = records[(e as Map)['record']]!;
          final d = devices[e['device']]!;
          if (r['revision'] != e['revision'] || d['status'] != 'active') {
            continue;
          }
          if (r['account_id'] != actor &&
              !(d['account'] == actor && _gate(r))) {
            continue;
          }
          final set = envelopes[r['id']]!;
          if (set.containsKey(d['id'])) continue;
          set[d['id'] as String] = {'data': e['data'], 'sender': p['sender']};
          added++;
        }
        return added;
    }
    throw UnimplementedError(name);
  }
}

Future<World> makeWorld(Directory root, String name) async {
  final vault = await Vault.open(
    databaseFactoryFfi,
    '${root.path}/$name',
    SecretKey(List.generate(32, (i) => i + name.length)),
  );
  final world = World(vault);
  await world.initialize(tick: false);
  addTearDown(() async {
    world.dispose();
    await vault.db.close();
  });
  return world;
}

class Phone {
  Phone(this.world, this.server, this.account, this.store, Directory scratch)
    : sealed = CloudSealed(
        world: world,
        request: (name, params) => server.call(account, name, params),
        upload: (path, file) async =>
            server.objects[path] = await file.readAsBytes(),
        download: (path) async => server.objects[path]!,
        wake: (_) {},
        keys: store,
        cost: RecoveryCost.testOnly,
        temporary: scratch,
        enabled: true,
      ) {
    sealed.scope(account, room);
  }
  final World world;
  final FakeServer server;
  final String account;
  final MemoryKeyStore store;
  final CloudSealed sealed;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  late Directory root;
  late FakeServer server;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('sealed');
    server = FakeServer();
  });
  tearDown(() => root.delete(recursive: true));

  Future<Phone> phone(String name, String account) async => Phone(
    await makeWorld(root, name),
    server,
    account,
    MemoryKeyStore(),
    await Directory('${root.path}/$name-tmp').create(recursive: true),
  );

  test(
    'the default build never starts encrypted sync, even with an outbox',
    () async {
      final a = await phone('a', ana);
      await a.sealed.enable();
      final entry = await a.world.save('journal', {
        'title': 'A local entry',
        'body': 'Kept on this device',
      });
      await a.sealed.publish(entry);
      expect(a.sealed.pending.single.id, entry.id);
      a.sealed.dispose();

      final owner = Object();
      final calls = <String>[];
      final disabled = CloudSealed(
        owner: owner,
        world: a.world,
        keys: a.store,
        request: (name, _) async => calls.add(name),
        upload: (_, _) async => calls.add('upload'),
        download: (_) async {
          calls.add('download');
          return Uint8List(0);
        },
        wake: (_) => calls.add('wake'),
      );
      addTearDown(disabled.dispose);
      disabled.scope(ana, room);
      await disabled.refresh();
      await expectLater(disabled.enable(), throwsFormatException);
      await expectLater(disabled.restore('secret'), throwsFormatException);
      await expectLater(disabled.approve(uuid.v4()), throwsFormatException);
      await expectLater(disabled.publish(entry), throwsFormatException);
      await a.world.save('journal', {'title': 'Edited locally'}, id: entry.id);
      expect(
        entryWithSealed(a.world, CloudSealed.of(owner), entry.id)!.title,
        'Edited locally',
      );
      expect(CloudSealed.of(owner), isNull);
      expect(disabled.pending, isEmpty);
      expect(calls, isEmpty);
    },
    skip: e2eeSyncEnabled,
  );

  testWidgets('the default build hides encrypted sync and device setup', (
    tester,
  ) async {
    final a = (await tester.runAsync(() => phone('a', ana)))!;
    addTearDown(a.sealed.dispose);
    final entry = (await tester.runAsync(
      () => a.world.save('journal', {'title': 'Local journal'}),
    ))!;
    a.sealed.state = SealedState.ready;
    await tester.pumpWidget(
      MaterialApp(
        home: Column(
          children: [
            SealedSyncButton(a.sealed, entry),
            E2eeSettings(a.sealed),
            Text(entry.title),
          ],
        ),
      ),
    );
    expect(find.text('Local journal'), findsOneWidget);
    expect(find.byType(OutlinedButton), findsNothing);
    expect(find.text('Encrypted space'), findsNothing);
    expect(find.text('End-to-end encryption'), findsNothing);
  }, skip: e2eeSyncEnabled);

  test('a scheduled letter reaches the partner only after release', () async {
    final a = await phone('a', ana);
    final b = await phone('b', binh);
    await a.world.localSpace('Ana', 'Bình', DateTime(2024));
    await b.world.localSpace('Bình', 'Ana', DateTime(2024));
    expect(a.sealed.state, SealedState.unavailable);
    await a.sealed.enable(label: 'Ana phone');
    await b.sealed.enable(label: 'Bình phone');
    expect(a.sealed.state, SealedState.ready);
    expect(b.sealed.state, SealedState.ready);
    await a.sealed.refresh();
    expect(await a.sealed.safetyNumber(), isNotNull);
    expect(await a.sealed.safetyNumber(), await b.sealed.safetyNumber());

    final photo = File('${root.path}/photo.jpg');
    await photo.writeAsBytes(List.generate(3000, (i) => i % 200));
    final media = await a.world.vault.importFile(photo.path);
    final release = server.now.add(const Duration(days: 2));
    final letter = await a.world.save(
      'letter',
      stampCreated({
        'title': 'For our anniversary',
        'body': 'Secret words',
        'media': [media],
      }),
      releaseAt: release,
    );
    await a.sealed.publish(letter);
    await a.sealed.refresh();
    expect(a.sealed.syncOf(letter.id), SealedSync.synced);
    expect(server.jobs[letter.id], 'pending');
    // Nothing readable reaches the server.
    final stored = jsonEncode(server.records[letter.id]);
    expect(stored.contains('Secret'), isFalse);
    expect(
      server.objects.values.single.length,
      greaterThan(await photo.length()),
    );

    await b.sealed.refresh();
    var seen = b.sealed.list('letter').single;
    expect(seen.data['sealed'], isTrue);
    expect(seen.title, isEmpty);
    expect(
      isSealed(seen, DateTime.now().add(const Duration(days: 999))),
      isTrue,
    );

    server.now = release.add(const Duration(minutes: 1));
    await b.sealed.refresh();
    seen = b.sealed.entry(letter.id)!;
    expect(seen.title, 'For our anniversary');
    expect(seen.body, 'Secret words');
    expect(seen.owner, ana);
    expect(
      await b.world.vault.file(media).readAsBytes(),
      await photo.readAsBytes(),
    );

    // Edits on the author's device follow; deletion removes the copy.
    await a.world.save(
      'letter',
      {'body': 'Edited words'},
      id: letter.id,
      merge: true,
    );
    await Future<void>.delayed(Duration.zero);
    await a.sealed.idle;
    await a.sealed.refresh();
    await b.sealed.refresh();
    expect(b.sealed.entry(letter.id)!.body, 'Edited words');
    await a.world.save('letter', letter.data, id: letter.id, deleted: true);
    await Future<void>.delayed(Duration.zero);
    await a.sealed.idle;
    await a.sealed.refresh();
    await b.sealed.refresh();
    expect(b.sealed.entry(letter.id), isNull);
    expect(await b.world.vault.file(media).exists(), isFalse);
  });

  test(
    'tampered ciphertext is shown as unreadable, never as content',
    () async {
      final a = await phone('a', ana);
      final b = await phone('b', binh);
      await a.world.localSpace('Ana', 'Bình', DateTime(2024));
      await a.sealed.enable();
      await b.sealed.enable();
      final entry = await a.world.save('journal', {
        'title': 'Our day',
        'body': 'Picnic',
        'entryType': 'diary',
        'date': '2026-12-10',
        'createdAt': '2026-12-10T10:00:00Z',
      });
      await a.sealed.publish(entry);
      await a.sealed.refresh();
      final body = base64Decode(server.records[entry.id]!['body'] as String);
      body[30] ^= 1;
      server.records[entry.id]!['body'] = base64Encode(body);
      await b.sealed.refresh();
      final seen = b.sealed.entry(entry.id)!;
      expect(seen.data[sealedPlaceholderKey], 'unreadable');
      expect(seen.body, isEmpty);
    },
  );

  test(
    'a new device is approved, a lost device restores with the secret',
    () async {
      final a = await phone('a', ana);
      final b = await phone('b', binh);
      await a.world.localSpace('Ana', 'Bình', DateTime(2024));
      await a.sealed.enable();
      await b.sealed.enable();
      final secret = await a.sealed.createRecoverySecret();
      final entry = await a.world.save('journal', {
        'title': 'Shared',
        'body': 'Hello from Ana',
        'entryType': 'diary',
        'date': '2026-12-10',
        'createdAt': '2026-12-10T10:00:00Z',
      });
      await a.sealed.publish(entry);
      await a.sealed.refresh();
      // Envelopes: Ana's phone, Ana's recovery key and Bình's phone.
      expect(server.envelopes[entry.id]!.length, 3);

      // Second device: pending until approved from the first one.
      final tablet = await phone('tablet', ana);
      await tablet.sealed.enable();
      expect(tablet.sealed.state, SealedState.awaitingApproval);
      await a.sealed.refresh();
      final pending = a.sealed.me!.devices.where((d) => d.pending).single;
      expect(pending.id, tablet.sealed.deviceId);
      expect(
        await E2ee.deviceCode(pending.encPublic),
        await E2ee.deviceCode(tablet.sealed.devicePublic!),
      );
      await a.sealed.approve(pending.id);
      await tablet.sealed.refresh();
      expect(tablet.sealed.state, SealedState.ready);
      // Written on another device of the same account, so shown as mine.
      expect(tablet.sealed.entry(entry.id)!.owner, tablet.world.me);
      expect(tablet.sealed.rows.single.data!['body'], 'Hello from Ana');

      // A replacement phone with only the recovery secret.
      final lost = await phone('replacement', ana);
      await lost.sealed.enable();
      expect(lost.sealed.state, SealedState.awaitingApproval);
      await expectLater(
        lost.sealed.restore(E2ee.newRecoverySecret()),
        throwsA(isA<E2eeFailure>()),
      );
      await lost.sealed.restore(secret);
      expect(lost.sealed.state, SealedState.ready);
      expect(lost.sealed.problem, isNull);
      expect(lost.sealed.rows.single.problem, isNull);
      expect(lost.sealed.rows.single.data!['body'], 'Hello from Ana');

      // Revocation stops future access for the tablet.
      await a.sealed.revoke(tablet.sealed.deviceId!);
      final later = await a.world.save('journal', {
        'title': 'After',
        'body': 'Not for the tablet',
        'entryType': 'diary',
        'date': '2026-12-11',
        'createdAt': '2026-12-11T10:00:00Z',
      });
      await a.sealed.publish(later);
      await a.sealed.refresh();
      expect(
        server.envelopes[later.id]!.containsKey(tablet.sealed.deviceId),
        isFalse,
      );
      await expectLater(
        server.call(ana, 'sealed_pull', {
          'device': tablet.sealed.deviceId,
          'after_cursor': 0,
        }),
        throwsA(anything),
      );
    },
  );

  test('a partner key change is flagged and holds partner envelopes', () async {
    final a = await phone('a', ana);
    final b = await phone('b', binh);
    await a.world.localSpace('Ana', 'Bình', DateTime(2024));
    await a.sealed.enable();
    await b.sealed.enable();
    await a.sealed.refresh();
    expect(a.sealed.partnerKeyChanged, isFalse);
    await b.sealed.rotateKeys();
    await a.sealed.refresh();
    expect(a.sealed.partnerKeyChanged, isTrue);
    final entry = await a.world.save('journal', {
      'title': 'Held',
      'body': 'Waiting for trust',
      'entryType': 'diary',
      'date': '2026-12-10',
      'createdAt': '2026-12-10T10:00:00Z',
    });
    await a.sealed.publish(entry);
    await a.sealed.refresh();
    final bDevice = b.sealed.deviceId!;
    expect(server.envelopes[entry.id]!.containsKey(bDevice), isFalse);
    await a.sealed.trustPartner();
    expect(a.sealed.partnerKeyChanged, isFalse);
    expect(server.envelopes[entry.id]!.containsKey(bDevice), isTrue);
    await b.sealed.refresh();
    expect(b.sealed.entry(entry.id)!.body, 'Waiting for trust');
  });

  test('guests and unpaired accounts see no change', () async {
    final a = await phone('a', ana);
    a.sealed.scope(null, null);
    await a.sealed.refresh();
    expect(a.sealed.list('letter'), isEmpty);
    expect(withSealed(a.world, null, 'letter'), isEmpty);
    expect(
      () => a.sealed.publish(
        Entry(
          id: uuid.v4(),
          kind: 'letter',
          owner: a.world.me,
          data: const {},
          updated: DateTime.now(),
          operation: uuid.v4(),
        ),
      ),
      throwsFormatException,
    );
  });
}
