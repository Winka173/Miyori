import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'domain.dart';

/// Kinds whose content is end-to-end encrypted before it reaches the cloud.
/// Metadata (author, kind, revision, release time, sizes, timing) is not.
const e2eeKinds = {'journal', 'letter', 'capsule', 'contribution'};

/// Largest plaintext attachment the encrypted sync uploads, per file.
const e2eeMaxFileBytes = 40 * 1024 * 1024;

/// Thrown when a key, envelope, record or file fails authentication. The
/// message never contains key material or plaintext.
class E2eeFailure extends FormatException {
  const E2eeFailure(super.message);
}

/// Platform secure storage for private keys. Tests use [MemoryKeyStore].
abstract interface class E2eeKeyStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

class SecureKeyStore implements E2eeKeyStore {
  const SecureKeyStore([this.secure = const FlutterSecureStorage()]);
  final FlutterSecureStorage secure;
  @override
  Future<String?> read(String key) => secure.read(key: key);
  @override
  Future<void> write(String key, String value) =>
      secure.write(key: key, value: value);
  @override
  Future<void> delete(String key) => secure.delete(key: key);
}

class MemoryKeyStore implements E2eeKeyStore {
  final values = <String, String>{};
  @override
  Future<String?> read(String key) async => values[key];
  @override
  Future<void> write(String key, String value) async => values[key] = value;
  @override
  Future<void> delete(String key) async => values.remove(key);
}

/// Argon2id cost for the recovery secret. The server rejects anything below
/// [standard] (OWASP: 19 MiB, 2 passes, 1 lane). [testOnly] exists so unit
/// tests finish quickly; it must never be sent to the server.
class RecoveryCost {
  const RecoveryCost(this.memory, this.iterations, this.parallelism);
  final int memory, iterations, parallelism;
  static const standard = RecoveryCost(19456, 2, 1);
  static const testOnly = RecoveryCost(64, 1, 1);
}

/// An X25519 key pair held by one device. The private half never leaves
/// secure storage except inside an authenticated, encrypted envelope.
class DeviceKey {
  DeviceKey._(this.id, this.pair, this.public, this._seed);
  final String id;
  final SimpleKeyPair pair;
  final List<int> public;
  final List<int> _seed;

  String encode() => jsonEncode({'id': id, 'seed': base64Encode(_seed)});

  static Future<DeviceKey> decode(String value) async {
    final data = jsonDecode(value) as Map;
    return E2ee._deviceFromSeed(
      data['id'] as String,
      base64Decode(data['seed'] as String),
    );
  }
}

/// The account identity: an Ed25519 signing key that certifies the account's
/// device keys. Its fingerprint is what partners compare.
class IdentityKey {
  IdentityKey._(this.pair, this.public, this.generation, this._seed);
  final SimpleKeyPair pair;
  final List<int> public;
  final int generation;
  final List<int> _seed;

  String encode() =>
      jsonEncode({'seed': base64Encode(_seed), 'generation': generation});

  static Future<IdentityKey> decode(String value) async {
    final data = jsonDecode(value) as Map;
    return E2ee._identityFromSeed(
      base64Decode(data['seed'] as String),
      data['generation'] as int,
    );
  }
}

/// Authenticated context bound into a record's ciphertext.
class RecordContext {
  const RecordContext({
    required this.couple,
    required this.record,
    required this.kind,
    required this.revision,
    required this.author,
    this.parent,
    this.releaseAt,
  });
  final String couple, record, kind, author;
  final int revision;
  final String? parent;
  final DateTime? releaseAt;

  List<int> get bytes => utf8.encode(
    [
      'miyori-e2ee/v1/record',
      couple,
      record,
      kind,
      '$revision',
      author,
      parent ?? '',
      kind == 'contribution'
          ? ''
          : '${releaseAt?.millisecondsSinceEpoch ?? ''}',
    ].join('\n'),
  );
}

/// Wrapped account keys protected by the recovery secret.
typedef RecoveryBlob = ({List<int> salt, RecoveryCost cost, List<int> wrapped});

/// What the recovery secret restores.
typedef RecoveredKeys = ({
  List<int> identitySeed,
  int generation,
  String recoveryDevice,
  List<int> recoverySeed,
});

