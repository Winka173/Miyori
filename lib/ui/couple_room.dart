import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/cloud_avatar.dart' show myAvatar, partnerAvatar;
import '../core/cloud_memories.dart' show memoryKind;
import '../core/domain.dart';
import '../core/model.dart' show World;
import '../core/pet.dart';
import '../core/storage.dart' show isVideo;
import '../core/voice.dart' show isAudio;
import 'chibi_walk.dart';
import 'design.dart';
import 'haptics.dart';
import 'pet.dart';
import 'strings.dart';

/// Preference: the photo chosen for each frame (null: the newest one).
const roomFramesKey = 'roomFrames';

/// Where things are in room.webp (room.json, in its 1200x900 pixels).
class RoomLayout {
  RoomLayout(this.frames, this.floorTop, this.floorBottom, this.sofa);
  final List<Rect> frames;
  final double floorTop, floorBottom;

  /// The sofa's seat line: left end, height and width (height 0).
  final Rect sofa;

  static const size = Size(1200, 900);
  static Future<RoomLayout>? _cached;
  static Future<RoomLayout> load() => _cached ??= rootBundle
      .loadString('assets/illustrations/keobong/room/room.json')
      .then(parse);

  static RoomLayout parse(String text) {
    final json = jsonDecode(text) as Map<String, dynamic>;
    double n(Object? v) => (v as num).toDouble();
    final floor = json['floor'] as Map<String, dynamic>;
    final sofa = json['sofa'] as Map<String, dynamic>;
    return RoomLayout(
      [
        for (final f in (json['frames'] as List).cast<Map<String, dynamic>>())
          Rect.fromLTWH(n(f['x']), n(f['y']), n(f['w']), n(f['h'])),
      ],
      n(floor['top']),
      n(floor['bottom']),
      Rect.fromLTWH(n(sofa['x']), n(sofa['y']), n(sofa['w']), 0),
    );
  }
}

/// The photo for each of [count] frames: a chosen one that is still here,
/// otherwise the next of [pool] (newest first) not chosen elsewhere.
List<String?> fillFrames(
  List<Object?> chosen,
  List<String> pool,
  int count,
  bool Function(String name) exists,
) {
  final kept = [
    for (var i = 0; i < count; i++)
      i < chosen.length && chosen[i] is String && exists(chosen[i]! as String)
          ? chosen[i]! as String
          : null,
  ];
  final free = pool.where((name) => !kept.contains(name)).iterator;
  return [
    for (final name in kept) name ?? (free.moveNext() ? free.current : null),
  ];
}

/// Photos the two have kept together (not private ones), newest first.
List<String> roomPool(World world) {
  final pool = <String>[];
  for (final kind in const [memoryKind, 'journal']) {
    for (final entry in world.list(kind)) {
      if (entry.isPrivate) continue;
      for (final name in entry.media) {
        if (isVideo(name) || isAudio(name) || pool.contains(name)) continue;
        if (world.vault.file(name).existsSync()) pool.add(name);
      }
    }
  }
  return pool;
}

/// Our room: the couple's photos on the wall, their chibis wandering about,
/// sitting on the sofa, and Mochi on the rug.
class CoupleRoom extends StatefulWidget {
  const CoupleRoom({super.key});
  @override
  State<CoupleRoom> createState() => _CoupleRoomState();
}

class _Walker {
  _Walker(double x, double y)
    : stride = ChibiStride(position: Offset(x, y), size: 150);

  /// Turns before it walks and steps on its way (room coordinates).
  final ChibiStride stride;
  double until = 0, waveUntil = 0, sitAt = -1;
  String mode = 'idle'; // idle, walk, sit
  int seat = -1;
  double get x => stride.position.dx;
  double get y => stride.position.dy;
}

