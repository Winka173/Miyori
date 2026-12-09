import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as image;
import 'package:miyori/core/backup.dart';
import 'package:miyori/core/backup_crypto.dart';
import 'package:miyori/core/composition.dart';
import 'package:miyori/core/coupons.dart';
import 'package:miyori/core/destination.dart';
import 'package:miyori/core/domain.dart';
import 'package:miyori/core/model.dart';
import 'package:miyori/core/storage.dart';
import 'package:miyori/core/virtual_gifts.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const password = 'orchid lantern summer 534';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  test(
    'offline coupon requires a recipient request and an issuer confirmation',
    () async {
      final root = await Directory.systemTemp.createTemp('miyori-coupon-');
      addTearDown(() => root.delete(recursive: true));
      final issuer = await _world(root, 'issuer');
      final recipient = await _world(root, 'recipient');
      await issuer.localSpace('An', 'Minh', DateTime(2024));
      await recipient.localSpace('Minh', 'An', DateTime(2024));
      final draft = await issuer.save(couponKind, {
        'title': 'Coffee together',
        'body': 'Pick a morning',
        'expiry': '',
        'status': 'draft',
      }, personal: true);
      expect(canTransfer(draft), isFalse);
      Future<Entry> move(World editor, CouponStatus state, {bool? personal}) {
        final previous = editor.entry(draft.id)!;
        return editor.save(
          couponKind,
          {'status': state.name},
          id: draft.id,
          merge: true,
          personal: personal,
          expectedOperation: previous.operation,
        );
      }

      final available = await move(
        issuer,
        CouponStatus.available,
        personal: false,
      );
      await expectLater(
        move(issuer, CouponStatus.requested),
        throwsFormatException,
      );
      final offer = await _package(root, issuer, [available]);
      expect((await _import(recipient, root, offer)).applied, 1);
      final request = await move(recipient, CouponStatus.requested);
      await expectLater(
        move(recipient, CouponStatus.redeemed),
        throwsFormatException,
      );
      final reply = await _package(root, recipient, [request]);
      expect((await _import(issuer, root, reply)).applied, 1);
      expect((await _import(issuer, root, reply)).unchanged, 1);
      final redeemed = await move(issuer, CouponStatus.redeemed);
      expect(
        (await _import(
          recipient,
          root,
          await _package(root, issuer, [redeemed]),
        )).applied,
        1,
      );
      expect(
        couponStatus(recipient.entry(draft.id)!.data, DateTime.now()),
        CouponStatus.redeemed,
      );
      expect((await _import(recipient, root, offer)).unchanged, 1);
    },
  );

  test('a wrapped gift imports once and remains owned by its sender', () async {
    final root = await Directory.systemTemp.createTemp('miyori-gift-');
    addTearDown(() => root.delete(recursive: true));
    final sender = await _world(root, 'sender');
    final recipient = await _world(root, 'recipient');
    await sender.localSpace('An', 'Minh', DateTime(2024));
    await recipient.localSpace('Minh', 'An', DateTime(2024));
    final gift = {
      'title': virtualGiftTitle,
      'body': 'Nhớ em',
      'artwork': GiftArtwork.heart.label,
    };
    final draft = await sender.save(virtualGiftKind, gift, personal: true);
    expect(canSendTransfer(draft, sender.me), isFalse);
    final wrapped = await sender.save(
      virtualGiftKind,
      gift,
      id: draft.id,
      personal: false,
      expectedOperation: draft.operation,
    );
    final archive = await _package(root, sender, [wrapped]);
    expect(recipient.list(virtualGiftKind), isEmpty);
    expect((await _import(recipient, root, archive)).applied, 1);
    final received = recipient.entry(wrapped.id)!;
    expect(received.body, 'Nhớ em');
    expect(received.owner, sender.me);
    expect(canSendTransfer(received, recipient.me), isFalse);
    await expectLater(
      recipient.save(virtualGiftKind, gift, id: received.id, deleted: true),
      throwsFormatException,
    );
    expect((await _import(recipient, root, archive)).unchanged, 1);
  });

  test('eligible Journal entries and ordered playlists transfer without duplicates', () async {
    final root = await Directory.systemTemp.createTemp(
      'miyori-journal-exchange-',
    );
    addTearDown(() => root.delete(recursive: true));
    final a = await _world(root, 'author');
    final b = await _world(root, 'partner');
    await a.localSpace('An', 'Minh', DateTime(2024));
    await b.localSpace('Minh', 'An', DateTime(2024));
    final source = {
      'entryType': 'diary',
      'title': 'Ở bên nhau',
      'body': 'Một ngày ở biển',
      'createdAt': '2026-12-08T02:00:00Z',
      'date': '2026-12-08',
      'timeZone': 'Asia/Bangkok',
    };
    final shared = await a.save('journal', source);
    final personal = await a.save('journal', {
      ...source,
      'title': 'Viết riêng',
    }, personal: true);
    final oldMemory = await a.save('memory', {'title': 'Original memory'});
    final tracks = [
      {
        'id': uuid.v4(),
        'title': 'Sunrise',
        'artist': '',
        'notes': 'The road home',
        'link': '',
      },
      {
        'id': uuid.v4(),
        'title': 'Moonlight',
        'artist': 'Ari',
        'notes': '',
        'link': 'https://example.com/music',
      },
    ];
    final playlist = await a.save('playlist', {
      'title': 'Our songs',
      'tracks': tracks,
    });
    expect(canTransfer(personal), isFalse);
    await expectLater(
      _package(root, a, [personal]),
      throwsA(isA<FormatException>()),
    );
    final pack = await _package(root, a, [shared, oldMemory, playlist]);
    expect((await _import(b, root, pack)).applied, 3);
    expect((await _import(b, root, pack)).unchanged, 3);
    expect(b.list('journal').single.id, shared.id);
    expect(b.list('journal').single.body, source['body']);
    expect(b.entry(personal.id), isNull);
    expect(b.list('memory').single.id, oldMemory.id);
    expect(b.entry(playlist.id)?.data['tracks'], tracks);
  });

  test(
    'two offline partners exchange captures and the editable print',
    () async {
      final root = await Directory.systemTemp.createTemp('miyori-shoot-');
      addTearDown(() => root.delete(recursive: true));
      final a = await _world(root, 'host');
      final b = await _world(root, 'guest');
      await a.localSpace('Mina', 'Kai', DateTime(2022, 1, 1));
      await b.localSpace('Kai', 'Mina', DateTime(2022, 1, 1));
      Future<String> capture(
        World owner,
        String name,
        image.Color color,
      ) async {
        final source = image.Image(width: 32, height: 24);
        image.fill(source, color: color);
        final file = await File('${root.path}/$name.png')
            .writeAsBytes(image.encodePng(source));
        return owner.vault.importFile(file.path);
      }

      final first = await capture(a, 'host', image.ColorRgb8(230, 100, 130));
      final started = await a.save('booth', {
        'title': 'Matching Pose',
        'phase': SessionPhase.firstSubmitted.name,
        'frames': 2,
        'expires': DateTime.now()
            .add(const Duration(days: 2))
            .toIso8601String(),
        'first': [first],
        'second': <String>[],
        'media': [first],
      });
      await _import(b, root, await _package(root, a, [started]));
      final guestSession = b.entry(started.id)!;
      expect(guestSession.owner, a.me);
      expect(await b.getMedia(guestSession, first), isTrue);

      final second = await capture(b, 'guest', image.ColorRgb8(20, 130, 220));
      final returned = await b.update(guestSession, {
        'phase': SessionPhase.bothCompleted.name,
        'second': [second],
        'media': [first, second],
      });
      await _import(a, root, await _package(root, b, [returned]));
      final ready = a.entry(started.id)!;
      expect(a.conflicts, isEmpty);
      expect(await a.getMedia(ready, second), isTrue);
      final edits = {0: const PrintFrameEdit(turns: 1)};
      final bytes = await composePrint(
        ready.media.map(a.vault.file).toList(),
        PrintStyle(templates.first, frames: edits),
        width: 320,
      );
      final print = await File('${root.path}/print.png').writeAsBytes(bytes);
      final output = await a.vault.importFile(print.path);
      final completed = await a.update(ready, {
        'phase': SessionPhase.completed.name,
        'result': output,
        'media': [...ready.media, output],
        'printRecipe': {
          'frames': {'0': edits[0]!.toJson()},
        },
      });
      await _import(b, root, await _package(root, a, [completed]));
      final received = b.entry(started.id)!;
      expect(received.data['phase'], SessionPhase.completed.name);
      expect(received.data['printRecipe']['frames']['0']['turns'], 1);
      expect(await b.vault.file(output).readAsBytes(), bytes);
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test(
    'versioned routes reject private paths, malformed IDs and unrelated hosts',
    () {
      final entry = uuid.v4(), space = uuid.v4();
      final route = AppDestination(
        Destination.memory,
        target: entry,
        space: space,
      );
      expect(AppDestination.parse(route.link)?.recordKinds, {'memory'});
      expect(AppDestination.parse(route.link)?.space, space);
      expect(AppDestination.parse('miyori://open/v1/memory/abc'), isNull);
      expect(AppDestination.parse('miyori://open/v2/memory/$entry'), isNull);
      expect(AppDestination.parse('${route.link}&space=$space'), isNull);
      expect(
        AppDestination.parse('miyori://open/v1/ping?url=https://example.com'),
        isNull,
      );
      expect(
        AppDestination.parse(
          'https://elsewhere.example/v1/memory/$entry',
          allowedHost: 'links.example',
        ),
        isNull,
      );
      expect(
        AppDestination.parse(
          'https://links.example/v1/memory/$entry',
          allowedHost: 'links.example',
        )?.target,
        entry,
      );
      expect(
        AppDestination.parse('miyori://invite/abcdefabcdefabcdefab')?.kind,
        Destination.transfer,
      );
    },
  );

  test('encrypted backup restores original identity and sealed media and rejects a modified file', () async {
    final root = await Directory.systemTemp.createTemp('miyori-recovery-');
    addTearDown(() => root.delete(recursive: true));
    final a = await _world(root, 'sender');
    final b = await _world(root, 'restore');
    await a.localSpace('Mina', 'Kai', DateTime(2022, 2, 28));
    final photo = File('${root.path}/original.jpg');
    await photo.writeAsBytes([20, 40, 60, 80]);
    final ref = await a.vault.importFile(photo.path);
    final capsule = await a.save(
      'capsule',
      {
        'title': 'A quiet weekend',
        'body': 'private capsule contents',
        'media': [ref],
      },
      personal: true,
      releaseAt: DateTime.now().add(const Duration(days: 50)),
    );
    final file = await _package(root, a, await a.vault.readAll(), backup: true);
    expect(await BackupCrypto.isEncrypted(file.path), isTrue);
    expect(
      String.fromCharCodes(await file.readAsBytes()),
      isNot(contains('private capsule contents')),
    );
    await expectLater(
      readPackage(file.path, root, password: 'wrong password'),
      throwsA(isA<FormatException>()),
    );
    final bytes = await file.readAsBytes();
    bytes[bytes.length - 4] ^= 0x40;
    final tampered = await File('${root.path}/tampered.miyori')
        .writeAsBytes(bytes);
    await expectLater(
      readPackage(tampered.path, root, password: password),
      throwsA(isA<FormatException>()),
    );
    final truncated = await File('${root.path}/truncated.miyori')
        .writeAsBytes(bytes.sublist(0, bytes.length - 4));
    await expectLater(
      readPackage(truncated.path, root, password: password),
      throwsA(isA<FormatException>()),
    );
    await _import(b, root, file);
    expect(b.me, a.me);
    expect(b.space?.id, a.space?.id);
    expect(b.entry(capsule.id)?.sealed(DateTime.now()), isTrue);
    expect(await b.vault.file(ref).readAsBytes(), [20, 40, 60, 80]);
  });

  test('two offline devices exchange records without duplicates or silent conflict loss', () async {
    final root = await Directory.systemTemp.createTemp('miyori-transfer-');
    addTearDown(() => root.delete(recursive: true));
    final a = await _world(root, 'a');
    final b = await _world(root, 'b');
    await a.localSpace('Mina', 'Kai', DateTime(2022, 1, 1));
    await b.localSpace('Kai', 'Mina', DateTime(2022, 1, 1));
    final goal = await a.save('goal', {'title': 'Take a train'});
    final private = await a.save('memory', {
      'title': 'Personal memory',
    }, personal: true);
    await expectLater(
      _package(root, a, [private]),
      throwsA(isA<FormatException>()),
    );
    final first = await _package(root, a, [goal]);
    expect((await _import(b, root, first)).applied, 1);
    expect((await _import(b, root, first)).unchanged, 1);
    expect(b.entry(goal.id)?.owner, a.me);
    expect(b.myName, 'Kai');
    final successor = await a.update(goal, {'title': 'Take a morning train'});
    final newer = await _package(root, a, [successor]);
    expect((await _import(b, root, newer)).applied, 1);
    final theirs = await b.update(b.entry(goal.id)!, {
      'title': 'Take the coastal route',
    });
    final ours = await a.update(successor, {'title': 'Take the night train'});
    final diverged = await _package(root, b, [theirs]);
    expect((await _import(a, root, diverged)).conflicts, 1);
    expect(a.entry(goal.id)?.title, ours.title);
    final conflict = a.conflicts.values.single;
    await a.resolve(conflict, useIncoming: true);
    expect(a.entry(goal.id)?.title, theirs.title);
    expect((await _import(a, root, diverged)).unchanged, 1);
    final tombstone = await a.save(
      'goal',
      a.entry(goal.id)!.data,
      id: goal.id,
      deleted: true,
    );
    await _import(b, root, await _package(root, a, [tombstone]));
    expect(b.list('goal'), isEmpty);
    await _import(b, root, first);
    expect(b.list('goal'), isEmpty);
    expect(a.entry(private.id)?.title, 'Personal memory');
    await b.detachPartner();
    expect(b.entry(goal.id), isNull);
    await expectLater(_import(b, root, newer), throwsA(isA<FormatException>()));
  }, timeout: const Timeout(Duration(minutes: 3)));
}

Future<World> _world(Directory root, String name) async {
  final vault = await Vault.open(
    databaseFactoryFfi,
    '${root.path}/$name',
    SecretKey(newKey()),
  );
  final world = World(vault);
  await world.initialize(tick: false);
  addTearDown(() async {
    world.dispose();
    await vault.db.close();
  });
  return world;
}

Future<File> _package(
  Directory root,
  World world,
  List<Entry> entries, {
  bool backup = false,
}) async => writePackage(
  vault: world.vault,
  working: await root.createTemp('export-'),
  password: password,
  purpose: backup ? PackagePurpose.backup : PackagePurpose.transfer,
  spaceId: world.space!.id,
  author: world.me,
  recipient: backup ? null : world.exchangePeer,
  entries: entries,
);

Future<ImportResult> _import(World world, Directory root, File file) async {
  final pack = await readPackage(file.path, root, password: password);
  try {
    return await world.importPackage(pack);
  } finally {
    await pack.dispose();
  }
}