abstract final class E2ee {
  static final _x25519 = X25519();
  static final _ed25519 = Ed25519();
  static final _aead = AesGcm.with256bits();
  static final _hkdf = Hkdf(hmac: Hmac.sha256(), outputLength: 32);
  static final _random = Random.secure();
  static const envelopeLength = 92;
  static const _fileMagic = 'MYE2EF01';
  static const _chunk = 1024 * 1024;

  static List<int> randomBytes(int length) =>
      List<int>.generate(length, (_) => _random.nextInt(256));

  static Future<DeviceKey> newDevice(String id) =>
      _deviceFromSeed(id, randomBytes(32));

  static Future<DeviceKey> _deviceFromSeed(String id, List<int> seed) async {
    final pair = await _x25519.newKeyPairFromSeed(seed);
    final public = (await pair.extractPublicKey()).bytes;
    return DeviceKey._(id, pair, public, List.unmodifiable(seed));
  }

  static Future<IdentityKey> newIdentity(int generation) =>
      _identityFromSeed(randomBytes(32), generation);

  static Future<IdentityKey> _identityFromSeed(
    List<int> seed,
    int generation,
  ) async {
    if (seed.length != 32 || generation < 1 || generation > 1000) {
      throw const E2eeFailure('Invalid identity key.');
    }
    final pair = await _ed25519.newKeyPairFromSeed(seed);
    final public = (await pair.extractPublicKey()).bytes;
    return IdentityKey._(pair, public, generation, List.unmodifiable(seed));
  }

  static Future<IdentityKey> identityFromSeed(List<int> seed, int generation) =>
      _identityFromSeed(seed, generation);

  static Future<DeviceKey> deviceFromSeed(String id, List<int> seed) =>
      _deviceFromSeed(id, seed);

  // Device certificates ----------------------------------------------------

  static List<int> _certificateMessage({
    required String account,
    required String device,
    required String role,
    required List<int> encPublic,
    required int generation,
  }) => utf8.encode(
    [
      'miyori-e2ee/v1/device',
      account,
      device,
      role,
      base64Encode(encPublic),
      '$generation',
    ].join('\n'),
  );

  static Future<List<int>> certify(
    IdentityKey identity, {
    required String account,
    required String device,
    required String role,
    required List<int> encPublic,
  }) async => (await _ed25519.sign(
    _certificateMessage(
      account: account,
      device: device,
      role: role,
      encPublic: encPublic,
      generation: identity.generation,
    ),
    keyPair: identity.pair,
  )).bytes;

  static Future<bool> verifyCertificate({
    required List<int> signPublic,
    required List<int> certificate,
    required String account,
    required String device,
    required String role,
    required List<int> encPublic,
    required int generation,
  }) async {
    if (signPublic.length != 32 ||
        certificate.length != 64 ||
        encPublic.length != 32) {
      return false;
    }
    return _ed25519.verify(
      _certificateMessage(
        account: account,
        device: device,
        role: role,
        encPublic: encPublic,
        generation: generation,
      ),
      signature: Signature(
        certificate,
        publicKey: SimplePublicKey(signPublic, type: KeyPairType.ed25519),
      ),
    );
  }

  // Authenticated boxes ----------------------------------------------------
  //
  // An ephemeral and a static X25519 agreement (sender static key with the
  // recipient key) feed HKDF-SHA256, so only the holder of the sender's device
  // key or the recipient's key can create a box that opens. AES-256-GCM then
  // binds the full context as associated data.

  static Future<SecretKey> _boxKey({
    required List<int> first,
    required List<int> second,
    required List<int> ephemeral,
    required List<int> recipient,
    required List<int> context,
  }) => _hkdf.deriveKey(
    secretKey: SecretKey([...first, ...second]),
    nonce: [...ephemeral, ...recipient],
    info: context,
  );

