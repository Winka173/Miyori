import 'dart:async';
import 'dart:convert';

import 'package:uuid/enums.dart';

import 'backup.dart' show isRecordId;
import 'cloud_plans.dart';
import 'cloud_sealed.dart';
import 'domain.dart';
import 'galaxy.dart';
import 'model.dart';
import 'tree_growth.dart';

/// Shared Galaxy and Tree (V3 §12.7, §6 "stable source IDs").
///
/// Both partners render the same sky and tree from the same approved
/// relationship events. Three registered record kinds carry them:
///
/// - `sky_moment`: one immutable record per member and approved source (a
///   memory, completed adventure, milestone, capsule or reached anniversary).
///   The server verifies the source in the couple's cloud space. The app
///   uses the source id to display one star and growth step even if both
///   partners approve it. `grow` marks the events that grow the tree.
/// - `sky_star`: one record per star key with its colour, style, pin,
///   hidden flag, note, date and name.
/// - `galaxy`: one record per couple with the sky, starlight colour,
///   constellation links and constellation names.
///
/// The device keeps its own galaxy entry and growth ledger as before; while
/// the person has chosen to share the sky ([skySyncKey]) [reconcileSky]
/// mirrors them in both directions. Mutable records use a three-way merge
/// against the last mirrored revision: an edit on one side wins over an
/// unchanged other side; when both sides changed, this device's edit wins
/// field by field and constellation links are united. Every push still goes
/// through the revision check of `miyori_v3_push_plan`, so nothing is
/// overwritten without the merge seeing the newer server copy first.
///
/// Per-event records instead of one tree singleton keep each record far
/// below the 32 KB payload limit (a singleton ledger would overflow after a
/// few hundred moments) and make concurrent approvals append, not conflict.

const galaxyCloudKind = 'galaxy';
const skyMomentKind = 'sky_moment';
const skyStarKind = 'sky_star';
const galaxyCloudTitle = 'Our sky';
const skyMomentTitle = 'Sky moment';
const skyStarTitle = 'Star';

/// Device preference holding the couple id this device shares its sky with.
const skySyncKey = 'skySync';

const skyNames = ['Twilight', 'Aurora', 'Rose nebula', 'Deep ocean'];
const skyMomentKinds = {
  'goal',
  'memory',
  'milestone',
  'capsule',
  'anniversary',
};
const skyEdgeLimit = 300;
const skyConstellationLimit = 60;
const _payloadLimit = 30000;

final _anniversarySource = RegExp(r'^anniversary/\d{4}$');
final _anniversaryKey = RegExp(r'^anniversary-\d{4}$');

/// A Galaxy star key: a record id, the start star or an anniversary star.
bool validStarKey(Object? key) =>
    key is String &&
    (isRecordId(key) || key == startStarKey || _anniversaryKey.hasMatch(key));

bool _civil(Object? value) {
  if (value is! String || value.length != 10) return false;
  final day = DateTime.tryParse(value);
  return day != null &&
      dayKey(day) == value &&
      day.year >= 1900 &&
      day.year <= 2200;
}

// Same rule as `miyori_cloud.sky_text`: at least one non-ASCII-space
// character, at most [max] code points.
final _visible = RegExp(r'[^ \t\n\r\f\v]');
bool _text(Object? value, int max) =>
    value is String && _visible.hasMatch(value) && value.runes.length <= max;

bool _small(Json data) => utf8.encode(jsonEncode(data)).length <= _payloadLimit;

String skyRecordId(String couple, String kind, [String part = '']) =>
    uuid.v5(Namespace.url.value, 'miyori:cloud:$couple:$kind:$part');

bool shareSky(World world, CloudPlans? plans) =>
    plans != null &&
    !plans.closed &&
    world.preferences[skySyncKey] == plans.couple;

// ---------------------------------------------------------------- validators

