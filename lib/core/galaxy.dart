import 'dart:math';

import 'domain.dart';
import 'model.dart';
import 'tree_growth.dart';

/// Galaxy logic shared by the sky view and tests. Star preferences,
/// constellation names and approved non-growth stars live in the device's
/// `galaxy` singleton entry, next to the older `sky`, `color` and `edges`
/// keys, so earlier galaxy records keep working unchanged.

const starColors = ['Gold', 'Pink', 'Mint', 'Lavender', 'Sky'];
const starStyles = ['Sparkle', 'Heart', 'Moon', 'Flower'];

/// Key of the relationship start star.
const startStarKey = 'start';

int starSeed(String value) =>
    value.codeUnits.fold(0, (hash, code) => (hash * 31 + code) & 0x7fffffff);

String starKeyOf(Entry entry) => entry.data['source'] as String? ?? entry.id;

String starDateOf(Entry entry) => entry.kind == 'goal'
    ? entry.data['completed'] as String? ?? entry.date
    : entry.date;

/// Galaxy star key of an anniversary growth mark (`anniversary/2024`).
/// Edges are stored as `a/b`, so star keys never contain a slash.
String anniversaryStarKey(String source) => source.replaceFirst('/', '-');

Entry? galaxyOf(World world) {
  final own = world.entry(world.singleton('galaxy'));
  if (own != null && !own.deleted) return own;
  // The shared `galaxy` cloud record is mirrored into this device's entry
  // by `reconcileSky` (cloud_sky.dart); it is never read directly here.
  return world.list('galaxy', includeCloud: false).firstOrNull;
}

Future<Entry> saveGalaxy(World world, Json data) {
  final own = world.entry(world.singleton('galaxy'));
  return world.save(
    'galaxy',
    data,
    id: world.singleton('galaxy'),
    expectedOperation: own?.operation,
  );
}

typedef StarPrefs = ({
  bool pinned,
  bool hidden,
  String? color,
  String? style,
  String? note,
  String? date,
  String? title,
});

StarPrefs starPrefs(Json? galaxy, String key) {
  final all = galaxy?['stars'];
  final raw = all is Map ? all[key] : null;
  final data = raw is Map ? raw : const {};
  String? text(String name, [int max = 400]) {
    final value = data[name];
    return value is String && value.trim().isNotEmpty && value.length <= max
        ? value
        : null;
  }

  final color = data['color'], style = data['style'], date = text('date', 10);
  final parsed = date == null ? null : DateTime.tryParse(date);
  return (
    pinned: data['pinned'] == true,
    hidden: data['hidden'] == true,
    color: starColors.contains(color) ? color as String : null,
    style: starStyles.contains(style) ? style as String : null,
    note: text('note', 2000),
    date: parsed != null && dayKey(parsed) == date ? date : null,
    title: text('title', 120),
  );
}

/// Returns galaxy data with [key]'s preferences changed. Null values
/// remove a preference.
Json withStarPrefs(Json? galaxy, String key, Json changes) {
  final all = Map<String, dynamic>.from(galaxy?['stars'] as Map? ?? const {});
  final current = Map<String, dynamic>.from(all[key] as Map? ?? const {});
  for (final change in changes.entries) {
    final value = change.value;
    if (value == null || value == false || value == '') {
      current.remove(change.key);
    } else {
      current[change.key] = value;
    }
  }
  if (current.isEmpty) {
    all.remove(key);
  } else {
    all[key] = current;
  }
  return {...?galaxy, 'stars': all};
}

String skyEdge(Iterable<String> endpoints) {
  final pair = endpoints.toSet().toList()..sort();
  return pair.length == 2 ? pair.join('/') : '';
}

typedef Constellation = ({
  String id,
  List<String> stars,
  String name,
  String description,
});

