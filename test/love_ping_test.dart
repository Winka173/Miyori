import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:miyori/core/cloud_love.dart';
import 'package:miyori/core/domain.dart';
import 'package:miyori/core/storage.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _account = '20000000-0000-4000-8000-000000000001';
const _room = '20000000-0000-4000-8000-000000000003';
const _partnerPing = '30000000-0000-4000-8000-000000000001';

void main() {
  sqfliteFfiInit();

  test('ten presets keep their server codes and unknown codes read gently', () {
    expect(LoveSignal.values.map((signal) => signal.name), [
      'hug',
      'kiss',
      'miss',
      'thinking',
      'love',
      'morning',
      'night',
      'proud',
      'call',
      'coming',
    ]);
    expect(LoveSignal.parse('coming'), LoveSignal.coming);
    expect(LoveSignal.parse('fireworks'), LoveSignal.thinking);
    expect(LoveSignal.parse(null), LoveSignal.thinking);
  });

  test('notes are cleaned of control characters and capped at 80', () {
    expect(cleanLoveNote(null), isNull);
    expect(cleanLoveNote('  \n\t '), isNull);
    expect(cleanLoveNote(' On my\nway\u0007 '), 'On my way');
    expect(cleanLoveNote('Hi \u202eevil\u2066'), 'Hi evil');
    expect(cleanLoveNote('Nhớ  em\r\nlắm'), 'Nhớ em lắm');
    final emoji = '💛' * loveNoteLimit;
    expect(cleanLoveNote(emoji), emoji);
    expect(() => cleanLoveNote('a' * 81), throwsFormatException);
  });

  test(
    'a queued note stays encrypted, is sent once and comes back in history',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'miyori-love-note',
      );
      final vault = await Vault.open(
        databaseFactoryFfi,
        directory.path,
        SecretKey(newKey()),
      );
      final sent = <Json>[];
      final lists = <Json>[];
      Future<Object?> request(String action, Json data) async {
        if (action == 'ping_send') {
          sent.add(data);
          return {'status': 'sent'};
        }
        lists.add(data);
        return {
          'recent': [
            {
              'id': _partnerPing,
              'signal': 'proud',
              'reply_to': null,
              'released_at': '2026-12-10T08:00:00Z',
              'mine': false,
              'note': 'Tự hào về anh',
            },
            {
              'id': '30000000-0000-4000-8000-000000000002',
              'signal': 'call',
              'reply_to': null,
              'released_at': '2026-12-10T07:00:00Z',
              'mine': true,
              'note': null,
            },
          ],
          'scheduled': [],
        };
      }

      final love = CloudLove(vault: vault, request: request, wake: (_) {});
      addTearDown(() async {
        love.dispose();
        await vault.db.close();
        await directory.delete(recursive: true);
      });
      love.scope(_account, _room);
      await expectLater(
        love.add(LoveSignal.coming, note: 'x' * 81),
        throwsFormatException,
      );
      await love.add(LoveSignal.coming, note: ' Almost\nhome ');
      expect(love.pending.single.note, 'Almost home');
      final raw = await vault.db.query('settings');
      expect(raw.toString(), isNot(contains('Almost home')));

      love.viewers++;
      await love.refresh();
      expect(sent.single['preset'], 'coming');
      expect(sent.single['message'], 'Almost home');
      expect(love.pending, isEmpty);
      expect(lists.last['presets'], 2);
      expect(love.recent.first.signal, LoveSignal.proud);
      expect(love.recent.first.note, 'Tự hào về anh');
      expect(love.recent.last.note, isNull);

      await love.add(LoveSignal.love, reply: _partnerPing);
      await love.refresh();
      expect(sent.last['reply'], _partnerPing);
      expect(sent.last.containsKey('message'), isFalse);
    },
  );
}
