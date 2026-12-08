import 'dart:async';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:miyori/core/cloud_link.dart';
import 'package:miyori/core/cloud_plans.dart';
import 'package:miyori/core/backup.dart' show canTransfer;
import 'package:miyori/core/domain.dart';
import 'package:miyori/core/model.dart';
import 'package:miyori/core/shared_notes.dart';
import 'package:miyori/core/storage.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _account = '10000000-0000-4000-8000-000000000001';
const _partner = '10000000-0000-4000-8000-000000000002';
const _couple = '10000000-0000-4000-8000-000000000003';

void main() {
  sqfliteFfiInit();

  test('accepts only generated invite and PKCE callback routes', () {
    const code = '1234567890abcdef1234567890abcdef';
    final invitation = CloudLink.invitation(code).toString();
    expect(CloudLink.inviteCode(invitation), code);
    expect(CloudLink.inviteCode('$invitation?tracking=yes'), isNull);
    expect(CloudLink.inviteCode('miyori://auth/callback/$code'), isNull);
    expect(CloudLink.inviteCode('miyori://invite/v3/not-a-code'), isNull);
    expect(
      CloudLink.authCallback(
        CloudLink.auth.replace(queryParameters: {'code': 'pkce'}),
      ),
      isTrue,
    );
    expect(
      CloudLink.authCallback(CloudLink.auth.replace(query: 'code=a&code=b')),
      isFalse,
    );
    expect(
      CloudLink.authCallback(
        CloudLink.auth.replace(fragment: 'access_token=a'),
      ),
      isFalse,
    );
  });

  test('shared changes survive restart and acknowledged replay while guest data stays intact', () async {
    final dir = await Directory.systemTemp.createTemp('miyori-cloud');
    final key = SecretKey(newKey());
    var vault = await Vault.open(databaseFactoryFfi, dir.path, key);
    var world = World(vault);
    await world.initialize(tick: false);
    addTearDown(() async {
      world.dispose();
      await vault.db.close();
      await dir.delete(recursive: true);
    });
    final original = await world.save('goal', {'title': 'A weekend together'});
    var ledger = _ledger(world);
    await ledger.stage(original, original.data, deleted: false);
    world.showCloudPlans(ledger);
    await world.save(
      'goal',
      {'title': 'A weekend in Hue'},
      id: original.id,
      merge: true,
    );
    expect(world.list('goal').single.title, 'A weekend in Hue');
    expect((await vault.readAll()).single.title, 'A weekend together');
    final ciphertext = await vault.db.query('settings');
    expect(ciphertext.toString(), isNot(contains('A weekend in Hue')));

    final revisions = <String, int>{};
    final bases = <int>[];
    var lostReply = false;
    Future<Json> push(CloudPlanAction action) async {
      final op = action.entry.operation;
      if (revisions.containsKey(op)) {
        return {'status': 'duplicate', 'revision': revisions[op]};
      }
      bases.add(action.base);
      revisions[op] = action.base + 1;
      if (!lostReply) {
        lostReply = true;
        throw const SocketException('Connection lost after commit');
      }
      return {'status': 'applied', 'revision': action.base + 1};
    }

    await expectLater(
      ledger.sync(push: push, pull: _emptyPage),
      throwsA(isA<SocketException>()),
    );
    expect(ledger.pendingCount, 1);
    ledger.close();
    world.dispose();
    await vault.db.close();
    vault = await Vault.open(databaseFactoryFfi, dir.path, key);
    world = World(vault);
    await world.initialize(tick: false);
    ledger = _ledger(world);
    await ledger.load();
    final anotherAccount = _ledger(world, account: _partner);
    await anotherAccount.load();
    expect(anotherAccount.rows, isEmpty);
    final anotherCouple = _ledger(
      world,
      couple: '10000000-0000-4000-8000-000000000004',
    );
    await anotherCouple.load();
    expect(anotherCouple.rows, isEmpty);
    await ledger.sync(push: push, pull: _emptyPage);
    expect(bases, [0, 1]);
    expect(ledger.pendingCount, 0);
    world.showCloudPlans(ledger);
    expect(world.entry(original.id)?.title, 'A weekend in Hue');
    ledger.close();
    world.showCloudPlans(null);
    expect(world.entry(original.id)?.title, 'A weekend together');
  });

  test('conflict preserves both versions and choosing edits creates a new revision', () async {
    final dir = await Directory.systemTemp.createTemp('miyori-conflict');
    final vault = await Vault.open(
      databaseFactoryFfi,
      dir.path,
      SecretKey(newKey()),
    );
    final world = World(vault);
    await world.initialize(tick: false);
    addTearDown(() async {
      world.dispose();
      await vault.db.close();
      await dir.delete(recursive: true);
    });
    final source = await world.save('goal', {'title': 'The guest plan'});
    final ledger = _ledger(world);
    await ledger.stage(source, {'title': 'My edit'}, deleted: false);
    final operation = ledger.row(source.id)!.entry.operation;
    final remote = {
      'id': source.id,
      'kind': source.kind,
      'account_id': _partner,
      'payload': {'title': 'Partner edit'},
      'revision': 3,
      'operation_id': uuid.v4(),
      'updated_at': DateTime.utc(2026).toIso8601String(),
    };
    await ledger.sync(
      push: (_) async => {'status': 'conflict', 'record': remote},
      pull: (cursor) async => {
        'cursor': 3,
        'records': [remote],
        'hasMore': false,
      },
    );
    expect(ledger.row(source.id)?.entry.title, 'My edit');
    expect(ledger.row(source.id)?.conflict?.title, 'Partner edit');
    await ledger.keepLocal(source.id);
    final rebased = ledger.row(source.id)!.queue.single;
    expect(rebased.base, 3);
    expect(rebased.entry.operation, isNot(operation));
    expect(rebased.entry.title, 'My edit');
    final network = Completer<Json>();
    final sync = ledger.sync(push: (_) => network.future, pull: _emptyPage);
    world.showCloudPlans(ledger);
    await world.eraseLocal();
    network.complete({'status': 'applied', 'revision': 4});
    await sync;
    expect(world.entry(source.id), isNull);
    expect(await vault.settingsWithPrefix('v3-cloud/'), isEmpty);
  });

  test('private records, linked data and invalid dates cannot enter the cloud ledger', () {
    expect(
      cloudPlanPayload('journal', {'title': 'Private', 'date': '2026-12-08'}),
      isNull,
    );
    expect(
      cloudPlanPayload('goal', {
        'title': 'With photo',
        'media': ['a.jpeg'],
      }),
      isNull,
    );
    expect(
      cloudPlanPayload('event', {'title': 'Impossible', 'date': '2026-02-30'}),
      isNull,
    );
    expect(cloudPlanPayload('goal', {'title': 'No date yet', 'media': []}), {
      'title': 'No date yet',
    });
  });

  test('a private gift cannot be transferred and a photo cannot enter the cloud plan', () {
    final gift = Entry(
      id: _couple,
      kind: 'wishlist',
      owner: _account,
      data: const {'title': 'A book', 'link': 'https://example.com/book'},
      operation: '',
      updated: DateTime.utc(2026),
      scope: 'private',
    );
    expect(canTransfer(gift), isFalse);
    expect(cloudPlanPayload('wishlist', gift.data), gift.data);
    expect(
      cloudPlanPayload('wishlist', {
        ...gift.data,
        'media': ['secret.jpg'],
      }),
      isNull,
    );
    expect(
      cloudPlanPayload('wishlist', {
        ...gift.data,
        'link': 'https://name@example.com',
      }),
      isNull,
    );
    expect(
      cloudPlanPayload('wishlist', {
        ...gift.data,
        'link': 'javascript:alert(1)',
      }),
      isNull,
    );
  });

  test('the shared counter is scoped to the active ledger and preserves the local date', () async {
    final dir = await Directory.systemTemp.createTemp('miyori-counter');
    final vault = await Vault.open(
      databaseFactoryFfi,
      dir.path,
      SecretKey(newKey()),
    );
    final world = World(vault);
    addTearDown(() async {
      world.dispose();
      await vault.db.close();
      await dir.delete(recursive: true);
    });
    await world.initialize(tick: false);
    await world.localSpace('Ari', 'June', DateTime(2021, 12, 8));
    final ledger = _ledger(world);
    final record = Entry(
      id: _couple,
      kind: 'counter',
      owner: world.me,
      data: const {'title': 'Relationship start date', 'date': '2020-02-29'},
      operation: '',
      updated: DateTime.utc(2026),
    );
    await ledger.stage(record, record.data, deleted: false);
    world.showCloudPlans(ledger);
    expect(world.relationshipStart, '2020-02-29');
    expect(world.space?.date, '2021-12-08');
    await ledger.sync(
      push: (_) async => {'status': 'rejected'},
      pull: _emptyPage,
    );
    expect(world.relationshipStart, '2021-12-08');
    await ledger.discardRejected(_couple);
    expect(ledger.row(_couple), isNull);
    final restored = _ledger(world);
    await restored.load();
    expect(restored.row(_couple), isNull);
    world.showCloudPlans(null);
    expect(world.relationshipStart, '2021-12-08');
  });

  test(
    'checklist revisions preserve reordered task identities and completion',
    () {
      final first = NoteTask(id: _account, text: 'Choose a book', done: true);
      final second = NoteTask(id: _partner, text: 'Set a date');
      final tasks = editNoteTasks([
        first,
        second,
      ], 'Set a date\nChoose a new book\nBring snacks');
      expect(tasks.map((task) => task.id).take(2), [_partner, _account]);
      expect(tasks[1].done, isTrue);
      expect(tasks[2].done, isFalse);
      expect(
        cloudPlanPayload('notes', {
          'title': 'For Saturday',
          'tasks': tasks.map((item) => item.encode()).toList(),
        }),
        isNotNull,
      );
      expect(
        cloudPlanPayload('notes', {
          'title': 'For Saturday',
          'tasks': [first.encode(), first.encode()],
        }),
        isNull,
      );
    },
  );
}

CloudPlans _ledger(
  World world, {
  String account = _account,
  String couple = _couple,
}) => CloudPlans(
  vault: world.vault,
  account: account,
  couple: couple,
  localOwner: world.me,
  onChanged: () {},
);

Future<Json> _emptyPage(int cursor) async => {
  'cursor': cursor,
  'records': [],
  'hasMore': false,
};
