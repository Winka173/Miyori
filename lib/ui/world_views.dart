import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:archive/archive.dart';
import 'package:path_provider/path_provider.dart';

import 'package:material_ui/material_ui.dart';
import 'package:geolocator/geolocator.dart';

import '../core/cloud_avatar.dart';
import '../core/cloud_sky.dart';
import '../core/domain.dart';
import '../core/galaxy.dart';
import '../core/model.dart' show World;
import '../core/storage.dart' show isVideo;
import '../core/tree_growth.dart';
import 'field_dialog.dart';
import 'love_gestures.dart';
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
import 'transfer.dart' show TransferView;
import 'wardrobe_editor.dart';

export 'avatar_art.dart' show AvatarArt;

int fingerprint(String value) => starSeed(value);

/// A star as the sky shows it: a shared source event, a hand-made star, the
/// relationship start or a reached anniversary.
class _SkyStar {
  const _SkyStar({
    required this.key,
    required this.kind,
    required this.title,
    required this.day,
    required this.prefs,
    this.source,
    this.custom,
  });
  final String key, kind, title, day;
  final StarPrefs prefs;
  final Entry? source, custom;
}

Color _starTint(String? name, Color fallback) => switch (name) {
  'Gold' => apricot,
  'Pink' => const Color(0xffffa9c4),
  'Mint' => mint,
  'Lavender' => lavender,
  'Sky' => const Color(0xff9ccdf5),
  _ => fallback,
};

IconData _starIcon(String? style) => switch (style) {
  'Heart' => Icons.favorite,
  'Moon' => Icons.nightlight_round,
  'Flower' => Icons.local_florist,
  _ => Icons.auto_awesome,
};

String _momentLabel(String kind) => switch (kind) {
  'anniversary' => 'Anniversary',
  'goal' => 'Completed adventure',
  'milestone' => 'Shared milestone',
  'capsule' => 'Time capsule',
  _ => 'Shared memory',
};

List<_SkyStar> _skyStars(World world, DateTime now) {
  final galaxy = galaxyOf(world)?.data;
  final custom = world.list('star');
  final overridden = {
    for (final star in custom)
      if (star.data['source'] is String && !star.isPrivate)
        star.data['source'] as String: star,
  };
  final chosen = overridden.keys.toSet();
  final stars = <_SkyStar>[
    for (final source in skySources(world, now))
      if (starApproved(world, galaxy, source, named: chosen))
        () {
          final prefs = starPrefs(galaxy, source.id);
          final named = overridden[source.id];
          return _SkyStar(
            key: source.id,
            kind: source.kind,
            title: named != null && named.title.isNotEmpty
                ? named.title
                : source.title,
            day: prefs.date ?? starDateOf(named ?? source),
            prefs: prefs,
            source: source,
            custom: named,
          );
        }(),
    for (final star in custom)
      if (star.data['source'] == null && !star.isPrivate)
        _SkyStar(
          key: star.id,
          kind: 'star',
          title: star.title,
          day: starPrefs(galaxy, star.id).date ?? starDateOf(star),
          prefs: starPrefs(galaxy, star.id),
          custom: star,
        ),
  ];
  final start = DateTime.tryParse(world.relationshipStart);
  if (start != null) {
    final prefs = starPrefs(galaxy, startStarKey);
    stars.add(
      _SkyStar(
        key: startStarKey,
        kind: 'start',
        title: prefs.title ?? '',
        day: prefs.date ?? dayKey(start),
        prefs: prefs,
      ),
    );
  }
  for (final mark in readGrowth(world.preferences['treeGrowth'])) {
    if (mark.kind != 'anniversary') continue;
    final key = anniversaryStarKey(mark.source);
    final prefs = starPrefs(galaxy, key);
    stars.add(
      _SkyStar(
        key: key,
        kind: 'anniversary',
        title: prefs.title ?? '',
        day: prefs.date ?? mark.day,
        prefs: prefs,
      ),
    );
  }
  return stars;
}

String _starTitle(BuildContext context, _SkyStar star) {
  if (star.title.isNotEmpty) return context.miyoriTitle(star.title);
  return context.miyoriLabel(switch (star.kind) {
    'start' => 'Where it all began',
    'anniversary' => 'Our anniversary',
    _ => 'Star',
  });
}

Future<void> _updateStar(World world, String key, Json changes) =>
    saveGalaxy(world, withStarPrefs(galaxyOf(world)?.data, key, changes));

class Galaxy extends StatefulWidget {
  const Galaxy({super.key, this.initialStar});
  final String? initialStar;
  @override
  State<Galaxy> createState() => _GalaxyState();
}

class _GalaxyState extends State<Galaxy> with TickerProviderStateMixin {
  int? _newStars;

