import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miyori/core/backup.dart';
import 'package:miyori/core/domain.dart';
import 'package:miyori/core/letters_capsules.dart';
import 'package:miyori/core/model.dart';
import 'package:miyori/core/storage.dart';
import 'package:miyori/ui/design.dart';
import 'package:miyori/ui/post.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const password = 'orchid lantern summer 534';
const letterId = '11111111-2222-4333-8444-555555555555';
const userId = '99999999-2222-4333-8444-555555555555';

Entry _entry(
  String kind,
  Json data, {
  String owner = userId,
  String scope = 'shared',
  DateTime? releaseAt,
}) => Entry(
  id: letterId,
  kind: kind,
  owner: owner,
  data: data,
  scope: scope,
  releaseAt: releaseAt,
  updated: DateTime.utc(2026, 1, 2),
  operation: letterId,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  group('validators stay backward compatible', () {
    test('legacy letters and capsules without the new fields validate', () {
      expect(validLetter({'title': 'Hi', 'body': 'Hello'}), isTrue);
      expect(validCapsule({'title': 'Someday'}), isTrue);
    });

    test('new letter fields are checked', () {
      expect(
        validLetter({
          replyToKey: letterId,
          replyTitleKey: 'Hello',
          createdKey: '2026-12-01T10:00:00.000Z',
        }),
        isTrue,
      );
      expect(validLetter({replyToKey: 'not-an-id'}), isFalse);
      expect(validLetter({createdKey: 'yesterday'}), isFalse);
      expect(validLetter({replyTitleKey: 'x' * 171}), isFalse);
    });

    test('new capsule fields are checked', () {
      for (final recipient in capsuleRecipients) {
        expect(validCapsule({recipientKey: recipient}), isTrue);
      }
      expect(validCapsule({recipientKey: 'Everyone'}), isFalse);
      expect(
        validCapsule({
          responsesKey: {
            userId: {'text': 'Thank you', 'at': '2026-12-01T10:00:00Z'},
          },
        }),
        isTrue,
      );
      expect(
        validCapsule({
          responsesKey: {
            userId: {'text': '  ', 'at': '2026-12-01T10:00:00Z'},
          },
        }),
        isFalse,
      );
      expect(
        validCapsule({
          responsesKey: {
            'me': {'text': 'Hi', 'at': '2026-12-01T10:00:00Z'},
          },
        }),
        isFalse,
      );
    });
  });

  test('letter states follow draft, schedule, owner and opening', () {
    final now = DateTime.utc(2026, 6, 1);
    final future = now.add(const Duration(days: 3));
    LetterState state(Entry e, {bool opened = false, String me = 'me'}) =>
        letterState(e, me: me, opened: opened, now: now);
    expect(state(_entry('letter', {}, scope: 'private')), LetterState.draft);
    expect(
      state(_entry('letter', {}, releaseAt: future)),
      LetterState.scheduled,
    );
    expect(state(_entry('letter', {'sealed': true})), LetterState.scheduled);
    expect(state(_entry('letter', {}), me: userId), LetterState.saved);
    expect(state(_entry('letter', {})), LetterState.ready);
    expect(state(_entry('letter', {}), opened: true), LetterState.opened);
  });

  test('capsule states, recipients, responses and memory data', () {
    final now = DateTime.utc(2026, 6, 1);
    final sealed = _entry('capsule', {
      'title': 'For us',
    }, releaseAt: now.add(const Duration(days: 1)));
    CapsuleState state(Entry e, {bool opened = false, bool archived = false}) =>
        capsuleState(e, opened: opened, archived: archived, now: now);
    expect(state(sealed), CapsuleState.sealed);
    expect(state(sealed, archived: true), CapsuleState.archived);
    final due = _entry('capsule', {
      'title': 'For us',
      'body': 'Hello',
      'promises': 'More picnics',
      'media': ['$letterId.jpg'],
    }, releaseAt: now.subtract(const Duration(days: 1)));
    expect(state(due), CapsuleState.ready);
    expect(state(due, opened: true), CapsuleState.opened);

    expect(capsuleRecipient(const {}), CapsuleRecipient.both);
    expect(capsuleRecipient({recipientKey: recipientMe}), CapsuleRecipient.me);

    final responded = capsuleWithResponse(due, userId, ' We kept it! ');
    expect(validCapsule(responded), isTrue);
    expect((responded[responsesKey] as Map)[userId]['text'], 'We kept it!');
    // Legacy capsules get their creation date backfilled from the record.
    expect(responded[createdKey], due.updated.toIso8601String());
    final cleared = capsuleWithResponse(
      _entry('capsule', responded),
      userId,
      '',
    );
    expect(cleared[responsesKey], isEmpty);

    final memory = capsuleMemoryData(due);
    expect(memory['title'], 'For us');
    expect(memory['body'], 'Hello\n\nMore picnics');
    expect(memory['date'], dayKey(due.updated.toLocal()));
    expect(memory['media'], ['$letterId.jpg']);
    expect(memory[memorySourceKey], due.id);
  });

  test('a reply links to the original letter', () {
    final original = _entry('letter', {'title': 'Good morning'});
    final reply = letterReplyInitial(original);
    expect(reply['title'], 'Re: Good morning');
    expect(reply[replyToKey], original.id);
    expect(validLetter(reply), isTrue);
    expect(stampCreated(reply)[createdKey], isA<String>());
    expect(
      stampCreated({createdKey: '2026-01-01T00:00:00Z'})[createdKey],
      '2026-01-01T00:00:00Z',
    );
  });

  test('time zone label names an offset', () {
    expect(timeZoneLabel(DateTime.now()), contains('UTC'));
  });

  test('reply, recipient and response fields survive a transfer', () async {
    final root = await Directory.systemTemp.createTemp('miyori-letters-');
    addTearDown(() => root.delete(recursive: true));
    final a = await _world(root, 'a');
    final b = await _world(root, 'b');
    await a.localSpace('An', 'Minh', DateTime(2024));
    await b.localSpace('Minh', 'An', DateTime(2024));
    final letter = await a.save(
      'letter',
      stampCreated({
        'title': 'Re: Hello',
        'body': 'Back at you',
        replyToKey: letterId,
        replyTitleKey: 'Hello',
      }),
    );
    final opened = await a.save('capsule', {
      'title': 'Last year',
      recipientKey: recipientPartner,
    }, releaseAt: DateTime.now().toUtc().subtract(const Duration(hours: 1)));
    final capsule = await a.save(
      'capsule',
      capsuleWithResponse(opened, a.me, 'So sweet'),
      id: opened.id,
    );
    final file = await writePackage(
      vault: a.vault,
      working: await root.createTemp('export-'),
      password: password,
      purpose: PackagePurpose.transfer,
      spaceId: a.space!.id,
      author: a.me,
      recipient: a.exchangePeer,
      entries: [letter, capsule],
    );
    final pack = await readPackage(file.path, root, password: password);
    try {
      expect((await b.importPackage(pack)).applied, 2);
    } finally {
      await pack.dispose();
    }
    final received = b.entry(letter.id)!;
    expect(received.data[replyToKey], letterId);
    expect(received.data[replyTitleKey], 'Hello');
    expect(createdAt(received), createdAt(letter));
    final gotCapsule = b.entry(capsule.id)!;
    expect(capsuleRecipient(gotCapsule.data), CapsuleRecipient.partner);
    expect((gotCapsule.data[responsesKey] as Map)[a.me]['text'], 'So sweet');
  });

  testWidgets('capsules are grouped and a sealed one can be cancelled', (
    tester,
  ) async {
    final (world, root) = (await tester.runAsync(() async {
      final root = await Directory.systemTemp.createTemp('miyori-capsules-');
      final world = await _world(root, 'w', tearDown: false);
      await world.localSpace('Ari', 'June', DateTime(2024));
      final now = DateTime.now().toUtc();
      await world.save('capsule', {
        'title': 'Sealed one',
      }, releaseAt: now.add(const Duration(days: 30)));
      await world.save('capsule', {
        'title': 'Ready one',
      }, releaseAt: now.subtract(const Duration(days: 1)));
      final archived = await world.save('capsule', {
        'title': 'Old one',
      }, releaseAt: now.subtract(const Duration(days: 2)));
      await world.setting('archive/${archived.id}', true);
      return (world, root);
    }))!;
    addTearDown(() async {
      world.dispose();
      await world.vault.db.close();
      await root.delete(recursive: true);
    });
    tester.view.physicalSize = const Size(480, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      WorldScope(
        world: world,
        child: MaterialApp(
          theme: miyoriTheme(Brightness.light),
          home: const Capsules(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Sealed'), findsOneWidget);
    expect(find.text('Ready to open'), findsOneWidget);
    expect(find.text('Archived'), findsOneWidget);
    expect(find.text('Opened'), findsNothing);
    expect(find.textContaining('For: Both of us'), findsNWidgets(3));

    await tester.tap(find.text('Sealed one'));
    await tester.pumpAndSettle();
    expect(find.textContaining('tamper-proof'), findsWidgets);
    await tester.tap(find.byTooltip('Cancel capsule'));
    await tester.pumpAndSettle();
    expect(find.text('Cancel this capsule?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Cancel capsule'));
    for (
      var i = 0;
      i < 40 && world.list('capsule').any((e) => e.title == 'Sealed one');
      i++
    ) {
      await tester.pump(const Duration(milliseconds: 20));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
    }
    await tester.pumpAndSettle();
    expect(
      world.list('capsule').map((e) => e.title),
      isNot(contains('Sealed one')),
    );
    expect(find.text('Sealed'), findsNothing);
  });

  testWidgets('a received letter shows its dates and offers a reply', (
    tester,
  ) async {
    final (world, root, id) = (await tester.runAsync(() async {
      final root = await Directory.systemTemp.createTemp('miyori-reply-');
      final sender = await _world(root, 'sender', tearDown: false);
      final world = await _world(root, 'w', tearDown: false);
      await sender.localSpace('Minh', 'Ari', DateTime(2024));
      await world.localSpace('Ari', 'Minh', DateTime(2024));
      final letter = await sender.save(
        'letter',
        stampCreated({'title': 'Hello', 'body': 'Thinking of you'}),
      );
      final file = await writePackage(
        vault: sender.vault,
        working: await root.createTemp('export-'),
        password: password,
        purpose: PackagePurpose.transfer,
        spaceId: sender.space!.id,
        author: sender.me,
        entries: [letter],
      );
      final pack = await readPackage(file.path, root, password: password);
      await world.importPackage(pack);
      await pack.dispose();
      sender.dispose();
      await sender.vault.db.close();
      return (world, root, letter.id);
    }))!;
    addTearDown(() async {
      world.dispose();
      await world.vault.db.close();
      await root.delete(recursive: true);
    });
    tester.view.physicalSize = const Size(480, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      WorldScope(
        world: world,
        child: MaterialApp(
          theme: miyoriTheme(Brightness.light),
          home: const Letters(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Ready to open'), findsOneWidget);
    await tester.tap(find.text('Hello'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Written on'), findsOneWidget);
    expect(find.text('From Minh'), findsOneWidget);
    await tester.runAsync(() async {
      await tester.tap(find.text('Open envelope'));
      await tester.pump();
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    // Marked as opened already, but the envelope opens on screen first.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(world.list('opened'), hasLength(1));
    expect(find.byType(Envelope), findsOneWidget);
    expect(find.text('Thinking of you'), findsNothing);
    await tester.pumpAndSettle();
    expect(find.byType(Envelope), findsNothing);
    expect(find.text('Thinking of you'), findsOneWidget);
    expect(find.textContaining('Opened on'), findsOneWidget);
    expect(world.list('opened').single.data['parent'], id);
    final reply = find.text('Reply with a letter');
    await tester.scrollUntilVisible(
      reply,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.runAsync(() async {
      await tester.tap(reply);
      await tester.pump();
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pumpAndSettle();
    expect(find.text('Re: Hello'), findsOneWidget);
    expect(find.textContaining('tamper-proof'), findsOneWidget);
  });

  for (final still in [false, true]) {
    testWidgets(
      'a capsule ${still ? 'opens at once with reduced motion' : 'pops its cork before it shows the inside'}',
      (tester) async {
        final (world, root, id) = (await tester.runAsync(() async {
          final root = await Directory.systemTemp.createTemp('miyori-cork-');
          final world = await _world(root, 'w', tearDown: false);
          await world.localSpace('Ari', 'Bao', DateTime(2024));
          final capsule = await world.save(
            'capsule',
            {'title': 'For us', 'body': 'You make every day better'},
            releaseAt: DateTime.now().toUtc().subtract(
              const Duration(minutes: 1),
            ),
          );
          return (world, root, capsule.id);
        }))!;
        addTearDown(() async {
          world.dispose();
          await world.vault.db.close();
          await root.delete(recursive: true);
        });
        tester.view.physicalSize = const Size(480, 1400);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          WorldScope(
            world: world,
            child: MaterialApp(
              theme: miyoriTheme(Brightness.light),
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(disableAnimations: still),
                child: child!,
              ),
              home: CapsuleDetail(id),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.runAsync(() async {
          await tester.tap(find.text('Open capsule'));
          await tester.pump();
          await Future<void>.delayed(const Duration(milliseconds: 200));
        });
        await tester.pump();
        if (!still) {
          await tester.pump(const Duration(milliseconds: 900));
          expect(world.list('opened'), hasLength(1));
          expect(find.byType(Treasure), findsOneWidget);
          expect(find.text('You make every day better'), findsNothing);
        }
        await tester.pumpAndSettle();
        expect(find.byType(Treasure), findsNothing);
        expect(find.text('You make every day better'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }
}

Future<World> _world(
  Directory root,
  String name, {
  bool tearDown = true,
}) async {
  final vault = await Vault.open(
    databaseFactoryFfi,
    '${root.path}/$name',
    SecretKey(newKey()),
  );
  final world = World(vault);
  await world.initialize(tick: false);
  if (tearDown) {
    addTearDown(() async {
      world.dispose();
      await vault.db.close();
    });
  }
  return world;
}
