import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

import '../core/backup.dart';
import '../core/cloud_avatar.dart' show avatarOf;
import '../core/domain.dart';
import '../core/voice.dart';
import '../core/cloud_memories.dart' show CloudMemoryHub, memoryKind;
import '../core/model.dart';
import 'booth.dart' show openAppSettings;
import 'cloud_space.dart' show CloudScope;
import 'memory_library.dart' show MemoryDetail;
import 'design.dart';
import 'forms.dart';
import 'strings.dart';
import 'transfer.dart';

// ---------------------------------------------------------------------------
// Recorder backend
// ---------------------------------------------------------------------------

/// The microphone, behind a seam so widget tests can use a fake.
abstract class VoiceRecorderBackend {
  Future<bool> hasPermission({required bool request});
  Future<void> start(String path);
  Future<void> pause();
  Future<void> resume();
  Future<String?> stop();
  Future<void> cancel();

  /// Input levels (0..1), roughly every 100 ms while recording.
  Stream<double> levels();
  Future<void> dispose();
}

/// AAC-LC mono at 64 kbps: about 1.5 MB for the 3-minute limit.
class RecordVoiceBackend implements VoiceRecorderBackend {
  final _recorder = AudioRecorder();

  @override
  Future<bool> hasPermission({required bool request}) =>
      _recorder.hasPermission(request: request);

  @override
  Future<void> start(String path) => _recorder.start(
    const RecordConfig(
      encoder: AudioEncoder.aacLc,
      bitRate: 64000,
      sampleRate: 44100,
      numChannels: 1,
    ),
    path: path,
  );

  @override
  Future<void> pause() => _recorder.pause();
  @override
  Future<void> resume() => _recorder.resume();
  @override
  Future<String?> stop() => _recorder.stop();
  @override
  Future<void> cancel() => _recorder.cancel();

  @override
  Stream<double> levels() => _recorder
      .onAmplitudeChanged(const Duration(milliseconds: 100))
      .map((amplitude) => levelFromDbfs(amplitude.current));

  @override
  Future<void> dispose() => _recorder.dispose();
}

/// Replaced in tests.
VoiceRecorderBackend Function() voiceRecorderFactory = RecordVoiceBackend.new;

/// Where unsaved recordings live until the user keeps them. Replaced in
/// tests, where path_provider has no platform implementation.
Future<Directory> Function() voiceTemporaryDirectory = getTemporaryDirectory;

// ---------------------------------------------------------------------------
// Microphone permission
// ---------------------------------------------------------------------------

const _boothChannel = MethodChannel('miyori/booth');
int _micDenials = 0;

/// After a denial, decides whether the system will still ask. iOS never asks
/// twice. Android answers through `micRationale` when the host supports it;
/// otherwise Android stops asking after the second denial.
Future<MicIssue> _deniedIssue() async {
  _micDenials++;
  if (Platform.isIOS) return MicIssue.blocked;
  try {
    final rationale = await _boothChannel
        .invokeMethod<bool>('micRationale')
        .timeout(const Duration(seconds: 2));
    if (rationale != null) {
      return rationale ? MicIssue.denied : MicIssue.blocked;
    }
  } catch (_) {
    // Older hosts do not implement micRationale.
  }
  return _micDenials >= 2 ? MicIssue.blocked : MicIssue.denied;
}

// ---------------------------------------------------------------------------
// Recorder widget
// ---------------------------------------------------------------------------

/// A finished, not yet saved recording in a temporary file.
class VoiceClip {
  const VoiceClip(this.path, this.durationMs, this.waveform);
  final String path;
  final int durationMs;
  final List<int> waveform;
}

/// Tap to start and stop, or hold to record and release to stop. Pause,
/// resume and discard while recording. Stops on its own at
/// [voiceMaxDuration]. Then offers "Record again" or "Keep". The state lives
/// in a [VoiceTake]; this widget only drives the microphone.
class VoiceRecorder extends StatefulWidget {
  const VoiceRecorder({
    super.key,
    required this.onKept,
    this.autoKeep = false,
    this.onCleared,
  });

  /// Receives the kept clip. The caller owns (moves or deletes) its file.
  final ValueChanged<VoiceClip> onKept;

  /// Hands the take over as soon as it stops, so the page's own Save is the
  /// only confirmation. "Record again" then calls [onCleared].
  final bool autoKeep;
  final VoidCallback? onCleared;

  @override
  State<VoiceRecorder> createState() => _VoiceRecorderState();
}

