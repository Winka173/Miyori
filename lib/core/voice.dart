import 'dart:io';
import 'dart:math';

import 'package:path/path.dart' as p;

import 'domain.dart';
import 'storage.dart';

/// Voice of Love: a short voice message for the partner. Shared scope, sent
/// through encrypted offline transfer. The audio is an app-private m4a file
/// referenced from `media`, exactly like a journal photo.
const voiceNoteKind = 'voice_note';
const voiceNoteTitle = 'Voice of Love';
const voiceDiaryTitle = 'Voice Diary';

const voiceDurationKey = 'durationMs';
const voiceWaveformKey = 'waveform';

/// Recordings shorter than this are treated as accidental taps.
const voiceMinDuration = Duration(seconds: 1);

/// Recording stops on its own at this length.
const voiceMaxDuration = Duration(minutes: 3);

/// Tag on a shared memory that carries a Voice of Love note.
const voiceLoveTag = 'Voice of Love';

/// Number of stored waveform bars (each 0..100).
const voiceWaveformBars = 48;
const voiceWaveformMaxBars = 64;

/// AAC-LC in an MPEG-4 container.
const voiceExtension = '.m4a';

const voiceNoteNameLimit = 80;
const voiceNoteCaptionLimit = 280;
const voiceTranscriptLimit = 4000;

const _audioExtensions = {'.m4a', '.aac', '.mp3', '.wav', '.ogg', '.opus'};

/// Whether an attachment name is an audio file (not a photo or video).
bool isAudio(String name) =>
    _audioExtensions.contains(p.extension(name).toLowerCase());

bool validVoiceDuration(Object? value) =>
    value is int &&
    value >= voiceMinDuration.inMilliseconds &&
    value <= voiceMaxDuration.inMilliseconds;

bool validWaveform(Object? value) =>
    value is List &&
    value.isNotEmpty &&
    value.length <= voiceWaveformMaxBars &&
    value.every((bar) => bar is int && bar >= 0 && bar <= 100);

/// Shared audio fields for a voice note and a voice diary entry: exactly one
/// m4a attachment, a bounded duration and a stored waveform.
bool validVoiceAudio(Json data) {
  final media = data['media'];
  return media is List &&
      media.length == 1 &&
      media.first is String &&
      RegExp(r'^[a-f0-9-]{36}\.m4a$').hasMatch(media.first as String) &&
      validVoiceDuration(data[voiceDurationKey]) &&
      validWaveform(data[voiceWaveformKey]);
}

const _voiceNoteKeys = {
  'title',
  'body',
  'media',
  'createdAt',
  voiceDurationKey,
  voiceWaveformKey,
};

/// Validates a `voice_note` payload.
bool validVoiceNote(Json data) {
  final title = data['title'], body = data['body'], created = data['createdAt'];
  return data.keys.every(_voiceNoteKeys.contains) &&
      title is String &&
      title.trim().isNotEmpty &&
      title.runes.length <= voiceNoteNameLimit &&
      (body == null ||
          body is String && body.runes.length <= voiceNoteCaptionLimit) &&
      created is String &&
      DateTime.tryParse(created) != null &&
      validVoiceAudio(data);
}

/// Converts a recorder amplitude in dBFS (about -160..0) to a 0..1 level.
/// Quiet rooms sit near -50 dBFS, so that is the floor.
double levelFromDbfs(double dbfs) {
  if (dbfs.isNaN) return 0;
  return ((dbfs + 50) / 50).clamp(0.0, 1.0);
}

/// Reduces live levels (0..1) to at most [bars] integer bars (0..100). Each
/// bar keeps the peak of its bucket so short syllables stay visible.
List<int> downsampleWaveform(
  List<double> levels, {
  int bars = voiceWaveformBars,
}) {
  final clean = [
    for (final level in levels)
      level.isFinite ? level.clamp(0.0, 1.0).toDouble() : 0.0,
  ];
  if (clean.isEmpty || bars <= 0) return const [0];
  final count = min(bars, clean.length);
  return List.generate(count, (bar) {
    final start = bar * clean.length ~/ count;
    final end = max(start + 1, (bar + 1) * clean.length ~/ count);
    return (clean.sublist(start, end).reduce(max) * 100).round();
  });
}

/// Clamps a measured recording time into the stored bounds.
int voiceMilliseconds(Duration measured) => measured.inMilliseconds.clamp(
  voiceMinDuration.inMilliseconds,
  voiceMaxDuration.inMilliseconds,
);

Duration voiceDuration(Json data) =>
    Duration(milliseconds: (data[voiceDurationKey] as num?)?.toInt() ?? 0);

