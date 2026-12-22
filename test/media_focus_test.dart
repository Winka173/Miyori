import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:miyori/ui/haptics.dart';
import 'package:miyori/ui/media_focus.dart';

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  final calls = <String>[];
  late List<MethodCall> player;

  setUp(() {
    calls.clear();
    player = [];
    messenger.setMockMethodCallHandler(MediaFocus.channel, (call) async {
      calls.add(call.method);
      return null;
    });
    for (final name in [
      'xyz.luan/audioplayers',
      'xyz.luan/audioplayers.global',
    ]) {
      messenger.setMockMethodCallHandler(MethodChannel(name), (call) async {
        player.add(call);
        return null;
      });
    }
  });

  Future<void> lose() => messenger.handlePlatformMessage(
    MediaFocus.channel.name,
    MediaFocus.channel.codec.encodeMethodCall(const MethodCall('lost')),
    (_) {},
  );

  test('A UI sound mixes: no focus on Android, ambient on iOS', () async {
    MiyoriFeedback.audible = true;
    addTearDown(() => MiyoriFeedback.audible = false);
    // The mock player never reports that its file is ready.
    MiyoriFeedback.sound(MiyoriSound.purr).ignore();
    await pumpEventQueue();
    final context = player
        .where((call) => call.method == 'setAudioContext')
        .map((call) => call.arguments as Map)
        .single;
    // 0 is AudioManager.AUDIOFOCUS_NONE, 14 USAGE_GAME.
    expect(context['audioFocus'], 0);
    expect(context['usageType'], 14);
    expect(calls, isEmpty);
    expect(uiSoundContext.iOS.toJson(), containsPair('category', 'ambient'));
    expect(voiceNoteContext.android.toJson(), containsPair('audioFocus', 0));
  });

  test('UI sounds stay quiet while a voice note plays', () async {
    MiyoriFeedback.audible = true;
    addTearDown(() => MiyoriFeedback.audible = false);
    final note = Object();
    await MediaFocus.take(note, () {});
    await MiyoriFeedback.sound(MiyoriSound.pop);
    expect(player, isEmpty);
    await MediaFocus.give(note);
  });

  test('Focus is taken for playing and handed back after it', () async {
    final note = Object();
    await MediaFocus.take(note, () {});
    expect(MediaFocus.held, isTrue);
    await MediaFocus.give(note);
    await MediaFocus.give(note);
    expect(MediaFocus.held, isFalse);
    expect(calls, ['take', 'give']);
  });

  test('A second player pauses the first and keeps the focus', () async {
    final note = Object(), video = Object();
    var paused = 0;
    await MediaFocus.take(note, () {
      paused++;
      MediaFocus.give(note);
    });
    await MediaFocus.take(video, () {});
    expect(paused, 1);
    expect(MediaFocus.held, isTrue);
    expect(calls, ['take', 'take']);
    await MediaFocus.give(video);
    expect(calls, ['take', 'take', 'give']);
  });

  test('A call pauses the holder once', () async {
    final note = Object();
    var paused = 0;
    await MediaFocus.take(note, () => paused++);
    await lose();
    await lose();
    expect(paused, 1);
    await MediaFocus.give(note);
  });
}
