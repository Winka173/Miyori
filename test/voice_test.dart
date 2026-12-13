import 'dart:async';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miyori/core/backup.dart';
import 'package:miyori/core/couple_journal.dart';
import 'package:miyori/core/domain.dart';
import 'package:miyori/core/model.dart';
import 'package:miyori/core/storage.dart';
import 'package:miyori/core/voice.dart';
import 'package:miyori/ui/design.dart';
import 'package:miyori/ui/voice.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _id = '11111111-2222-4333-8444-555555555555';
const _owner = '99999999-2222-4333-8444-555555555555';
const _audio = '$_id.m4a';
final _recordButton = find.byKey(const ValueKey('voice-record'));

Json _note([Json extra = const {}]) => {
  ...voiceNoteData(
    media: _audio,
    durationMs: 4200,
    waveform: const [10, 50, 100, 0],
    createdAt: '2026-12-01T10:00:00.000Z',
  ),
  ...extra,
};

Entry _journal(Json data) => Entry(
  id: _id,
  kind: 'journal',
  owner: _owner,
  data: data,
  scope: 'private',
  updated: DateTime.utc(2026, 12, 1),
  operation: _id,
);

class _FakeRecorder implements VoiceRecorderBackend {
  _FakeRecorder(this.answers);

  /// Answers for permission requests (request: true), in order.
  final List<bool> answers;
  bool granted = false;
  String? path;
  final levelsOut = StreamController<double>.broadcast();

  @override
  Future<bool> hasPermission({required bool request}) async {
    if (request && answers.isNotEmpty) granted = answers.removeAt(0);
    return granted;
  }

  @override
  Future<void> start(String path) async {
    this.path = path;
    File(path).writeAsBytesSync(List.filled(64, 7));
  }

  @override
  Future<void> pause() async {}
  @override
  Future<void> resume() async {}
  @override
  Future<String?> stop() async => path;
  @override
  Future<void> cancel() async {}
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  group('voice validators', () {
    test('a voice note validates and its bounds are checked', () {
      expect(validVoiceNote(_note()), isTrue);
      expect(validVoiceNote(_note({'body': 'Good night'})), isTrue);
      expect(validVoiceNote(_note({'title': ''})), isFalse);
      expect(validVoiceNote(_note({'title': 'x' * 81})), isFalse);
      expect(validVoiceNote(_note({'body': 'x' * 281})), isFalse);
      expect(validVoiceNote(_note({'createdAt': 'yesterday'})), isFalse);
      expect(validVoiceNote(_note({'extra': true})), isFalse);
      expect(
        validVoiceNote(
          _note({
            'media': ['$_id.mp4'],
          }),
        ),
        isFalse,
      );
      expect(
        validVoiceNote(
          _note({
            'media': [_audio, _audio],
          }),
        ),
        isFalse,
      );
      expect(
        validVoiceNote(
          _note({
            voiceWaveformKey: [101],
          }),
        ),
        isFalse,
      );
      expect(
        validVoiceNote(_note({voiceWaveformKey: List.filled(65, 3)})),
        isFalse,
      );
      expect(validVoiceNote(_note({voiceWaveformKey: <int>[]})), isFalse);
    });

    test('duration bounds', () {
      expect(validVoiceDuration(999), isFalse);
      expect(validVoiceDuration(1000), isTrue);
      expect(validVoiceDuration(180000), isTrue);
      expect(validVoiceDuration(180001), isFalse);
      expect(validVoiceDuration(1500.0), isFalse);
      expect(voiceMilliseconds(const Duration(milliseconds: 300)), 1000);
      expect(voiceMilliseconds(const Duration(minutes: 4)), 180000);
      expect(voiceMilliseconds(const Duration(seconds: 42)), 42000);
      expect(voiceClock(const Duration(seconds: 65)), '1:05');
      expect(voiceClock(voiceMaxDuration), '3:00');
    });

    test('voice diary entries need a valid recording when one is set', () {
      final data = voiceDiaryData(
        media: _audio,
        durationMs: 3000,
        waveform: const [1, 2, 3],
        now: DateTime(2026, 12, 1, 9),
      );
      expect(data['title'], voiceDiaryTitle);
      expect(validJournal(_journal(data)), isTrue);
      expect(
        validJournal(_journal({...data, voiceDurationKey: 200000})),
        isFalse,
      );
      expect(
        validJournal(
          _journal({
            ...data,
            'media': ['$_id.jpg'],
          }),
        ),
        isFalse,
      );
      // Voice entries saved before recordings existed still load.
      final legacy = Json.from(data)
        ..remove(voiceDurationKey)
        ..remove(voiceWaveformKey)
        ..['media'] = <String>[];
      expect(validJournal(_journal(legacy)), isTrue);
    });

    test('audio names are not photos or videos', () {
      expect(isAudio(_audio), isTrue);
      expect(isAudio('$_id.jpg'), isFalse);
      expect(isVideo(_audio), isFalse);
    });
  });

  group('waveform', () {
    test('downsampling keeps bucket peaks and bounds the bar count', () {
      final levels = List.generate(480, (i) => i % 10 == 0 ? 1.0 : .1);
      final bars = downsampleWaveform(levels);
      expect(bars, hasLength(voiceWaveformBars));
      expect(bars.every((bar) => bar == 100), isTrue);
      expect(validWaveform(bars), isTrue);
    });

    test('short takes keep one bar per level and bad values are clamped', () {
      expect(downsampleWaveform([.5, double.nan, 2, -1]), [50, 0, 100, 0]);
      expect(downsampleWaveform([]), [0]);
      expect(downsampleWaveform([.25, .75], bars: 1), [75]);
    });

    test('decibels map to levels', () {
      expect(levelFromDbfs(0), 1);
      expect(levelFromDbfs(-25), .5);
      expect(levelFromDbfs(-160), 0);
      expect(levelFromDbfs(double.negativeInfinity), 0);
      expect(levelFromDbfs(double.nan), 0);
    });
  });