/// Connected groups of [edges]. A group is identified by its first star
/// key, so its name survives when stars are added to it.
List<Constellation> constellationsOf(Json? galaxy, Iterable<String> edges) {
  final links = <String, Set<String>>{};
  for (final edge in edges) {
    final pair = edge.split('/');
    if (pair.length != 2) continue;
    links.putIfAbsent(pair.first, () => {}).add(pair.last);
    links.putIfAbsent(pair.last, () => {}).add(pair.first);
  }
  final names = galaxy?['constellations'];
  final seen = <String>{};
  final groups = <Constellation>[];
  for (final root in links.keys.toList()..sort()) {
    if (!seen.add(root)) continue;
    final members = <String>[root];
    for (var i = 0; i < members.length; i++) {
      for (final next in links[members[i]]!) {
        if (seen.add(next)) members.add(next);
      }
    }
    members.sort();
    final id = members.first;
    final label = names is Map ? names[id] : null;
    groups.add((
      id: id,
      stars: members,
      name: label is Map ? label['name'] as String? ?? '' : '',
      description: label is Map ? label['description'] as String? ?? '' : '',
    ));
  }
  return groups;
}

Json nameConstellation(
  Json? galaxy,
  String id,
  String name,
  String description,
) {
  final names = Map<String, dynamic>.from(
    galaxy?['constellations'] as Map? ?? const {},
  );
  final trimmed = (
    name: name.trim().characters(60),
    description: description.trim().characters(280),
  );
  if (trimmed.name.isEmpty && trimmed.description.isEmpty) {
    names.remove(id);
  } else {
    names[id] = {
      if (trimmed.name.isNotEmpty) 'name': trimmed.name,
      if (trimmed.description.isNotEmpty) 'description': trimmed.description,
    };
  }
  return {...?galaxy, 'constellations': names};
}

/// Removes every link between the constellation's stars and its name.
/// The stars themselves stay in the sky.
Json deleteConstellation(
  Json? galaxy,
  Constellation group,
  String Function(String) keyOf,
) {
  final members = group.stars.toSet();
  final edges = [
    for (final edge
        in (galaxy?['edges'] as List? ?? const []).whereType<String>())
      if (!edge.split('/').map(keyOf).every(members.contains)) edge,
  ];
  final names = Map<String, dynamic>.from(
    galaxy?['constellations'] as Map? ?? const {},
  )..remove(group.id);
  return {...?galaxy, 'edges': edges, 'constellations': names};
}

extension on String {
  String characters(int max) => length <= max ? this : substring(0, max);
}

/// Height that leaves room for [count] stars [spacing] apart at [width].
double skyHeight(
  int count,
  double width, {
  double minHeight = 410,
  double spacing = 44,
  double margin = 24,
}) {
  final usable = max(width - 2 * margin, spacing);
  final needed = count * spacing * spacing * 2.2 / usable + 2 * margin;
  return max(minHeight, needed);
}

