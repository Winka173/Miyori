import 'dart:collection';

/// Version shown in Help & About and in diagnostic reports. Release builds
/// pass `--dart-define=MIYORI_APP_VERSION=<name>+<build>`; otherwise this
/// falls back to the pubspec version.
const appVersion = String.fromEnvironment(
  'MIYORI_APP_VERSION',
  defaultValue: '1.0.0+1',
);

/// A small in-memory ring buffer of errors the app recovered from.
///
/// Only the error type, an optional fixed code-site tag and the time are kept.
/// Messages and stack traces are never stored because they can echo personal
/// content. Nothing here is written to disk or sent anywhere: the user copies
/// a report explicitly.
abstract final class Diagnostics {
  static const capacity = 20;
  static final _recent = ListQueue<String>();

  static void record(Object error, {String where = ''}) {
    final tag = RegExp(r'^[A-Za-z0-9_./-]{0,40}$').hasMatch(where) ? where : '';
    final type = error.runtimeType.toString().replaceAll(
      RegExp(r'[^A-Za-z0-9_<>, ]'),
      '',
    );
    _recent.addLast(
      [
        DateTime.now().toUtc().toIso8601String().substring(0, 19),
        if (tag.isNotEmpty) tag,
        type.length > 60 ? type.substring(0, 60) : type,
      ].join(' '),
    );
    while (_recent.length > capacity) {
      _recent.removeFirst();
    }
  }

  static List<String> get recent => List.unmodifiable(_recent);

  static void clear() => _recent.clear();

  /// Plain-text report. [flags] must only hold on/off switches or other
  /// non-personal values.
  static String report({
    required String platform,
    required String locale,
    Map<String, Object> flags = const {},
    String version = appVersion,
  }) => [
    'Miyori diagnostic info',
    'App version: $version',
    'Platform: $platform',
    'Locale: $locale',
    'Features:',
    for (final flag in flags.entries) '  ${flag.key}: ${flag.value}',
    'Recent recovered errors (${_recent.length}):',
    if (_recent.isEmpty) '  none',
    for (final line in _recent) '  $line',
  ].join('\n');
}