List<int> voiceWaveform(Json data) => [
  for (final bar in data[voiceWaveformKey] as List? ?? const [])
    if (bar is int) bar.clamp(0, 100),
];

/// `m:ss` clock text for a duration.
String voiceClock(Duration value) {
  final seconds = max(0, value.inSeconds);
  return '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
}

// ---------------------------------------------------------------------------
// Recording problems
// ---------------------------------------------------------------------------

/// Why a recording could not start, continue or be kept.
enum MicIssue { denied, blocked, unavailable, busy, storage, failed }

String micIssueMessage(MicIssue issue) => switch (issue) {
  MicIssue.denied => 'Miyori needs the microphone to record your voice. Allow microphone access to continue.',
  MicIssue.blocked => 'Microphone access is turned off for Miyori. Turn it on in Settings to record.',
  MicIssue.unavailable => 'Recording is not available on this device.',
  MicIssue.busy =>
    'Another app is using the microphone. Close it, then try again.',
  MicIssue.storage =>
    'Your device is out of space. Free some space, then try again.',
  MicIssue.failed => 'The recording could not start. Try again.',
};

/// Thrown when a finished recording cannot be kept because storage is full.
/// The temporary recording is left in place so the user can save again.
class VoiceStorageFull extends FormatException {
  const VoiceStorageFull()
    : super('There is not enough space to keep this recording.');
}

/// ENOSPC on Android, iOS, macOS and Linux.
const _noSpaceErrno = 28;

/// Whether [error] means the device (or its database) has no space left.
bool isStorageFull(Object error) {
  if (error is VoiceStorageFull) return true;
  if (error is FileSystemException &&
      error.osError?.errorCode == _noSpaceErrno) {
    return true;
  }
  final text = error.toString().toLowerCase();
  return const [
    'no space left',
    'enospc',
    'disk full',
    'disk is full',
    'not enough space',
    'storage full',
  ].any(text.contains);
}

/// Whether [error] means another app holds the microphone. Android reports a
/// failed `start`, iOS an audio session that cannot interrupt a call.
bool isMicBusy(Object error) {
  final text = error.toString().toLowerCase();
  return const [
    'busy',
    'in use',
    'already recording',
    'insufficientpriority',
    '!pri',
    '561017449',
    'cannotinterruptothers',
    'audio focus',
  ].any(text.contains);
}

/// Maps a recorder or file error to what the user can do about it.
MicIssue micIssueFor(Object error) {
  if (error.toString().contains('MissingPluginException')) {
    return MicIssue.unavailable;
  }
  if (isStorageFull(error)) return MicIssue.storage;
  if (isMicBusy(error)) return MicIssue.busy;
  return MicIssue.failed;
}

// ---------------------------------------------------------------------------
// One take
// ---------------------------------------------------------------------------

/// Where a take is. `rationale` explains the microphone before the system
/// prompt; `issue` shows a [MicIssue].
enum VoicePhase { ready, rationale, recording, paused, review, issue }

/// The limit warning shows for the last stretch of a take.
const voiceLimitWarning = Duration(seconds: 15);

/// Measures of a finished take.
typedef VoiceMeasures = ({int durationMs, List<int> waveform});

/// The state of one recording, without the microphone or any widget. The
/// recorder widget drives the platform backend and reports what happened.
class VoiceTake {
  VoiceTake({this.limit = voiceMaxDuration});

  /// The take stops on its own at this length.
  final Duration limit;

  VoicePhase _phase = VoicePhase.ready;
  MicIssue? _issue;
  Duration _elapsed = Duration.zero;
  final _levels = <double>[];

  VoicePhase get phase => _phase;
  MicIssue? get issue => _issue;
  Duration get elapsed => _elapsed;
  List<double> get levels => List.unmodifiable(_levels);

  /// Recording or paused: the microphone is held.
  bool get live =>
      _phase == VoicePhase.recording || _phase == VoicePhase.paused;
  Duration get remaining {
    final left = limit - _elapsed;
    return left.isNegative ? Duration.zero : left;
  }

  bool get nearLimit => live && remaining <= voiceLimitWarning;

  /// The last [count] levels, for the live meter.
  List<double> recent([int count = 40]) => _levels.length <= count
      ? List.unmodifiable(_levels)
      : List.unmodifiable(_levels.sublist(_levels.length - count));

  /// The microphone is not granted yet: explain before asking.
  void needPermission() {
    if (live) return;
    _phase = VoicePhase.rationale;
    _issue = null;
  }