class _CoupleRoomState extends State<CoupleRoom>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_tick);
  // Each frame rebuilds only the walkers, not the room and its photos.
  final _frame = ValueNotifier<int>(0);
  final _random = Random();
  final _walkers = [_Walker(380, 760), _Walker(820, 800)];
  RoomLayout? _room;
  Duration _last = Duration.zero;
  double _clock = 0;

  @override
  void initState() {
    super.initState();
    unawaited(
      RoomLayout.load().then((room) {
        if (mounted) setState(() => _room = room);
      }),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final run = KeoBong.loops && !KeoBong.still(context);
    if (run && !_ticker.isActive) {
      _last = Duration.zero;
      unawaited(_ticker.start());
    } else if (!run && _ticker.isActive) {
      _ticker.stop();
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _frame.dispose();
    super.dispose();
  }

  void _tick(Duration elapsed) {
    final room = _room;
    final dt = _last == Duration.zero
        ? .016
        : ((elapsed - _last).inMicroseconds / 1e6).clamp(0.0, .05);
    _last = elapsed;
    _clock += dt;
    if (room == null) return;
    for (final w in _walkers) {
      switch (w.mode) {
        case 'walk':
          w.stride.advance(dt);
          if (!w.stride.moving) {
            if (w.seat >= 0) {
              // Hops up onto the sofa.
              w.stride.place(Offset(w.x, room.sofa.top + 70));
              w
                ..mode = 'sit'
                ..sitAt = _clock
                ..until = _clock + 6 + _random.nextDouble() * 6;
            } else {
              w
                ..mode = 'idle'
                ..until = _clock + 1.5 + _random.nextDouble() * 3;
            }
          }
        case 'sit':
          if (_clock > w.until) {
            w.stride.place(Offset(w.x, room.floorTop + 30));
            w
              ..mode = 'idle'
              ..seat = -1
              ..sitAt = _clock
              ..until = _clock + 1;
          }
        default:
          if (_clock > w.until) _decide(w, room);
      }
    }
    _frame.value++;
  }

  void _decide(_Walker w, RoomLayout room) {
    final taken = {for (final o in _walkers) o.seat};
    final seat = taken.contains(0) ? 1 : 0;
    final Offset target;
    if (_random.nextDouble() < .3 && !taken.contains(seat)) {
      w.seat = seat;
      target = Offset(
        room.sofa.left + room.sofa.width * (seat == 0 ? .3 : .7),
        room.floorTop + 30,
      );
    } else {
      target = Offset(
        140 + _random.nextDouble() * 920,
        room.floorTop +
            40 +
            _random.nextDouble() * (room.floorBottom - room.floorTop - 50),
      );
    }
    // Turns to face the way it goes first, walks, settles, turns back.
    w.stride.walkTo(target);
    w.mode = 'walk';
  }

  Future<void> _choose(int index, List<String> pool) async {
    final world = WorldScope.of(context);
    final picked = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => _PhotoPicker(pool),
    );
    if (picked == null || !mounted) return;
    await protect(context, () async {
      final name = picked == _PhotoPicker.fromPhone
          ? await pickMedia(context, compress: true)
          : picked;
      if (name == null) return;
      final chosen = List<Object?>.from(
        world.preferences[roomFramesKey] as List? ?? const [],
      );
      while (chosen.length <= index) {
        chosen.add(null);
      }
      chosen[index] = name == _PhotoPicker.newest ? null : name;
      await world.setting(roomFramesKey, chosen);
    });
  }

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final labels = context.miyoriLabel;
    final room = _room;
    return Frame(
      title: 'Our room',
      localizeTitle: true,
      children: [
        if (room == null)
          const AspectRatio(aspectRatio: 4 / 3, child: Skeleton())
        else
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 820),
              child: AspectRatio(
                aspectRatio: 4 / 3,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(18),
                  child: LayoutBuilder(
                    builder: (context, box) =>
                        _scene(context, world, room, box.maxWidth / 1200),
                  ),
                ),
              ),
            ),
          ),
        const SizedBox(height: 12),
        Text(
          labels('Tap a frame to hang a photo. Tap your chibis to say hi.'),
          textAlign: TextAlign.center,
        ),
      ],
    );
  }

  Widget _scene(BuildContext context, World world, RoomLayout room, double k) {
    final labels = context.miyoriLabel;
    final pool = roomPool(world);
    final photos = fillFrames(
      world.preferences[roomFramesKey] as List? ?? const [],
      pool,
      room.frames.length,
      (name) => world.vault.file(name).existsSync(),
    );
    final avatars = [myAvatar(world), partnerAvatar(world)];
    final hour = DateTime.now().hour;
    return Stack(
      children: [
        Positioned.fill(
          child: Image.asset(
            'assets/illustrations/keobong/room/room.webp',
            fit: BoxFit.fill,
            excludeFromSemantics: true,
          ),
        ),
        for (var i = 0; i < room.frames.length; i++)
          Positioned.fromRect(
            rect: Rect.fromLTWH(
              room.frames[i].left * k,
              room.frames[i].top * k,
              room.frames[i].width * k,
              room.frames[i].height * k,
            ),
            child: Semantics(
              button: true,
              label: '${labels('Photo frame')} ${i + 1}',
              hint: labels('Choose a photo'),
              child: GestureDetector(
                onTap: () => _choose(i, pool),
                child: photos[i] == null
                    ? ColoredBox(
                        color: const Color(0xfff6efe6),
                        child: Icon(
                          Icons.add_photo_alternate_outlined,
                          size: min(28, room.frames[i].shortestSide * k * .6),
                          color: const Color(0xffb98a6a),
                        ),
                      )
                    : Image.file(
                        world.vault.file(photos[i]!),
                        fit: BoxFit.cover,
                        cacheWidth: 360,
                        excludeFromSemantics: true,
                        errorBuilder: (_, _, _) => const SizedBox.shrink(),
                      ),
              ),
            ),
          ),
        // Mochi naps on the rug at night and sits there by day.
        Positioned(
          left: 250 * k,
          top: (room.floorTop + 150) * k - 141 * k,
          child: PetMochi(
            size: 141 * k,
            pose: hour >= 22 || hour < 6 ? PetPose.sleep : PetPose.sit,
            walkOnIdle: true,
          ),
        ),
        Positioned.fill(
          child: ValueListenableBuilder<int>(
            valueListenable: _frame,
            builder: (context, _, _) {
              final order = [0, 1]
                ..sort((a, b) => _walkers[a].y.compareTo(_walkers[b].y));
              return Stack(
                clipBehavior: Clip.none,
                children: [
                  for (final i in order)
                    _walker(room, k, _walkers[i], avatars[i], i == 0),
                ],
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _walker(RoomLayout room, double k, _Walker w, Json? avatar, bool me) {
    final depth = w.mode == 'sit'
        ? 0.0
        : ((w.y - room.floorTop) / (room.floorBottom - room.floorTop)).clamp(
            0.0,
            1.0,
          );
    final height = 300 * (.82 + .18 * depth) * k;
    final width = height * 600 / 850;
    final walking = w.mode == 'walk';
    final waving = _clock < w.waveUntil;
    final since = _clock - w.sitAt;
    final g = walking
        ? w.stride.gait
        : ChibiGait.settling(w.stride.yaw, since < .2 ? since / .2 : 1);
    // The stride works in room units; the bob is drawn at the room's scale.
    final gait = g.copyWith(bob: g.bob * k);
    final chibi = Chibi.of(
      avatar,
      partner: !me,
      full: true,
      size: width,
      pose: waving
          ? ChibiPose.wave
          : w.mode == 'sit'
          ? ChibiPose.sit
          : ChibiPose.none,
      mood: waving ? ChibiMood.happy : ChibiMood.smile,
    );
    w.stride.painted = chibi.costume == null;
    // Match the room-space travel speed to the painted stance registration.
    if (k > 0) w.stride.size = w.stride.painted ? width / k : 150;
    return Positioned(
      left: w.x * k - width / 2,
      top: w.y * k - height,
      child: Semantics(
        button: true,
        label: context.miyoriLabel(me ? 'Your chibi' : 'Your partner’s chibi'),
        child: GestureDetector(
          onTap: () {
            MiyoriFeedback.light(context);
            w.waveUntil = _clock + 1.6;
            _frame.value++;
          },
          child: walking
              ? ChibiFigure(chibi, gait: gait)
              : ChibiFigure(LivelyChibi(chibi), gait: gait),
        ),
      ),
    );
  }
}

class _PhotoPicker extends StatelessWidget {
  const _PhotoPicker(this.pool);
  final List<String> pool;
  static const fromPhone = '\u0000phone', newest = '\u0000newest';

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                CandyButton(
                  compact: true,
                  icon: const Icon(Icons.photo_library_outlined),
                  label: const LocalizedText('From your phone'),
                  onPressed: () => Navigator.pop(context, fromPhone),
                ),
                CandyButton(
                  compact: true,
                  icon: const Icon(Icons.auto_awesome_outlined),
                  label: const LocalizedText('Newest photo'),
                  onPressed: () => Navigator.pop(context, newest),
                ),
              ],
            ),
            if (pool.isNotEmpty) ...[
              const SizedBox(height: 12),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 320),
                child: GridView.builder(
                  shrinkWrap: true,
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 110,
                    mainAxisSpacing: 6,
                    crossAxisSpacing: 6,
                  ),
                  itemCount: pool.length,
                  itemBuilder: (context, index) => Semantics(
                    button: true,
                    label: '${context.miyoriLabel('Photo')} ${index + 1}',
                    child: InkWell(
                      onTap: () => Navigator.pop(context, pool[index]),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: Image.file(
                          world.vault.file(pool[index]),
                          fit: BoxFit.cover,
                          cacheWidth: 220,
                          excludeFromSemantics: true,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ] else ...[
              const SizedBox(height: 12),
              const LocalizedText(
                'Photos you keep in Memories or the journal show up here.',
              ),
            ],
          ],
        ),
      ),
    );
  }
}
