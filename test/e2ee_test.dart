import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:miyori/core/e2ee.dart';

const couple = '11111111-1111-4111-8111-111111111111';
const record = '22222222-2222-4222-8222-222222222222';
const author = '33333333-3333-4333-8333-333333333333';

RecordContext context({int revision = 1, DateTime? releaseAt}) => RecordContext(
  couple: couple,
  record: record,
  kind: 'letter',
  revision: revision,
  author: author,
  releaseAt: releaseAt,
);

void main() {
  group('records', () {
    test('round trip, wrong key and tampering fail authentication', () async {
      final key = E2ee.randomBytes(32);
      final payload = {
        'data': {'title': 'Dear you', 'body': 'Thư tình 💌'},
      };
      final sealed = await E2ee.encryptRecord(key, payload, context());
      expect(sealed.length % 256, 28 % 256);
      expect(await E2ee.decryptRecord(key, sealed, context()), payload);

      await expectLater(
        E2ee.decryptRecord(E2ee.randomBytes(32), sealed, context()),
        throwsA(isA<E2eeFailure>()),
      );
      final flipped = [...sealed]..[20] ^= 1;
      await expectLater(
        E2ee.decryptRecord(key, flipped, context()),
        throwsA(isA<E2eeFailure>()),
      );
      // Moving the record to another revision or release time breaks the
      // authenticated context.
      await expectLater(
        E2ee.decryptRecord(key, sealed, context(revision: 2)),
        throwsA(isA<E2eeFailure>()),
      );
      await expectLater(
        E2ee.decryptRecord(key, sealed, context(releaseAt: DateTime.utc(2030))),
        throwsA(isA<E2eeFailure>()),
      );
    });

    test('padding hides the exact length', () async {
      final key = E2ee.randomBytes(32);
      final short = await E2ee.encryptRecord(key, {'b': 'a'}, context());
      final longer = await E2ee.encryptRecord(key, {'b': 'a' * 100}, context());
      expect(short.length, longer.length);
    });
  });

  group('envelopes', () {
    test('low-order recipient keys are refused', () async {
      final sender = await E2ee.newDevice('sender');
      await expectLater(
        E2ee.wrapKey(
          sender: sender,
          recipientId: 'phone',
          recipientPublic: List.filled(32, 0),
          contentKey: List.filled(32, 7),
          couple: 'c',
          record: 'r',
          revision: 1,
        ),
        throwsA(isA<E2eeFailure>()),
      );
    });

    test(
      'one envelope per device, only the addressed device opens it',
      () async {
        final sender = await E2ee.newDevice('sender');
        final phone = await E2ee.newDevice('phone');
        final tablet = await E2ee.newDevice('tablet');
        final key = E2ee.randomBytes(32);
        Future<List<int>> wrap(DeviceKey to) => E2ee.wrapKey(
          sender: sender,
          recipientId: to.id,
          recipientPublic: to.public,
          contentKey: key,
          couple: couple,
          record: record,
          revision: 1,
        );
        final forPhone = await wrap(phone);
        final forTablet = await wrap(tablet);
        expect(forPhone.length, E2ee.envelopeLength);
        expect(forPhone, isNot(forTablet));

        Future<List<int>> open(
          DeviceKey device,
          List<int> envelope, {
          String? as,
          List<int>? senderPublic,
          int revision = 1,
        }) => E2ee.unwrapKey(
          recipient: device.pair,
          recipientId: as ?? device.id,
          senderId: sender.id,
          senderPublic: senderPublic ?? sender.public,
          envelope: envelope,
          couple: couple,
          record: record,
          revision: revision,
        );
        expect(await open(phone, forPhone), key);
        expect(await open(tablet, forTablet), key);
        await expectLater(open(tablet, forPhone), throwsA(isA<E2eeFailure>()));
        await expectLater(
          open(phone, forPhone, as: 'tablet'),
          throwsA(isA<E2eeFailure>()),
        );
        await expectLater(
          open(phone, forPhone, revision: 2),
          throwsA(isA<E2eeFailure>()),
        );
        // A forged sender key cannot produce or open the envelope.
        final impostor = await E2ee.newDevice('sender');
        await expectLater(
          open(phone, forPhone, senderPublic: impostor.public),
          throwsA(isA<E2eeFailure>()),
        );
        final tampered = [...forPhone]..[60] ^= 1;
        await expectLater(open(phone, tampered), throwsA(isA<E2eeFailure>()));
      },
    );

    test('device keys survive secure storage round trips', () async {
      final store = MemoryKeyStore();
      final device = await E2ee.newDevice('d1');
      await store.write('device', device.encode());
      final back = await DeviceKey.decode((await store.read('device'))!);
      expect(back.id, 'd1');
      expect(back.public, device.public);
      final identity = await E2ee.newIdentity(3);
      final restored = await IdentityKey.decode(identity.encode());
      expect(restored.public, identity.public);
      expect(restored.generation, 3);
    });
  });

  group('identity', () {
    test(
      'certificates bind account, device, role, key and generation',
      () async {
        final identity = await E2ee.newIdentity(1);
        final device = await E2ee.newDevice('d1');
        final certificate = await E2ee.certify(
          identity,
          account: author,
          device: 'd1',
          role: 'device',
          encPublic: device.public,
        );
        Future<bool> verify({
          String account = author,
          String role = 'device',
          int generation = 1,
          List<int>? key,
          List<int>? signer,
        }) => E2ee.verifyCertificate(
          signPublic: signer ?? identity.public,
          certificate: certificate,
          account: account,
          device: 'd1',
          role: role,
          encPublic: key ?? device.public,
          generation: generation,
        );
        expect(await verify(), isTrue);
        expect(await verify(account: couple), isFalse);
        expect(await verify(role: 'recovery'), isFalse);
        expect(await verify(generation: 2), isFalse);
        expect(await verify(key: E2ee.randomBytes(32)), isFalse);
        expect(
          await verify(signer: (await E2ee.newIdentity(1)).public),
          isFalse,
        );
      },
    );

    test('enrollment hands the identity to the approved device only', () async {
      final identity = await E2ee.newIdentity(2);
      final approver = await E2ee.newDevice('old');
      final newcomer = await E2ee.newDevice('new');
      final payload = await E2ee.sealEnrollment(
        sender: approver,
        account: author,
        device: newcomer.id,
        devicePublic: newcomer.public,
        identity: identity,
      );
      final opened = await E2ee.openEnrollment(
        device: newcomer,
        account: author,
        senderId: approver.id,
        senderPublic: approver.public,
        payload: payload,
      );
      expect(opened.public, identity.public);
      expect(opened.generation, 2);
      final stranger = await E2ee.newDevice('new');
      await expectLater(
        E2ee.openEnrollment(
          device: stranger,
          account: author,
          senderId: approver.id,
          senderPublic: approver.public,
          payload: payload,
        ),
        throwsA(isA<E2eeFailure>()),
      );
    });

    test('safety numbers match on both sides and change with a key', () async {
      final a = await E2ee.newIdentity(1);
      final b = await E2ee.newIdentity(1);
      final mine = await E2ee.safetyNumber(author, a.public, couple, b.public);
      final theirs = await E2ee.safetyNumber(
        couple,
        b.public,
        author,
        a.public,
      );
      expect(mine, theirs);
      expect(RegExp(r'^(\d{5} ){11}\d{5}$').hasMatch(mine), isTrue);
      final rotated = await E2ee.newIdentity(2);
      expect(
        await E2ee.safetyNumber(author, a.public, couple, rotated.public),
        isNot(mine),
      );
      final code = await E2ee.deviceCode(E2ee.randomBytes(32));
      expect(RegExp(r'^(\d{5} ){3}\d{5}$').hasMatch(code), isTrue);
    });
  });

  group('recovery', () {
    test('secret wraps and unwraps the account keys', () async {
      final secret = E2ee.newRecoverySecret();
      expect(
        RegExp(r'^([A-Z2-9]{5}-){7}[A-Z2-9]{5}$').hasMatch(secret),
        isTrue,
      );
      expect(
        E2ee.normalizeRecoverySecret(secret.toLowerCase().replaceAll('-', ' ')),
        secret,
      );
      expect(E2ee.normalizeRecoverySecret('too short'), isNull);
      final identity = await E2ee.newIdentity(1);
      final recovery = await E2ee.newDevice('recovery-id');
      final blob = await E2ee.wrapRecovery(
        secret: secret,
        account: author,
        identity: identity,
        recovery: recovery,
        cost: RecoveryCost.testOnly,
      );
      final keys = await E2ee.unwrapRecovery(
        secret: secret,
        account: author,
        recoveryDevice: recovery.id,
        blob: blob,
      );
      expect(
        (await E2ee.identityFromSeed(
          keys.identitySeed,
          keys.generation,
        )).public,
        identity.public,
      );
      expect(
        (await E2ee.deviceFromSeed(recovery.id, keys.recoverySeed)).public,
        recovery.public,
      );
      await expectLater(
        E2ee.unwrapRecovery(
          secret: E2ee.newRecoverySecret(),
          account: author,
          recoveryDevice: recovery.id,
          blob: blob,
        ),
        throwsA(isA<E2eeFailure>()),
      );
      await expectLater(
        E2ee.unwrapRecovery(
          secret: secret,
          account: couple,
          recoveryDevice: recovery.id,
          blob: blob,
        ),
        throwsA(isA<E2eeFailure>()),
      );
      expect(RecoveryCost.standard.memory, greaterThanOrEqualTo(19456));
    });
  });

  group('attachments', () {
    late Directory dir;
    setUp(() async => dir = await Directory.systemTemp.createTemp('e2ee'));
    tearDown(() => dir.delete(recursive: true));

    test('chunked file round trip and tamper detection', () async {
      final plain = File('${dir.path}/plain.bin');
      final bytes = Uint8List.fromList(
        List.generate(2 * 1024 * 1024 + 77, (i) => i % 251),
      );
      await plain.writeAsBytes(bytes);
      final key = E2ee.randomBytes(32);
      final sealed = '${dir.path}/sealed.bin';
      await E2ee.encryptFile(key, 'file-1', plain.path, sealed);
      expect(await File(sealed).length(), greaterThan(bytes.length));
      final back = '${dir.path}/back.bin';
      await E2ee.decryptFile(key, 'file-1', sealed, back);
      expect(await File(back).readAsBytes(), bytes);

      await expectLater(
        E2ee.decryptFile(key, 'file-2', sealed, '${dir.path}/x.bin'),
        throwsA(anything),
      );
      expect(File('${dir.path}/x.bin').existsSync(), isFalse);
      final damaged = await File(sealed).readAsBytes();
      damaged[damaged.length - 40] ^= 1;
      await File(sealed).writeAsBytes(damaged);
      await expectLater(
        E2ee.decryptFile(key, 'file-1', sealed, '${dir.path}/y.bin'),
        throwsA(anything),
      );
      expect(File('${dir.path}/y.bin').existsSync(), isFalse);
    });
  });

  group('release gate', () {
    final release = DateTime.utc(2027, 1, 1, 9);
    test('only the server clock and server release open content', () {
      // A device clock set far ahead changes nothing: the server has not
      // released the ciphertext.
      expect(
        sealedContentVisible(
          serverReleased: false,
          hasCiphertext: false,
          releaseAt: release,
          serverNow: DateTime.utc(2026, 12, 31),
        ),
        isFalse,
      );
      // Inconsistent answers are treated as sealed.
      expect(
        sealedContentVisible(
          serverReleased: true,
          hasCiphertext: true,
          releaseAt: release,
          serverNow: DateTime.utc(2026, 12, 31),
        ),
        isFalse,
      );
      expect(
        sealedContentVisible(
          serverReleased: true,
          hasCiphertext: false,
          releaseAt: release,
          serverNow: DateTime.utc(2027, 2),
        ),
        isFalse,
      );
      expect(
        sealedContentVisible(
          serverReleased: true,
          hasCiphertext: true,
          releaseAt: release,
          serverNow: DateTime.utc(2027, 1, 1, 9),
        ),
        isTrue,
      );
      expect(
        sealedContentVisible(
          serverReleased: true,
          hasCiphertext: true,
          releaseAt: null,
          serverNow: DateTime.utc(2020),
        ),
        isTrue,
      );
    });
  });
}