/// Deterministic star layout. Each star starts at a position seeded by
/// its key, then overlapping stars are pushed apart until every pair is at
/// least [spacing] apart (when the area allows it). Adding a star moves
/// only its close neighbours.
Map<String, Point<double>> placeStars(
  Iterable<String> keys,
  double width,
  double height, {
  double spacing = 44,
  double margin = 24,
  int passes = 400,
}) {
  final order = keys.toSet().toList()..sort();
  final left = margin, top = margin;
  final right = max(width - margin, left), bottom = max(height - margin, top);
  final xs = <double>[], ys = <double>[];
  for (final key in order) {
    final random = Random(starSeed(key));
    xs.add(left + random.nextDouble() * (right - left));
    ys.add(top + random.nextDouble() * (bottom - top));
  }
  final cell = spacing;
  for (var pass = 0; pass < passes; pass++) {
    final grid = <int, List<int>>{};
    int cellOf(int x, int y) => x * 100003 + y;
    for (var i = 0; i < order.length; i++) {
      grid
          .putIfAbsent(
            cellOf((xs[i] / cell).floor(), (ys[i] / cell).floor()),
            () => [],
          )
          .add(i);
    }
    var moved = false;
    for (var i = 0; i < order.length; i++) {
      final cx = (xs[i] / cell).floor(), cy = (ys[i] / cell).floor();
      for (var dx = -1; dx <= 1; dx++) {
        for (var dy = -1; dy <= 1; dy++) {
          for (final j in grid[cellOf(cx + dx, cy + dy)] ?? const <int>[]) {
            if (j <= i) continue;
            var vx = xs[j] - xs[i], vy = ys[j] - ys[i];
            final distance = sqrt(vx * vx + vy * vy);
            if (distance >= spacing) continue;
            if (distance < 1e-6) {
              final angle =
                  Random(starSeed('${order[i]}|${order[j]}')).nextDouble() *
                  2 *
                  pi;
              vx = cos(angle);
              vy = sin(angle);
            } else {
              vx /= distance;
              vy /= distance;
            }
            final push = (spacing - distance) / 2 + .01;
            xs[i] = (xs[i] - vx * push).clamp(left, right);
            ys[i] = (ys[i] - vy * push).clamp(top, bottom);
            xs[j] = (xs[j] + vx * push).clamp(left, right);
            ys[j] = (ys[j] + vy * push).clamp(top, bottom);
            moved = true;
          }
        }
      }
    }
    if (!moved) break;
  }
  return {for (var i = 0; i < order.length; i++) order[i]: Point(xs[i], ys[i])};
}

/// One event waiting in the New moments tray.
typedef Moment = ({
  String key,
  String kind,
  String day,
  Entry? entry,
  GrowthMark? mark,
});

bool _growthKind(Entry entry) =>
    entry.kind == 'goal' ||
    entry.kind == 'milestone' ||
    entry.kind == 'memory' && entry.data['goalSource'] == null;

/// Shared timeline events that can become stars. Memories made from a
/// completed adventure share that adventure's star; future milestones wait
/// for their date.
List<Entry> skySources(World world, DateTime now) {
  final timeline = world.timeline;
  final goals = {
    for (final entry in timeline)
      if (entry.kind == 'goal') entry.id,
  };
  final today = dayKey(now);
  return timeline
      .where(
        (entry) =>
            !goals.contains(entry.data['goalSource']) &&
            (entry.kind != 'milestone' || entry.date.compareTo(today) <= 0),
      )
      .toList();
}

/// Sources the user named from a memory or adventure. Naming a star is an
/// explicit choice to keep it in the sky.
Set<String> namedStarSources(World world) => {
  for (final star in world.list('star'))
    if (!star.isPrivate && star.data['source'] is String)
      star.data['source'] as String,
};

/// Whether [source] already belongs in the sky: chosen by the user, added
/// automatically, recorded in the growth ledger, or shown before approval
/// was introduced.
bool starApproved(
  World world,
  Json? galaxy,
  Entry source, {
  Set<String>? named,
}) {
  final preferences = world.preferences;
  if (automaticMoments(preferences)) return true;
  final ledger = preferences['treeGrowth'];
  if (ledger is Map && ledger.containsKey(source.id)) return true;
  final accepted = galaxy?['accepted'];
  if (accepted is List && accepted.contains(source.id)) return true;
  if ((named ?? namedStarSources(world)).contains(source.id)) return true;
  if (_growthKind(source)) return false;
  final since = momentReviewSince(preferences);
  return since != null && !(source.releaseAt ?? source.updated).isAfter(since);
}