  /// The backend started recording.
  void begin() {
    _phase = VoicePhase.recording;
    _issue = null;
    _elapsed = Duration.zero;
    _levels.clear();
  }

  /// Stores a live input level (0..1). Bounded to 20 levels a second.
  void addLevel(double level) {
    if (_phase != VoicePhase.recording) return;
    if (_levels.length >= limit.inMilliseconds ~/ 50) return;
    _levels.add(level.isFinite ? level.clamp(0.0, 1.0).toDouble() : 0);
  }

  /// Advances the clock while recording. Returns true once the limit is
  /// reached, when the caller must stop the take.
  bool advance(Duration step) {
    if (_phase != VoicePhase.recording) return false;
    _elapsed += step;
    if (_elapsed < limit) return false;
    _elapsed = limit;
    return true;
  }

  bool pause() {
    if (_phase != VoicePhase.recording) return false;
    _phase = VoicePhase.paused;
    return true;
  }

  bool resume() {
    if (_phase != VoicePhase.paused || _elapsed >= limit) return false;
    _phase = VoicePhase.recording;
    return true;
  }

  /// Ends a live take. Returns its measures and moves to review, or null
  /// (back to ready) when it was shorter than [voiceMinDuration].
  VoiceMeasures? stop() {
    if (!live) return null;
    if (_elapsed < voiceMinDuration) {
      reset();
      return null;
    }
    _phase = VoicePhase.review;
    return (
      durationMs: voiceMilliseconds(_elapsed),
      waveform: downsampleWaveform(_levels),
    );
  }

  void fail(MicIssue issue) {
    _phase = VoicePhase.issue;
    _issue = issue;
  }

  /// Back to an empty take (after discard, record again or try again).
  void reset() {
    _phase = VoicePhase.ready;
    _issue = null;
    _elapsed = Duration.zero;
    _levels.clear();
  }
}

/// Moves a finished recording into app-private media and returns its
/// attachment name. The temporary [source] is removed unless [removeSource]
/// is false (the caller then removes it once the entry is saved, so a failed
/// save can be retried). Throws [VoiceStorageFull] when the device is full.
Future<String> storeVoiceRecording(
  Vault vault,
  String source, {
  bool removeSource = true,
}) async {
  final input = File(source);
  if (!await input.exists() || await input.length() == 0) {
    throw const FormatException('The recording is empty. Try again.');
  }
  if (await input.length() > Vault.maxAttachmentBytes) {
    throw const FormatException('This recording is too large to keep.');
  }
  final name = '${uuid.v4()}$voiceExtension';
  final target = vault.file(name);
  try {
    await input.copy(target.path);
  } catch (error) {
    if (await target.exists()) await target.delete();
    if (isStorageFull(error)) throw const VoiceStorageFull();
    throw const FormatException('The recording could not be saved. Try again.');
  }
  if (removeSource) await input.delete().catchError((Object _) => input);
  return name;
}

/// Deletes an attachment that was stored but never saved in an entry.
Future<void> discardVoiceMedia(Vault vault, String name) async {
  final file = vault.file(name);
  if (await file.exists()) await file.delete();
}

/// Payload for a new or renamed `voice_note`.
Json voiceNoteData({
  required String media,
  required int durationMs,
  required List<int> waveform,
  String name = '',
  String caption = '',
  String? createdAt,
}) => {
  'title': name.trim().isEmpty ? voiceNoteTitle : name.trim(),
  if (caption.trim().isNotEmpty) 'body': caption.trim(),
  'media': [media],
  voiceDurationKey: durationMs,
  voiceWaveformKey: waveform,
  'createdAt': createdAt ?? DateTime.now().toUtc().toIso8601String(),
};

/// Payload for a Voice Diary journal entry (`entryType: voice`). The
/// transcript note is the entry body; it is typed, never machine-generated.
Json voiceDiaryData({
  required String media,
  required int durationMs,
  required List<int> waveform,
  String title = '',
  String transcript = '',
  String? mood,
  Json? existing,
  DateTime? now,
}) {
  final at = now ?? DateTime.now();
  return {
    'entryType': 'voice',
    'title': title.trim().isEmpty ? voiceDiaryTitle : title.trim(),
    'body': transcript.trim(),
    if (mood != null && mood != 'None') 'mood': mood,
    'media': [media],
    voiceDurationKey: durationMs,
    voiceWaveformKey: waveform,
    'date': existing?['date'] ?? dayKey(at),
    'timeZone': existing?['timeZone'] ?? at.timeZoneName,
    'createdAt': existing?['createdAt'] ?? at.toUtc().toIso8601String(),
  };
}