bool validSkyMoment(Json data) {
  final source = data['source'], kind = data['kind'], grow = data['grow'];
  if (data.length != 5 ||
      data['title'] != skyMomentTitle ||
      !skyMomentKinds.contains(kind) ||
      grow is! bool ||
      !_civil(data['day']) ||
      source is! String) {
    return false;
  }
  if (kind == 'anniversary') return grow && _anniversarySource.hasMatch(source);
  return isRecordId(source) && (kind != 'capsule' || !grow);
}

const _starFields = {'pinned', 'hidden', 'color', 'style', 'note', 'date'};

bool validSkyStar(Json data) {
  if (data['title'] != skyStarTitle || !validStarKey(data['key'])) {
    return false;
  }
  for (final MapEntry(:key, :value) in data.entries) {
    final ok = switch (key) {
      'title' || 'key' => true,
      'pinned' || 'hidden' => value == true,
      'color' => starColors.contains(value),
      'style' => starStyles.contains(value),
      'note' => _text(value, 2000),
      'date' => _civil(value),
      'name' => _text(value, 120),
      _ => false,
    };
    if (!ok) return false;
  }
  return _small(data);
}

bool _validEdge(Object? edge) {
  if (edge is! String) return false;
  final pair = edge.split('/');
  return pair.length == 2 &&
      validStarKey(pair.first) &&
      validStarKey(pair.last) &&
      pair.first.compareTo(pair.last) < 0;
}

bool _validNames(Object? value) {
  if (value is! Map || value.isEmpty) return false;
  for (final MapEntry(:key, value: text) in value.entries) {
    if (key == 'name' ? !_text(text, 60) : key != 'description') return false;
    if (key == 'description' && !_text(text, 280)) return false;
  }
  return true;
}

bool validGalaxyCloud(Json data) {
  if (data['title'] != galaxyCloudTitle) return false;
  for (final MapEntry(:key, :value) in data.entries) {
    final ok = switch (key) {
      'title' => true,
      'sky' => skyNames.contains(value),
      'color' => starColors.contains(value),
      'edges' =>
        value is List &&
            value.length <= skyEdgeLimit &&
            value.every(_validEdge) &&
            value.toSet().length == value.length,
      'constellations' =>
        value is Map &&
            value.length <= skyConstellationLimit &&
            value.entries.every(
              (item) => validStarKey(item.key) && _validNames(item.value),
            ),
      _ => false,
    };
    if (!ok) return false;
  }
  return _small(data);
}

/// Cloud payload check for the three sky kinds, or null for other kinds.
/// For `cloudPlanPayload` in cloud_plans.dart.
Json? skyCloudPayload(String kind, Json data) => switch (kind) {
  galaxyCloudKind => validGalaxyCloud(data) ? data : null,
  skyMomentKind => validSkyMoment(data) ? data : null,
  skyStarKind => validSkyStar(data) ? data : null,
  _ => null,
};

// ---------------------------------------------------------------- projections

List<String> _edges(Object? value) {
  final edges = <String>{};
  for (final edge in (value is List ? value : const []).whereType<String>()) {
    final normal = skyEdge(edge.split('/'));
    if (_validEdge(normal)) edges.add(normal);
  }
  return (edges.toList()..sort()).take(skyEdgeLimit).toList();
}

Json _names(Object? value) {
  final out = <String, dynamic>{};
  if (value is! Map) return out;
  final keys = value.keys.whereType<String>().where(validStarKey).toList()
    ..sort();
  for (final key in keys) {
    final raw = value[key];
    if (raw is! Map) continue;
    final name = raw['name'], description = raw['description'];
    final label = {
      if (_text(name, 60)) 'name': name,
      if (_text(description, 280)) 'description': description,
    };
    if (label.isNotEmpty) out[key] = label;
    if (out.length == skyConstellationLimit) break;
  }
  return out;
}

/// The shared part of a device's galaxy entry: sky, starlight, links and
/// constellation names. Star preferences travel as `sky_star` records.
Json galaxyCloudPayload(Json? galaxy) {
  final sky = galaxy?['sky'], color = galaxy?['color'];
  final edges = _edges(galaxy?['edges']);
  final names = _names(galaxy?['constellations']);
  return {
    'title': galaxyCloudTitle,
    if (skyNames.contains(sky)) 'sky': sky,
    if (starColors.contains(color)) 'color': color,
    if (edges.isNotEmpty) 'edges': edges,
    if (names.isNotEmpty) 'constellations': names,
  };
}

