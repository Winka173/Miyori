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

/// Moves a finished recording into app-private media and returns its
/// attachment name. The temporary [source] is removed.
Future<String> storeVoiceRecording(Vault vault, String source) async {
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
  } catch (_) {
    if (await target.exists()) await target.delete();
    throw const FormatException(
      'There is not enough space to keep this recording.',
    );
  }
  await input.delete().catchError((Object _) => input);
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