  /// X25519 agreement that rejects non-contributory (low-order) public keys,
  /// whose shared secret is all zeros (RFC 7748 section 6.1).
  static Future<List<int>> _agree(
    SimpleKeyPair pair,
    SimplePublicKey remote,
  ) async {
    final shared = await (await _x25519.sharedSecretKey(
      keyPair: pair,
      remotePublicKey: remote,
    )).extractBytes();
    if (shared.every((b) => b == 0)) {
      throw const E2eeFailure('Invalid device key.');
    }
    return shared;
  }

  static Future<List<int>> _seal({
    required DeviceKey sender,
    required List<int> recipientPublic,
    required List<int> plaintext,
    required List<int> context,
  }) async {
    if (recipientPublic.length != 32) {
      throw const E2eeFailure('Invalid recipient key.');
    }
    final ephemeral = await _x25519.newKeyPair();
    final ephemeralPublic = (await ephemeral.extractPublicKey()).bytes;
    final remote = SimplePublicKey(recipientPublic, type: KeyPairType.x25519);
    final first = await _agree(ephemeral, remote);
    final second = await _agree(sender.pair, remote);
    final key = await _boxKey(
      first: first,
      second: second,
      ephemeral: ephemeralPublic,
      recipient: recipientPublic,
      context: context,
    );
    final box = await _aead.encrypt(
      plaintext,
      secretKey: key,
      nonce: randomBytes(12),
      aad: context,
    );
    return [...ephemeralPublic, ...box.concatenation()];
  }

  static Future<List<int>> _open({
    required SimpleKeyPair recipient,
    required List<int> senderPublic,
    required List<int> sealed,
    required List<int> context,
  }) async {
    if (sealed.length < 32 + 12 + 16 || senderPublic.length != 32) {
      throw const E2eeFailure('This key envelope is damaged.');
    }
    final ephemeralPublic = sealed.sublist(0, 32);
    final recipientPublic = (await recipient.extractPublicKey()).bytes;
    final first = await _agree(
      recipient,
      SimplePublicKey(ephemeralPublic, type: KeyPairType.x25519),
    );
    final second = await _agree(
      recipient,
      SimplePublicKey(senderPublic, type: KeyPairType.x25519),
    );
    final key = await _boxKey(
      first: first,
      second: second,
      ephemeral: ephemeralPublic,
      recipient: recipientPublic,
      context: context,
    );
    try {
      return await _aead.decrypt(
        SecretBox.fromConcatenation(
          sealed.sublist(32),
          nonceLength: 12,
          macLength: 16,
        ),
        secretKey: key,
        aad: context,
      );
    } on SecretBoxAuthenticationError {
      throw const E2eeFailure('This key envelope failed authentication.');
    }
  }

  static List<int> envelopeContext({
    required String couple,
    required String record,
    required int revision,
    required String sender,
    required String recipient,
  }) => utf8.encode(
    [
      'miyori-e2ee/v1/envelope',
      couple,
      record,
      '$revision',
      sender,
      recipient,
    ].join('\n'),
  );

  /// Wraps a 32-byte content key for one recipient device.
  static Future<List<int>> wrapKey({
    required DeviceKey sender,
    required String recipientId,
    required List<int> recipientPublic,
    required List<int> contentKey,
    required String couple,
    required String record,
    required int revision,
  }) async {
    if (contentKey.length != 32) {
      throw const E2eeFailure('Invalid content key.');
    }
    final sealed = await _seal(
      sender: sender,
      recipientPublic: recipientPublic,
      plaintext: contentKey,
      context: envelopeContext(
        couple: couple,
        record: record,
        revision: revision,
        sender: sender.id,
        recipient: recipientId,
      ),
    );
    assert(sealed.length == envelopeLength);
    return sealed;
  }

  static Future<List<int>> unwrapKey({
    required SimpleKeyPair recipient,
    required String recipientId,
    required String senderId,
    required List<int> senderPublic,
    required List<int> envelope,
    required String couple,
    required String record,
    required int revision,
  }) async {
    if (envelope.length != envelopeLength) {
      throw const E2eeFailure('This key envelope is damaged.');
    }
    final key = await _open(
      recipient: recipient,
      senderPublic: senderPublic,
      sealed: envelope,
      context: envelopeContext(
        couple: couple,
        record: record,
        revision: revision,
        sender: senderId,
        recipient: recipientId,
      ),
    );
    if (key.length != 32) throw const E2eeFailure('Invalid content key.');
    return key;
  }