Json _withGalaxy(Json? galaxy, Json cloud) => {
  ...?galaxy,
  'sky': ?cloud['sky'],
  'color': ?cloud['color'],
  'edges': cloud['edges'] ?? const <String>[],
  'constellations': cloud['constellations'] ?? const <String, dynamic>{},
}..removeWhere((key, value) => value == null);

Json starCloudPayload(Json? galaxy, String key) {
  final prefs = starPrefs(galaxy, key);
  return {
    'title': skyStarTitle,
    'key': key,
    if (prefs.pinned) 'pinned': true,
    if (prefs.hidden) 'hidden': true,
    'color': ?prefs.color,
    'style': ?prefs.style,
    'note': ?prefs.note,
    'date': ?prefs.date,
    'name': ?prefs.title,
  };
}

Json _withStar(Json? galaxy, Json cloud) =>
    withStarPrefs(galaxy, cloud['key'] as String, {
      for (final field in _starFields) field: cloud[field],
      'title': cloud['name'],
    });

/// Moment payload for an approved event.
Json skyMomentPayload({
  required String source,
  required String kind,
  required String day,
  required bool grow,
}) => {
  'title': skyMomentTitle,
  'source': source,
  'kind': kind,
  'day': day,
  'grow': grow,
};

/// Approved events on this device: growth-ledger marks and sky sources that
/// [starApproved] already shows, keyed by source id.
Map<String, Json> localSkyMoments(World world, DateTime now) {
  final moments = <String, Json>{};
  for (final mark in readGrowth(world.preferences['treeGrowth'])) {
    final moment = skyMomentPayload(
      source: mark.source,
      kind: mark.kind,
      day: mark.day,
      grow: true,
    );
    if (validSkyMoment(moment)) moments[mark.source] = moment;
  }
  final galaxy = galaxyOf(world)?.data;
  final named = namedStarSources(world);
  for (final source in skySources(world, now)) {
    if (moments.containsKey(source.id) ||
        !starApproved(world, galaxy, source, named: named)) {
      continue;
    }
    final moment = skyMomentPayload(
      source: source.id,
      kind: source.kind,
      day: starDateOf(source),
      // Growth kinds are approved through the ledger; any other approved
      // source only adds a star.
      grow: false,
    );
    if (validSkyMoment(moment)) moments[source.id] = moment;
  }
  return moments;
}

// --------------------------------------------------------------------- merge

/// Stable FNV-1a digest of a canonical JSON value, for the mirror base.
String skyDigest(Object? value) {
  Object? canon(Object? v) => v is Map
      ? {
          for (final key in (v.keys.map((k) => '$k').toList()..sort()))
            key: canon(v[key]),
        }
      : v is List
      ? v.map(canon).toList()
      : v;
  var hash = 0xcbf29ce484222325;
  for (final byte in utf8.encode(jsonEncode(canon(value)))) {
    hash ^= byte;
    hash = (hash * 0x100000001b3) & 0xFFFFFFFFFFFFFFFF;
  }
  return hash.toUnsigned(64).toRadixString(16);
}

bool _same(Object? a, Object? b) => skyDigest(a) == skyDigest(b);