  test('a voice diary recording travels with its journal entry', () async {
    final root = await Directory.systemTemp.createTemp('miyori-voice-');
    final a = await _world(root, 'a');
    final b = await _world(root, 'b');
    addTearDown(() async {
      a.dispose();
      b.dispose();
      await a.vault.db.close();
      await b.vault.db.close();
      await root.delete(recursive: true);
    });
    await a.localSpace('An', 'Minh', DateTime(2024));
    await b.localSpace('Minh', 'An', DateTime(2024));
    final temp = File('${root.path}/take.m4a')
      ..writeAsBytesSync(List.filled(128, 3));
    final name = await storeVoiceRecording(a.vault, temp.path);
    expect(temp.existsSync(), isFalse);
    expect(a.vault.file(name).lengthSync(), 128);
    final entry = await a.save(
      'journal',
      voiceDiaryData(
        media: name,
        durationMs: 2500,
        waveform: const [20, 80],
        title: 'Rainy evening',
      ),
      personal: false,
    );
    final note = await a.save(
      voiceNoteKind,
      voiceNoteData(media: name, durationMs: 2500, waveform: const [20, 80]),
      personal: false,
    );
    expect(validVoiceNote(a.entry(note.id)!.data), isTrue);
    final file = await writePackage(
      vault: a.vault,
      working: await root.createTemp('export-'),
      password: 'orchid lantern summer 534',
      purpose: PackagePurpose.transfer,
      spaceId: a.space!.id,
      author: a.me,
      recipient: a.exchangePeer,
      entries: [entry],
    );
    final pack = await readPackage(
      file.path,
      root,
      password: 'orchid lantern summer 534',
    );
    try {
      expect((await b.importPackage(pack)).applied, 1);
    } finally {
      await pack.dispose();
    }
    final received = b.entry(entry.id)!;
    expect(validJournal(received), isTrue);
    expect(b.vault.file(name).lengthSync(), 128);
  });

  testWidgets('record, keep and save a voice note', (tester) async {
    final root = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('miyori-voice-ui-'),
    ))!;
    final world = (await tester.runAsync(() => _world(root, 'w')))!;
    final fake = _FakeRecorder([true]);
    voiceRecorderFactory = () => fake;
    voiceTemporaryDirectory = () async => root;
    addTearDown(() => voiceTemporaryDirectory = getTemporaryDirectory);
    addTearDown(() => voiceRecorderFactory = RecordVoiceBackend.new);
    tester.view.physicalSize = const Size(480, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    Future<void> settle([int rounds = 8]) async {
      for (var i = 0; i < rounds; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    await tester.pumpWidget(
      WorldScope(
        world: world,
        child: MaterialApp(
          theme: miyoriTheme(Brightness.light),
          home: const VoiceOfLovePage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Voice notes you record appear here.'), findsOneWidget);
    await tester.tap(find.text('Record a voice note'));
    await tester.pumpAndSettle();

    await tester.tap(_recordButton);
    await settle(2);
    expect(find.textContaining('only while you record'), findsOneWidget);
    await tester.tap(find.text('Allow microphone'));
    await settle(2);
    expect(fake.path, isNotNull);
    fake.levelsOut
      ..add(.4)
      ..add(.9);
    await settle(15);
    await tester.tap(_recordButton);
    await settle(4);
    // Stopping keeps the take: there is no separate Keep step.
    expect(find.text('Keep'), findsNothing);
    expect(find.text('Record again'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, 'Morning hello');
    await tester.tap(find.text('Save voice note'));
    await settle(30);
    await tester.pumpAndSettle();

    final saved = world.list(voiceNoteKind).single;
    expect(saved.title, 'Morning hello');
    expect(saved.isPrivate, isFalse);
    expect(validVoiceNote(saved.data), isTrue);
    expect(saved.data[voiceDurationKey], greaterThanOrEqualTo(1000));
    expect(saved.data[voiceWaveformKey], [40, 90]);
    expect(
      (await tester.runAsync(
        () => world.vault.file(saved.media.first).exists(),
      )),
      isTrue,
    );
    expect((await tester.runAsync(() => File(fake.path!).exists())), isFalse);
    expect(find.text('Morning hello'), findsWidgets);
    expect(find.byTooltip('Play voice note'), findsOneWidget);

    await tester.runAsync(() async {
      world.dispose();
      await world.vault.db.close();
      await root.delete(recursive: true);
    });
  });

  testWidgets('a refused microphone points to Settings', (tester) async {
    final fake = _FakeRecorder([false, false]);
    voiceRecorderFactory = () => fake;
    addTearDown(() => voiceRecorderFactory = RecordVoiceBackend.new);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(children: [VoiceRecorder(onKept: (_) {})]),
        ),
      ),
    );
    await tester.tap(_recordButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Allow microphone'));
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.text(micIssueMessage(MicIssue.denied)), findsOneWidget);
    expect(find.text('Open settings'), findsNothing);
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    await tester.tap(_recordButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Allow microphone'));
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.text(micIssueMessage(MicIssue.blocked)), findsOneWidget);
    expect(find.text('Open settings'), findsOneWidget);
  });
}
