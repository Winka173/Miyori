import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

/// Miyori encrypted package v1. The authenticated header binds every chunk
/// to its package, position and declared plaintext length.
abstract final class BackupCrypto {
  static const suffix = 'miyori';
  static const maxBytes = 512 * 1024 * 1024;
  static const _chunk = 1024 * 1024;
  static const _tag = 16;
  static const _headerBytes = 40;
  static const _rounds = 600000;
  static final _magic = ascii.encode('MIYORI01');

  static Future<bool> isEncrypted(String path) async {
    final source = await File(path).open();
    try {
      final bytes = await source.read(_magic.length);
      return _matchesMagic(bytes);
    } finally {
      await source.close();
    }
  }

  static bool _matchesMagic(Uint8List bytes) =>
      bytes.length >= _magic.length &&
      List.generate(
        _magic.length,
        (i) => bytes[i] == _magic[i],
      ).every((value) => value);

  static Future<void> seal(String input, String output, String password) {
    if (password.runes.length < 12 || utf8.encode(password).length > 1024) {
      throw const FormatException(
        'Use a passphrase of at least 12 characters.',
      );
    }
    return Isolate.run(() => _process(input, output, password, encrypt: true));
  }

  static Future<void> open(String input, String output, String password) {
    if (utf8.encode(password).length > 1024) {
      throw const FormatException('The passphrase is too long.');
    }
    return Isolate.run(() => _process(input, output, password, encrypt: false));
  }

  static Future<void> _process(
    String input,
    String output,
    String password, {
    required bool encrypt,
  }) async {
    final source = File(input).openSync();
    RandomAccessFile? target;
    var finished = false;
    try {
      final total = source.lengthSync();
      final header = encrypt ? _header(total) : source.readSync(_headerBytes);
      if (header.length != _headerBytes || !_matchesMagic(header)) {
        throw const FormatException('Unsupported Miyori package.');
      }
      final size = ByteData.sublistView(header).getUint64(32);
      final count = (size + _chunk - 1) ~/ _chunk;
      if (size < 1 ||
          size > maxBytes ||
          (!encrypt && total != _headerBytes + size + count * _tag)) {
        throw const FormatException(
          'The package size is invalid or incomplete.',
        );
      }
      final key =
          await Pbkdf2(
            macAlgorithm: Hmac.sha256(),
            iterations: _rounds,
            bits: 256,
          ).deriveKey(
            secretKey: SecretKey(utf8.encode(password)),
            nonce: header.sublist(8, 24),
          );
      final cipher = AesGcm.with256bits();
      target = File(output).openSync(mode: FileMode.write);
      if (encrypt) target.writeFromSync(header);
      for (var index = 0; index < count; index++) {
        final plainLength = min(_chunk, size - index * _chunk);
        final nonce = Uint8List(12)..setRange(0, 8, header, 24);
        ByteData.sublistView(nonce).setUint32(8, index);
        final aad = Uint8List(_headerBytes + 4)..setAll(0, header);
        ByteData.sublistView(aad).setUint32(_headerBytes, index);
        final countBytes = plainLength + (encrypt ? 0 : _tag);
        final bytes = source.readSync(countBytes);
        if (bytes.length != countBytes) {
          throw const FormatException('The package is incomplete.');
        }
        if (encrypt) {
          final box = await cipher.encrypt(
            bytes,
            secretKey: key,
            nonce: nonce,
            aad: aad,
          );
          target.writeFromSync(box.cipherText);
          target.writeFromSync(box.mac.bytes);
        } else {
          final plaintext = await cipher.decrypt(
            SecretBox(
              Uint8List.sublistView(bytes, 0, plainLength),
              nonce: nonce,
              mac: Mac(Uint8List.sublistView(bytes, plainLength)),
            ),
            secretKey: key,
            aad: aad,
          );
          target.writeFromSync(plaintext);
        }
      }
      target.flushSync();
      finished = true;
    } on SecretBoxAuthenticationError {
      throw const FormatException(
        'The passphrase is incorrect or the file has changed.',
      );
    } finally {
      source.closeSync();
      target?.closeSync();
      if (!finished && target != null && File(output).existsSync()) {
        File(output).deleteSync();
      }
    }
  }

  static Uint8List _header(int length) {
    final random = Random.secure();
    final bytes = Uint8List(_headerBytes)
      ..setAll(0, _magic)
      ..setRange(8, 32, List.generate(24, (_) => random.nextInt(256)));
    ByteData.sublistView(bytes).setUint64(32, length);
    return bytes;
  }
}
