import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miyori/core/backup.dart';
import 'package:miyori/core/cloud_sealed.dart' show e2eeSyncEnabled;
import 'package:miyori/core/couple_journal.dart';
import 'package:miyori/core/domain.dart';
import 'package:miyori/core/model.dart';
import 'package:miyori/core/storage.dart';
import 'package:miyori/core/voice.dart';
import 'package:miyori/ui/design.dart';
import 'package:miyori/ui/voice.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _password = 'orchid lantern summer 534';
final _recordButton = find.byKey(const ValueKey('voice-record'));
final _status = find.byKey(const ValueKey('voice-status'));

String _statusText(WidgetTester tester) =>
    tester.widget<Text>(_status).data ?? '';

class _FakeRecorder implements VoiceRecorderBackend {
  _FakeRecorder({this.granted = true, this.startError});

  bool granted;
  Object? startError;
  String? path;
  int pauses = 0, resumes = 0, cancels = 0;
  final levelsOut = StreamController<double>.broadcast();

  @override
  Future<bool> hasPermission({required bool request}) async => granted;

  @override
  Future<void> start(String path) async {
    final error = startError;
    if (error != null) throw error;
    this.path = path;
    File(path).writeAsBytesSync(List.filled(64, 7));
  }

  @override
  Future<void> pause() async => pauses++;
  @override
  Future<void> resume() async => resumes++;
  @override
  Future<String?> stop() async => path;
  @override
  Future<void> cancel() async {
    cancels++;
    final file = path == null ? null : File(path!);
    if (file != null && file.existsSync()) file.deleteSync();
  }

  @override
  Stream<double> levels() => levelsOut.stream;
  @override
  Future<void> dispose() => levelsOut.close();
}

Future<World> _world(Directory root, String name) async {
  final vault = await Vault.open(
    databaseFactoryFfi,
    '${root.path}/$name',
    SecretKey(newKey()),
  );
  final world = World(vault);
  await world.initialize(tick: false);
  return world;
}