class _VoiceRecorderState extends State<VoiceRecorder>
    with WidgetsBindingObserver {
  static const _tick = Duration(milliseconds: 100);
  late final VoiceRecorderBackend _backend = voiceRecorderFactory();
  final _take = VoiceTake();
  Timer? _ticker;
  StreamSubscription<double>? _levelSub;
  String? _path;
  VoiceClip? _clip;
  bool _busy = false, _hold = false, _kept = false;

  VoicePhase get _phase => _take.phase;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_phase == VoicePhase.recording &&
        (state == AppLifecycleState.paused ||
            state == AppLifecycleState.hidden)) {
      unawaited(_pause());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ticker?.cancel();
    _levelSub?.cancel();
    final recording = _take.live;
    final path = _path;
    final backend = _backend;
    unawaited(() async {
      try {
        if (recording) await backend.cancel();
      } catch (_) {}
      try {
        await backend.dispose();
      } catch (_) {}
      if (!_kept && path != null) await _deleteQuietly(path);
    }());
    super.dispose();
  }

  static Future<void> _deleteQuietly(String path) async {
    try {
      final file = File(path);
      if (await file.exists()) await file.delete();
    } catch (_) {}
  }

  Future<void> _guard(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _record({bool hold = false}) => _guard(() async {
    _hold = hold;
    bool granted;
    try {
      granted = await _backend.hasPermission(request: false);
    } catch (error) {
      return _fail(micIssueFor(error));
    }
    if (!granted) {
      if (mounted) setState(_take.needPermission);
      return;
    }
    await _begin();
  });

  Future<void> _allow() => _guard(() async {
    bool granted;
    try {
      granted = await _backend.hasPermission(request: true);
    } catch (error) {
      return _fail(micIssueFor(error));
    }
    if (!granted) return _fail(await _deniedIssue());
    _hold = false;
    await _begin();
  });

  Future<void> _stopListening() async {
    _ticker?.cancel();
    _ticker = null;
    await _levelSub?.cancel();
    _levelSub = null;
  }

  Future<void> _fail(MicIssue issue) async {
    final live = _take.live;
    await _stopListening();
    if (live) {
      try {
        await _backend.cancel();
      } catch (_) {}
    }
    await _discardTemp();
    if (!mounted) return;
    setState(() => _take.fail(issue));
  }

  Future<void> _begin() async {
    await _discardTemp();
    String? path;
    try {
      final folder = await voiceTemporaryDirectory();
      path = '${folder.path}/miyori-voice-${uuid.v4()}$voiceExtension';
      await _backend.start(path);
    } catch (error) {
      if (path != null) await _deleteQuietly(path);
      return _fail(micIssueFor(error));
    }
    _path = path;
    if (!mounted) return;
    setState(_take.begin);
    _levelSub = _backend.levels().listen(_take.addLevel);
    _startTicker();
  }

  void _startTicker() {
    _ticker?.cancel();
    _ticker = Timer.periodic(_tick, (_) {
      if (!mounted) return;
      var limit = false;
      setState(() => limit = _take.advance(_tick));
      if (limit) {
        _ticker?.cancel();
        unawaited(_finish());
      }
    });
  }

  Future<void> _pause() async {
    if (_phase != VoicePhase.recording) return;
    _ticker?.cancel();
    try {
      await _backend.pause();
      if (mounted) setState(() => _take.pause());
    } catch (_) {
      // Pausing is not supported everywhere; finish the take instead.
      await _finish();
    }
  }

  Future<void> _resume() async {
    if (_phase != VoicePhase.paused) return;
    try {
      await _backend.resume();
    } catch (error) {
      return _fail(micIssueFor(error));
    }
    if (!mounted) return;
    setState(() => _take.resume());
    _startTicker();
  }

  Future<void> _finish() async {
    if (!_take.live) return;
    await _stopListening();
    _hold = false;
    String? path;
    try {
      path = await _backend.stop() ?? _path;
    } catch (error) {
      return _fail(micIssueFor(error));
    }
    _path = path;
    final file = path == null ? null : File(path);
    if (file == null || !await file.exists() || await file.length() == 0) {
      return _fail(MicIssue.failed);
    }
    if (!mounted) return;
    VoiceMeasures? measures;
    setState(() => measures = _take.stop());
    final kept = measures;
    if (kept == null) {
      await _discardTemp();
      if (mounted) note(context, 'Hold a little longer to record your voice.');
      return;
    }
    setState(() => _clip = VoiceClip(path!, kept.durationMs, kept.waveform));
    if (widget.autoKeep) _keep();
  }

  /// Throws the live take away: nothing is kept.
  Future<void> _discard() => _guard(() async {
    if (!_take.live) return;
    await _stopListening();
    try {
      await _backend.cancel();
    } catch (_) {}
    await _discardTemp();
    if (!mounted) return;
    setState(_take.reset);
    note(context, 'Recording discarded.');
  });

  Future<void> _discardTemp() async {
    final path = _path;
    _path = null;
    _clip = null;
    if (path != null) await _deleteQuietly(path);
  }

  Future<void> _again() => _guard(() async {
    if (_kept) {
      // The page owned this take; let it drop the clip before the file goes.
      _kept = false;
      widget.onCleared?.call();
    }
    await _discardTemp();
    if (mounted) setState(_take.reset);
  });

  void _keep() {
    final clip = _clip;
    if (clip == null) return;
    _kept = true;
    widget.onKept(clip);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Panel(
      tone: CandyTone.rose,
      child: switch (_phase) {
        VoicePhase.rationale => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Icon(Icons.mic_none_rounded, size: 40),
            const SizedBox(height: 8),
            const LocalizedText(
              'Miyori uses the microphone only while you record. Your voice stays on this device unless you choose to share it.',
              style: TextStyle(fontSize: 15),
            ),
            const SizedBox(height: 14),
            CandyButton(
              label: const LocalizedText('Allow microphone'),
              icon: const Icon(Icons.mic_rounded),
              onPressed: _busy ? null : _allow,
            ),
            TextButton(
              onPressed: _busy ? null : () => setState(_take.reset),
              child: const LocalizedText('Not now'),
            ),
          ],
        ),
        VoicePhase.issue => _issueView(_take.issue ?? MicIssue.failed),
        VoicePhase.review => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            VoiceNotePlayer(
              file: File(_clip!.path),
              duration: Duration(milliseconds: _clip!.durationMs),
              waveform: _clip!.waveform,
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                OutlinedButton.icon(
                  onPressed: _busy ? null : _again,
                  icon: const Icon(Icons.replay_rounded),
                  label: const LocalizedText('Record again'),
                ),
                if (!widget.autoKeep)
                  CandyButton(
                    label: const LocalizedText('Keep'),
                    icon: const Icon(Icons.check_rounded),
                    onPressed: _busy || _kept ? null : _keep,
                  ),
              ],
            ),
          ],
        ),
        _ => _recorderControls(scheme),
      },
    );
  }

  Widget _issueView(MicIssue issue) => Column(
    key: ValueKey('voice-issue-${issue.name}'),
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Icon(switch (issue) {
        MicIssue.storage => Icons.sd_card_alert_outlined,
        MicIssue.busy => Icons.headset_off_rounded,
        _ => Icons.mic_off_rounded,
      }, size: 40),
      const SizedBox(height: 8),
      Semantics(
        container: true,
        liveRegion: true,
        child: LocalizedText(micIssueMessage(issue)),
      ),
      const SizedBox(height: 14),
      if (issue == MicIssue.blocked)
        CandyButton(
          label: const LocalizedText('Open settings'),
          icon: const Icon(Icons.settings_outlined),
          onPressed: () async {
            if (!await openAppSettings() && mounted) {
              note(context, 'Open Settings to allow the microphone.');
            }
          },
        ),
      if (issue != MicIssue.unavailable)
        TextButton(
          onPressed: _busy ? null : () => setState(_take.reset),
          child: const LocalizedText('Try again'),
        ),
    ],
  );

  Widget _recorderControls(ColorScheme scheme) {
    final live = _take.live;
    final paused = _phase == VoicePhase.paused;
    final labels = context.miyoriLabel;
    final clock = live
        ? '${voiceClock(_take.elapsed)} / ${voiceClock(voiceMaxDuration)}'
        : voiceClock(voiceMaxDuration);
    return Column(
      children: [
        Semantics(
          container: true,
          liveRegion: true,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (live)
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 8),
                  child: Icon(
                    paused ? Icons.pause_circle_rounded : Icons.circle,
                    size: 12,
                    color: paused ? scheme.onSurfaceVariant : scheme.error,
                  ),
                ),
              Flexible(
                child: Text(
                  key: const ValueKey('voice-status'),
                  labels(switch (_phase) {
                    VoicePhase.recording => 'Recording',
                    VoicePhase.paused => 'Recording paused',
                    _ => 'No recording yet',
                  }),
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 56,
          child: Semantics(
            container: true,
            label: labels('Input level'),
            child: CustomPaint(
              size: const Size.fromHeight(56),
              painter: WaveformPainter(
                [for (final level in _take.recent()) (level * 100).round()],
                progress: 1,
                color: scheme.primary,
                track: scheme.outlineVariant,
                fixedBars: 40,
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          clock,
          style: const TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w800,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
        if (_take.nearLimit)
          const LocalizedText('Almost at the 3-minute limit'),
        const SizedBox(height: 12),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (live)
              IconButton.filledTonal(
                tooltip: labels(paused ? 'Resume recording' : 'Pause'),
                onPressed: _busy
                    ? null
                    : paused
                    ? _resume
                    : _pause,
                icon: Icon(
                  paused
                      ? Icons.fiber_manual_record_rounded
                      : Icons.pause_rounded,
                ),
              ),
            if (live) const SizedBox(width: 16),
            Semantics(
              key: const ValueKey('voice-record'),
              container: true,
              button: true,
              label: labels(live ? 'Stop recording' : 'Start recording'),
              excludeSemantics: true,
              child: GestureDetector(
                onTap: _busy
                    ? null
                    : live
                    ? () => _guard(_finish)
                    : () => _record(),
                onLongPressStart: live || _busy
                    ? null
                    : (_) => _record(hold: true),
                onLongPressEnd: (_) {
                  if (_hold && _phase == VoicePhase.recording) {
                    unawaited(_guard(_finish));
                  }
                },
                child: Container(
                  width: 76,
                  height: 76,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: live ? scheme.error : scheme.primary,
                  ),
                  child: Icon(
                    live ? Icons.stop_rounded : Icons.mic_rounded,
                    size: 38,
                    color: live ? scheme.onError : scheme.onPrimary,
                  ),
                ),
              ),
            ),
            if (live) const SizedBox(width: 16),
            if (live)
              IconButton.outlined(
                key: const ValueKey('voice-discard'),
                tooltip: labels('Discard recording'),
                onPressed: _busy ? null : _discard,
                icon: const Icon(Icons.delete_outline_rounded),
              ),
          ],
        ),
        const SizedBox(height: 10),
        Text(
          labels(
            live
                ? 'Tap to stop, or let go if you are holding.'
                : 'Tap to record, or hold and let go to stop.',
          ),
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 13),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Playback
// ---------------------------------------------------------------------------

/// Draws stored bars (0..100). Bars before [progress] use [color].
class WaveformPainter extends CustomPainter {
  WaveformPainter(
    this.bars, {
    required this.progress,
    required this.color,
    required this.track,
    this.fixedBars,
  });
  final List<int> bars;
  final double progress;
  final Color color, track;

  /// When set, the strip always has this many slots (live meter).
  final int? fixedBars;

  @override
  void paint(Canvas canvas, Size size) {
    final slots = fixedBars ?? max(1, bars.length);
    final slot = size.width / slots;
    final width = max(1.5, slot * .6);
    final paint = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = width;
    final offset = slots - bars.length;
    for (var i = 0; i < slots; i++) {
      final index = i - offset;
      final value = index < 0 ? 0 : bars[index];
      final height = max(width, size.height * value / 100);
      final x = slot * i + slot / 2;
      paint.color = (i + .5) / slots <= progress ? color : track;
      canvas.drawLine(
        Offset(x, (size.height - height) / 2 + width / 2),
        Offset(x, (size.height + height) / 2 - width / 2),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(WaveformPainter old) =>
      old.progress != progress ||
      old.bars != bars ||
      old.color != color ||
      old.track != track;
}

/// Play/pause, a waveform with a seek bar and the time. The platform player
/// is created on first play, so lists of notes stay cheap.
class VoiceNotePlayer extends StatefulWidget {
  const VoiceNotePlayer({
    super.key,
    required this.file,
    required this.duration,
    required this.waveform,
    this.speaker,
  });
  final File file;
  final Duration duration;
  final List<int> waveform;

  /// The look of whoever recorded it: their chibi lip-syncs while it plays.
  final Json? speaker;

  @override
  State<VoiceNotePlayer> createState() => _VoiceNotePlayerState();
}

class _VoiceNotePlayerState extends State<VoiceNotePlayer> {
  AudioPlayer? _player;
  final _subs = <StreamSubscription<Object?>>[];
  Duration _position = Duration.zero;
  late Duration _total = widget.duration;
  bool _playing = false, _failed = false;
  double? _dragging;
  final _loud = ValueNotifier<double>(0);

  /// The waveform bar under [position], 0 to 1, for the lip-sync.
  double _loudness(Duration position) {
    final bars = widget.waveform;
    if (bars.isEmpty) return .5;
    final at = position.inMilliseconds / max(1, _total.inMilliseconds);
    final index = (at * bars.length).floor().clamp(0, bars.length - 1);
    return (bars[index] / 100).clamp(0.0, 1.0);
  }

  @override
  void didUpdateWidget(VoiceNotePlayer old) {
    super.didUpdateWidget(old);
    if (old.file.path != widget.file.path) {
      unawaited(_release());
      _position = Duration.zero;
      _total = widget.duration;
      _playing = _failed = false;
    }
  }

  @override
  void dispose() {
    unawaited(_release());
    _loud.dispose();
    super.dispose();
  }

  Future<void> _release() async {
    final player = _player;
    _player = null;
    for (final sub in _subs) {
      await sub.cancel();
    }
    _subs.clear();
    await player?.dispose();
  }

  Future<AudioPlayer> _ensure() async {
    final existing = _player;
    if (existing != null) return existing;
    final player = AudioPlayer();
    _player = player;
    _subs.addAll([
      player.onPositionChanged.listen((value) {
        _loud.value = _playing ? _loudness(value) : 0;
        if (mounted && _dragging == null) setState(() => _position = value);
      }),
      player.onDurationChanged.listen((value) {
        if (mounted && value > Duration.zero) setState(() => _total = value);
      }),
      player.onPlayerStateChanged.listen((state) {
        if (state != PlayerState.playing) _loud.value = 0;
        if (mounted) setState(() => _playing = state == PlayerState.playing);
      }),
      player.onPlayerComplete.listen((_) {
        _loud.value = 0;
        if (mounted) {
          setState(() {
            _playing = false;
            _position = Duration.zero;
          });
        }
      }),
    ]);
    return player;
  }

  Future<void> _toggle() async {
    try {
      if (_playing) {
        await _player?.pause();
        return;
      }
      final fresh = _player == null;
      final player = await _ensure();
      if (fresh || player.state == PlayerState.completed) {
        await player.play(
          DeviceFileSource(widget.file.path),
          position: _position,
        );
      } else {
        await player.resume();
      }
    } catch (_) {
      await _release();
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _seek(double fraction) async {
    final target = _total * fraction;
    setState(() {
      _dragging = null;
      _position = target;
    });
    try {
      await _player?.seek(target);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final labels = context.miyoriLabel;
    if (!widget.file.existsSync()) {
      return const LocalizedText('This recording is not on this device.');
    }
    final totalMs = max(1, _total.inMilliseconds);
    final fraction =
        _dragging ?? (_position.inMilliseconds / totalMs).clamp(0.0, 1.0);
    final speaker = widget.speaker;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (speaker != null)
          Center(
            child: ExcludeSemantics(
              child: ValueListenableBuilder<double>(
                valueListenable: _loud,
                // The hand-drawn chibi bobs with the voice: a soft stretch
                // on loud bars, still when the OS asks for less motion.
                builder: (context, loud, child) {
                  final k = MediaQuery.disableAnimationsOf(context)
                      ? 0.0
                      : loud;
                  return Transform(
                    alignment: Alignment.bottomCenter,
                    transform: Matrix4.diagonal3Values(
                      1 - .03 * k,
                      1 + .06 * k,
                      1,
                    ),
                    child: child,
                  );
                },
                child: LivelyChibi(
                  Chibi.of(
                    speaker,
                    size: 120,
                    mood: _playing ? ChibiMood.happy : ChibiMood.smile,
                  ),
                ),
              ),
            ),
          ),
        Row(
          children: [
            IconButton.filled(
              tooltip: labels(_playing ? 'Pause' : 'Play voice note'),
              onPressed: _failed ? null : _toggle,
              icon: Icon(
                _playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: SizedBox(
                height: 44,
                child: ExcludeSemantics(
                  child: CustomPaint(
                    painter: WaveformPainter(
                      widget.waveform,
                      progress: fraction,
                      color: scheme.primary,
                      track: scheme.outlineVariant,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
        Slider(
          value: fraction,
          semanticFormatterCallback: (value) =>
              '${voiceClock(_total * value)} / ${voiceClock(_total)}',
          onChanged: _failed
              ? null
              : (value) => setState(() => _dragging = value),
          onChangeEnd: _failed ? null : _seek,
        ),
        Row(
          children: [
            Text(voiceClock(_total * fraction)),
            const Spacer(),
            Text(voiceClock(_total)),
          ],
        ),
        if (_failed)
          const LocalizedText(
            'This recording cannot be played on this device.',
          ),
      ],
    );
  }
}

/// A player for a saved Voice Diary entry or voice note.
class VoiceEntryPlayer extends StatelessWidget {
  const VoiceEntryPlayer(this.entry, {super.key});
  final Entry entry;

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    if (!validVoiceAudio(entry.data)) {
      return const LocalizedText('This recording is not on this device.');
    }
    return VoiceNotePlayer(
      file: world.vault.file(entry.media.first),
      duration: voiceDuration(entry.data),
      waveform: voiceWaveform(entry.data),
      speaker: avatarOf(world, partner: entry.owner != world.me),
    );
  }
}

// ---------------------------------------------------------------------------
// Voice Diary
// ---------------------------------------------------------------------------

const voiceMoods = [
  'None',
  'Happy',
  'Loved',
  'Calm',
  'Grateful',
  'Tired',
  'Sad',
  'Anxious',
  'Not sure',
];

/// Creates or edits a Voice Diary journal entry (`entryType: voice`).
/// Pops with the saved [Entry].
class VoiceDiaryPage extends StatefulWidget {
  const VoiceDiaryPage({super.key, this.existing});
  final Entry? existing;

  @override
  State<VoiceDiaryPage> createState() => _VoiceDiaryPageState();
}

class _VoiceDiaryPageState extends State<VoiceDiaryPage> {
  late final _title = TextEditingController(
    text: widget.existing?.title == voiceDiaryTitle
        ? ''
        : widget.existing?.title ?? '',
  );
  late final _transcript = TextEditingController(
    text: widget.existing?.body ?? '',
  );
  late String _mood = voiceMoods.contains(widget.existing?.data['mood'])
      ? widget.existing!.data['mood'] as String
      : 'None';
  late bool _personal = widget.existing?.isPrivate ?? true;
  VoiceClip? _clip;
  bool _rerecord = false, _busy = false, _saved = false;

  /// Shown when the last save failed because the device is full. The clip
  /// is kept so the user can free space and save again.
  bool _storageFull = false;

  bool get _savedAudio =>
      widget.existing != null && validVoiceAudio(widget.existing!.data);

  bool get _hasAudio => _clip != null || !_rerecord && _savedAudio;

  @override
  void dispose() {
    _title.dispose();
    _transcript.dispose();
    final clip = _clip;
    if (!_saved && clip != null) {
      unawaited(File(clip.path).delete().then((_) {}, onError: (Object _) {}));
    }
    super.dispose();
  }

  Future<void> _dropClip({bool rerecord = true}) async {
    final clip = _clip;
    setState(() {
      _clip = null;
      _rerecord = rerecord;
      _storageFull = false;
    });
    if (clip != null) {
      final file = File(clip.path);
      if (await file.exists()) await file.delete();
    }
  }

  /// Deletes the new take. A new entry closes; an edited one keeps its
  /// saved recording.
  Future<void> _discard() async {
    if (_busy) return;
    if (!await confirm(
      context,
      'Discard this recording?',
      'The new recording is deleted from this device.',
      'Discard',
    )) {
      return;
    }
    await _dropClip(rerecord: false);
    if (mounted && widget.existing == null) Navigator.pop(context);
  }

  Future<void> _save() async {
    if (_busy || !_hasAudio) return;
    setState(() {
      _busy = true;
      _storageFull = false;
    });
    final world = WorldScope.of(context);
    await protect(context, () async {
      final existing = widget.existing;
      final clip = _clip;
      String? stored;
      try {
        if (clip != null) {
          stored = await storeVoiceRecording(
            world.vault,
            clip.path,
            removeSource: false,
          );
        }
        final media = stored ?? existing!.media.first;
        final data = {
          ...?existing?.data,
          ...voiceDiaryData(
            media: media,
            durationMs:
                clip?.durationMs ?? existing!.data[voiceDurationKey] as int,
            waveform: clip?.waveform ?? voiceWaveform(existing!.data),
            title: _title.text,
            transcript: _transcript.text,
            mood: _mood,
            existing: existing?.data,
          ),
        };
        if (_mood == 'None') data.remove('mood');
        final saved = await world.save(
          'journal',
          data,
          id: existing?.id,
          personal: _personal,
          expectedOperation: existing?.operation,
        );
        _saved = true;
        if (clip != null) {
          await File(clip.path).delete().then((_) {}, onError: (Object _) {});
        }
        if (mounted) Navigator.pop(context, saved);
      } catch (error) {
        // A full device keeps the take on screen so it can be saved again.
        if (!isStorageFull(error)) rethrow;
        if (mounted) setState(() => _storageFull = true);
      } finally {
        if (!_saved && stored != null) {
          await discardVoiceMedia(world.vault, stored);
        }
      }
    });
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final existing = widget.existing;
    final labels = context.miyoriLabel;
    final clip = _clip;
    return Frame(
      title: voiceDiaryTitle,
      localizeTitle: true,
      children: [
        if (clip != null) ...[
          Panel(
            tone: CandyTone.rose,
            child: VoiceNotePlayer(
              file: File(clip.path),
              duration: Duration(milliseconds: clip.durationMs),
              waveform: clip.waveform,
            ),
          ),
          Wrap(
            spacing: 8,
            children: [
              TextButton.icon(
                onPressed: _busy ? null : _dropClip,
                icon: const Icon(Icons.replay_rounded),
                label: const LocalizedText('Record again'),
              ),
              TextButton.icon(
                key: const ValueKey('voice-diary-discard'),
                onPressed: _busy ? null : _discard,
                icon: const Icon(Icons.delete_outline_rounded),
                label: const LocalizedText('Discard'),
              ),
            ],
          ),
        ] else if (_hasAudio) ...[
          Panel(tone: CandyTone.rose, child: VoiceEntryPlayer(existing!)),
          TextButton.icon(
            onPressed: _busy ? null : () => setState(() => _rerecord = true),
            icon: const Icon(Icons.replay_rounded),
            label: const LocalizedText('Record again'),
          ),
        ] else ...[
          VoiceRecorder(
            autoKeep: true,
            onKept: (clip) => setState(() => _clip = clip),
            onCleared: () => setState(() => _clip = null),
          ),
          if (_rerecord && _savedAudio)
            TextButton.icon(
              onPressed: () => setState(() => _rerecord = false),
              icon: const Icon(Icons.undo_rounded),
              label: const LocalizedText('Keep the saved recording'),
            ),
        ],
        if (_storageFull) ...[
          const SizedBox(height: 12),
          Panel(
            key: const ValueKey('voice-diary-storage'),
            tone: CandyTone.butter,
            child: Semantics(
              container: true,
              liveRegion: true,
              child: const Row(
                children: [
                  Icon(Icons.sd_card_alert_outlined),
                  SizedBox(width: 12),
                  Expanded(
                    child: LocalizedText(
                      'There is not enough space to keep this recording. Free some space, then save again.',
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
        const SizedBox(height: 16),
        TextField(
          controller: _title,
          maxLength: 170,
          decoration: InputDecoration(labelText: labels('Title (optional)')),
        ),
        DropdownButtonFormField<String>(
          initialValue: _mood,
          decoration: InputDecoration(labelText: labels('Mood')),
          items: [
            for (final mood in voiceMoods)
              DropdownMenuItem(value: mood, child: LocalizedText(mood)),
          ],
          onChanged: (value) => setState(() => _mood = value ?? 'None'),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _transcript,
          maxLength: voiceTranscriptLimit,
          minLines: 3,
          maxLines: 8,
          decoration: InputDecoration(
            labelText: labels('Transcript note (optional)'),
            helperText: labels(
              'Type what you said if you like. Miyori does not transcribe audio.',
            ),
            helperMaxLines: 3,
          ),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: !_personal,
          onChanged: (value) => setState(() => _personal = !value),
          title: const LocalizedText('Share with partner'),
          subtitle: LocalizedText(
            _personal
                ? 'Only you can see this entry.'
                : 'Included when you share selected items with your partner.',
          ),
        ),
        const SizedBox(height: 12),
        Semantics(
          liveRegion: _busy,
          child: CandyButton(
            key: const ValueKey('voice-diary-save'),
            label: LocalizedText(_busy ? 'Saving…' : 'Save voice diary'),
            icon: !_busy
                ? const Icon(Icons.check_rounded)
                : MediaQuery.disableAnimationsOf(context)
                ? const Icon(Icons.hourglass_top_rounded)
                : const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
            onPressed: _busy || !_hasAudio ? null : _save,
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Voice of Love
// ---------------------------------------------------------------------------

Iterable<Entry> _voiceNotes(BuildContext context) =>
    WorldScope.of(context)
        .list(voiceNoteKind)
        .where((item) => validVoiceNote(item.data));

class VoiceOfLovePage extends StatelessWidget {
  const VoiceOfLovePage({super.key});

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final notes = _voiceNotes(context).toList()
      ..sort(
        (a, b) => (b.data['createdAt'] as String).compareTo(
          a.data['createdAt'] as String,
        ),
      );
    final mine = notes.where((item) => item.owner == world.me);
    final received = notes.where((item) => item.owner != world.me);
    // Through the cloud, a partner's voice note arrives as a shared memory
    // tagged Voice of Love.
    final paired = CloudScope.maybeOf(context)?.paired == true;
    final arrived = world
        .list(memoryKind)
        .where(
          (item) =>
              item.owner != world.me &&
              !item.deleted &&
              // The recording plays from the cloud, so there may be no
              // local file; any attachments it does have are audio.
              item.data['tags'] == voiceLoveTag &&
              item.media.every(isAudio),
        )
        .toList();
    return Frame(
      title: voiceNoteTitle,
      localizeTitle: true,
      actions: [
        if (!paired)
          IconButton(
            icon: const Icon(Icons.file_open_outlined),
            tooltip: context.miyoriLabel('Import a voice note file'),
            onPressed: () => page(context, const TransferView()),
          ),
      ],
      children: [
        Panel(
          tone: CandyTone.rose,
          stitched: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              LocalizedText(
                paired
                    ? 'Record a short voice message, then send it to your partner.'
                    : 'Record a short voice message for your partner. It stays on this device until you share it.',
              ),
              const SizedBox(height: 12),
              CandyButton(
                label: const LocalizedText('Record a voice note'),
                icon: const Icon(Icons.mic_rounded),
                onPressed: () async {
                  final saved = await page<Entry>(
                    context,
                    const VoiceNoteComposer(),
                  );
                  if (saved != null && context.mounted) {
                    await page(context, VoiceNoteDetail(saved.id));
                  }
                },
              ),
              const SizedBox(height: 4),
              // Voice of Love is a message to your partner; the Voice Diary
              // is a journal page about your day. Point to the other one.
              TextButton.icon(
                icon: const Icon(Icons.auto_stories_outlined, size: 18),
                label: const LocalizedText(
                  'Talking about your day? Keep a voice diary',
                ),
                onPressed: () => page(context, const VoiceDiaryPage()),
              ),
            ],
          ),
        ),
        const Section('My voice notes', localize: true),
        if (mine.isEmpty)
          const LocalizedText('Voice notes you record appear here.'),
        for (final item in mine) _VoiceNoteLink(item),
        const Section('From your partner', localize: true),
        if (received.isEmpty && arrived.isEmpty)
          LocalizedText(
            paired
                ? 'Voice notes your partner sends appear here.'
                : 'Import a voice note from your partner to keep it here.',
          ),
        for (final item in arrived)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.graphic_eq_rounded),
            title: Text(item.title),
            subtitle: Text(displayDate(context, item.date), maxLines: 1),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => page(context, MemoryDetail(item.id)),
          ),
        for (final item in received) _VoiceNoteLink(item),
        if (paired)
          OfflineRoute(
            children: [
              TextButton.icon(
                icon: const Icon(Icons.file_open_outlined),
                label: const LocalizedText('Import a voice note file'),
                onPressed: () => page(context, const TransferView()),
              ),
            ],
          ),
      ],
    );
  }
}

class _VoiceNoteLink extends StatelessWidget {
  const _VoiceNoteLink(this.item);
  final Entry item;

  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: EdgeInsets.zero,
    leading: const Icon(Icons.graphic_eq_rounded),
    title: Text(item.title),
    subtitle: Text(
      [
        voiceClock(voiceDuration(item.data)),
        if (item.body.isNotEmpty) item.body,
      ].join(' · '),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    ),
    trailing: const Icon(Icons.chevron_right),
    onTap: () => page(context, VoiceNoteDetail(item.id)),
  );
}

/// Records and saves a new `voice_note`. Pops with the saved [Entry].
class VoiceNoteComposer extends StatefulWidget {
  const VoiceNoteComposer({super.key});

  @override
  State<VoiceNoteComposer> createState() => _VoiceNoteComposerState();
}

class _VoiceNoteComposerState extends State<VoiceNoteComposer> {
  final _name = TextEditingController();
  final _caption = TextEditingController();
  VoiceClip? _clip;
  bool _busy = false, _saved = false;

  @override
  void dispose() {
    _name.dispose();
    _caption.dispose();
    final clip = _clip;
    if (!_saved && clip != null) {
      unawaited(File(clip.path).delete().then((_) {}, onError: (Object _) {}));
    }
    super.dispose();
  }

  Future<void> _save() async {
    final clip = _clip;
    if (_busy || clip == null) return;
    final data = voiceNoteData(
      media: '00000000-0000-4000-8000-000000000000$voiceExtension',
      durationMs: clip.durationMs,
      waveform: clip.waveform,
      name: _name.text,
      caption: _caption.text,
    );
    if (!validVoiceNote(data)) {
      note(context, 'Names can be up to 80 characters and captions up to 280.');
      return;
    }
    setState(() => _busy = true);
    final world = WorldScope.of(context);
    await protect(context, () async {
      String? stored;
      try {
        stored = await storeVoiceRecording(world.vault, clip.path);
        final saved = await world.save(voiceNoteKind, {
          ...data,
          'media': [stored],
        }, personal: false);
        _saved = true;
        if (mounted) Navigator.pop(context, saved);
      } finally {
        if (!_saved && stored != null) {
          await discardVoiceMedia(world.vault, stored);
        }
      }
    });
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final labels = context.miyoriLabel;
    final clip = _clip;
    return Frame(
      title: 'New voice note',
      localizeTitle: true,
      children: [
        if (clip == null)
          // Stopping keeps the clip; Save is the only confirmation.
          VoiceRecorder(
            autoKeep: true,
            onKept: (clip) => setState(() => _clip = clip),
          )
        else ...[
          Panel(
            tone: CandyTone.rose,
            child: VoiceNotePlayer(
              file: File(clip.path),
              duration: Duration(milliseconds: clip.durationMs),
              waveform: clip.waveform,
            ),
          ),
          TextButton.icon(
            onPressed: _busy
                ? null
                : () async {
                    setState(() => _clip = null);
                    final file = File(clip.path);
                    if (await file.exists()) await file.delete();
                  },
            icon: const Icon(Icons.replay_rounded),
            label: const LocalizedText('Record again'),
          ),
        ],
        const SizedBox(height: 16),
        TextField(
          controller: _name,
          maxLength: voiceNoteNameLimit,
          decoration: InputDecoration(labelText: labels('Name (optional)')),
        ),
        TextField(
          controller: _caption,
          maxLength: voiceNoteCaptionLimit,
          minLines: 2,
          maxLines: 4,
          decoration: InputDecoration(labelText: labels('Caption (optional)')),
        ),
        const SizedBox(height: 12),
        CandyButton(
          label: const LocalizedText('Save voice note'),
          icon: const Icon(Icons.check_rounded),
          onPressed: _busy || clip == null ? null : _save,
        ),
      ],
    );
  }
}

class VoiceNoteDetail extends StatefulWidget {
  const VoiceNoteDetail(this.id, {super.key});
  final String id;

  @override
  State<VoiceNoteDetail> createState() => _VoiceNoteDetailState();
}

class _VoiceNoteDetailState extends State<VoiceNoteDetail> {
  bool _busy = false;

  /// The shared-memories hub, when paired through the cloud.
  CloudMemoryHub? _hub(BuildContext context) {
    final account = CloudScope.maybeOf(context);
    return account?.paired == true ? CloudMemoryHub.of(account!) : null;
  }

  static String _sentKey(String id) => 'voiceSent/$id';
  String? _sentTo(World world, Entry item) =>
      world.preferences[_sentKey(item.id)] as String?;

  /// Sends the voice note through the couple cloud as a shared memory that
  /// carries the recording (a copy, so deleting one keeps the other).
  Future<void> _send(Entry item) async {
    final world = WorldScope.of(context);
    final hub = _hub(context);
    if (hub == null || item.media.isEmpty) return;
    final copy = await storeVoiceRecording(
      world.vault,
      world.vault.file(item.media.first).path,
      removeSource: false,
    );
    final memory = await world.save(memoryKind, {
      'title': item.title,
      if (item.body.isNotEmpty) 'body': item.body,
      'date': dayKey(DateTime.now()),
      'tags': voiceLoveTag,
      'media': [copy],
      voiceDurationKey: item.data[voiceDurationKey],
      voiceWaveformKey: item.data[voiceWaveformKey],
    }, personal: false);
    await hub.memories.publish(memory, me: world.me);
    await world.setting(_sentKey(item.id), memory.id);
    if (mounted) {
      heartRain(context);
      note(context, 'Sent to your partner.');
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    await protect(context, action);
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final item = world.entry(widget.id);
    if (item == null ||
        item.kind != voiceNoteKind ||
        item.deleted ||
        !validVoiceNote(item.data)) {
      return const Frame(
        title: voiceNoteTitle,
        localizeTitle: true,
        children: [LocalizedText('This item is unavailable')],
      );
    }
    final mine = item.owner == world.me;
    final labels = context.miyoriLabel;
    return Frame(
      title: voiceNoteTitle,
      localizeTitle: true,
      actions: [
        if (mine)
          IconButton(
            tooltip: labels('Rename'),
            icon: const Icon(Icons.edit_outlined),
            onPressed: _busy
                ? null
                : () => _run(() async {
                    final name = await askText(
                      context,
                      'Rename voice note',
                      'Name',
                      initial: item.title,
                    );
                    if (name == null) return;
                    final data = {
                      ...item.data,
                      'title': name.isEmpty ? voiceNoteTitle : name,
                    };
                    if (!validVoiceNote(data)) {
                      throw const FormatException(
                        'Names can be up to 80 characters and captions up to 280.',
                      );
                    }
                    await world.save(
                      voiceNoteKind,
                      data,
                      id: item.id,
                      expectedOperation: item.operation,
                    );
                  }),
          ),
        if (mine)
          IconButton(
            tooltip: labels('Delete voice note'),
            icon: const Icon(Icons.delete_outline),
            onPressed: _busy
                ? null
                : () => _run(() async {
                    if (!await confirm(
                      context,
                      'Delete voice note?',
                      'Copies already shared may still be with your partner.',
                      'Delete',
                    )) {
                      return;
                    }
                    await world.save(
                      voiceNoteKind,
                      item.data,
                      id: item.id,
                      deleted: true,
                      expectedOperation: item.operation,
                    );
                    if (context.mounted) Navigator.pop(context);
                  }),
          ),
      ],
      children: [
        Text(item.title, style: Theme.of(context).textTheme.headlineSmall),
        LocalizedText(mine ? 'From me' : 'From your partner'),
        const SizedBox(height: 12),
        Panel(tone: CandyTone.rose, child: VoiceEntryPlayer(item)),
        if (item.body.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(item.body),
          ),
        const SizedBox(height: 14),
        if (mine && _hub(context) != null) ...[
          _sentTo(world, item) == null
              ? CandyButton(
                  icon: const Icon(Icons.send_rounded),
                  label: LocalizedText(
                    _busy ? 'Sending…' : 'Send to your partner',
                  ),
                  onPressed: _busy ? null : () => _run(() => _send(item)),
                )
              : const ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.check_circle_rounded),
                  title: LocalizedText('Sent to your partner'),
                  subtitle: LocalizedText('It is in your shared memories too.'),
                ),
          if (canSendTransfer(item, world.me))
            OfflineRoute(
              children: [
                OutlinedButton.icon(
                  icon: const Icon(Icons.ios_share),
                  label: const LocalizedText('Share selected items'),
                  onPressed: _busy
                      ? null
                      : () => page(context, TransferView(selection: [item])),
                ),
              ],
            ),
        ] else if (mine && canSendTransfer(item, world.me))
          OutlinedButton.icon(
            icon: const Icon(Icons.ios_share),
            label: const LocalizedText('Share selected items'),
            onPressed: _busy
                ? null
                : () => page(context, TransferView(selection: [item])),
          ),
      ],
    );
  }
}