  /// Account keys for a newly approved device of the same account.
  static Future<List<int>> sealEnrollment({
    required DeviceKey sender,
    required String account,
    required String device,
    required List<int> devicePublic,
    required IdentityKey identity,
  }) => _seal(
    sender: sender,
    recipientPublic: devicePublic,
    plaintext: utf8.encode(
      jsonEncode({
        'seed': base64Encode(identity._seed),
        'generation': identity.generation,
      }),
    ),
    context: utf8.encode(
      ['miyori-e2ee/v1/enroll', account, sender.id, device].join('\n'),
    ),
  );

  static Future<IdentityKey> openEnrollment({
    required DeviceKey device,
    required String account,
    required String senderId,
    required List<int> senderPublic,
    required List<int> payload,
  }) async {
    final plain = await _open(
      recipient: device.pair,
      senderPublic: senderPublic,
      sealed: payload,
      context: utf8.encode(
        ['miyori-e2ee/v1/enroll', account, senderId, device.id].join('\n'),
      ),
    );
    final data = jsonDecode(utf8.decode(plain)) as Map;
    return _identityFromSeed(
      base64Decode(data['seed'] as String),
      data['generation'] as int,
    );
  }

  // Records ----------------------------------------------------------------

  /// Encrypts a record payload under a fresh per-revision content key. The
  /// plaintext is padded to a multiple of 256 bytes so the ciphertext size
  /// only reveals an approximate length.
  static Future<List<int>> encryptRecord(
    List<int> contentKey,
    Json payload,
    RecordContext context,
  ) async {
    final json = utf8.encode(jsonEncode(payload));
    final padded = ((json.length + 4 + 255) ~/ 256) * 256;
    if (padded > 196608 - 28) {
      throw const E2eeFailure('This entry is too long to sync.');
    }
    final plain = Uint8List(padded)
      ..buffer.asByteData().setUint32(0, json.length)
      ..setRange(4, 4 + json.length, json);
    final box = await _aead.encrypt(
      plain,
      secretKey: SecretKey(contentKey),
      nonce: randomBytes(12),
      aad: context.bytes,
    );
    return box.concatenation();
  }

  static Future<Json> decryptRecord(
    List<int> contentKey,
    List<int> ciphertext,
    RecordContext context,
  ) async {
    if (contentKey.length != 32 || ciphertext.length < 28 + 4) {
      throw const E2eeFailure('This record is damaged.');
    }
    final List<int> plain;
    try {
      plain = await _aead.decrypt(
        SecretBox.fromConcatenation(ciphertext, nonceLength: 12, macLength: 16),
        secretKey: SecretKey(contentKey),
        aad: context.bytes,
      );
    } on SecretBoxAuthenticationError {
      throw const E2eeFailure('This record failed authentication.');
    }
    final bytes = Uint8List.fromList(plain);
    final length = bytes.buffer.asByteData().getUint32(0);
    if (length + 4 > bytes.length ||
        bytes.skip(4 + length).any((value) => value != 0)) {
      throw const E2eeFailure('This record is damaged.');
    }
    final value = jsonDecode(utf8.decode(bytes.sublist(4, 4 + length)));
    if (value is! Map) throw const E2eeFailure('This record is damaged.');
    return Json.from(value);
  }

  // Attachments ------------------------------------------------------------
  //
  // Each attachment has its own random 32-byte key, so chunk nonces can be a
  // counter. The header binds the file ID and plaintext length; each chunk
  // binds its index and whether it is the last one.

  static Future<void> encryptFile(
    List<int> fileKey,
    String fileId,
    String input,
    String output,
  ) => Isolate.run(() => _processFile(fileKey, fileId, input, output, true));

  static Future<void> decryptFile(
    List<int> fileKey,
    String fileId,
    String input,
    String output,
  ) => Isolate.run(() => _processFile(fileKey, fileId, input, output, false));