  /// Stars added since this sky was last opened; remembers the new count.
  int _countNew(int count) {
    final world = WorldScope.of(context);
    final seen = world.preferences['galaxySeen'];
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (seen != count) unawaited(world.setting('galaxySeen', count));
    });
    return seen is int ? (count - seen).clamp(0, 6) : 0;
  }

  bool openedInitial = false;
  late final AnimationController shimmer = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 8),
  );

  /// Stars pop in one by one and constellation lines draw themselves.
  late final AnimationController appear = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (KeoBong.still(context)) {
        appear.value = 1;
      } else {
        appear.forward();
        if (KeoBong.loops) shimmer.repeat();
      }
    });
  }

  final transform = TransformationController();
  bool theater = false;
  String period = 'All years';
  int shown = 40;
  String? layoutKey;
  Map<String, Offset> layout = const {};

  @override
  void dispose() {
    appear.dispose();
    shimmer.dispose();
    transform.dispose();
    super.dispose();
  }

  Map<String, Offset> placements(List<String> keys, double width, double h) {
    final signature = '${width.round()}x${h.round()}:${keys.join(',')}';
    if (signature != layoutKey) {
      layoutKey = signature;
      layout = {
        for (final placed in placeStars(keys, width, h).entries)
          placed.key: Offset(placed.value.x, placed.value.y),
      };
    }
    return layout;
  }

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final now = DateTime.now();
    final settings = galaxyOf(world);
    final sky = settings?.data['sky'] as String? ?? 'Twilight';
    final starColor = _starTint(settings?.data['color'] as String?, apricot);
    final everything = _skyStars(world, now);
    final hidden = everything.where((star) => star.prefs.hidden).toList();
    final visible = everything.where((star) => !star.prefs.hidden).toList()
      ..sort((a, b) {
        if (a.prefs.pinned != b.prefs.pinned) return a.prefs.pinned ? -1 : 1;
        final byDay = b.day.compareTo(a.day);
        return byDay == 0 ? a.key.compareTo(b.key) : byDay;
      });
    final years =
        visible
            .map((star) => star.day.split('-').first)
            .where((year) => year.isNotEmpty)
            .toSet()
            .toList()
          ..sort();
    if (period != 'All years' && !years.contains(period)) period = 'All years';
    final records = visible
        .where((star) => period == 'All years' || star.day.startsWith(period))
        .toList();
    final byKey = {for (final star in everything) star.key: star};
    final priorKeys = {
      for (final star in world.list('star')) star.id: starKeyOf(star),
    };
    String keyOf(String key) => priorKeys[key] ?? key;
    final connections = {
      for (final edge
          in (settings?.data['edges'] as List? ?? []).whereType<String>())
        skyEdge(edge.split('/').map(keyOf)),
    }.where((edge) => edge.isNotEmpty).toList();
    final groups = constellationsOf(settings?.data, connections);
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
          initial: {...?settings?.data, 'sky': sky},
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

    Future<void> detail(_SkyStar star) => page(
      context,
      _StarDetail(
        starKey: star.key,
        others: [
          for (final other in visible)
            if (other.key != star.key) other.key,
        ],
        connections: connections,
      ),
    );

    final reduce = MediaQuery.disableAnimationsOf(context);
    if (!openedInitial && widget.initialStar != null) {
      openedInitial = true;
      final wanted = widget.initialStar!;
      final initial =
          byKey[wanted] ??
          everything.where((star) => star.custom?.id == wanted).firstOrNull;
      final waiting = initial != null
          ? null
          : pendingMoments(
              world,
              now,
            ).where((moment) => moment.key == wanted).firstOrNull;
      if (initial != null || waiting != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          unawaited(
            initial != null
                ? detail(initial)
                : page(context, _MomentDetail(waiting!)),
          );
        });
      }
    }

    final tints = {
      for (final star in records)
        star.key: _starTint(star.prefs.color, starColor),
    };

    return Frame(
      title: 'Our Galaxy',
      actions: [
        IconButton(
          tooltip: context.miyoriLabel(
            theater ? 'Exit presentation' : 'Presentation mode',
          ),
          onPressed: () => setState(() => theater = !theater),
          icon: Icon(theater ? Icons.fullscreen_exit : Icons.fullscreen),
        ),
        IconButton(
          tooltip: context.miyoriLabel('Customize sky'),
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
            localize: true,
          ),
        // The sky itself comes first; how moments are added and shared sits
        // under it.
        ClipRRect(
          borderRadius: BorderRadius.circular(26),
          child: SizedBox(
            height: theater ? MediaQuery.sizeOf(context).height * .72 : 410,
            child: LayoutBuilder(
              builder: (context, size) {
                final width = size.maxWidth;
                final height = skyHeight(
                  records.length,
                  width,
                  minHeight: size.maxHeight,
                );
                final placed = placements(
                  [for (final star in records) star.key],
                  width,
                  height,
                );
                return InteractiveViewer(
                  transformationController: transform,
                  constrained: false,
                  maxScale: 4,
                  minScale: 1,
                  child: SizedBox(
                    width: width,
                    height: height,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        const TiltParallax(
                          child: SceneImage(SceneArtwork.galaxy),
                        ),
                        ShootingStars(
                          burst: _newStars ??= _countNew(records.length),
                        ),
                        CustomPaint(
                          painter: SkyPainter(
                            sky,
                            starColor,
                            placed,
                            connections,
                            anniversary,
                            reduce ? null : shimmer,
                            appear,
                            tints,
                            {
                              for (final star in records)
                                if (star.prefs.pinned) star.key,
                            },
                          ),
                        ),
                        for (var i = 0; i < records.length; i++)
                          Positioned(
                            left: placed[records[i].key]!.dx - 23,
                            top: placed[records[i].key]!.dy - 23,
                            child: AnimatedBuilder(
                              animation: appear,
                              builder: (context, child) {
                                final start = min(i, 12) * .045;
                                final t = ((appear.value - start) / .4).clamp(
                                  0.0,
                                  1.0,
                                );
                                return Transform.scale(
                                  scale: Curves.elasticOut.transform(t),
                                  child: Transform.rotate(
                                    angle: (1 - t) * pi,
                                    child: child,
                                  ),
                                );
                              },
                              child: IconButton(
                                tooltip: _starTitle(context, records[i]),
                                color: tints[records[i].key],
                                iconSize: records[i].prefs.pinned ? 26 : 20,
                                onPressed: () => detail(records[i]),
                                icon: Icon(_starIcon(records[i].prefs.style)),
                              ),
                            ),
                          ),
                        if (records.isEmpty)
                          Center(
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Text(
                                context.miyoriLabel(
                                  'Add a memory or milestone to light the first star.',
                                ),
                                textAlign: TextAlign.center,
                                style: TextStyle(color: paper),
                              ),
                            ),
                          ),
                      ],
                    ),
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
              tooltip: context.miyoriLabel('Zoom in'),
              onPressed: () =>
                  transform.value = Matrix4.diagonal3Values(2, 2, 1),
              icon: const Icon(Icons.zoom_in),
            ),
            IconButton(
              tooltip: context.miyoriLabel('Reset sky view'),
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
        if (!theater) const MomentsTray(),
        if (!theater) const SharedSkyCard(),
        if (!theater) ...[
          Wrap(
            spacing: 8,
            children: [
              for (final year in ['All years', ...years])
                ChoiceChip(
                  label: LocalizedText(year),
                  selected: period == year,
                  onSelected: (_) => setState(() {
                    period = year;
                    shown = 40;
                  }),
                ),
            ],
          ),
          for (final item in records.take(shown))
            ListTile(
              leading: _StarThumb(item),
              title: Text(_starTitle(context, item)),
              subtitle: Text(displayDate(context, item.day)),
              trailing: item.prefs.pinned
                  ? Icon(
                      Icons.push_pin,
                      semanticLabel: context.miyoriLabel('Pinned'),
                    )
                  : null,
              onTap: () => detail(item),
            ),
          if (records.length > shown)
            TextButton(
              onPressed: () => setState(() => shown += 40),
              child: const LocalizedText('Show more stars'),
            ),
          if (groups.isNotEmpty) ...[
            const Section('Constellations', localize: true),
            for (final group in groups)
              ListTile(
                leading: const Icon(Icons.hub_outlined),
                title: Text(
                  group.name.isEmpty
                      ? context.miyoriLabel('Unnamed constellation')
                      : group.name,
                ),
                subtitle: Text(
                  group.description.isNotEmpty
                      ? group.description
                      : group.stars
                            .map((key) => byKey[key])
                            .nonNulls
                            .map((star) => _starTitle(context, star))
                            .take(4)
                            .join(' · '),
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: context.miyoriLabel('Edit'),
                      icon: const Icon(Icons.edit_outlined),
                      onPressed: () => _editConstellation(context, group),
                    ),
                    IconButton(
                      tooltip: context.miyoriLabel('Delete'),
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () => protect(context, () async {
                        if (!await confirm(
                          context,
                          'Delete this constellation?',
                          'The stars stay in your sky. Only their links are removed.',
                          'Delete',
                        )) {
                          return;
                        }
                        await saveGalaxy(
                          world,
                          deleteConstellation(
                            galaxyOf(world)?.data,
                            group,
                            keyOf,
                          ),
                        );
                      }),
                    ),
                  ],
                ),
              ),
          ],
          if (hidden.isNotEmpty)
            ExpansionTile(
              leading: const Icon(Icons.visibility_off_outlined),
              title: const LocalizedText('Hidden stars'),
              children: [
                for (final star in hidden)
                  ListTile(
                    title: Text(_starTitle(context, star)),
                    subtitle: Text(displayDate(context, star.day)),
                    onTap: () => detail(star),
                    trailing: TextButton(
                      onPressed: () => protect(
                        context,
                        () => _updateStar(world, star.key, {'hidden': null}),
                      ),
                      child: const LocalizedText('Show star'),
                    ),
                  ),
              ],
            ),
        ],
      ],
    );
  }
}

