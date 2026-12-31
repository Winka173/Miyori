import 'dart:async';
import 'dart:io' show File, Platform;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

/// `video_player` on Windows, which has no player of its own there: files
/// and the app's own sounds through Windows' media engine
/// (`windows/reel_player.cpp`). Speeds keep the pitch, many play at once.
class WindowsVideoPlayer extends VideoPlayerPlatform {
  WindowsVideoPlayer({
    this.channel = const MethodChannel('miyori/player'),
    this._assets,
  });

  final MethodChannel channel;
  final String? _assets;
  final _events = <int, StreamController<VideoEvent>>{};

  static void registerWith() {
    VideoPlayerPlatform.instance = WindowsVideoPlayer();
  }

  /// Where Flutter keeps the app's assets beside the program.
  String get _assetDir =>
      _assets ??
      '${File(Platform.resolvedExecutable).parent.path}/data/flutter_assets';

  /// Not when registered: Flutter's messenger is not there yet.
  void _listen() => channel.setMethodCallHandler(_heard);

  Future<void> _heard(MethodCall call) async {
    if (call.method != 'event') return;
    final e = call.arguments as Map;
    final out = _events[e['id']];
    if (out == null || out.isClosed) return;
    switch (e['name']) {
      case 'ready':
        out.add(
          VideoEvent(
            eventType: VideoEventType.initialized,
            duration: Duration(milliseconds: e['durationMs'] as int),
            size: Size(
              (e['width'] as int).toDouble(),
              (e['height'] as int).toDouble(),
            ),
            rotationCorrection: 0,
          ),
        );
      case 'failed':
        out.addError(
          PlatformException(
            code: 'VideoError',
            message: 'Windows could not play it: ${e['message']}',
          ),
        );
      case 'ended':
        out.add(VideoEvent(eventType: VideoEventType.completed));
      case 'playing' || 'paused':
        out.add(
          VideoEvent(
            eventType: VideoEventType.isPlayingStateUpdate,
            isPlaying: e['name'] == 'playing',
          ),
        );
    }
  }

  @override
  Future<void> init() async {
    _listen();
    for (final id in _events.keys.toList()) {
      await dispose(id);
    }
  }

  @override
  Future<int?> create(DataSource dataSource) async {
    final source = switch (dataSource.sourceType) {
      DataSourceType.asset => '$_assetDir/${dataSource.asset}',
      DataSourceType.file => dataSource.uri,
      _ => null,
    };
    if (source == null) {
      throw UnimplementedError('Only files play on Windows');
    }
    _listen();
    final id = await channel.invokeMethod<int>('open', {'source': source});
    // Heard from before anyone listens: nothing said meanwhile is lost.
    _events[id!] = StreamController<VideoEvent>();
    return id;
  }

  @override
  Future<int?> createWithOptions(VideoCreationOptions options) =>
      create(options.dataSource);

  @override
  Stream<VideoEvent> videoEventsFor(int playerId) => _events[playerId]!.stream;

  Future<void> _tell(
    String what,
    int id, [
    Map<String, Object> more = const {},
  ]) => channel.invokeMethod<void>(what, {'id': id, ...more});

  @override
  Future<void> dispose(int playerId) async {
    final events = _events.remove(playerId);
    await _tell('close', playerId);
    unawaited(events?.close());
  }

  @override
  Future<void> play(int playerId) => _tell('play', playerId);
  @override
  Future<void> pause(int playerId) => _tell('pause', playerId);
  @override
  Future<void> setLooping(int playerId, bool looping) =>
      _tell('loop', playerId, {'on': looping ? 1 : 0});
  @override
  Future<void> setVolume(int playerId, double volume) =>
      _tell('volume', playerId, {'value': volume});
  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) =>
      _tell('speed', playerId, {'value': speed});
  @override
  Future<void> seekTo(int playerId, Duration position) =>
      _tell('seek', playerId, {'ms': position.inMilliseconds});

  @override
  Future<Duration> getPosition(int playerId) async => Duration(
    milliseconds:
        await channel.invokeMethod<int>('position', {'id': playerId}) ?? 0,
  );

  @override
  Widget buildView(int playerId) => Texture(textureId: playerId);

  @override
  Widget buildViewWithOptions(VideoViewOptions options) =>
      buildView(options.playerId);

  // Windows mixes every player's sound anyway.
  @override
  Future<void> setMixWithOthers(bool mixWithOthers) async {}
}