/// Three-way merge of two edits of a shared sky record against [base], the
/// copy both sides last agreed on. A field changed on one side only takes
/// that change; a field changed on both sides keeps [mine] (the later
/// writer). Lists (constellation links) merge as sets, so an addition on
/// either side stays and a removal on either side sticks. Maps
/// (constellation names) merge per key. Without a [base] (first join) the
/// shared copy [theirs] wins per field and links are united.
Json mergeSky(Json? base, Json mine, Json theirs) {
  final keys = {...mine.keys, ...theirs.keys, ...?base?.keys};
  final out = <String, dynamic>{};
  Object? pick(Object? b, Object? m, Object? t, bool known) {
    if (!known) return t ?? m;
    if (_same(m, b)) return t;
    if (_same(t, b)) return m;
    return m;
  }

  for (final key in keys) {
    final m = mine[key], t = theirs[key], b = base?[key];
    if (m is List || t is List) {
      final ms = {...?(m as List?)}, ts = {...?(t as List?)};
      if (base == null) {
        out[key] = {...ms, ...ts}.toList();
        continue;
      }
      final bs = {...?(b as List?)};
      out[key] = [
        for (final item in {...ms, ...ts})
          if (ms.contains(item) && ts.contains(item) ||
              ms.contains(item) && !bs.contains(item) ||
              ts.contains(item) && !bs.contains(item))
            item,
      ];
    } else if (m is Map || t is Map) {
      final mm = m is Map ? m : const {}, tm = t is Map ? t : const {};
      final bm = b is Map ? b : const {};
      final merged = <String, dynamic>{};
      for (final name in {...mm.keys, ...tm.keys, ...bm.keys}) {
        final value = pick(bm[name], mm[name], tm[name], base != null);
        if (value != null) merged['$name'] = value;
      }
      out[key] = merged;
    } else {
      out[key] = pick(b, m, t, base != null);
    }
  }
  out.removeWhere((_, value) => value == null);
  return out;
}

/// What a three-way mirror step should do with one mutable record.
enum SkyStep { none, mirror, push, pull, merge }

/// Decides one mutable record from the [local] and [cloud] copies, the
/// [cloudRevision] and [base], the mirrored `(revision, copy)` both sides
/// last agreed on.
SkyStep skyStep({
  required Json local,
  required Json? cloud,
  required int? cloudRevision,
  required (int, Json)? base,
  required bool localEmpty,
}) {
  if (cloud == null) return localEmpty ? SkyStep.none : SkyStep.push;
  if (_same(cloud, local)) return SkyStep.mirror;
  if (base == null) return localEmpty ? SkyStep.pull : SkyStep.merge;
  final cloudMoved = base.$1 != cloudRevision;
  final localMoved = !_same(base.$2, local);
  if (!cloudMoved) return localMoved ? SkyStep.push : SkyStep.none;
  if (!localMoved) return SkyStep.pull;
  return SkyStep.merge;
}

/// Uploads one sky record; returns whether it was accepted for upload.
typedef SkyUpload = Future<bool> Function(String id, String kind, Json data);

// ----------------------------------------------------------------- reconcile

String _mirrorKey(CloudPlans plans) =>
    'v3-cloud/${plans.account}/${plans.couple}/sky-mirror';