Future<void> _editConstellation(
  BuildContext context,
  Constellation group,
) async {
  final named = await showDialog<(String, String)>(
    context: context,
    builder: (_) => ConstellationDialog(group.name, group.description),
  );
  if (named == null || !context.mounted) return;
  final (name, description) = named;
  final world = WorldScope.of(context);
  await protect(
    context,
    () => saveGalaxy(
      world,
      nameConstellation(galaxyOf(world)?.data, group.id, name, description),
    ),
  );
}

/// Thumbnail of a memory star's first photo, or its star glyph.
class _StarThumb extends StatelessWidget {
  const _StarThumb(this.star);
  final _SkyStar star;

  @override
  Widget build(BuildContext context) {
    final source = star.source;
    final vault = WorldScope.of(context).vault;
    if (source != null && source.kind == 'memory') {
      for (final name in source.media) {
        if (isVideo(name)) continue;
        final File thumb;
        try {
          thumb = vault.thumbnail(name);
        } on FormatException {
          continue;
        }
        if (!thumb.existsSync()) continue;
        return ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: Image.file(
            thumb,
            width: 44,
            height: 44,
            fit: BoxFit.cover,
            cacheWidth: 132,
            excludeFromSemantics: true,
            errorBuilder: (_, _, _) => Icon(_starIcon(star.prefs.style)),
          ),
        );
      }
    }
    return Icon(switch (star.kind) {
      'start' => Icons.favorite_outline,
      'anniversary' => Icons.celebration_outlined,
      _ =>
        star.prefs.style == null
            ? Icons.star_outline
            : _starIcon(star.prefs.style),
    });
  }
}

class _StarDetail extends StatelessWidget {
  const _StarDetail({
    required this.starKey,
    required this.others,
    required this.connections,
  });
  final String starKey;
  final List<String> others;
  final List<String> connections;

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final stars = {
      for (final star in _skyStars(world, DateTime.now())) star.key: star,
    };
    final star = stars[starKey];
    final source = star?.source;
    if (star == null ||
        (star.kind != 'start' &&
            star.kind != 'anniversary' &&
            star.kind != 'star' &&
            (source == null || source.isPrivate || source.deleted))) {
      return const Frame(
        title: 'Star',
        localizeTitle: true,
        children: [LocalizedText('This moment is no longer shared.')],
      );
    }
    final galaxy = galaxyOf(world);
    final prefs = star.prefs;
    final title = _starTitle(context, star);
    final body = prefs.note ?? (source ?? star.custom)?.body ?? '';
    final edges = {
      for (final edge
          in (galaxy?.data['edges'] as List? ?? []).whereType<String>())
        skyEdge(
          edge.split('/').map((key) {
            final custom = world.entry(key);
            return custom?.kind == 'star' ? starKeyOf(custom!) : key;
          }),
        ),
    }..remove('');
    Future<void> change(Json changes) =>
        protect(context, () => _updateStar(world, star.key, changes));

    Future<void> rename() async {
      final name = await askText(
        context,
        'Name this star',
        'Star name',
        initial: star.title,
      );
      if (name == null || name.isEmpty || !context.mounted) return;
      await protect(context, () async {
        if (star.kind == 'start' || star.kind == 'anniversary') {
          await _updateStar(world, star.key, {'title': name});
        } else if (star.kind == 'star') {
          await world.save('star', {
            ...star.custom!.data,
            'title': name,
          }, id: star.custom!.id);
        } else {
          await world.save('star', {
            'title': name,
            'source': source!.id,
            'date': starDateOf(source).isEmpty
                ? dayKey(DateTime.now())
                : starDateOf(source),
          }, id: star.custom?.id ?? world.singleton('star', source.id));
        }
      });
    }

    return Frame(
      title: title,
      localizeTitle: false,
      children: [
        Scene(
          height: 138,
          pair: false,
          child: Row(
            children: [
              Icon(
                _starIcon(prefs.style),
                color: _starTint(prefs.color, apricot),
                size: 34,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  title,
                  style: Theme.of(context).textTheme.headlineLarge!
                      .copyWith(color: paper),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            _StarThumb(star),
            const SizedBox(width: 12),
            Expanded(child: Text(displayDate(context, star.day))),
          ],
        ),
        if (body.isNotEmpty) Text(body),
        if (source?.kind == 'memory')
          TextButton(
            onPressed: () => page(context, MemoryDetail(source!.id)),
            child: const LocalizedText('Open memory'),
          ),
        if (source?.kind == 'goal')
          TextButton(
            onPressed: () => page(context, GoalDetail(source!.id)),
            child: const LocalizedText('Open adventure'),
          ),
        if (source?.kind == 'milestone')
          TextButton(
            onPressed: () => page(context, MilestoneDetail(source!.id)),
            child: const LocalizedText('Open milestone'),
          ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              onPressed: rename,
              icon: const Icon(Icons.edit_outlined),
              label: const LocalizedText('Name star'),
            ),
            OutlinedButton.icon(
              onPressed: () async {
                final note = await askText(
                  context,
                  'Edit description',
                  'Star description',
                  initial: body,
                );
                if (note == null || !context.mounted) return;
                await change({'note': note});
              },
              icon: const Icon(Icons.notes),
              label: const LocalizedText('Edit description'),
            ),
            OutlinedButton.icon(
              onPressed: () async {
                final day = await selectDate(
                  context,
                  initial: DateTime.tryParse(star.day),
                );
                if (day == null || !context.mounted) return;
                await change({'date': dayKey(day)});
              },
              icon: const Icon(Icons.event_outlined),
              label: const LocalizedText('Change date'),
            ),
            OutlinedButton.icon(
              onPressed: () => change({'pinned': !prefs.pinned}),
              icon: Icon(
                prefs.pinned ? Icons.push_pin : Icons.push_pin_outlined,
              ),
              label: LocalizedText(prefs.pinned ? 'Unpin star' : 'Pin star'),
            ),
            OutlinedButton.icon(
              onPressed: () async {
                await change({'hidden': !prefs.hidden});
                if (!prefs.hidden && context.mounted) {
                  note(context, 'Moved to Hidden stars.');
                }
              },
              icon: Icon(
                prefs.hidden
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined,
              ),
              label: LocalizedText(prefs.hidden ? 'Show star' : 'Hide star'),
            ),
          ],
        ),
        const Section('Star colour', localize: true),
        Wrap(
          spacing: 8,
          children: [
            for (final color in starColors)
              ChoiceChip(
                showCheckmark: false,
                avatar: ChipMark(
                  selected: (prefs.color ?? 'Gold') == color,
                  color: _starTint(color, apricot),
                ),
                label: LocalizedText(color),
                selected: (prefs.color ?? 'Gold') == color,
                onSelected: (_) =>
                    change({'color': color == 'Gold' ? null : color}),
              ),
          ],
        ),
        const Section('Star style', localize: true),
        Wrap(
          spacing: 8,
          children: [
            for (final style in starStyles)
              ChoiceChip(
                showCheckmark: false,
                avatar: ChipMark(
                  selected: (prefs.style ?? 'Sparkle') == style,
                  icon: _starIcon(style),
                ),
                label: LocalizedText(style),
                selected: (prefs.style ?? 'Sparkle') == style,
                onSelected: (_) =>
                    change({'style': style == 'Sparkle' ? null : style}),
              ),
          ],
        ),
        if (others.isNotEmpty)
          const Section('Connect a constellation', localize: true),
        for (final other in others)
          if (stars[other] case final target?)
            CheckboxListTile(
              title: Text(_starTitle(context, target)),
              value: edges.contains(skyEdge([star.key, other])),
              onChanged: (add) => protect(context, () async {
                final key = skyEdge([star.key, other]);
                final next = {...edges};
                if (add == true) {
                  next.add(key);
                } else {
                  next.remove(key);
                }
                await saveGalaxy(world, {
                  ...?galaxyOf(world)?.data,
                  'edges': next.toList(),
                });
              }),
            ),
      ],
    );
  }
}

