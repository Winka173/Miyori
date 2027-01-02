import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/backup_preferences.dart' show roomFramesKey;
import '../core/cloud_avatar.dart' show myAvatar, partnerAvatar;
import '../core/cloud_memories.dart' show memoryKind;
import '../core/model.dart' show World;
import '../core/pet.dart';
import '../core/storage.dart' show isVideo;
import '../core/voice.dart' show isAudio;
import 'design.dart';
import 'pet.dart';
import 'strings.dart';

/// Preference: the photo chosen for each frame (null: the newest one).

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

/// The couple’s photos, their chibis and Mochi on the rug.
class CoupleRoom extends StatefulWidget {
  const CoupleRoom({super.key});
  @override
  State<CoupleRoom> createState() => _CoupleRoomState();
}

class _CoupleRoomState extends State<CoupleRoom> {
  RoomLayout? _room;

  @override
  void initState() {
    super.initState();
    unawaited(
      RoomLayout.load().then((room) {
        if (mounted) setState(() => _room = room);
      }),
    );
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
    return ChibiCouple(
      child: Stack(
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
            ),
          ),
          for (var i = 0; i < 2; i++)
            Positioned(
              left: (i == 0 ? 372 : 636) * k,
              top: (room.floorTop + 150 - _tall) * k,
              child: Semantics(
                button: true,
                label: labels(i == 0 ? 'Your chibi' : 'Your partner’s chibi'),
                child: LivelyChibi(
                  Chibi.of(
                    avatars[i],
                    partner: i == 1,
                    full: true,
                    size: _tall * k * 600 / 850,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// Height of a chibi in the picture of the room.
  static const _tall = 350.0;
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
