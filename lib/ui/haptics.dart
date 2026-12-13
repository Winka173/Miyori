import 'dart:io' show Platform;

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'design.dart' show WorldScope;

/// Preference keys. Both default to on.
const hapticsSetting = 'haptics';
const soundsSetting = 'sounds';

/// Opt-in: show on Home when both partners have Miyori open. Default off.
const togetherSetting = 'showTogether';

/// Short bundled UI sounds (assets/sounds/*.wav), synthesized for Miyori.
enum MiyoriSound { pop, send, chime }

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

  // Widget tests have no audio plugin; KeoBong.loops uses the same check.
  static final bool _audible = !Platform.environment.containsKey(
    'FLUTTER_TEST',
  );

  /// Plays one of the bundled UI sounds softly, if Sounds is on. Failures
  /// (no audio device, tests) are ignored: sound is decoration.
  static Future<void> sound(MiyoriSound which, [BuildContext? context]) async {
    _resolve(context);
    if (!sounds || !_audible) return;
    try {
      final player = _players[which] ??= AudioPlayer()
        ..setPlayerMode(PlayerMode.lowLatency)
        ..setReleaseMode(ReleaseMode.stop);
      await player.stop();
      await player.play(AssetSource('sounds/${which.name}.wav'), volume: 0.45);
    } catch (_) {}
  }
}