/// A moment waiting for approval, opened from a deep link or the tray.
class _MomentDetail extends StatelessWidget {
  const _MomentDetail(this.moment);
  final Moment moment;

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final entry = moment.entry;
    return Frame(
      title: entry?.title.isNotEmpty == true
          ? entry!.title
          : context.miyoriLabel(_momentLabel(moment.kind)),
      children: [
        LocalizedText(_momentLabel(moment.kind)),
        Text(displayDate(context, moment.day)),
        if (entry != null && entry.body.isNotEmpty) Text(entry.body),
        const SizedBox(height: 12),
        const LocalizedText('This moment is waiting in New moments.'),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          children: [
            CandyButton(
              label: const LocalizedText('Add to our sky and tree'),
              icon: const Icon(Icons.auto_awesome),
              onPressed: () => protect(context, () async {
                await acceptMoments(world, [moment]);
                if (context.mounted) Navigator.pop(context);
              }),
            ),
            TextButton(
              onPressed: () => protect(context, () async {
                await dismissMomentKeys(world, [moment.key]);
                if (context.mounted) Navigator.pop(context);
              }),
              child: const LocalizedText('Dismiss'),
            ),
          ],
        ),
      ],
    );
  }
}

/// New moments tray shared by Galaxy and Tree. Events only join the sky
/// and the tree after the user accepts them, unless Automatic is chosen.
/// Opt-in for the shared Galaxy and Tree (V3 §12.7). Shown only in a paired
/// cloud space. Sharing mirrors approved moments, star choices and
/// constellations both ways; stopping keeps everything on this device.
class SharedSkyCard extends StatelessWidget {
  const SharedSkyCard({super.key});

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final cloud = CloudScope.maybeOf(context);
    final plans = cloud?.plans;
    if (plans == null || plans.closed) return const SizedBox.shrink();
    final sharing = shareSky(world, plans);
    final partnerShares = plans.rows.any(
      (row) =>
          row.entry.owner != world.me &&
          const {
            galaxyCloudKind,
            skyMomentKind,
            skyStarKind,
          }.contains(row.entry.kind),
    );
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LocalizedText(
            sharing ? 'Our sky is shared' : 'Share our sky',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 4),
          LocalizedText(
            sharing
                ? 'Approved moments from shared cloud records sync with your partner, along with star colours, notes and constellation names.'
                : partnerShares
                ? 'Your partner shares their sky. Join to sync approved moments from shared cloud records, star colours, notes and constellation names.'
                : 'Sync approved moments from shared cloud records, star colours, notes and constellation names with your partner.',
          ),
          const SizedBox(height: 8),
          if (sharing)
            TextButton(
              onPressed: () =>
                  protect(context, () => world.setting(skySyncKey, '')),
              child: const LocalizedText('Stop syncing'),
            )
          else
            FilledButton.icon(
              icon: const Icon(Icons.auto_awesome_outlined),
              label: const LocalizedText('Share our sky'),
              onPressed: () => protect(context, () async {
                await world.setting(skySyncKey, plans.couple);
                await reconcileSky(world, plans, sealed: cloud?.sealed);
              }),
            ),
        ],
      ),
    );
  }
}

class MomentsTray extends StatelessWidget {
  const MomentsTray({super.key});

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final now = DateTime.now();
    final automatic = automaticMoments(world.preferences);
    final pending = pendingMoments(world, now);
    final dismissed = dismissedMomentList(world, now);
    Widget tile(Moment moment, List<Widget> actions) {
      final entry = moment.entry;
      return ListTile(
        contentPadding: EdgeInsets.zero,
        leading: Icon(
          moment.kind == 'anniversary'
              ? Icons.celebration_outlined
              : Icons.auto_awesome_outlined,
        ),
        title: Text(
          entry != null && entry.title.isNotEmpty
              ? entry.title
              : context.miyoriLabel(_momentLabel(moment.kind)),
        ),
        subtitle: Text(
          '${context.miyoriLabel(_momentLabel(moment.kind))} · '
          '${displayDate(context, moment.day)}',
        ),
        trailing: Row(mainAxisSize: MainAxisSize.min, children: actions),
        onTap: () => page(context, _MomentDetail(moment)),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (pending.isNotEmpty) ...[
          Section(
            'New moments',
            localize: true,
            subtitle: 'Choose which moments join your sky and tree.',
            action: TextButton(
              onPressed: () =>
                  protect(context, () => acceptMoments(world, pending)),
              child: const LocalizedText('Add all'),
            ),
          ),
          Panel(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            child: Column(
              children: [
                for (final moment in pending.take(20))
                  tile(moment, [
                    IconButton(
                      tooltip: context.miyoriLabel('Add to our sky and tree'),
                      icon: const Icon(Icons.check_circle_outline),
                      onPressed: () => protect(
                        context,
                        () => acceptMoments(world, [moment]),
                      ),
                    ),
                    IconButton(
                      tooltip: context.miyoriLabel('Dismiss'),
                      icon: const Icon(Icons.close),
                      onPressed: () => protect(
                        context,
                        () => dismissMomentKeys(world, [moment.key]),
                      ),
                    ),
                  ]),
              ],
            ),
          ),
        ],
        if (dismissed.isNotEmpty)
          ExpansionTile(
            leading: const Icon(Icons.inbox_outlined),
            title: const LocalizedText('Dismissed moments'),
            children: [
              for (final moment in dismissed.take(40))
                tile(moment, [
                  TextButton(
                    onPressed: () => protect(
                      context,
                      () => restoreMomentKeys(world, [moment.key]),
                    ),
                    child: const LocalizedText('Bring back'),
                  ),
                ]),
            ],
          ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.how_to_reg_outlined),
          title: const LocalizedText('Add new moments'),
          trailing: const HelpButton(
            'Ask lets you choose each moment. Automatic adds them as they happen.',
          ),
        ),
        Wrap(
          spacing: 8,
          children: [
            for (final (label, value) in const [
              ('Ask', false),
              ('Automatic', true),
            ])
              ChoiceChip(
                label: LocalizedText(label),
                selected: automatic == value,
                onSelected: (_) =>
                    protect(context, () => setMomentApproval(world, value)),
              ),
          ],
        ),
      ],
    );
  }
}