/// One mirror pass between this device and the shared sky. Does nothing
/// unless the person chose to share the sky with this couple. Returns the
/// number of records handed to [upload] (by default staged in [plans]).
Future<int> reconcileSky(
  World world,
  CloudPlans plans, {
  DateTime? now,
  int stageLimit = 60,
  SkyUpload? upload,
  CloudSealed? sealed,
}) async {
  if (!shareSky(world, plans) || !world.exists) return 0;
  final when = now ?? DateTime.now();
  final couple = plans.couple;
  var staged = 0;
  final stored = await world.vault.setting<Object?>(_mirrorKey(plans), null);
  final mirror = <String, dynamic>{
    if (stored is Map) ...Map<String, dynamic>.from(stored),
  };
  (int, Json)? baseOf(String id) {
    final value = mirror[id];
    return value is List &&
            value.length == 2 &&
            value.first is int &&
            value.last is Map
        ? (value.first as int, Json.from(value.last as Map))
        : null;
  }

  Future<bool> stage(String id, String kind, Json data) async {
    if (staged >= stageLimit || plans.closed) return false;
    if (upload != null) {
      final sent = await upload(id, kind, data);
      if (sent) staged++;
      return sent;
    }
    final row = plans.row(id);
    final entry =
        row?.entry ??
        Entry(
          id: id,
          kind: kind,
          owner: world.me,
          data: data,
          operation: '',
          updated: DateTime.now().toUtc(),
        );
    try {
      await plans.stage(entry, data, deleted: false);
      staged++;
      return true;
    } on FormatException {
      return false;
    }
  }

  // Server copies win for conflicted rows; the merge below then reapplies
  // this device's edits on top of them.
  for (final row in plans.rows.toList()) {
    if (row.conflict != null &&
        const {
          galaxyCloudKind,
          skyMomentKind,
          skyStarKind,
        }.contains(row.entry.kind)) {
      await plans.useServer(row.entry.id);
    }
  }
  Entry? settled(String id) {
    final row = plans.row(id);
    if (row == null ||
        row.queue.isNotEmpty ||
        row.failed ||
        row.conflict != null) {
      return null;
    }
    return row.entry.deleted ? null : row.entry;
  }

  bool busy(String id) {
    final row = plans.row(id);
    return row != null &&
        (row.queue.isNotEmpty || row.failed || row.conflict != null);
  }

  // 1. Moments: append-only both ways.
  final local = localSkyMoments(world, when);
  final ledger = {
    for (final mark in readGrowth(world.preferences['treeGrowth']))
      mark.source: mark,
  };
  final addMarks = <String, GrowthMark>{};
  final accept = <String>[];
  final cloudMoments = <String, List<Json>>{};
  for (final row in plans.rows) {
    final entry = row.entry;
    if (entry.kind != skyMomentKind ||
        row.failed ||
        entry.deleted ||
        !validSkyMoment(entry.data)) {
      continue;
    }
    final data = entry.data;
    final source = data['source'] as String;
    (cloudMoments[source] ??= []).add(data);
    if (data['grow'] == true) {
      if (!ledger.containsKey(source)) {
        addMarks.putIfAbsent(
          source,
          () => (
            source: source,
            kind: data['kind'] as String,
            day: data['day'] as String,
            owner: data['kind'] == 'anniversary' ? null : entry.owner,
          ),
        );
      }
    } else if (!local.containsKey(source)) {
      accept.add(source);
    }
  }
  for (final MapEntry(key: source, value: moment) in local.entries) {
    if (cloudMoments[source]?.any((data) => _same(data, moment)) ?? false) {
      continue;
    }
    final kind = moment['kind'];
    final sourceEntry = settled(kind == 'anniversary' ? couple : source);
    final eligible = switch (kind) {
      'anniversary' =>
        sourceEntry?.kind == 'counter' &&
            _matchesAnniversary(sourceEntry!.date, moment['day'] as String),
      'capsule' =>
        sealed?.coupleId == couple && sealed!.hasReadableCapsule(source),
      'goal' =>
        sourceEntry?.kind == kind &&
            GoalStatus.of(sourceEntry!) == GoalStatus.completed,
      'milestone' =>
        sourceEntry?.kind == kind && sourceEntry!.date == moment['day'],
      'memory' => sourceEntry?.kind == kind,
      _ => false,
    };
    if (!eligible) continue;
    final id = skyRecordId(couple, skyMomentKind, '${plans.account}:$source');
    if (plans.row(id) == null) await stage(id, skyMomentKind, moment);
  }
  if (addMarks.isNotEmpty) {
    final grown = acceptGrowth(world.preferences, addMarks.values);
    if (grown['treeGrowth'] != null) {
      await world.setting('treeGrowth', grown['treeGrowth'] as Object);
    }
  }

  // 2. Galaxy and stars: three-way mirror.
  var galaxy = Json.from(galaxyOf(world)?.data ?? const {});
  final before = skyDigest(galaxy);
  if (accept.isNotEmpty) {
    galaxy = {
      ...galaxy,
      'accepted': {
        ...(galaxy['accepted'] as List? ?? const []).whereType<String>(),
        ...accept,
      }.toList(),
    };
  }

  Future<void> mirrorOne({
    required String id,
    required String kind,
    required Json mine,
    required Json? Function(Entry) read,
    required bool localEmpty,
    required void Function(Json) apply,
    required Json Function(Json) clean,
  }) async {
    if (busy(id)) return;
    final cloud = settled(id);
    final cloudData = cloud == null ? null : read(cloud);
    final base = baseOf(id);
    final step = skyStep(
      local: mine,
      cloud: cloudData,
      cloudRevision: cloud?.revision,
      base: base,
      localEmpty: localEmpty,
    );
    switch (step) {
      case SkyStep.none:
        break;
      case SkyStep.mirror:
        mirror[id] = [cloud!.revision, cloudData];
      case SkyStep.push:
        // A cloud row that is unreadable here is left alone.
        if (cloudData == null && plans.row(id) != null) break;
        await stage(id, kind, mine);
      case SkyStep.pull:
        apply(cloudData!);
        mirror[id] = [cloud!.revision, cloudData];
      case SkyStep.merge:
        final merged = clean(mergeSky(base?.$2, mine, cloudData!));
        apply(merged);
        if (_same(merged, cloudData)) {
          mirror[id] = [cloud!.revision, cloudData];
        } else {
          await stage(id, kind, merged);
        }
    }
  }

  final galaxyId = skyRecordId(couple, galaxyCloudKind);
  final galaxyMine = galaxyCloudPayload(galaxy);
  await mirrorOne(
    id: galaxyId,
    kind: galaxyCloudKind,
    mine: galaxyMine,
    read: (entry) => validGalaxyCloud(entry.data) ? entry.data : null,
    localEmpty: galaxyMine.length == 1,
    apply: (cloud) => galaxy = _withGalaxy(galaxy, cloud),
    clean: galaxyCloudPayload,
  );

  final starKeys = <String>{
    for (final key in (galaxy['stars'] as Map? ?? const {}).keys)
      if (validStarKey(key)) key as String,
    for (final row in plans.rows)
      if (row.entry.kind == skyStarKind && validSkyStar(row.entry.data))
        row.entry.data['key'] as String,
  };
  for (final key in starKeys.toList()..sort()) {
    final mine = starCloudPayload(galaxy, key);
    await mirrorOne(
      id: skyRecordId(couple, skyStarKind, key),
      kind: skyStarKind,
      mine: mine,
      read: (entry) => validSkyStar(entry.data) && entry.data['key'] == key
          ? entry.data
          : null,
      localEmpty: mine.length == 2,
      apply: (cloud) => galaxy = _withStar(galaxy, cloud),
      clean: (merged) => validSkyStar(merged) ? merged : mine,
    );
  }

  if (skyDigest(galaxy) != before) await saveGalaxy(world, galaxy);
  if (!plans.closed && skyDigest(mirror) != skyDigest(stored)) {
    await world.vault.commit(settings: {_mirrorKey(plans): mirror});
  }
  return staged;
}

