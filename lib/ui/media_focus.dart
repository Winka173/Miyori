import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/services.dart';

/// Short UI sounds play over the user's music: no audio focus on Android, the
/// ambient category (which mixes) on iOS.
final uiSoundContext = AudioContext(
  android: const AudioContextAndroid(
    contentType: AndroidContentType.sonification,
    usageType: AndroidUsageType.game,
    audioFocus: AndroidAudioFocus.none,
  ),
  iOS: AudioContextIOS(category: AVAudioSessionCategory.ambient),
);

/// Voice notes leave focus to [MediaFocus]: the plugin would keep it after a
/// pause, so other apps would stay silent.
final voiceNoteContext = AudioContext(
  android: const AudioContextAndroid(
    contentType: AndroidContentType.speech,
    usageType: AndroidUsageType.media,
    audioFocus: AndroidAudioFocus.none,
  ),
);

/// Borrows the phone's audio while a voice note, a video or the recorder
/// runs, and hands it back so the user's music goes on. One holder at a time:
/// starting one pauses the other.
abstract final class MediaFocus {
  static const channel = MethodChannel('miyori/audio');
  static Object? _owner;
  static void Function()? _lost;
  static bool _listening = false;

  /// Something in Miyori is playing or recording now.
  static bool get held => _owner != null;

  /// Call before playing. [lost] pauses [owner] when a call or another app
  /// takes the audio.
  static Future<void> take(
    Object owner,
    void Function() lost, {
    bool record = false,
  }) async {
    if (!_listening) {
      _listening = true;
      channel.setMethodCallHandler((call) async {
        if (call.method == 'lost') _drop();
      });
    }
    final before = identical(_owner, owner) ? null : _lost;
    _owner = owner;
    _lost = lost;
    before?.call();
    await _call('take', {'record': record});
  }

  /// Call when [owner] pauses, ends or goes away. Others are not affected.
  static Future<void> give(Object owner) async {
    if (!identical(_owner, owner)) return;
    _owner = null;
    _lost = null;
    await _call('give');
  }

  static void _drop() {
    final lost = _lost;
    // The owner still gives the focus back once it has paused.
    _lost = null;
    lost?.call();
  }

  static Future<void> _call(String method, [Object? arguments]) async {
    try {
      await channel.invokeMethod<void>(method, arguments);
    } on MissingPluginException {
      // Desktop and tests have no audio focus.
    } on PlatformException {
      // A refused focus must not stop the user's own recording or note.
    }
  }
}