class SkyPainter extends CustomPainter {
  SkyPainter(
    this.sky,
    this.star,
    this.placements,
    this.links,
    this.anniversary,
    this.motion, [
    this.appear,
    this.tints = const {},
    this.pinned = const {},
  ]) : super(repaint: Listenable.merge([motion, appear]));
  final String sky;
  final Color star;
  final Map<String, Offset> placements;
  final List<String> links;
  final bool anniversary;
  final Animation<double>? motion;
  final Animation<double>? appear;
  final Map<String, Color> tints;
  final Set<String> pinned;
  @override
  void paint(Canvas c, Size s) {
    final bounds = Offset.zero & s;
    final shown = appear?.value ?? 1;
    final lines = ((shown - .45) / .55).clamp(0.0, 1.0);
    final glow = (shown / .6).clamp(0.0, 1.0);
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
      if (a != null && b != null && lines > 0) {
        c.drawLine(a, Offset.lerp(a, b, lines)!, paint);
      }
    }
    for (final placed in placements.entries) {
      final center = placed.value;
      final tint = tints[placed.key] ?? star;
      final r =
          (anniversary || pinned.contains(placed.key) ? 26.0 : 17.0) * glow;
      if (r <= 0) continue;
      paint.shader = RadialGradient(
        colors: [tint.withValues(alpha: .42), tint.withValues(alpha: 0)],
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
          tooltip: context.miyoriLabel('How your tree grows'),
          icon: const Icon(Icons.help_outline),
          onPressed: () => showGrowthRules(context, stage),
        ),
        IconButton(
          tooltip: context.miyoriLabel('Customize garden'),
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
          localize: true,
          subtitle: growthStageNotes[stage],
        ),
        Text(MiyoriStrings.of(context).gardenGrown(count)),
        const SizedBox(height: 10),
        ClipRRect(
          borderRadius: BorderRadius.circular(26),
          child: SizedBox(
            height: 320,
            // Moments added since the last visit fall on the tree as drops
            // of water, and the tree shakes them off.
            child: _WateredTree(
              count: count,
              child: TweenAnimationBuilder<double>(
                key: ValueKey(stage),
                tween: Tween(begin: 0, end: 1),
                duration: KeoBong.still(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 1900),
                builder: (context, grow, _) => CustomPaint(
                  painter: TreePainter(
                    stage,
                    data,
                    grow: grow,
                    dark: Theme.of(context).brightness == Brightness.dark,
                  ),
                  size: Size.infinite,
                ),
              ),
            ),
          ),
        ),
        if (next != null) ...[
          const SizedBox(height: 12),
          Text(
            MiyoriStrings.of(context).growthProgress(
              count,
              next,
              context.miyoriLabel(growthStages[stage + 1]),
            ),
          ),
          const SizedBox(height: 6),
          LinearProgressIndicator(
            value:
                (count - growthThresholds[stage]) /
                (next - growthThresholds[stage]),
            semanticsLabel: MiyoriStrings.of(context)
                .progressTo(context.miyoriLabel(growthStages[stage + 1])),
          ),
        ],
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            onPressed: () => showGrowthRules(context, stage),
            icon: const Icon(Icons.eco_outlined),
            label: const LocalizedText('How your tree grows'),
          ),
        ),
        if (!premium.active)
          TextButton(
            onPressed: () => page(context, const Paywall()),
            child: const LocalizedText('Explore more tree species'),
          ),
        const MomentsTray(),
        const SharedSkyCard(),
        if (stage > 0) const Section('Stages reached', localize: true),
        for (var level = stage; level > 0; level--)
          ListTile(
            leading: const Icon(Icons.park_outlined),
            title: LocalizedText(growthStages[level]),
            subtitle: Text(
              '${context.miyoriLabel(growthStageNotes[level])}\n'
              '${displayDate(context, ledger[growthThresholds[level] - 1].day)}',
            ),
          ),
        const Section('Growth history', localize: true),
        if (ledger.isEmpty)
          const LocalizedText(
            'Your tree will sprout when the first moment is added.',
          ),
        for (final mark in ledger.reversed.take(30)) _GrowthTile(mark),
      ],
    );
  }
}

/// "How your tree grows": the growth rules and what every stage needs.
Future<void> showGrowthRules(
  BuildContext context,
  int current,
) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (context) => SafeArea(
    child: ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      children: [
        const Section('How your tree grows', localize: true),
        for (final rule in const [
          'Each shared memory, milestone, completed adventure and reached anniversary adds one moment.',
          'Private entries never count.',
          'A memory made from an adventure shares that adventure’s moment.',
          'A moment stays counted even if you rename, reopen or delete it later.',
          'In Ask mode, new moments wait in New moments until you add them.',
        ])
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.favorite_outline),
            title: LocalizedText(rule),
          ),
        const Section('Stages', localize: true),
        for (var level = 0; level < growthStages.length; level++)
          ListTile(
            contentPadding: EdgeInsets.zero,
            selected: level == current,
            leading: CircleAvatar(child: Text('${growthThresholds[level]}')),
            title: LocalizedText(growthStages[level]),
            subtitle: LocalizedText(growthStageNotes[level]),
          ),
      ],
    ),
  ),
);

class _GrowthTile extends StatelessWidget {
  const _GrowthTile(this.mark);
  final GrowthMark mark;

