import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:archive/archive.dart';
import 'package:path_provider/path_provider.dart';

import 'package:material_ui/material_ui.dart';
import 'package:geolocator/geolocator.dart';

import '../core/domain.dart';
import '../core/tree_growth.dart';
import 'avatar_art.dart';
import 'cloud_distance_card.dart';
import 'cloud_space.dart' show CloudScope;
import 'design.dart';
import 'strings.dart';
import 'forms.dart';
import 'home.dart' show MilestoneDetail;
import 'journal.dart';
import 'paywall.dart';
import 'plans.dart';

export 'avatar_art.dart' show AvatarArt;

int fingerprint(String value) =>
    value.codeUnits.fold(0, (hash, code) => (hash * 31 + code) & 0x7fffffff);

String _starKey(Entry entry) => entry.data['source'] as String? ?? entry.id;

String _starDate(Entry entry) => entry.kind == 'goal'
    ? entry.data['completed'] as String? ?? entry.date
    : entry.date;

class Galaxy extends StatefulWidget {
  const Galaxy({super.key, this.initialStar});
  final String? initialStar;
  @override
  State<Galaxy> createState() => _GalaxyState();
}

class _GalaxyState extends State<Galaxy> with SingleTickerProviderStateMixin {
  bool openedInitial = false;
  late final AnimationController shimmer = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 8),
  )..repeat();
  final transform = TransformationController();
  bool theater = false;
  String period = 'All years';
  @override
  void dispose() {
    shimmer.dispose();
    transform.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final timeline = world.timeline;
    final goalIds = {
      for (final entry in timeline)
        if (entry.kind == 'goal') entry.id,
    };
    final today = dayKey(DateTime.now());
    final all = timeline
        .where(
          (entry) =>
              !goalIds.contains(entry.data['goalSource']) &&
              (entry.kind != 'milestone' || entry.date.compareTo(today) <= 0),
        )
        .toList();
    final custom = world.list('star');
    final settings = world.list('galaxy').firstOrNull;
    final sky = settings?.data['sky'] as String? ?? 'Twilight';
    final starColor = switch (settings?.data['color']) {
      'Pink' => const Color(0xffffa9c4),
      'Mint' => mint,
      'Lavender' => lavender,
      _ => apricot,
    };
    final overridden = {
      for (final star in custom)
        if (star.data['source'] != null) star.data['source'] as String: star,
    };
    final years =
        all
            .map((e) => _starDate(e).split('-').first)
            .where((e) => e.isNotEmpty)
            .toSet()
            .toList()
          ..sort();
    final candidates = [
      ...all
          .where(
            (e) => period == 'All years' || _starDate(e).startsWith(period),
          )
          .map((e) => overridden[e.id] ?? e),
      ...custom.where((e) => e.data['source'] == null && !e.isPrivate),
    ];
    final records = candidates.take(75).toList();
    final initialStar = widget.initialStar;
    if (initialStar != null &&
        period == 'All years' &&
        !records.any((entry) => _starKey(entry) == initialStar)) {
      final target = candidates
          .where((entry) => _starKey(entry) == initialStar)
          .firstOrNull;
      if (target != null) {
        if (records.length == 75) records.removeLast();
        records.add(target);
      }
    }
    final priorKeys = {for (final star in custom) star.id: _starKey(star)};
    final connections = {
      for (final edge
          in (settings?.data['edges'] as List? ?? []).whereType<String>())
        _skyEdge(edge.split('/').map((key) => priorKeys[key] ?? key)),
    }.where((edge) => edge.isNotEmpty).toList();
    final start = DateTime.tryParse(world.relationshipStart);
    final anniversary =
        start != null && Together(start, DateTime.now()).countdown == 0;

    Future<void> controls() async {
      final premium = PremiumScope.of(context);
      await page(
        context,
        EntryEditor(
          title: 'Customize your sky',
          kind: 'galaxy',
          existing: settings,
          id: world.singleton('galaxy'),
          initial: {'sky': sky},
          fields: [
            Field(
              'sky',
              'Sky',
              choices: [
                'Twilight',
                if (premium.active) ...['Aurora', 'Rose nebula', 'Deep ocean'],
              ],
            ),
            const Field(
              'color',
              'Starlight',
              choices: ['Gold', 'Pink', 'Mint', 'Lavender'],
            ),
          ],
        ),
      );
    }

    Future<void> detail(Entry star) async {
      await page(
        context,
        Builder(
          builder: (context) {
            final current = WorldScope.of(context);
            final source = current.entry(_starKey(star));
            if (source == null || source.isPrivate || source.deleted) {
              return const Frame(
                title: 'Star',
                children: [LocalizedText('This moment is no longer shared.')],
              );
            }
            return Frame(
              title: star.title,
              children: [
                Scene(
                  height: 138,
                  pair: false,
                  child: Text(
                    star.title,
                    style: Theme.of(context).textTheme.headlineLarge!
                        .copyWith(color: paper),
                  ),
                ),
                const SizedBox(height: 12),
                Text(displayDate(context, _starDate(source))),
                if (source.body.isNotEmpty) Text(source.body),
                if (source.kind == 'memory')
                  TextButton(
                    onPressed: () => page(context, MemoryDetail(source.id)),
                    child: const LocalizedText('Open memory'),
                  ),
                if (source.kind == 'goal')
                  TextButton(
                    onPressed: () => page(context, GoalDetail(source.id)),
                    child: const LocalizedText('Open adventure'),
                  ),
                if (source.kind == 'milestone')
                  TextButton(
                    onPressed: () => page(context, MilestoneDetail(source.id)),
                    child: const LocalizedText('Open milestone'),
                  ),
                OutlinedButton(
                  onPressed: () async {
                    final name = await askText(
                      context,
                      'Name this star',
                      'Star name',
                    );
                    if (name == null || name.isEmpty || !context.mounted) {
                      return;
                    }
                    await protect(context, () async {
                      await world.save(
                        'star',
                        {
                          'title': name,
                          if (source.kind != 'star') 'source': source.id,
                          'date': _starDate(source).isEmpty
                              ? dayKey(DateTime.now())
                              : _starDate(source),
                        },
                        id: star.kind == 'star'
                            ? star.id
                            : world.singleton('star', source.id),
                      );
                      if (context.mounted) Navigator.pop(context);
                    });
                  },
                  child: const LocalizedText('Name star'),
                ),
                if (records.length > 1)
                  const Section('Connect a constellation'),
                for (final other in records.where(
                  (entry) => _starKey(entry) != _starKey(star),
                ))
                  Builder(
                    builder: (context) {
                      final visible = current.entry(_starKey(other));
                      if (visible == null ||
                          visible.isPrivate ||
                          visible.deleted) {
                        return const SizedBox.shrink();
                      }
                      final key = _skyEdge([_starKey(star), _starKey(other)]);
                      return CheckboxListTile(
                        title: Text(other.title),
                        value: connections.contains(key),
                        onChanged: (add) => protect(context, () async {
                          final next = {...connections};
                          if (add == true) {
                            next.add(key);
                          } else {
                            next.remove(key);
                          }
                          await world.save(
                            'galaxy',
                            {...?settings?.data, 'edges': next.toList()},
                            id: world.singleton('galaxy'),
                            expectedOperation: settings?.operation,
                          );
                          if (context.mounted) Navigator.pop(context);
                        }),
                      );
                    },
                  ),
              ],
            );
          },
        ),
      );
    }

    final reduce = MediaQuery.disableAnimationsOf(context);
    if (!openedInitial && widget.initialStar != null) {
      openedInitial = true;
      final initial = records
          .where(
            (entry) =>
                entry.id == widget.initialStar ||
                _starKey(entry) == widget.initialStar,
          )
          .firstOrNull;
      if (initial != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) unawaited(detail(initial));
        });
      }
    }

    return Frame(
      title: 'Our Galaxy',
      actions: [
        IconButton(
          tooltip: theater ? 'Exit presentation' : 'Presentation mode',
          onPressed: () => setState(() => theater = !theater),
          icon: Icon(theater ? Icons.fullscreen_exit : Icons.fullscreen),
        ),
        IconButton(
          tooltip: 'Customize sky',
          onPressed: controls,
          icon: const Icon(Icons.palette_outlined),
        ),
      ],
      children: [
        if (!theater)
          Section(
            'Look what we’ve made',
            subtitle: anniversary
                ? 'Anniversary skies are glowing tonight.'
                : 'Every star holds a moment.',
          ),
        ClipRRect(
          borderRadius: BorderRadius.circular(26),
          child: SizedBox(
            height: theater ? MediaQuery.sizeOf(context).height * .72 : 410,
            child: LayoutBuilder(
              builder: (context, size) {
                final placements = <String, Offset>{};
                for (final entry in records) {
                  final key = _starKey(entry);
                  final random = Random(fingerprint(key));
                  placements[key] = Offset(
                    24 + random.nextDouble() * (size.maxWidth - 48),
                    28 + random.nextDouble() * (size.maxHeight - 56),
                  );
                }
                return InteractiveViewer(
                  transformationController: transform,
                  maxScale: 4,
                  minScale: 1,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      const SceneImage(SceneArtwork.galaxy),
                      CustomPaint(
                        painter: SkyPainter(
                          sky,
                          starColor,
                          placements,
                          connections,
                          anniversary,
                          reduce ? null : shimmer,
                        ),
                      ),
                      for (final entry in records)
                        Positioned(
                          left: placements[_starKey(entry)]!.dx - 23,
                          top: placements[_starKey(entry)]!.dy - 23,
                          child: IconButton(
                            tooltip: entry.title,
                            color: starColor,
                            iconSize: 20,
                            onPressed: () => detail(entry),
                            icon: const Icon(Icons.auto_awesome),
                          ),
                        ),
                      if (records.isEmpty)
                        const Center(
                          child: Padding(
                            padding: EdgeInsets.all(24),
                            child: Text(
                              'Add a memory or milestone to light the first star.',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: paper),
                            ),
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
        Wrap(
          spacing: 8,
          children: [
            IconButton(
              tooltip: 'Zoom in',
              onPressed: () =>
                  transform.value = Matrix4.diagonal3Values(2, 2, 1),
              icon: const Icon(Icons.zoom_in),
            ),
            IconButton(
              tooltip: 'Reset sky view',
              onPressed: () => transform.value = Matrix4.identity(),
              icon: const Icon(Icons.zoom_out_map),
            ),
            TextButton(
              onPressed: () => page(
                context,
                EntryEditor(
                  title: 'Add a star',
                  kind: 'star',
                  initial: {'date': dayKey(DateTime.now())},
                  fields: const [
                    Field('title', 'Star name', required: true),
                    Field('body', 'The moment', lines: 4),
                  ],
                ),
              ),
              child: const LocalizedText('Add a star'),
            ),
            if (!PremiumScope.of(context).active)
              TextButton(
                onPressed: () => page(context, const Paywall()),
                child: const LocalizedText('More skies'),
              ),
          ],
        ),
        if (!theater) ...[
          Wrap(
            spacing: 8,
            children: [
              for (final year in ['All years', ...years])
                ChoiceChip(
                  label: Text(year),
                  selected: period == year,
                  onSelected: (_) => setState(() => period = year),
                ),
            ],
          ),
          for (final item in records)
            ListTile(
              leading: const Icon(Icons.star_outline),
              title: Text(item.title),
              subtitle: Text(displayDate(context, _starDate(item))),
              onTap: () => detail(item),
            ),
        ],
      ],
    );
  }
}

String _skyEdge(Iterable<String> endpoints) {
  final pair = endpoints.toSet().toList()..sort();
  return pair.length == 2 ? pair.join('/') : '';
}

class SkyPainter extends CustomPainter {
  SkyPainter(
    this.sky,
    this.star,
    this.placements,
    this.links,
    this.anniversary,
    this.motion,
  ) : super(repaint: motion);
  final String sky;
  final Color star;
  final Map<String, Offset> placements;
  final List<String> links;
  final bool anniversary;
  final Animation<double>? motion;
  @override
  void paint(Canvas c, Size s) {
    final bounds = Offset.zero & s;
    final colors = switch (sky) {
      'Aurora' => [
        const Color(0xff101b32),
        const Color(0xff226247),
        const Color(0xff43315a),
      ],
      'Rose nebula' => [
        const Color(0xff240d2e),
        const Color(0xff6c3157),
        const Color(0xff322047),
      ],
      'Deep ocean' => [
        const Color(0xff07142c),
        const Color(0xff184c66),
        const Color(0xff282345),
      ],
      _ => [
        const Color(0xff161128),
        const Color(0xff423864),
        const Color(0xff231833),
      ],
    };
    final paint = Paint()
      ..shader = LinearGradient(
        colors: colors.map((color) => color.withValues(alpha: .52)).toList(),
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ).createShader(bounds);
    c.drawRect(bounds, paint);
    final random = Random(617);
    paint.shader = null;
    final phase = (motion?.value ?? 0) * 2 * pi;
    for (var i = 0; i < 180; i++) {
      final at = Offset(
        random.nextDouble() * s.width,
        random.nextDouble() * s.height,
      );
      final radius = random.nextDouble() * 1.5 + .25;
      paint.color = star.withValues(
        alpha: (.4 + .27 * sin(i + phase)).clamp(0, 1),
      );
      c.drawCircle(at, radius, paint);
    }
    paint
      ..strokeWidth = 1.15
      ..color = star.withValues(alpha: .7);
    for (final link in links) {
      final pair = link.split('/');
      if (pair.length != 2) continue;
      final a = placements[pair.first], b = placements[pair.last];
      if (a != null && b != null) c.drawLine(a, b, paint);
    }
    for (final center in placements.values) {
      final r = anniversary ? 26.0 : 17.0;
      paint.shader = RadialGradient(
        colors: [star.withValues(alpha: .42), star.withValues(alpha: 0)],
      ).createShader(Rect.fromCircle(center: center, radius: r));
      c.drawCircle(center, r, paint);
    }
  }

  @override
  bool shouldRepaint(covariant SkyPainter oldDelegate) => true;
}

class TreeView extends StatelessWidget {
  const TreeView({super.key});
  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final premium = PremiumScope.of(context);
    final ledger = readGrowth(world.preferences['treeGrowth']);
    final count = ledger.length;
    final stage = growthThresholds.lastIndexWhere((limit) => count >= limit);
    final next = stage + 1 < growthThresholds.length
        ? growthThresholds[stage + 1]
        : null;
    final item = world.list('tree').firstOrNull;
    final data = item?.data ?? {};
    return Frame(
      title: 'Relationship tree',
      actions: [
        IconButton(
          tooltip: 'Customize garden',
          icon: const Icon(Icons.tune),
          onPressed: () => page(
            context,
            EntryEditor(
              title: 'Your garden',
              kind: 'tree',
              existing: item,
              id: world.singleton('tree'),
              fields: [
                Field(
                  'species',
                  'Tree species',
                  choices: [
                    'Orchard',
                    'Willow',
                    if (premium.active) ...['Cherry blossom', 'Golden maple'],
                  ],
                ),
                const Field(
                  'season',
                  'Season',
                  choices: ['Spring', 'Summer', 'Autumn', 'Winter'],
                ),
                const Field(
                  'weather',
                  'Weather',
                  choices: ['Clear', 'Rain', 'Snow'],
                ),
                const Field(
                  'yard',
                  'Environment',
                  choices: ['Meadow', 'Hills', 'Lakeside'],
                ),
                const Field(
                  'decor',
                  'Decoration',
                  choices: ['None', 'Lanterns', 'Ribbon', 'Birdhouse'],
                ),
              ],
            ),
          ),
        ),
      ],
      children: [
        Section(
          growthStages[stage],
          subtitle:
              'Your garden has grown through $count shared moments and anniversaries.',
        ),
        ClipRRect(
          borderRadius: BorderRadius.circular(26),
          child: SizedBox(
            height: 320,
            child: AnimatedSwitcher(
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 420),
              child: CustomPaint(
                key: ValueKey(stage),
                painter: TreePainter(stage, data),
                size: Size.infinite,
              ),
            ),
          ),
        ),
        if (next != null) ...[
          const SizedBox(height: 12),
          Text(
            '$count of $next shared moments to ${growthStages[stage + 1].toLowerCase()}',
          ),
          const SizedBox(height: 6),
          LinearProgressIndicator(
            value:
                (count - growthThresholds[stage]) /
                (next - growthThresholds[stage]),
            semanticsLabel: 'Progress to ${growthStages[stage + 1]}',
          ),
        ],
        if (!premium.active)
          TextButton(
            onPressed: () => page(context, const Paywall()),
            child: const LocalizedText('Explore more tree species'),
          ),
        if (stage > 0) const Section('Stages reached'),
        for (var level = stage; level > 0; level--)
          ListTile(
            leading: const Icon(Icons.park_outlined),
            title: Text(growthStages[level]),
            subtitle: Text(
              displayDate(context, ledger[growthThresholds[level] - 1].day),
            ),
          ),
        const Section('Growth history'),
        if (ledger.isEmpty)
          const LocalizedText(
            'Your tree will sprout when the first moment is added.',
          ),
        for (final mark in ledger.reversed.take(30)) _GrowthTile(mark),
      ],
    );
  }
}

class _GrowthTile extends StatelessWidget {
  const _GrowthTile(this.mark);
  final GrowthMark mark;

  @override
  Widget build(BuildContext context) {
    final entry = WorldScope.of(context).entry(mark.source);
    final shared = entry != null && !entry.isPrivate && !entry.deleted;
    final title = switch (mark.kind) {
      'anniversary' => 'Anniversary',
      'goal' => 'Completed adventure',
      'milestone' => 'Shared milestone',
      _ => 'Shared memory',
    };
    final target = shared
        ? switch (entry.kind) {
            'goal' => GoalDetail(entry.id),
            'memory' => MemoryDetail(entry.id),
            'milestone' => MilestoneDetail(entry.id),
            _ => null,
          }
        : null;
    return ListTile(
      leading: Icon(
        mark.kind == 'anniversary'
            ? Icons.celebration_outlined
            : Icons.eco_outlined,
      ),
      title: Text(shared && entry.title.isNotEmpty ? entry.title : title),
      subtitle: Text(displayDate(context, mark.day)),
      trailing: target == null ? null : const Icon(Icons.chevron_right),
      onTap: target == null ? null : () => page(context, target),
    );
  }
}

class TreePainter extends CustomPainter {
  TreePainter(this.stage, this.data);
  final int stage;
  final Json data;
  @override
  void paint(Canvas c, Size s) {
    final paint = Paint();
    final season = data['season'] ?? 'Spring';
    final sky = season == 'Winter'
        ? const Color(0xffddd9ef)
        : const Color(0xffffe7c8);
    final leaves = switch (data['species']) {
      'Cherry blossom' => const Color(0xffdf89b1),
      'Golden maple' => const Color(0xffc88131),
      _ => switch (season) {
        'Autumn' => const Color(0xffd88455),
        'Winter' => const Color(0xffa5a0ba),
        _ => const Color(0xff57947d),
      },
    };
    c.drawRect(Offset.zero & s, paint..color = sky);
    final middle = s.width / 2, floor = s.height * .84;
    c.drawCircle(
      Offset(s.width * .79, s.height * .22),
      25,
      paint..color = const Color(0xffffb980),
    );
    c.drawPath(
      Path()
        ..moveTo(0, floor)
        ..quadraticBezierTo(
          s.width * .30,
          data['yard'] == 'Hills' ? floor - 97 : floor - 40,
          s.width,
          floor - 18,
        )
        ..lineTo(s.width, s.height)
        ..lineTo(0, s.height)
        ..close(),
      paint
        ..color = season == 'Winter'
            ? paper
            : data['yard'] == 'Lakeside'
            ? const Color(0xff8bbfc5)
            : mint,
    );
    c.drawOval(
      Rect.fromCenter(
        center: Offset(middle, floor + 5),
        width: 55 + stage * 8,
        height: 20,
      ),
      paint..color = leaves.withValues(alpha: .45),
    );
    if (stage == 0) {
      c.drawOval(
        Rect.fromCenter(
          center: Offset(middle, floor - 4),
          width: 18,
          height: 10,
        ),
        paint..color = dusk,
      );
      return;
    }
    final random = Random(631);
    void branch(Offset root, double angle, double length, int levels) {
      final end = root + Offset(cos(angle) * length, sin(angle) * length);
      paint
        ..color = const Color(0xff725369)
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 2 + levels * 2.5;
      c.drawLine(root, end, paint);
      if (levels > 0) {
        for (var j = 0; j < 2; j++) {
          final sway = data['species'] == 'Willow' ? .65 : .44;
          branch(
            end,
            angle + (j == 0 ? -sway : sway) + random.nextDouble() * .21,
            length * (.57 + random.nextDouble() * .17),
            levels - 1,
          );
        }
      } else if (season != 'Winter' || stage > 4) {
        for (var i = 0; i < 7; i++) {
          final at =
              end +
              Offset(
                random.nextDouble() * 32 - 16,
                random.nextDouble() * 26 - 13,
              );
          final bright = i % 3 == 0 && stage >= 5;
          paint.color = bright
              ? (stage == 6 ? const Color(0xffed8a9d) : apricot)
              : leaves.withValues(alpha: .58 + random.nextDouble() * .42);
          c.drawOval(
            Rect.fromCenter(
              center: at,
              width: 8 + stage * 1.8,
              height: 5.0 + stage,
            ),
            paint,
          );
        }
      }
    }

    branch(Offset(middle, floor), -pi / 2, 18 + stage * 9, min(stage - 1, 5));
    if (data['decor'] == 'Lanterns' ||
        data['decor'] == 'Birdhouse' ||
        data['decor'] == 'Ribbon') {
      paintLantern(
        c,
        Offset(middle + 37, floor - 25),
        47,
        data['decor'] == 'Ribbon' ? lavender : apricot,
      );
    }
    if (data['weather'] == 'Rain' || data['weather'] == 'Snow') {
      paint.color = Colors.white.withValues(alpha: .72);
      paint.strokeWidth = 1.3;
      for (var i = 0; i < 75; i++) {
        final at = Offset(
          random.nextDouble() * s.width,
          random.nextDouble() * s.height,
        );
        if (data['weather'] == 'Snow') {
          c.drawCircle(at, 1.6, paint);
        } else {
          c.drawLine(at, at + const Offset(-4, 11), paint);
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant TreePainter oldDelegate) =>
      oldDelegate.stage != stage || oldDelegate.data != data;
}

class Avatars extends StatefulWidget {
  const Avatars({super.key});
  @override
  State<Avatars> createState() => _AvatarsState();
}

class _AvatarsState extends State<Avatars> {
  Json? pending;
  bool exporting = false;
  String pose = 'Side by side';
  Future<void> exportStickers(
    Json mine,
    Json theirs, {
    required bool pack,
  }) async {
    final selectedPose = pose;
    setState(() => exporting = true);
    try {
      await protect(context, () async {
        final root = await getTemporaryDirectory();
        final archive = Archive();
        File? exported;
        for (final variant in pack ? avatarPoses : [selectedPose]) {
          final portrait = await renderAvatarImage(mine, theirs, variant);
          try {
            final png = await portrait.toByteData(
              format: ui.ImageByteFormat.png,
            );
            if (png == null) throw StateError('Sticker encoding failed.');
            final suffix = variant.toLowerCase().replaceAll(' ', '-');
            if (pack) {
              archive.addFile(
                ArchiveFile(
                  'miyori-$suffix.png',
                  png.lengthInBytes,
                  png.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes),
                ),
              );
            } else {
              exported =
                  await File('${root.path}/miyori-$suffix-${uuid.v4()}.png')
                      .writeAsBytes(
                        png.buffer.asUint8List(
                          png.offsetInBytes,
                          png.lengthInBytes,
                        ),
                        flush: true,
                      );
            }
          } finally {
            portrait.dispose();
          }
        }
        if (pack) {
          exported = await File('${root.path}/miyori-stickers-${uuid.v4()}.zip')
              .writeAsBytes(ZipEncoder().encode(archive), flush: true);
        }
        if (mounted && exported != null) {
          await shareFile(context, exported.path);
        }
      });
    } finally {
      if (mounted) setState(() => exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final profile = world.profile;
    final premium = PremiumScope.of(context);
    final config = pending ??= Json.from(profile?.data['avatar'] as Map? ?? {});
    final other = Json.from(
      world.partner?.data['avatar'] as Map? ??
          {'skin': 2, 'clothes': 1, 'hair': 2},
    );
    return Frame(
      title: 'Couple avatars',
      children: [
        Panel(
          child: SizedBox(
            height: 198,
            child: AvatarArt(config: config, other: other, pose: pose),
          ),
        ),
        const SizedBox(height: 10),
        DropdownButtonFormField(
          initialValue: pose,
          decoration: const InputDecoration(labelText: 'Portrait pose'),
          items: avatarPoses
              .map(
                (value) => DropdownMenuItem(value: value, child: Text(value)),
              )
              .toList(),
          onChanged: (value) => setState(() => pose = value ?? pose),
        ),
        Wrap(
          spacing: 8,
          children: [
            FilledButton(
              onPressed: profile == null
                  ? null
                  : () => protect(context, () async {
                      await world.update(profile, {
                        'avatar': Json.from(config),
                      });
                      if (context.mounted) note(context, 'Avatar saved.');
                    }),
              child: const LocalizedText('Save avatar'),
            ),
            OutlinedButton.icon(
              icon: const Icon(Icons.ios_share),
              label: const LocalizedText('Share portrait'),
              onPressed: () => page(
                context,
                Keepsake(
                  title: '${world.myName} & ${world.partnerName}',
                  subtitle: pose,
                  art: AvatarArt(config: config, other: other, pose: pose),
                ),
              ),
            ),
          ],
        ),
        Wrap(
          spacing: 8,
          children: [
            OutlinedButton.icon(
              onPressed: exporting
                  ? null
                  : () => exportStickers(Json.from(config), other, pack: false),
              icon: const Icon(Icons.image_outlined),
              label: const LocalizedText('Share PNG sticker'),
            ),
            OutlinedButton.icon(
              onPressed: exporting
                  ? null
                  : () => exportStickers(Json.from(config), other, pack: true),
              icon: const Icon(Icons.archive_outlined),
              label: const LocalizedText('Export sticker pack'),
            ),
          ],
        ),
        if (exporting) const LinearProgressIndicator(),
        const Section('Make your character'),
        for (final part in avatarParts.entries) ...[
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(part.key[0].toUpperCase() + part.key.substring(1)),
          ),
          Wrap(
            spacing: 8,
            children: [
              for (var index = 0; index < part.value.length; index++)
                ChoiceChip(
                  label: Text(part.value[index]),
                  avatar:
                      part.key == 'headwear' && index >= 2 && !premium.active
                      ? const Icon(Icons.lock_outline, size: 16)
                      : null,
                  selected: (config[part.key] ?? 0) == index,
                  onSelected: (_) {
                    if (part.key == 'headwear' &&
                        index >= 2 &&
                        !premium.active) {
                      page(context, const Paywall());
                      return;
                    }
                    setState(() => config[part.key] = index);
                  },
                ),
            ],
          ),
        ],
      ],
    );
  }
}

const knownCities = <String, (double, double)>{
  'Bangkok, Thailand': (13.76, 100.50),
  'Hanoi, Vietnam': (21.03, 105.85),
  'Ho Chi Minh City, Vietnam': (10.82, 106.63),
  'London, United Kingdom': (51.51, -.13),
  'New York, United States': (40.71, -74.01),
  'Paris, France': (48.86, 2.35),
  'Seoul, South Korea': (37.57, 126.98),
  'Singapore, Singapore': (1.35, 103.82),
  'Sydney, Australia': (-33.87, 151.21),
  'Tokyo, Japan': (35.68, 139.69),
  'Toronto, Canada': (43.65, -79.38),
  'Mexico City, Mexico': (19.43, -99.13),
  'Berlin, Germany': (52.52, 13.41),
  'Manila, Philippines': (14.60, 120.98),
  'Mumbai, India': (19.08, 72.88),
};

class DistanceView extends StatelessWidget {
  const DistanceView({super.key});
  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final cloud = CloudScope.maybeOf(context);
    final places = world.list('location');
    final mine = places
        .where((e) => e.owner == world.me && e.data['slot'] != 'partner')
        .firstOrNull;
    final theirs = places.where((e) => e.data['slot'] == 'partner').firstOrNull;
    final miles = world.preferences['miles'] == true;
    final distance = mine == null || theirs == null
        ? null
        : distanceKm(
                (mine.data['lat'] as num).toDouble(),
                (mine.data['lon'] as num).toDouble(),
                (theirs.data['lat'] as num).toDouble(),
                (theirs.data['lon'] as num).toDouble(),
              ) *
              (miles ? .621371 : 1);
    Future<void> save(
      String title,
      double lat,
      double lon, {
      bool partner = false,
      int? accuracyKm,
    }) async {
      await world.save(
        'location',
        {
          'title': title,
          'lat': (lat * 10).round() / 10,
          'lon': (lon * 10).round() / 10,
          'slot': partner ? 'partner' : 'me',
          'accuracyKm': ?accuracyKm,
        },
        id: world.singleton('location', partner ? 'partner' : world.me),
        personal: true,
      );
      final history = List<Json>.from(
        (world.preferences['distanceHistory'] as List? ?? []).map(
          (e) => Json.from(e as Map),
        ),
      );
      final other = partner ? mine : theirs;
      if (other != null) {
        final value = distanceKm(
          (lat * 10).round() / 10,
          (lon * 10).round() / 10,
          (other.data['lat'] as num).toDouble(),
          (other.data['lon'] as num).toDouble(),
        );
        await world.setting('distanceHistory', [
          {'date': dayKey(DateTime.now()), 'km': (value / 10).round() * 10},
          ...history.take(19),
        ]);
      }
    }

    return Frame(
      title: 'Distance',
      children: [
        Scene(
          height: 190,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                distance == null
                    ? 'Across the map'
                    : (distance < 10
                          ? 'Within 10 ${miles ? 'mi' : 'km'}'
                          : 'About ${(distance / 10).round() * 10} ${miles ? 'mi' : 'km'}'),
                style: Theme.of(context).textTheme.headlineLarge!
                    .copyWith(color: paper),
              ),
              Text(
                distance == null
                    ? 'Both places are needed.'
                    : 'Straight-line distance',
                style: const TextStyle(color: paper),
              ),
            ],
          ),
        ),
        SwitchListTile(
          value: miles,
          onChanged: (value) => world.setting('miles', value),
          title: const LocalizedText('Show miles'),
        ),
        if (cloud?.paired == true)
          CloudDistanceCard(cloud!.distance, localPlace: mine, miles: miles),
        ListTile(
          leading: const Icon(Icons.place_outlined),
          title: Text(world.myName),
          subtitle: Text(mine?.title ?? 'No place selected'),
        ),
        ListTile(
          leading: const Icon(Icons.place_outlined),
          title: Text(world.partnerName),
          subtitle: Text(theirs?.title ?? 'No place entered'),
        ),
        const Section(
          'Set two places',
          subtitle: 'Choose the places with your partner’s agreement. Miyori uses these saved places for your calculation on this device.',
        ),
        OutlinedButton(
          onPressed: () => page(
            context,
            Frame(
              title: 'Partner’s city',
              children: [
                for (final city in knownCities.entries)
                  ListTile(
                    title: Text(city.key),
                    onTap: () => protect(context, () async {
                      await save(
                        city.key,
                        city.value.$1,
                        city.value.$2,
                        partner: true,
                      );
                      if (context.mounted) Navigator.pop(context);
                    }),
                  ),
              ],
            ),
          ),
          child: const LocalizedText('Set partner’s city'),
        ),
        OutlinedButton(
          onPressed: () => page(
            context,
            Frame(
              title: 'Choose a city',
              children: [
                for (final city in knownCities.entries)
                  ListTile(
                    title: Text(city.key),
                    onTap: () => protect(context, () async {
                      await save(city.key, city.value.$1, city.value.$2);
                      if (context.mounted) Navigator.pop(context);
                    }),
                  ),
              ],
            ),
          ),
          child: const LocalizedText('Set my city'),
        ),
        OutlinedButton(
          onPressed: () => page(
            context,
            EntryEditor(
              title: 'Set my coordinates',
              kind: 'location',
              fields: const [
                Field('title', 'City and country', required: true),
                Field('lat', 'Latitude', required: true, number: true),
                Field('lon', 'Longitude', required: true, number: true),
              ],
              onSave: (data, _, _) async {
                final lat = double.parse(data['lat'] as String),
                    lon = double.parse(data['lon'] as String);
                if (!lat.isFinite ||
                    !lon.isFinite ||
                    lat.abs() > 90 ||
                    lon.abs() > 180) {
                  throw const FormatException('Invalid coordinates.');
                }
                await save(data['title'] as String, lat, lon);
                return world.entry(world.singleton('location', world.me))!;
              },
            ),
          ),
          child: const LocalizedText('Set my coordinates'),
        ),
        OutlinedButton(
          onPressed: () => protect(context, () async {
            if (!await confirm(
              context,
              'Use this device’s location?',
              'Miyori rounds the coordinates before saving them locally.',
              'Continue',
            )) {
              return;
            }
            if (!context.mounted) return;
            var permission = await Geolocator.checkPermission();
            if (permission == LocationPermission.denied) {
              permission = await Geolocator.requestPermission();
            }
            if (permission == LocationPermission.denied ||
                permission == LocationPermission.deniedForever) {
              if (context.mounted) {
                note(
                  context,
                  'Location permission is off. Choose a city manually.',
                );
              }
              return;
            }
            final position = await Geolocator.getCurrentPosition(
              locationSettings: const LocationSettings(
                accuracy: LocationAccuracy.low,
                timeLimit: Duration(seconds: 15),
              ),
            );
            await save(
              'Approximate device location',
              position.latitude,
              position.longitude,
              accuracyKm: (position.accuracy / 1000).ceil().clamp(11, 2000),
            );
          }),
          child: const LocalizedText('Use approximate device location'),
        ),
        if (mine != null || theirs != null)
          TextButton(
            onPressed: () => protect(context, () async {
              for (final place in [?mine, ?theirs]) {
                await world.save(
                  'location',
                  {'title': 'Location removed'},
                  id: place.id,
                  deleted: true,
                );
              }
              await world.setting('distanceHistory', <Json>[]);
            }),
            child: const LocalizedText('Clear places and distance history'),
          ),
        if ((world.preferences['distanceHistory'] as List? ?? [])
            .isNotEmpty) ...[
          const Section('Distance history'),
          for (final value in world.preferences['distanceHistory'] as List)
            ListTile(
              title: Text(displayDate(context, value['date'] as String)),
              trailing: Text(
                'About ${miles ? (((value['km'] as num) * .621371) / 10).round() * 10 : value['km']} ${miles ? 'mi' : 'km'}',
              ),
            ),
          TextButton(
            onPressed: () => world.setting('distanceHistory', <Json>[]),
            child: const LocalizedText('Clear history'),
          ),
        ],
      ],
    );
  }
}