bool _matchesAnniversary(String startDay, String momentDay) {
  final start = DateTime.tryParse(startDay);
  final day = DateTime.parse(momentDay);
  return start != null &&
      day.year > start.year &&
      dayKey(inYear(start, day.year)) == momentDay;
}

/// Runs [reconcileSky] after cloud or local changes, one pass at a time.
/// Wire it from main.dart (see the integration notes in docs/v3-status.md).
class SkySync {
  SkySync(this.world, this.plans, {this.sealed});
  final World world;
  final CloudPlans? Function() plans;
  final CloudSealed? sealed;
  Timer? _timer;
  Future<void>? _running;
  bool _again = false;

  void schedule([Duration delay = const Duration(milliseconds: 600)]) {
    final current = plans();
    if (!shareSky(world, current)) return;
    _timer?.cancel();
    _timer = Timer(delay, () {
      if (_running != null) {
        _again = true;
        return;
      }
      _running = _pass().whenComplete(() {
        _running = null;
        if (_again) {
          _again = false;
          schedule();
        }
      });
    });
  }

  Future<void> _pass() async {
    final current = plans();
    if (current == null || current.closed) return;
    try {
      await current.idle;
      await reconcileSky(world, current, sealed: sealed);
    } catch (_) {
      // The next cloud or local change schedules another pass.
    }
  }

  void dispose() => _timer?.cancel();
}