  @override
  Widget build(BuildContext context) {
    final entry = WorldScope.of(context).entry(mark.source);
    final shared = entry != null && !entry.isPrivate && !entry.deleted;
    final title = context.miyoriLabel(_momentLabel(mark.kind));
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

/// Kẹo bông relationship tree: outlined trunk, puffy candy canopy, hearts
/// for decorations. [grow] (0→1) plays the sprout → branches → leaves →
/// blossoms growth on screen open.
class TreePainter extends CustomPainter {
  TreePainter(this.stage, this.data, {this.grow = 1, this.dark = false});
  final int stage;
  final Json data;
  final double grow;
  final bool dark;

  static double _span(double t, double a, double b) =>
      ((t - a) / (b - a)).clamp(0.0, 1.0);

  @override
  void paint(Canvas c, Size s) {
    final paint = Paint();
    final line = Paint()
      ..color = KeoBong.line
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.6
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;
    final season = data['season'] ?? 'Spring';
    final area = Offset.zero & s;
    c.drawRect(
      area,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: dark
              ? const [Color(0xff2b1d3d), Color(0xff4a2f52)]
              : season == 'Winter'
              ? const [Color(0xffe3e4f7), Color(0xfff6f1ff)]
              : season == 'Autumn'
              ? const [Color(0xffffe1c9), Color(0xfffff3e6)]
              : const [Color(0xffffdbe6), Color(0xfffff4f1)],
        ).createShader(area),
    );
    final leaves = switch (data['species']) {
      'Cherry blossom' => const Color(0xfff7a8c4),
      'Golden maple' => const Color(0xfff2b54d),
      _ => switch (season) {
        'Autumn' => const Color(0xfff09a5d),
        'Winter' => const Color(0xffc9c3e3),
        _ => const Color(0xff8fd3a0),
      },
    };
    final leavesShade = Color.lerp(leaves, KeoBong.line, .18)!;
    final sun = Offset(s.width * .82, s.height * .2);
    c.drawCircle(
      sun,
      34,
      Paint()
        ..shader = RadialGradient(
          colors: [
            const Color(0xffffe08a).withValues(alpha: .9),
            const Color(0xffffe08a).withValues(alpha: 0),
          ],
        ).createShader(Rect.fromCircle(center: sun, radius: 34)),
    );
    c.drawCircle(sun, 16, paint..color = const Color(0xffffd36b));
    c.drawCircle(sun, 16, line);
    for (final (x, y, k) in const [(.18, .18, 1.0), (.55, .1, .7)]) {
      final at = Offset(s.width * x + 6 * grow, s.height * y);
      final cloud = Path();
      for (final (dx, dy, r) in const [
        (-18.0, 4.0, 12.0),
        (0.0, -4.0, 16.0),
        (18.0, 4.0, 12.0),
      ]) {
        cloud.addOval(
          Rect.fromCircle(center: at + Offset(dx * k, dy * k), radius: r * k),
        );
      }
      c.drawPath(
        cloud,
        paint..color = Colors.white.withValues(alpha: dark ? .15 : .9),
      );
    }
    final middle = s.width / 2, floor = s.height * .84;
    final ground = Path()
      ..moveTo(0, floor)
      ..quadraticBezierTo(
        s.width * .3,
        data['yard'] == 'Hills' ? floor - 70 : floor - 30,
        s.width,
        floor - 14,
      )
      ..lineTo(s.width, s.height)
      ..lineTo(0, s.height)
      ..close();
    c.drawPath(
      ground,
      paint
        ..color = season == 'Winter'
            ? const Color(0xfff4f2ff)
            : data['yard'] == 'Lakeside'
            ? const Color(0xff9ccdf5)
            : KeoBong.grass,
    );
    c.drawPath(ground, line);
    final flowers = Random(9);
    for (var i = 0; i < 9; i++) {
      final at = Offset(
        flowers.nextDouble() * s.width,
        floor + 10 + flowers.nextDouble() * (s.height - floor - 18),
      );
      final pop = _span(grow, .55 + i * .03, .75 + i * .03);
      if (pop == 0) continue;
      for (var p = 0; p < 5; p++) {
        final a = p * 2 * pi / 5;
        c.drawCircle(
          at + Offset(cos(a), sin(a)) * 3.2 * pop,
          2.6 * pop,
          paint..color = i.isEven ? Colors.white : const Color(0xffffc2d1),
        );
      }
      c.drawCircle(at, 1.8 * pop, paint..color = KeoBong.sparkle);
    }
    final sprout = Curves.easeOutBack.transform(_span(grow, 0, .25));
    if (stage == 0) {
      final top = Offset(middle, floor - 22 * sprout);
      c.drawLine(Offset(middle, floor), top, line..strokeWidth = 3);
      for (final side in [-1.0, 1.0]) {
        final leaf = Path()
          ..moveTo(top.dx, top.dy)
          ..quadraticBezierTo(
            top.dx + side * 16 * sprout,
            top.dy - 14 * sprout,
            top.dx + side * 22 * sprout,
            top.dy + 2,
          )
          ..quadraticBezierTo(
            top.dx + side * 10 * sprout,
            top.dy + 6,
            top.dx,
            top.dy,
          );
        c.drawPath(leaf, paint..color = leaves);
        c.drawPath(leaf, line..strokeWidth = 2.2);
      }
      return;
    }
    final random = Random(631);
    final twigs = <(Offset, double)>[];
    final branchGrow = Curves.easeOutCubic.transform(_span(grow, .08, .6));
    final bark = const Color(0xffa8724f);
    void branch(
      Offset root,
      double angle,
      double length,
      int levels,
      int depth,
    ) {
      final local = _span(branchGrow, depth * .12, depth * .12 + .5);
      final end = root + Offset(cos(angle), sin(angle)) * length * local;
      final width = 2.5 + levels * 2.6;
      c.drawLine(
        root,
        end,
        Paint()
          ..color = KeoBong.line
          ..strokeCap = StrokeCap.round
          ..strokeWidth = width + 4,
      );
      c.drawLine(
        root,
        end,
        Paint()
          ..color = bark
          ..strokeCap = StrokeCap.round
          ..strokeWidth = width,
      );
      if (levels > 0) {
        for (var j = 0; j < 2; j++) {
          final sway = data['species'] == 'Willow' ? .65 : .44;
          branch(
            end,
            angle + (j == 0 ? -sway : sway) + random.nextDouble() * .21,
            length * (.57 + random.nextDouble() * .17),
            levels - 1,
            depth + 1,
          );
        }
      } else {
        twigs.add((end, random.nextDouble()));
      }
    }

    branch(
      Offset(middle, floor),
      -pi / 2,
      min(18 + stage * 9.0, s.height * .2),
      min(stage - 1, 5),
      0,
    );
    if (season != 'Winter' || stage > 4) {
      // Outline every puff first, then fill them, so the canopy reads as
      // one fluffy cotton-candy cloud.
      final puffs = <(Offset, double)>[];
      final hearts = <Offset>[];
      final rand = Random(77);
      for (var i = 0; i < twigs.length; i++) {
        final (end, jitter) = twigs[i];
        final pop = Curves.easeOutBack.transform(
          _span(grow, .45 + jitter * .25, .7 + jitter * .25),
        );
        if (pop == 0) continue;
        final r = (10 + stage * 1.2) * pop;
        for (final d in const [
          Offset(0, -.7),
          Offset(-.75, .15),
          Offset(.75, .15),
        ]) {
          puffs.add((end + d * r + Offset(rand.nextDouble() * 4 - 2, 0), r));
        }
        if (stage >= 5 && i % 2 == 0) hearts.add(end + Offset(r * .3, -r * .5));
      }
      for (final (at, r) in puffs) {
        c.drawCircle(at, r + 2.6, paint..color = KeoBong.line);
      }
      for (final (at, r) in puffs) {
        c.drawCircle(at, r, paint..color = leaves);
      }
      for (final (at, r) in puffs) {
        c.drawCircle(
          at + Offset(r * .3, r * .35),
          r * .5,
          paint..color = leavesShade.withValues(alpha: .22),
        );
      }
      for (final (at, r) in puffs.take(puffs.length)) {
        if (at.dy.round().isEven) {
          c.drawCircle(
            at - Offset(r * .35, r * .4),
            r * .2,
            paint..color = Colors.white.withValues(alpha: .55),
          );
        }
      }
      final bloom = _span(grow, .8, 1);
      for (final at in hearts) {
        paintHeart(
          c,
          at,
          5.5 * bloom,
          stage == 6 ? KeoBong.heart : const Color(0xffff8fab),
        );
      }
    }
    if (data['decor'] == 'Lanterns' ||
        data['decor'] == 'Birdhouse' ||
        data['decor'] == 'Ribbon') {
      final swing = _span(grow, .85, 1);
      final at = Offset(middle + 40, floor - 40 - stage * 6);
      if (swing > 0) {
        c.drawLine(at - const Offset(0, 16), at, line..strokeWidth = 1.8);
        paintHeart(
          c,
          at + const Offset(0, 8),
          10 * swing,
          data['decor'] == 'Ribbon' ? const Color(0xffb9a4f0) : KeoBong.sparkle,
        );
      }
    }
    if (data['weather'] == 'Rain' || data['weather'] == 'Snow') {
      paint.color = Colors.white.withValues(alpha: .8);
      paint.strokeWidth = 1.6;
      paint.strokeCap = StrokeCap.round;
      for (var i = 0; i < 60; i++) {
        final at = Offset(
          random.nextDouble() * s.width,
          (random.nextDouble() * s.height + grow * 40) % s.height,
        );
        if (data['weather'] == 'Snow') {
          c.drawCircle(at, 2, paint);
        } else {
          c.drawLine(at, at + const Offset(-3, 9), paint);
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant TreePainter oldDelegate) =>
      oldDelegate.stage != stage ||
      oldDelegate.data != data ||
      oldDelegate.grow != grow ||
      oldDelegate.dark != dark;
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

  Future<void> _save(World world, Json config) async {
    final account = CloudScope.maybeOf(context);
    final saved = await saveMyAvatar(world, config);
    // Paired in the cloud, a saved look goes to your partner too, unless
    // you chose to stop sharing it.
    final plans = account?.plans;
    if (account != null &&
        plans != null &&
        account.paired &&
        plans.row(saved.id) == null &&
        world.preferences[avatarShareOffKey] != true) {
      await account.publish(saved.id, saved.operation);
    }
    if (mounted) note(context, 'Avatar saved.');
  }

  @override
  Widget build(BuildContext context) {
    final world = WorldScope.of(context);
    final profile = world.profile;
    final premium = PremiumScope.of(context);
    final account = CloudScope.maybeOf(context);
    final plans = account?.plans;
    final config = pending ??= Json.from(avatarOf(world) ?? const {});
    final other =
        avatarOf(world, partner: true) ??
        const {'skin': 2, 'clothes': 1, 'hair': 2};
    final own = myAvatarEntry(world);
    final onCloud = own != null && plans?.row(own.id) != null;
    final partnerShared = partnerAvatarEntry(world) != null;
    return Frame(
      title: 'Couple avatars',
      children: [
        Panel(
          child: SizedBox(
            height: 236,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                LivelyChibi(Chibi.of(config, full: true, size: 150)),
                LivelyChibi(
                  Chibi.of(other, partner: true, full: true, size: 150),
                  delay: const Duration(milliseconds: 900),
                ),
              ],
            ),
          ),
        ),
        Wrap(
          spacing: 8,
          children: [
            FilledButton(
              onPressed: profile == null
                  ? null
                  : () => protect(context, () => _save(world, config)),
              child: const LocalizedText('Save avatar'),
            ),
          ],
        ),
        WardrobeEditor(
          config: config,
          premium: premium.active,
          onLocked: () => page(context, const Paywall()),
          onChange: (key, value) => setState(() {
            if (value == null) {
              config.remove(key);
            } else {
              config[key] = value;
            }
          }),
        ),
        const Section('Share with your partner', localize: true),
        LocalizedText(
          partnerShared ? 'Your partner’s chibi shows the look they shared.' : 'Your partner’s chibi uses a default look until they share theirs.',
        ),
        const SizedBox(height: 6),
        LocalizedText(
          onCloud
              ? 'Your avatar is shared in your cloud space. Saving updates it for your partner.'
              : 'Only your look is shared: hair, skin tone, outfit and accessories. Nothing else from your profile.',
        ),
        Wrap(
          spacing: 8,
          children: [
            if (plans != null && !onCloud)
              OutlinedButton.icon(
                icon: const Icon(Icons.cloud_upload_outlined),
                label: const LocalizedText('Share in cloud space'),
                onPressed: profile == null
                    ? null
                    : () => protect(context, () async {
                        final saved = await saveMyAvatar(world, config);
                        await account!.publish(saved.id, saved.operation);
                        await world.setting(avatarShareOffKey, false);
                        if (context.mounted) note(context, 'Avatar shared.');
                      }),
              ),
            if (onCloud)
              TextButton(
                onPressed: () => protect(context, () async {
                  if (await confirm(
                    context,
                    'Stop sharing your avatar?',
                    'Your partner will see the default look. Copies already sent in a package stay with them.',
                    'Stop sharing',
                  )) {
                    await world.save(
                      avatarKind,
                      own.data,
                      id: own.id,
                      deleted: true,
                      expectedOperation: own.operation,
                    );
                    await world.setting(avatarShareOffKey, true);
                  }
                }),
                child: const LocalizedText('Stop sharing'),
              ),
            if (own != null && !onCloud)
              OutlinedButton.icon(
                icon: const Icon(Icons.ios_share),
                label: const LocalizedText('Send in a package'),
                onPressed: () => page(context, TransferView(selection: [own])),
              ),
          ],
        ),
        const Section('Sticker portrait', localize: true),
        Panel(
          child: SizedBox(
            height: 198,
            child: AvatarArt(config: config, other: other, pose: pose),
          ),
        ),
        const SizedBox(height: 10),
        DropdownButtonFormField(
          initialValue: pose,
          decoration: InputDecoration(
            labelText: context.miyoriLabel('Portrait pose'),
          ),
          items: avatarPoses
              .map(
                (value) =>
                    DropdownMenuItem(value: value, child: LocalizedText(value)),
              )
              .toList(),
          onChanged: (value) => setState(() => pose = value ?? pose),
        ),
        Wrap(
          spacing: 8,
          children: [
            OutlinedButton.icon(
              icon: const Icon(Icons.ios_share),
              label: const LocalizedText('Share portrait'),
              onPressed: () => page(
                context,
                Keepsake(
                  title: '${world.myName} & ${world.partnerName}',
                  subtitle: context.miyoriLabel(pose),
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

/// Explains that the device's location services (GPS) are off, which is a
/// different fix from a denied permission, and offers the system setting.
Future<void> locationServicesOff(BuildContext context) async {
  final open = await confirm(
    context,
    'Location services are off',
    'Turn on location in your device settings, or choose a city manually.',
    'Open location settings',
  );
  if (open) await Geolocator.openLocationSettings();
}

/// Checks location services first, then permission. Returns true when a
/// position can be requested.
Future<bool> locationReady(BuildContext context) async {
  if (!await Geolocator.isLocationServiceEnabled()) {
    if (context.mounted) await locationServicesOff(context);
    return false;
  }
  var permission = await Geolocator.checkPermission();
  if (permission == LocationPermission.denied) {
    permission = await Geolocator.requestPermission();
  }
  if (permission == LocationPermission.deniedForever) {
    if (context.mounted &&
        await confirm(
          context,
          'Location permission is off',
          'Allow location for Miyori in app settings, or choose a city manually.',
          'Open app settings',
        )) {
      await Geolocator.openAppSettings();
    }
    return false;
  }
  if (permission == LocationPermission.denied) {
    if (context.mounted) {
      note(context, 'Location permission is off. Choose a city manually.');
    }
    return false;
  }
  return true;
}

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
          artwork: SceneArtwork.distance,
          height: 190,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                distance == null
                    ? context.miyoriLabel('Across the map')
                    : MiyoriStrings.of(context)
                          .distanceAbout(distance, miles: miles),
                style: Theme.of(context).textTheme.headlineLarge!
                    .copyWith(color: paper),
              ),
              LocalizedText(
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
        SwitchListTile(
          value: world.preferences['widgetDistance'] == true,
          onChanged: (value) => world.setting('widgetDistance', value),
          title: const LocalizedText(
            'Show distance on the Love Counter widget',
          ),
          secondary: const HelpButton(
            'Only when widget details are on, app lock is off and both places were updated in the last 14 days.',
          ),
        ),
        if (cloud?.paired == true)
          CloudDistanceCard(cloud!.distance, localPlace: mine, miles: miles),
        ListTile(
          leading: const Icon(Icons.place_outlined),
          title: Text(world.myName),
          subtitle: LocalizedText(mine?.title ?? 'No place selected'),
        ),
        ListTile(
          leading: const Icon(Icons.place_outlined),
          title: Text(world.partnerName),
          subtitle: LocalizedText(theirs?.title ?? 'No place entered'),
        ),
        const Section(
          'Set two places',
          subtitle: 'Agree on both places together.',
          localize: true,
        ),
        OutlinedButton(
          onPressed: () => page(
            context,
            Frame(
              title: 'Partner’s city',
              localizeTitle: true,
              children: [
                for (final city in knownCities.entries)
                  ListTile(
                    title: LocalizedText(city.key),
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
              localizeTitle: true,
              children: [
                for (final city in knownCities.entries)
                  ListTile(
                    title: LocalizedText(city.key),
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
            if (!await locationReady(context)) return;
            final Position position;
            try {
              position = await Geolocator.getCurrentPosition(
                locationSettings: const LocationSettings(
                  accuracy: LocationAccuracy.low,
                  timeLimit: Duration(seconds: 15),
                ),
              );
            } on LocationServiceDisabledException {
              if (context.mounted) await locationServicesOff(context);
              return;
            }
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
          const Section('Distance history', localize: true),
          for (final value in world.preferences['distanceHistory'] as List)
            ListTile(
              title: Text(displayDate(context, value['date'] as String)),
              trailing: Text(
                MiyoriStrings.of(context).distanceAbout(
                  (value['km'] as num) * (miles ? .621371 : 1),
                  miles: miles,
                ),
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

class _WateredTree extends StatefulWidget {
  const _WateredTree({required this.count, required this.child});
  final int count;
  final Widget child;
  @override
  State<_WateredTree> createState() => _WateredTreeState();
}

class _WateredTreeState extends State<_WateredTree>
    with SingleTickerProviderStateMixin {
  late final _rain = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2200),
  );
  int _drops = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final world = WorldScope.of(context);
      final seen = world.preferences['treeSeen'];
      if (seen != widget.count) {
        unawaited(world.setting('treeSeen', widget.count));
      }
      // First visit: nothing to water yet.
      if (seen is! int || widget.count <= seen || KeoBong.still(context)) {
        return;
      }
      setState(() => _drops = min(6, widget.count - seen));
      _rain.forward(from: 0);
    });
  }

  @override
  void dispose() {
    _rain.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _rain,
    child: widget.child,
    builder: (context, child) {
      if (!_rain.isAnimating || _drops == 0) return child!;
      final t = _rain.value;
      // The tree sways after the last drop lands.
      final landed = .25 + (_drops - 1) * .08 + .3;
      final sway = t > landed
          ? .025 * sin((t - landed) * pi * 8) * (1 - t)
          : 0.0;
      return LayoutBuilder(
        builder: (context, box) => Stack(
          children: [
            Positioned.fill(
              child: Transform.rotate(
                angle: sway,
                alignment: Alignment.bottomCenter,
                child: child,
              ),
            ),
            for (var i = 0; i < _drops; i++)
              Builder(
                builder: (context) {
                  final start = i * .08;
                  final p = ((t - start) / .45).clamp(0.0, 1.0);
                  if (p <= 0 || p >= 1) return const SizedBox.shrink();
                  final x = box.maxWidth * (.36 + .28 * ((i * 37 % 10) / 10));
                  return Positioned(
                    left: x,
                    top:
                        box.maxHeight * (.02 + .5 * Curves.easeIn.transform(p)),
                    child: Opacity(
                      opacity: p < .85 ? 1 : (1 - p) / .15,
                      child: const Icon(
                        Icons.water_drop_rounded,
                        size: 22,
                        color: Color(0xff6fb6f0),
                      ),
                    ),
                  );
                },
              ),
          ],
        ),
      );
    },
  );
}

/// Names a constellation; answers the name and its short description.
class ConstellationDialog extends StatefulWidget {
  const ConstellationDialog(this.name, this.description, {super.key});
  final String name, description;
  @override
  State<ConstellationDialog> createState() => _ConstellationDialogState();
}

class _ConstellationDialogState extends State<ConstellationDialog> {
  late String _name = widget.name, _description = widget.description;

  @override
  Widget build(BuildContext context) => FieldDialog(
    title: 'Name this constellation',
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextFormField(
          initialValue: _name,
          maxLength: 60,
          autofocus: true,
          onChanged: (value) => _name = value,
          decoration: InputDecoration(
            labelText: context.miyoriLabel('Constellation name'),
          ),
        ),
        TextFormField(
          initialValue: _description,
          maxLength: 280,
          maxLines: 3,
          minLines: 1,
          onChanged: (value) => _description = value,
          decoration: InputDecoration(
            labelText: context.miyoriLabel('Short description'),
          ),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const LocalizedText('Cancel'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, (_name, _description)),
        child: const LocalizedText('Save'),
      ),
    ],
  );
}