/// Events waiting for approval, newest first. Empty in Automatic mode.
List<Moment> pendingMoments(World world, DateTime now) {
  final preferences = world.preferences;
  if (automaticMoments(preferences)) return const [];
  final dismissed = dismissedMoments(preferences);
  final galaxy = galaxyOf(world)?.data;
  final moments = <String, Moment>{};
  final growth = pendingGrowth(
    preferences,
    [
      ...world.list('goal'),
      ...world.list('milestone'),
      ...world.list('memory'),
    ],
    world.space,
    now,
  );
  for (final mark in growth) {
    moments[mark.source] = (
      key: mark.source,
      kind: mark.kind,
      day: mark.day,
      entry: mark.kind == 'anniversary' ? null : world.entry(mark.source),
      mark: mark,
    );
  }
  final named = namedStarSources(world);
  for (final source in skySources(world, now)) {
    if (moments.containsKey(source.id) ||
        dismissed.contains(source.id) ||
        _growthKind(source) ||
        starApproved(world, galaxy, source, named: named)) {
      continue;
    }
    moments[source.id] = (
      key: source.id,
      kind: source.kind,
      day: starDateOf(source),
      entry: source,
      mark: null,
    );
  }
  return moments.values.toList()..sort((a, b) => b.day.compareTo(a.day));
}

/// Moments the user dismissed that still exist, for the restore list.
List<Moment> dismissedMomentList(World world, DateTime now) {
  final dismissed = dismissedMoments(world.preferences);
  if (dismissed.isEmpty) return const [];
  final saved = world.preferences[momentDismissedKey];
  final everything = {
    ...world.preferences,
    momentDismissedKey: const <String>[],
    momentApprovalKey: 'ask',
  };
  final growth = {
    for (final mark in growthCandidates(
      everything,
      [
        ...world.list('goal'),
        ...world.list('milestone'),
        ...world.list('memory'),
      ],
      world.space,
      now,
    ).values)
      mark.source: mark,
  };
  final moments = <Moment>[];
  for (final key in (saved as List).whereType<String>()) {
    final mark = growth[key];
    final entry = key.startsWith('anniversary/') ? null : world.entry(key);
    if (mark == null && (entry == null || entry.deleted || entry.isPrivate)) {
      continue;
    }
    moments.add((
      key: key,
      kind: mark?.kind ?? entry!.kind,
      day: mark?.day ?? starDateOf(entry!),
      entry: entry,
      mark: mark,
    ));
  }
  return moments..sort((a, b) => b.day.compareTo(a.day));
}

/// Adds approved moments to the sky and, when they qualify, the tree.
Future<void> acceptMoments(World world, Iterable<Moment> moments) async {
  final chosen = moments.toList();
  if (chosen.isEmpty) return;
  final keys = chosen.map((moment) => moment.key).toSet();
  var next = acceptGrowth(world.preferences, [
    for (final moment in chosen) ?moment.mark,
  ]);
  if (dismissedMoments(next).any(keys.contains)) {
    next = restoreMoments(next, keys);
  }
  for (final name in ['treeGrowth', momentDismissedKey]) {
    if (next[name] != null && next[name] != world.preferences[name]) {
      await world.setting(name, next[name] as Object);
    }
  }
  final others = [
    for (final moment in chosen)
      if (moment.mark == null) moment.key,
  ];
  if (others.isNotEmpty) {
    final galaxy = galaxyOf(world)?.data;
    await saveGalaxy(world, {
      ...?galaxy,
      'accepted': {
        ...(galaxy?['accepted'] as List? ?? const []).whereType<String>(),
        ...others,
      }.toList(),
    });
  }
}

Future<void> dismissMomentKeys(World world, Iterable<String> keys) =>
    world.setting(
      momentDismissedKey,
      dismissMoments(world.preferences, keys)[momentDismissedKey] as Object,
    );

Future<void> restoreMomentKeys(World world, Iterable<String> keys) =>
    world.setting(
      momentDismissedKey,
      restoreMoments(world.preferences, keys)[momentDismissedKey] as Object,
    );

/// Switches between Ask and Automatic. Turning Automatic on adds the
/// moments that are currently waiting; dismissed ones stay dismissed.
Future<void> setMomentApproval(World world, bool automatic) async {
  if (automatic) {
    await acceptMoments(world, pendingMoments(world, DateTime.now()));
  }
  await world.setting(momentApprovalKey, automatic ? 'automatic' : 'ask');
}
