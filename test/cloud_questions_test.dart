import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:miyori/core/cloud_questions.dart';
import 'package:miyori/core/domain.dart';
import 'package:miyori/core/storage.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _account = '10000000-0000-4000-8000-000000000001';
const _partner = '10000000-0000-4000-8000-000000000002';
const _room = '10000000-0000-4000-8000-000000000003';
const _today = '2026-12-08';

void main() {
  sqfliteFfiInit();

  test('keeps drafts encrypted and isolated, then reuses the submission ID after reconnect', () async {
    final directory = await Directory.systemTemp.createTemp('miyori-questions');
    final vault = await Vault.open(
      databaseFactoryFfi,
      directory.path,
      SecretKey(newKey()),
    );
    final operations = <String>[];
    var posted = false;
    var connected = true;
    Future<Json> request(String name, Json params) async {
      if (name == 'question_submit') {
        operations.add(params['operation'] as String);
        if (!connected) throw const SocketException('Offline');
        posted = true;
        return {'status': 'submitted'};
      }
      return {
        'today': _today,
        'timezone': 'Asia/Ho_Chi_Minh',
        'prompt_id': 7,
        'days': [
          {
            'day': _today,
            'prompt_id': 7,
            'my_answer': posted ? 'Our picnic' : null,
            'partner_answer': 'The Sunday walk',
            'partner_submitted': true,
          },
        ],
      };
    }

    CloudQuestions create() =>
        CloudQuestions(vault: vault, request: request, wake: (_) {})
          ..viewers = 1;
    final initial = create();
    final recovered = create();
    addTearDown(() async {
      initial.dispose();
      recovered.dispose();
      await vault.db.close();
      await directory.delete(recursive: true);
    });
    initial.scope(_account, _room);
    await initial.refresh();
    expect(initial.today?.partnerSubmitted, isTrue);
    expect(initial.today?.partner, isNull);
    await initial.save(_today, 'Our picnic', submit: false);
    await initial.refresh();
    expect(operations, isEmpty);
    expect(
      (await vault.db.query('settings')).toString(),
      isNot(contains('Our picnic')),
    );
    recovered.scope(_partner, _room);
    await recovered.refresh();
    expect(recovered.draft(_today), isNull);
    recovered.scope(_account, _room);
    await recovered.refresh();
    expect(recovered.draft(_today)?.body, 'Our picnic');
    connected = false;
    await recovered.save(_today, 'Our picnic', submit: true);
    await recovered.refresh();
    expect(recovered.draft(_today)?.retryAt, isNotNull);
    expect(operations, hasLength(1));
    connected = true;
    await recovered.save(_today, 'Our picnic', submit: true);
    await recovered.refresh();
    expect(operations, [operations.first, operations.first]);
    expect(recovered.draft(_today), isNull);
    expect(recovered.today?.mine, 'Our picnic');
    expect(recovered.today?.partner, 'The Sunday walk');
    recovered.scope(null, null);
    expect(recovered.today, isNull);
  });

  test('a sent answer never looks unsent while the day reloads', () async {
    final directory = await Directory.systemTemp.createTemp('miyori-answer');
    final vault = await Vault.open(
      databaseFactoryFfi,
      directory.path,
      SecretKey(newKey()),
    );
    var lists = 0;
    final questions = CloudQuestions(
      vault: vault,
      request: (name, params) async {
        if (name == 'question_submit') return {'status': 'submitted'};
        if (lists++ > 0) throw const SocketException('Offline');
        return {
          'today': _today,
          'timezone': 'UTC',
          'prompt_id': 7,
          'days': [
            {'day': _today, 'prompt_id': 7, 'partner_submitted': true},
          ],
        };
      },
      wake: (_) {},
    )..viewers = 1;
    addTearDown(() async {
      questions.dispose();
      await vault.db.close();
      await directory.delete(recursive: true);
    });
    questions.scope(_account, _room);
    await questions.refresh();
    var unsent = false;
    await questions.save(_today, 'Our picnic', submit: true);
    questions.addListener(() {
      unsent |=
          questions.draft(_today) == null && questions.today?.mine == null;
    });
    await questions.refresh();
    expect(unsent, isFalse);
    expect(questions.today?.mine, 'Our picnic');
    expect(questions.today?.partnerSubmitted, isTrue);
  });
}