Future<void> _close(World world) async {
  world.dispose();
  await world.vault.db.close();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  group('VoiceTake', () {
    test('records, pauses, resumes and stops with measures', () {
      final take = VoiceTake();
      expect(take.phase, VoicePhase.ready);
      expect(take.live, isFalse);
      take.begin();
      expect(take.phase, VoicePhase.recording);
      take
        ..addLevel(.4)
        ..addLevel(2)
        ..addLevel(double.nan);
      expect(take.levels, [.4, 1.0, 0.0]);
      for (var i = 0; i < 12; i++) {
        expect(take.advance(const Duration(milliseconds: 100)), isFalse);
      }
      expect(take.pause(), isTrue);
      expect(take.phase, VoicePhase.paused);
      expect(take.live, isTrue);
      // A paused take neither counts time nor stores levels.
      expect(take.advance(const Duration(seconds: 5)), isFalse);
      take.addLevel(.9);
      expect(take.elapsed, const Duration(milliseconds: 1200));
      expect(take.levels, hasLength(3));
      expect(take.pause(), isFalse);
      expect(take.resume(), isTrue);
      expect(take.resume(), isFalse);
      final measures = take.stop();
      expect(take.phase, VoicePhase.review);
      expect(measures!.durationMs, 1200);
      expect(measures.waveform, [40, 100, 0]);
      expect(validWaveform(measures.waveform), isTrue);
      expect(take.stop(), isNull);
    });

    test('a short take goes back to empty', () {
      final take = VoiceTake()..begin();
      take.advance(const Duration(milliseconds: 500));
      expect(take.stop(), isNull);
      expect(take.phase, VoicePhase.ready);
      expect(take.elapsed, Duration.zero);
    });

    test('the limit stops the take and warns before it', () {
      final take = VoiceTake(limit: const Duration(seconds: 20))..begin();
      expect(take.nearLimit, isFalse);
      take.advance(const Duration(seconds: 6));
      expect(take.nearLimit, isTrue);
      expect(take.remaining, const Duration(seconds: 14));
      expect(take.advance(const Duration(seconds: 30)), isTrue);
      expect(take.elapsed, const Duration(seconds: 20));
      expect(take.remaining, Duration.zero);
      take.pause();
      expect(take.resume(), isFalse, reason: 'no time left to record');
      expect(take.stop()!.durationMs, 20000);
      expect(VoiceTake().limit, voiceMaxDuration);
    });

    test('permission, issues and reset', () {
      final take = VoiceTake()..needPermission();
      expect(take.phase, VoicePhase.rationale);
      take.fail(MicIssue.blocked);
      expect(take.phase, VoicePhase.issue);
      expect(take.issue, MicIssue.blocked);
      take.begin();
      expect(take.issue, isNull);
      take.needPermission();
      expect(take.phase, VoicePhase.recording, reason: 'ignored while live');
      take
        ..addLevel(.5)
        ..reset();
      expect(take.phase, VoicePhase.ready);
      expect(take.levels, isEmpty);
    });

    test('the live meter keeps the latest levels', () {
      final take = VoiceTake()..begin();
      for (var i = 0; i < 50; i++) {
        take.addLevel(i / 100);
      }
      expect(take.recent(), hasLength(40));
      expect(take.recent().first, .1);
      expect(take.recent(5), [.45, .46, .47, .48, .49]);
    });
  });

  group('recording problems', () {
    test('errors map to what the user can do', () {
      expect(
        micIssueFor(MissingPluginException('no recorder')),
        MicIssue.unavailable,
      );
      expect(
        micIssueFor(
          PlatformException(code: 'record', message: 'Microphone is busy'),
        ),
        MicIssue.busy,
      );
      expect(
        micIssueFor(
          PlatformException(
            code: 'record',
            message: 'The operation could not be completed. (OSStatus error 561017449.)',
          ),
        ),
        MicIssue.busy,
      );
      expect(
        micIssueFor(
          const FileSystemException(
            'Cannot create file',
            '/tmp/take.m4a',
            OSError('No space left on device', 28),
          ),
        ),
        MicIssue.storage,
      );
      expect(
        micIssueFor(Exception('database or disk is full')),
        MicIssue.storage,
      );
      expect(micIssueFor(StateError('odd')), MicIssue.failed);
      expect(isStorageFull(const VoiceStorageFull()), isTrue);
      expect(isStorageFull(const FormatException('bad')), isFalse);
      for (final issue in MicIssue.values) {
        expect(micIssueMessage(issue), isNotEmpty);
      }
    });

    test('a kept recording can stay in place until the entry saves', () async {
      final root = await Directory.systemTemp.createTemp('miyori-vd-');
      final world = await _world(root, 'w');
      addTearDown(() async {
        await _close(world);
        await root.delete(recursive: true);
      });
      final take = File('${root.path}/take.m4a')
        ..writeAsBytesSync(List.filled(32, 1));
      final name = await storeVoiceRecording(
        world.vault,
        take.path,
        removeSource: false,
      );
      expect(take.existsSync(), isTrue);
      expect(world.vault.file(name).lengthSync(), 32);
      final empty = File('${root.path}/empty.m4a')..writeAsBytesSync([]);
      await expectLater(
        storeVoiceRecording(world.vault, empty.path),
        throwsA(isA<FormatException>()),
      );
    });
  });

  group('privacy and backups', () {
    test(
      'a private voice entry is backed up with its recording, never sent',
      () async {
        final root = await Directory.systemTemp.createTemp('miyori-vd-');
        final world = await _world(root, 'w');
        addTearDown(() async {
          await _close(world);
          await root.delete(recursive: true);
        });
        await world.localSpace('An', 'Minh', DateTime(2024));
        final take = File('${root.path}/take.m4a')
          ..writeAsBytesSync(List.filled(96, 5));
        final name = await storeVoiceRecording(world.vault, take.path);
        final entry = await world.save(
          'journal',
          voiceDiaryData(
            media: name,
            durationMs: 4000,
            waveform: const [10, 60, 30],
            title: 'Night thoughts',
            mood: 'Calm',
          ),
          personal: true,
        );
        expect(entry.isPrivate, isTrue);
        expect(validJournal(entry), isTrue);
        expect(canTransfer(entry), isFalse);
        expect(canSendTransfer(entry, world.me), isFalse);
        expect(canBackUp(entry, world.me), isTrue);
        expect(
          canBackUp(entry, '99999999-2222-4333-8444-555555555555'),
          isFalse,
        );
        // Encrypted cloud sync is off in 1.0; private entries never qualify.
        expect(e2eeSyncEnabled, isFalse);

        await expectLater(
          writePackage(
            vault: world.vault,
            working: await root.createTemp('send-'),
            password: _password,
            purpose: PackagePurpose.transfer,
            spaceId: world.space!.id,
            author: world.me,
            recipient: world.exchangePeer,
            entries: [entry],
          ),
          throwsA(isA<FormatException>()),
        );

        final backup = await writePackage(
          vault: world.vault,
          working: await root.createTemp('backup-'),
          password: _password,
          purpose: PackagePurpose.backup,
          spaceId: world.space!.id,
          author: world.me,
          entries: (await world.vault.readAll())
              .where((e) => canBackUp(e, world.me))
              .toList(),
        );
        final pack = await readPackage(backup.path, root, password: _password);
        try {
          final restored = pack.entries.singleWhere((e) => e.id == entry.id);
          expect(restored.isPrivate, isTrue);
          expect(restored.data['entryType'], 'voice');
          expect(restored.data[voiceDurationKey], 4000);
          expect(pack.media.keys, contains(name));
          expect(File(pack.media[name]!).lengthSync(), 96);
        } finally {
          await pack.dispose();
        }
      },
    );

    test('journal entries saved before Voice Diary load unchanged', () async {
      final root = await Directory.systemTemp.createTemp('miyori-vd-');
      final first = await _world(root, 'w');
      await first.localSpace('An', 'Minh', DateTime(2024));
      final me = first.me;
      // Payloads exactly as an older build stored them.
      final diary = Entry.fromJson(
        jsonDecode('''
{"id":"0a1b2c3d-1111-4222-8333-444455556666","kind":"journal","owner":"$me",
 "scope":"private","data":{"entryType":"diary","title":"First rainy day",
 "body":"We shared an umbrella.","mood":"Happy","tags":"rain, walk",
 "date":"2025-06-01","timeZone":"ICT","createdAt":"2025-06-01T12:00:00.000Z",
 "media":[]},"operation":"0a1b2c3d-1111-4222-8333-444455556666",
 "updated":"2025-06-01T12:00:00.000Z","release_at":null,"revision":0,
 "dirty":false,"deleted":false}''') as Json,
      );
      final voice = Entry.fromJson(
        jsonDecode('''
{"id":"0a1b2c3d-1111-4222-8333-444455557777","kind":"journal","owner":"$me",
 "scope":"shared","data":{"entryType":"voice","title":"Voice Diary",
 "body":"Typed before recordings existed","date":"2025-07-02",
 "createdAt":"2025-07-02T08:00:00.000Z"},
 "operation":"0a1b2c3d-1111-4222-8333-444455557777",
 "updated":"2025-07-02T08:00:00.000Z","release_at":null,"revision":0,
 "dirty":false,"deleted":false}''') as Json,
      );
      await first.vault.commit(entries: [diary, voice]);
      first.dispose();
      final world = World(first.vault);
      await world.initialize(tick: false);
      addTearDown(() async {
        await _close(world);
        await root.delete(recursive: true);
      });
      for (final old in [diary, voice]) {
        final loaded = world.entry(old.id)!;
        expect(loaded.data, old.data);
        expect(loaded.scope, old.scope);
        expect(validJournal(loaded), isTrue);
      }
      expect(validVoiceAudio(world.entry(voice.id)!.data), isFalse);
    });
  });

  group('Voice Diary page', () {
    late _FakeRecorder fake;
    late Directory root;
    late World world;

    Future<void> settle(WidgetTester tester, [int rounds = 6]) async {
      for (var i = 0; i < rounds; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> open(
      WidgetTester tester, {
      Size size = const Size(480, 1600),
      double textScale = 1,
      bool reduceMotion = false,
      Entry? existing,
    }) async {
      root = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('miyori-vd-ui-'),
      ))!;
      world = (await tester.runAsync(() => _world(root, 'w')))!;
      await tester.runAsync(
        () => world.localSpace('An', 'Minh', DateTime(2024)),
      );
      voiceRecorderFactory = () => fake;
      voiceTemporaryDirectory = () async => root;
      addTearDown(() => voiceTemporaryDirectory = getTemporaryDirectory);
      addTearDown(() => voiceRecorderFactory = RecordVoiceBackend.new);
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        WorldScope(
          world: world,
          child: MaterialApp(
            theme: miyoriTheme(Brightness.light),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: TextScaler.linear(textScale),
                disableAnimations: reduceMotion,
              ),
              child: child!,
            ),
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: TextButton(
                    onPressed: () =>
                        page(context, VoiceDiaryPage(existing: existing)),
                    child: const Text('Open diary'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open diary'));
      await tester.pumpAndSettle();
    }

    Future<void> cleanUp(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(() async {
        await _close(world);
        await root.delete(recursive: true);
      });
    }

    Finder saveButton() => find.byKey(const ValueKey('voice-diary-save'));

    testWidgets('empty, recording, paused, review and a private save', (
      tester,
    ) async {
      fake = _FakeRecorder(granted: false);
      await open(tester);
      expect(_statusText(tester), 'No recording yet');
      expect(saveButton(), findsOneWidget);
      expect(tester.widget<CandyButton>(saveButton()).onPressed, isNull);

      // Permission is asked at the point of use.
      await tester.tap(_recordButton);
      await settle(tester, 2);
      expect(find.text('Allow microphone'), findsOneWidget);
      fake.granted = true;
      await tester.tap(find.text('Allow microphone'));
      await settle(tester, 2);
      expect(_statusText(tester), 'Recording');
      expect(find.byTooltip('Discard recording'), findsOneWidget);
      fake.levelsOut
        ..add(.3)
        ..add(.8);
      await settle(tester, 8);

      await tester.tap(find.byTooltip('Pause'));
      await settle(tester, 2);
      expect(fake.pauses, 1);
      expect(_statusText(tester), 'Recording paused');
      String clock() =>
          tester.widget<Text>(find.textContaining(' / 3:00')).data ?? '';
      final pausedAt = clock();
      await settle(tester, 5);
      expect(clock(), pausedAt, reason: 'a paused take does not count');
      await tester.tap(find.byTooltip('Resume recording'));
      await settle(tester, 6);
      expect(fake.resumes, 1);
      expect(_statusText(tester), 'Recording');

      await tester.tap(_recordButton);
      await settle(tester, 4);
      expect(find.byTooltip('Play voice note'), findsOneWidget);
      expect(find.byType(Slider), findsOneWidget, reason: 'scrub bar');
      // A stopped take is the page's at once; Save is the only step.
      expect(find.text('Keep'), findsNothing);
      await tester.pump();
      expect(find.byKey(const ValueKey('voice-diary-discard')), findsOneWidget);
      final temp = fake.path!;

      await tester.enterText(find.byType(TextField).first, 'Rainy walk');
      await tester.ensureVisible(saveButton());
      await tester.tap(saveButton());
      await tester.pump();
      expect(find.text('Saving…'), findsOneWidget);
      await settle(tester, 20);
      await tester.pumpAndSettle();

      final saved = world.list('journal').single;
      expect(saved.isPrivate, isTrue, reason: 'private by default');
      expect(saved.title, 'Rainy walk');
      expect(saved.data['entryType'], 'voice');
      expect(saved.data.containsKey('mood'), isFalse);
      expect(validJournal(saved), isTrue);
      expect(saved.data[voiceWaveformKey], [30, 80]);
      expect(
        await tester.runAsync(
          () => world.vault.file(saved.media.first).exists(),
        ),
        isTrue,
      );
      expect(await tester.runAsync(() => File(temp).exists()), isFalse);
      expect(find.text('Open diary'), findsOneWidget);
      await cleanUp(tester);
    });

    testWidgets('a take can be discarded while recording or after it stops', (
      tester,
    ) async {
      fake = _FakeRecorder();
      await open(tester);
      await tester.tap(_recordButton);
      await settle(tester, 3);
      final first = fake.path!;
      await tester.tap(find.byTooltip('Discard recording'));
      await settle(tester, 3);
      expect(fake.cancels, 1);
      expect(_statusText(tester), 'No recording yet');
      expect(await tester.runAsync(() => File(first).exists()), isFalse);
      expect(find.text('Recording discarded.'), findsOneWidget);

      await tester.tap(_recordButton);
      await settle(tester, 14);
      await tester.tap(_recordButton);
      await settle(tester, 4);
      // A stopped take is the page's at once; Save is the only step.
      expect(find.text('Keep'), findsNothing);
      await tester.pump();
      final kept = fake.path!;
      await tester.tap(find.byKey(const ValueKey('voice-diary-discard')));
      await tester.pumpAndSettle();
      expect(find.text('Discard this recording?'), findsOneWidget);
      await tester.tap(find.text('Discard').last);
      await settle(tester, 4);
      await tester.pumpAndSettle();
      expect(find.text('Open diary'), findsOneWidget, reason: 'page closed');
      expect(await tester.runAsync(() => File(kept).exists()), isFalse);
      expect(world.list('journal'), isEmpty);
      await cleanUp(tester);
    });

    testWidgets('a busy microphone and a full device explain what to do', (
      tester,
    ) async {
      fake = _FakeRecorder(
        startError: PlatformException(
          code: 'record',
          message: 'Microphone is busy',
        ),
      );
      await open(tester);
      await tester.tap(_recordButton);
      await settle(tester, 3);
      expect(find.text(micIssueMessage(MicIssue.busy)), findsOneWidget);
      expect(find.text('Open settings'), findsNothing);
      await tester.tap(find.text('Try again'));
      await tester.pump();
      expect(_statusText(tester), 'No recording yet');

      fake.startError = const FileSystemException(
        'Cannot create file',
        'take.m4a',
        OSError('No space left on device', 28),
      );
      await tester.tap(_recordButton);
      await settle(tester, 3);
      expect(find.text(micIssueMessage(MicIssue.storage)), findsOneWidget);
      expect(find.byKey(const ValueKey('voice-issue-storage')), findsOneWidget);
      await cleanUp(tester);
    });

    testWidgets('large text at 360 dp, reduced motion and screen readers', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      fake = _FakeRecorder();
      await open(
        tester,
        size: const Size(360, 800),
        textScale: 1.3,
        reduceMotion: true,
      );
      expect(find.bySemanticsLabel('Start recording'), findsOneWidget);
      expect(find.bySemanticsLabel('Input level'), findsOneWidget);
      await tester.ensureVisible(_recordButton);
      await tester.tap(_recordButton);
      await settle(tester, 14);
      expect(find.bySemanticsLabel('Stop recording'), findsOneWidget);
      expect(find.byTooltip('Pause'), findsOneWidget);
      expect(find.byTooltip('Discard recording'), findsOneWidget);
      await tester.tap(_recordButton);
      await settle(tester, 4);
      // A stopped take is the page's at once; Save is the only step.
      expect(find.text('Keep'), findsNothing);
      await tester.pump();
      await tester.ensureVisible(saveButton());
      await tester.tap(saveButton());
      await tester.pump();
      expect(find.byIcon(Icons.hourglass_top_rounded), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      await settle(tester, 20);
      await tester.pumpAndSettle();
      expect(world.list('journal'), hasLength(1));
      handle.dispose();
      await cleanUp(tester);
    });

    testWidgets('an old voice entry without a recording opens the recorder', (
      tester,
    ) async {
      fake = _FakeRecorder();
      final legacy = Entry(
        id: '0a1b2c3d-1111-4222-8333-444455557777',
        kind: 'journal',
        owner: '99999999-2222-4333-8444-555555555555',
        scope: 'private',
        data: const {
          'entryType': 'voice',
          'title': 'Evening voice',
          'body': 'Typed before recordings existed',
          'date': '2025-07-02',
          'createdAt': '2025-07-02T08:00:00.000Z',
        },
        updated: DateTime.utc(2025, 7, 2),
        operation: '0a1b2c3d-1111-4222-8333-444455557777',
      );
      await open(tester, existing: legacy);
      expect(_statusText(tester), 'No recording yet');
      expect(find.text('Evening voice'), findsOneWidget);
      expect(find.text('Typed before recordings existed'), findsOneWidget);
      expect(
        tester.widget<CandyButton>(saveButton()).onPressed,
        isNull,
        reason: 'nothing to save until a recording exists',
      );
      await cleanUp(tester);
    });
  });
}
