import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:miyori_windows/miyori_windows.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('miyori/player');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final calls = <MethodCall>[];

  Future<void> say(Map<String, Object?> event) =>
      messenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(MethodCall('event', event)),
        (_) {},
      );

  setUp(() {
    calls.clear();
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return switch (call.method) {
        'open' => 7,
        'position' => 1234,
        _ => null,
      };
    });
  });

  test('a file and an asset are opened by their place on the disk', () async {
    final player = WindowsVideoPlayer(assets: 'C:/app/data/flutter_assets');
    await player.create(
      DataSource(sourceType: DataSourceType.file, uri: 'file:///C:/a%20b.mp4'),
    );
    await player.create(
      DataSource(
        sourceType: DataSourceType.asset,
        asset: 'assets/music/hop.m4a',
      ),
    );
    expect(
      [for (final c in calls) (c.arguments as Map)['source']],
      [
        'file:///C:/a%20b.mp4',
        'C:/app/data/flutter_assets/assets/music/hop.m4a',
      ],
    );
    await expectLater(
      player.create(
        DataSource(sourceType: DataSourceType.network, uri: 'https://x.y/a'),
      ),
      throwsUnimplementedError,
    );
  });

  test('what Windows says before anyone listens is still heard', () async {
    final player = WindowsVideoPlayer(assets: '');
    final id = (await player.create(
      DataSource(sourceType: DataSourceType.file, uri: 'C:/a.mp4'),
    ))!;
    await say({
      'id': 7,
      'name': 'ready',
      'message': '',
      'width': 640,
      'height': 360,
      'durationMs': 4000,
    });
    await say({'id': 7, 'name': 'playing'});
    await say({'id': 7, 'name': 'ended'});
    await say({'id': 99, 'name': 'ended'});
    final heard = await player.videoEventsFor(id).take(3).toList();
    expect(heard[0].eventType, VideoEventType.initialized);
    expect(heard[0].size, const Size(640, 360));
    expect(heard[0].duration, const Duration(seconds: 4));
    expect(heard[1].isPlaying, isTrue);
    expect(heard[2].eventType, VideoEventType.completed);
  });

  test('a clip that cannot be played is an error on its stream', () async {
    final player = WindowsVideoPlayer(assets: '');
    await player.create(
      DataSource(sourceType: DataSourceType.file, uri: 'C:/a.mp4'),
    );
    final error = expectLater(
      player.videoEventsFor(7),
      emitsError(isA<PlatformException>()),
    );
    await say({'id': 7, 'name': 'failed', 'message': '4 0xC00D5212'});
    await error;
  });

  test('orders go to the right player, and closing ends its events', () async {
    final player = WindowsVideoPlayer(assets: '');
    await player.create(
      DataSource(sourceType: DataSourceType.file, uri: 'C:/a.mp4'),
    );
    calls.clear();
    await player.play(7);
    await player.setVolume(7, .5);
    await player.setPlaybackSpeed(7, 2);
    await player.seekTo(7, const Duration(milliseconds: 1500));
    expect(await player.getPosition(7), const Duration(milliseconds: 1234));
    expect(
      [for (final c in calls) '${c.method} ${c.arguments}'],
      [
        'play {id: 7}',
        'volume {id: 7, value: 0.5}',
        'speed {id: 7, value: 2.0}',
        'seek {id: 7, ms: 1500}',
        'position {id: 7}',
      ],
    );
    final done = expectLater(player.videoEventsFor(7), emitsDone);
    await player.dispose(7);
    await done;
    expect(calls.last.method, 'close');
  });
}