  static Future<void> _processFile(
    List<int> fileKey,
    String fileId,
    String input,
    String output,
    bool encrypt,
  ) async {
    if (fileKey.length != 32) throw const E2eeFailure('Invalid file key.');
    final id = utf8.encode(fileId);
    final source = File(input).openSync();
    final target = File(output).openSync(mode: FileMode.write);
    var finished = false;
    try {
      final total = source.lengthSync();
      final headerLength = 8 + id.length + 8;
      late final Uint8List header;
      late final int size;
      if (encrypt) {
        size = total;
        if (size < 1 || size > e2eeMaxFileBytes) {
          throw const E2eeFailure('This attachment is too large to sync.');
        }
        header = Uint8List(headerLength)
          ..setRange(0, 8, ascii.encode(_fileMagic))
          ..setRange(8, 8 + id.length, id);
        header.buffer.asByteData().setUint64(8 + id.length, size);
        target.writeFromSync(header);
      } else {
        header = source.readSync(headerLength);
        if (header.length != headerLength ||
            ascii.decode(header.sublist(0, 8), allowInvalid: true) !=
                _fileMagic ||
            !_same(header.sublist(8, 8 + id.length), id)) {
          throw const E2eeFailure('This attachment is damaged.');
        }
        size = header.buffer.asByteData().getUint64(8 + id.length);
      }
      final count = (size + _chunk - 1) ~/ _chunk;
      if (size < 1 ||
          size > e2eeMaxFileBytes ||
          (!encrypt && total != headerLength + size + count * 16)) {
        throw const E2eeFailure('This attachment is damaged.');
      }
      final key = SecretKey(fileKey);
      for (var index = 0; index < count; index++) {
        final last = index == count - 1;
        final plainLength = last ? size - index * _chunk : _chunk;
        final nonce = Uint8List(12)..buffer.asByteData().setUint64(4, index);
        final aad = Uint8List(header.length + 9)
          ..setRange(0, header.length, header);
        aad.buffer.asByteData().setUint64(header.length, index);
        aad[header.length + 8] = last ? 1 : 0;
        if (encrypt) {
          final box = await _aead.encrypt(
            source.readSync(plainLength),
            secretKey: key,
            nonce: nonce,
            aad: aad,
          );
          target
            ..writeFromSync(box.cipherText)
            ..writeFromSync(box.mac.bytes);
        } else {
          final cipher = source.readSync(plainLength);
          final mac = source.readSync(16);
          try {
            target.writeFromSync(
              await _aead.decrypt(
                SecretBox(cipher, nonce: nonce, mac: Mac(mac)),
                secretKey: key,
                aad: aad,
              ),
            );
          } on SecretBoxAuthenticationError {
            throw const E2eeFailure('This attachment failed authentication.');
          }
        }
      }
      finished = true;
    } finally {
      source.closeSync();
      target.closeSync();
      if (!finished) {
        final file = File(output);
        if (file.existsSync()) file.deleteSync();
      }
    }
  }

