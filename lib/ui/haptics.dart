import 'dart:io' show Platform;

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'design.dart' show WorldScope;
import 'media_focus.dart';

/// Preference keys. Both default to on.
const hapticsSetting = 'haptics';
const soundsSetting = 'sounds';

/// Opt-in: show on Home when both partners have Miyori open. Default off.
const togetherSetting = 'showTogether';

/// Motion level for effects: `full` (default), `light` (no full-screen
/// rains or confetti, chibis rest instead of breathing) or `off` (the app
/// runs as if the OS asked for reduced motion, see main.dart).
const effectsSetting = 'effects';

/// Short bundled UI sounds (assets/sounds/*.wav), synthesized for Miyori
/// (`tool/sounds/synth.py` makes rustle, thud, twinkle and purr).
enum MiyoriSound { pop, send, chime, rustle, thud, twinkle, purr }

/// Every haptic tick and UI sound goes through here so the "Haptics" and
/// "Sounds" preferences apply everywhere.
///
/// The preference map is the live [World.preferences] instance, which World
/// updates in place, so attaching once keeps the switches current. Calls that
/// pass a mounted [BuildContext] attach automatically.
abstract final class MiyoriFeedback {
  static Map<String, dynamic>? _preferences;

  static void attach(Map<String, dynamic> preferences) =>
      _preferences = preferences;

  static bool get haptics => _preferences?[hapticsSetting] != false;
  static bool get sounds => _preferences?[soundsSetting] != false;

  /// `full`, `light` or `off` (see [effectsSetting]).
  static String get effects => switch (_preferences?[effectsSetting]) {
    'light' => 'light',
    'off' => 'off',
    _ => 'full',
  };

  /// Effects is set to Light or Off: skip full-screen rains, confetti and
  /// endless chibi breathing (the haptic, sound and end state stay).
  static bool get lightEffects => effects != 'full';

  /// [lightEffects], reading the live preferences through [context].
  static bool effectsLight([BuildContext? context]) {
    _resolve(context);
    return lightEffects;
  }

  static void _resolve(BuildContext? context) {
    if (context == null || !context.mounted) return;
    final world = context.getInheritedWidgetOfExactType<WorldScope>()?.notifier;
    if (world != null) _preferences = world.preferences;
  }

  static void selection([BuildContext? context]) {
    _resolve(context);
    if (haptics) HapticFeedback.selectionClick();
  }

  static void light([BuildContext? context]) {
    _resolve(context);
    if (haptics) HapticFeedback.lightImpact();
  }

  static void medium([BuildContext? context]) {
    _resolve(context);
    if (haptics) HapticFeedback.mediumImpact();
  }

  static void click([BuildContext? context]) {
    _resolve(context);
    if (sounds) SystemSound.play(SystemSoundType.click);
  }

  static final Map<MiyoriSound, AudioPlayer> _players = {};
  static final Map<MiyoriSound, DateTime> _lastPlayed = {};

  // Widget tests have no audio plugin; KeoBong.loops uses the same check.
  @visibleForTesting
  static bool audible = !Platform.environment.containsKey('FLUTTER_TEST');

  /// Plays one of the bundled UI sounds softly, if Sounds is on. Failures
  /// (no audio device, tests) are ignored: sound is decoration. It mixes with
  /// the user's music, and stays quiet while a voice note or video runs.
  static Future<void> sound(MiyoriSound which, [BuildContext? context]) async {
    _resolve(context);
    if (!sounds || !audible || MediaFocus.held) return;
    // Many kit pieces can land together (a list of stamps, a few bursts):
    // the same sound plays at most every 220 ms.
    final now = DateTime.now();
    final last = _lastPlayed[which];
    if (last != null && now.difference(last).inMilliseconds < 220) return;
    _lastPlayed[which] = now;
    try {
      var player = _players[which];
      if (player == null) {
        player = _players[which] = AudioPlayer();
        await player.setPlayerMode(PlayerMode.lowLatency);
        await player.setReleaseMode(ReleaseMode.stop);
        await player.setAudioContext(uiSoundContext);
      }
      await player.stop();
      await player.play(AssetSource('sounds/${which.name}.wav'), volume: 0.45);
    } catch (_) {}
  }
}
