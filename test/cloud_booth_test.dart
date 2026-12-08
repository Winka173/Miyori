import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miyori/core/cloud_booth.dart';
import 'package:miyori/core/destination.dart';
import 'package:miyori/core/model.dart';
import 'package:miyori/core/storage.dart';
import 'package:miyori/ui/cloud_booth_page.dart';
import 'package:miyori/ui/design.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _session = '11223344-1122-1122-1122-000000000001';

void main() {
  sqfliteFfiInit();

  test('a queued Photobooth photo resumes with its original operation after restart', () async {
    final directory = await Directory.systemTemp.createTemp(
      'miyori-booth-test-',
    );
    final vault = await Vault.open(
      databaseFactoryFfi,
      directory.path,
      SecretKey(newKey()),
    );
    final client = SupabaseClient('http://127.0.0.1:56821', 'qa');
    addTearDown(() async {
      await client.dispose();
      await vault.db.close();
      await directory.delete(recursive: true);
    });
    final attempts = <Map<String, dynamic>>[];
    CloudBooth open() => CloudBooth(
      vault: vault,
      client: client,
      wake: (_) {},
      request: (name, args) async {
        expect(name, 'booth_reserve');
        attempts.add(args);
        return {'status': 'ready'};
      },
    );
    final first = open()..scope('owner', 'room');
    final photo = Uint8List.fromList(
      List<int>.generate(220000, (index) => index % 17),
    );
    final session = CloudBoothSession({
      'id': _session,
      'state': 'shooting',
      'revision': 4,
      'frames': 2,
      'template': 1,
      'version': 1,
      'mode': 'Matching Pose',
      'instruction': '',
      'host': true,
      'created_at': '2026-12-08T12:00:00Z',
      'expires_at': '2026-12-15T12:00:00Z',
    });
    await first.enqueue(session, 0, photo);
    final original = first.queueFor(_session).single;
    final keys = await vault.settingsWithPrefix('v3-booth/owner/room/');
    expect(keys.keys.where((key) => key.contains('/bytes/')).length, 2);
    final rows = await vault.db.query('settings');
    expect(rows.toString(), isNot(contains(original.operation)));
    first.dispose();

    final second = open()..scope('partner', 'room');
    addTearDown(second.dispose);
    await second.refresh();
    expect(attempts, isEmpty);
    second.scope('owner', 'room');
    await second.refresh();
    expect(attempts.single['operation'], original.operation);
    expect(attempts.single['expected'], 4);
    expect(attempts.single['bytes'], photo.length);
    expect(await vault.settingsWithPrefix('v3-booth/owner/room/'), isEmpty);
  });

  test('a shared Photobooth link requires a session identifier', () {
    final link = const AppDestination(
      Destination.cloudBooth,
      target: _session,
    ).link;
    expect(AppDestination.parse(link)?.target, _session);
    expect(AppDestination.parse('miyori://open/v1/cloudBooth'), isNull);
    expect(AppDestination.parse('miyori://open/v1/cloudBooth/invalid'), isNull);
  });

  test(
    'a downloaded Photobooth print does not replace an edited memory',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'miyori-booth-memory-',
      );
      final vault = await Vault.open(
        databaseFactoryFfi,
        directory.path,
        SecretKey(newKey()),
      );
      final world = World(vault);
      addTearDown(() async {
        world.dispose();
        await vault.db.close();
        await directory.delete(recursive: true);
      });
      await world.initialize(tick: false);
      final id = world.singleton('cloud-booth-memory', _session);
      Future<void> savePrint() async {
        await world.save(
          'memory',
          {'title': 'Our shared print', 'booth': _session},
          id: id,
          createOnly: true,
        );
      }

      await Future.wait([savePrint(), savePrint()]);
      expect(world.list('memory'), hasLength(1));
      final memory = world.list('memory').single;
      await world.update(memory, {'title': 'The first print'});
      await savePrint();
      expect(world.list('memory').single.title, 'The first print');
    },
  );

  testWidgets('a guest accepts the invitation on a small dark screen', (
    tester,
  ) async {
    final world = World(_UnusedVault())..localId = 'guest';
    var joined = false;
    final booth = CloudBooth(
      vault: world.vault,
      client: _UnusedClient(),
      wake: (_) {},
      request: (name, args) async {
        if (name == 'booth_action') {
          expect(args['action'], 'join');
          expect(args['expected'], 1);
          joined = true;
          return 'applied';
        }
        return {
          'id': _session,
          'state': joined ? 'shooting' : 'invited',
          'revision': joined ? 2 : 1,
          'frames': 2,
          'template': 1,
          'version': 1,
          'mode': 'Matching Pose',
          'instruction': '',
          'host': false,
          'created_at': DateTime.now().toUtc().toIso8601String(),
          'expires_at': DateTime.now()
              .toUtc()
              .add(const Duration(hours: 1))
              .toIso8601String(),
        };
      },
    )..scope('guest', 'room');
    addTearDown(() {
      booth.dispose();
      world.dispose();
    });
    tester.view.physicalSize = const Size(375, 670);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.4;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      WorldScope(
        world: world,
        child: MaterialApp(
          theme: ThemeData.dark(),
          home: CloudBoothPage(booth, _session),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('Join this session'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(joined, isTrue);
    expect(
      find.text('Your partner is getting the pose references ready.'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}

class _UnusedVault implements Vault {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _UnusedClient implements SupabaseClient {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