  static bool _same(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a[i] ^ b[i];
    }
    return diff == 0;
  }

  // Recovery ---------------------------------------------------------------

  static const _alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';

  /// A 160-bit secret in eight groups of five characters. It is shown once
  /// and never stored by the app or the server.
  static String newRecoverySecret() {
    final chars = List.generate(
      40,
      (_) => _alphabet[_random.nextInt(_alphabet.length)],
    ).join();
    return [for (var i = 0; i < 40; i += 5) chars.substring(i, i + 5)]
        .join('-');
  }

  /// Normalizes typed input. Returns null when it cannot be a secret.
  static String? normalizeRecoverySecret(String input) {
    final clean = input
        .toUpperCase()
        .replaceAll(RegExp(r'[\s-]'), '')
        .replaceAll('O', '0')
        .replaceAll('I', '1');
    if (clean.length != 40 ||
        clean.split('').any((c) => !_alphabet.contains(c))) {
      return null;
    }
    return [for (var i = 0; i < 40; i += 5) clean.substring(i, i + 5)]
        .join('-');
  }

  static List<int> _recoveryContext(String account, String recoveryDevice) =>
      utf8.encode(
        ['miyori-e2ee/v1/recovery', account, recoveryDevice].join('\n'),
      );

  static Future<SecretKey> _recoveryKey(
    String secret,
    List<int> salt,
    RecoveryCost cost,
  ) async {
    final normalized = normalizeRecoverySecret(secret);
    if (normalized == null) {
      throw const E2eeFailure('Check the recovery secret and try again.');
    }
    final bytes = await Isolate.run(() async {
      final key = await Argon2id(
        parallelism: cost.parallelism,
        memory: cost.memory,
        iterations: cost.iterations,
        hashLength: 32,
      ).deriveKey(secretKey: SecretKey(utf8.encode(normalized)), nonce: salt);
      return key.extractBytes();
    });
    return SecretKey(bytes);
  }

  static Future<RecoveryBlob> wrapRecovery({
    required String secret,
    required String account,
    required IdentityKey identity,
    required DeviceKey recovery,
    RecoveryCost cost = RecoveryCost.standard,
  }) async {
    final salt = randomBytes(16);
    final key = await _recoveryKey(secret, salt, cost);
    final box = await _aead.encrypt(
      utf8.encode(
        jsonEncode({
          'identity': base64Encode(identity._seed),
          'generation': identity.generation,
          'recovery': base64Encode(recovery._seed),
        }),
      ),
      secretKey: key,
      nonce: randomBytes(12),
      aad: _recoveryContext(account, recovery.id),
    );
    return (salt: salt, cost: cost, wrapped: box.concatenation());
  }

  static Future<RecoveredKeys> unwrapRecovery({
    required String secret,
    required String account,
    required String recoveryDevice,
    required RecoveryBlob blob,
  }) async {
    final key = await _recoveryKey(secret, blob.salt, blob.cost);
    final List<int> plain;
    try {
      plain = await _aead.decrypt(
        SecretBox.fromConcatenation(
          blob.wrapped,
          nonceLength: 12,
          macLength: 16,
        ),
        secretKey: key,
        aad: _recoveryContext(account, recoveryDevice),
      );
    } on SecretBoxAuthenticationError {
      throw const E2eeFailure('Check the recovery secret and try again.');
    }
    final data = jsonDecode(utf8.decode(plain)) as Map;
    return (
      identitySeed: base64Decode(data['identity'] as String),
      generation: data['generation'] as int,
      recoveryDevice: recoveryDevice,
      recoverySeed: base64Decode(data['recovery'] as String),
    );
  }

  // Fingerprints -----------------------------------------------------------

  static Future<List<int>> _digest(String label, List<int> key) async =>
      (await Sha256().hash([...utf8.encode(label), ...key])).bytes;

  static String _digits(List<int> hash, int groups) => [
    for (var i = 0; i < groups; i++)
      (((hash[i * 4] << 24) |
                  (hash[i * 4 + 1] << 16) |
                  (hash[i * 4 + 2] << 8) |
                  hash[i * 4 + 3]) %
              100000)
          .toString()
          .padLeft(5, '0'),
  ].join(' ');

  /// A short code for one device key, compared when approving a device.
  static Future<String> deviceCode(List<int> encPublic) async =>
      _digits(await _digest('miyori-e2ee/v1/device-code', encPublic), 4);

  /// The couple's safety number: 12 groups of five digits that both
  /// partners see identically while neither identity key has changed.
  static Future<String> safetyNumber(
    String accountA,
    List<int> signA,
    String accountB,
    List<int> signB,
  ) async {
    final ordered = accountA.compareTo(accountB) <= 0
        ? [(accountA, signA), (accountB, signB)]
        : [(accountB, signB), (accountA, signA)];
    final parts = <String>[];
    for (final (account, key) in ordered) {
      parts.add(
        _digits(await _digest('miyori-e2ee/v1/safety\n$account\n', key), 6),
      );
    }
    return parts.join(' ');
  }
}

/// Whether a record's content may be shown. Only the server decides release:
/// content is visible once the server returned its ciphertext and the
/// server's clock (not this device's) has passed the release time.
bool sealedContentVisible({
  required bool serverReleased,
  required bool hasCiphertext,
  required DateTime? releaseAt,
  required DateTime serverNow,
}) =>
    serverReleased &&
    hasCiphertext &&
    (releaseAt == null || !releaseAt.isAfter(serverNow));
