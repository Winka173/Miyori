import 'dart:convert';

import 'cloud_plans.dart';
import 'cloud_sealed.dart';
import 'coupons.dart';
import 'domain.dart';
import 'e2ee.dart';
import 'model.dart';

/// Guest to cloud migration (V3 §4, §15) and the matching cloud restore summary.
///
/// The migration copies selected shared entries from the guest space into the
/// couple's cloud plans. The plan-kind allowlist keeps Journal, letters,
/// capsules and contributions out of migration. The local
/// entries stay in the device store untouched; the cloud ledger only hides
/// them behind the cloud copy while the couple stays paired.
///
/// Idempotency: the cloud record keeps the local entry ID. An entry already in
/// the cloud ledger (staged, synced or pulled) is never staged again, staging
/// is committed atomically with the encrypted ledger, and the server answers a
/// second create for an existing ID with a conflict instead of a duplicate. The
/// checkpoint in encrypted settings records consent and progress so an
/// interrupted run resumes where it stopped.
const guestMigrationVersion = 1;

/// How many record IDs one reconciliation request checks on the server.
const migrationStatusBatch = 500;

/// Server allowance of shared records per couple (push_plan, migration 0001).
const cloudRecordLimit = 10000;

typedef MigrationStatus = Future<Json> Function(List<String> ids);

enum MigrationOffer { migrate, restore, none }

class MigrationKindPreview {
  MigrationKindPreview(this.kind);
  final String kind;
  final List<Entry> ready = [];
  int inCloud = 0, private = 0, sealed = 0, partner = 0, unsupported = 0;
  int bytes = 0;
}

class MigrationPreview {
  MigrationPreview(
    this.kinds, {
    required this.privateCount,
    required this.localOnly,
  });

  /// Cloud-capable kinds that have local entries, in [cloudPlanKinds] order.
  final Map<String, MigrationKindPreview> kinds;

  /// Private entries of any kind. They never upload.
  final int privateCount;

  /// Shared entries of kinds that do not sync, by kind.
  final Map<String, int> localOnly;

  int get ready => kinds.values.fold(0, (sum, kind) => sum + kind.ready.length);
  int get inCloud => kinds.values.fold(0, (sum, kind) => sum + kind.inCloud);
  int get localOnlyCount => localOnly.values.fold(0, (sum, n) => sum + n);
}

class MigrationResult {
  const MigrationResult({
    required this.selected,
    required this.staged,
    required this.synced,
    required this.pending,
    required this.failed,
    required this.overAllowance,
    required this.localKept,
    this.confirmed,
  });
  final int selected, staged, synced, pending, failed, overAllowance, localKept;

  /// Live records the server confirmed for the staged IDs, or null offline.
  final int? confirmed;

  bool get complete =>
      pending == 0 &&
      failed == 0 &&
      (confirmed == null || confirmed == synced) &&
      localKept == staged;

  /// Human readable discrepancies (English, localized by the UI).
  List<String> get discrepancies => [
    if (pending > 0) 'Some entries are still waiting to sync.',
    if (failed > 0) 'Some entries need review in Our cloud space.',
    if (confirmed != null && confirmed != synced)
      'The cloud count does not match this device yet.',
    if (overAllowance > 0) 'The cloud space allowance was reached.',
    if (localKept != staged) 'Some local entries could not be found.',
  ];

  Json encode() => {
    'selected': selected,
    'staged': staged,
    'synced': synced,
    'pending': pending,
    'failed': failed,
    'overAllowance': overAllowance,
    'localKept': localKept,
    'confirmed': ?confirmed,
  };

  static MigrationResult? decode(Object? value) {
    if (value is! Map) return null;
    int read(String name) => value[name] is int ? value[name] as int : 0;
    return MigrationResult(
      selected: read('selected'),
      staged: read('staged'),
      synced: read('synced'),
      pending: read('pending'),
      failed: read('failed'),
      overAllowance: read('overAllowance'),
      localKept: read('localKept'),
      confirmed: value['confirmed'] is int ? value['confirmed'] as int : null,
    );
  }
}

class MigrationCheckpoint {
  const MigrationCheckpoint({
    required this.kinds,
    required this.staged,
    this.overAllowance = 0,
    this.stagedAll = false,
    this.finished = false,
    this.dismissed = false,
    this.result,
  });

  /// The kinds the person agreed to copy.
  final Set<String> kinds;

  /// IDs staged into the cloud ledger by this migration, in order.
  final List<String> staged;
  final int overAllowance;
  final bool stagedAll, finished, dismissed;
  final MigrationResult? result;

  MigrationCheckpoint copyWith({
    Set<String>? kinds,
    List<String>? staged,
    int? overAllowance,
    bool? stagedAll,
    bool? finished,
    bool? dismissed,
    MigrationResult? result,
  }) => MigrationCheckpoint(
    kinds: kinds ?? this.kinds,
    staged: staged ?? this.staged,
    overAllowance: overAllowance ?? this.overAllowance,
    stagedAll: stagedAll ?? this.stagedAll,
    finished: finished ?? this.finished,
    dismissed: dismissed ?? this.dismissed,
    result: result ?? this.result,
  );

  Json encode() => {
    'version': guestMigrationVersion,
    'kinds': kinds.toList()..sort(),
    'staged': staged,
    'overAllowance': overAllowance,
    'stagedAll': stagedAll,
    'finished': finished,
    'dismissed': dismissed,
    if (result != null) 'result': result!.encode(),
  };

  static MigrationCheckpoint? decode(Object? value) {
    if (value is! Map || value['version'] != guestMigrationVersion) return null;
    final kinds = value['kinds'];
    final staged = value['staged'];
    if (kinds is! List || staged is! List) return null;
    return MigrationCheckpoint(
      kinds: {
        for (final kind in kinds)
          if (kind is String && cloudPlanKinds.contains(kind)) kind,
      },
      staged: [
        for (final id in staged.take(cloudRecordLimit))
          if (id is String && id.length <= 64) id,
      ],
      overAllowance: value['overAllowance'] is int
          ? value['overAllowance'] as int
          : 0,
      stagedAll: value['stagedAll'] == true,
      finished: value['finished'] == true,
      dismissed: value['dismissed'] == true,
      result: MigrationResult.decode(value['result']),
    );
  }
}

/// What a new device can restore from the couple's cloud space and what it
/// cannot.
class RestoreSummary {
  const RestoreSummary({
    required this.cloudByKind,
    required this.pending,
    required this.needsReview,
    required this.syncing,
    required this.localOnly,
    required this.privateCount,
  });

  /// Live shared cloud records on this device, by kind.
  final Map<String, int> cloudByKind;
  final int pending, needsReview;
  final bool syncing;

  /// Entries on this device that live only here, by kind. Cloud restore
  /// cannot bring these back on another device.
  final Map<String, int> localOnly;
  final int privateCount;

  int get cloudCount => cloudByKind.values.fold(0, (sum, n) => sum + n);
  int get localOnlyCount => localOnly.values.fold(0, (sum, n) => sum + n);
}

class GuestMigration {
  GuestMigration({required this.world, required this.plans, this.status});
  final World world;
  final CloudPlans plans;

  /// Server reconciliation (`miyori_v3_migration_status`). Optional so the
  /// migration still works, and reports honestly, while offline.
  final MigrationStatus? status;

  String get _key =>
      'v3-cloud/${plans.account}/${plans.couple}/guest-migration';

  Future<MigrationCheckpoint?> checkpoint() async => MigrationCheckpoint.decode(
    await world.vault.setting<Object?>(_key, null),
  );

  Future<void> _save(MigrationCheckpoint point) async {
    if (plans.closed) {
      throw const FormatException('Cloud space is unavailable.');
    }
    await world.vault.commit(settings: {_key: point.encode()});
  }

  Future<List<Entry>> _localEntries() async => [
    for (final entry in await world.vault.readAll())
      if (!entry.deleted && entry.kind != 'space') entry,
  ];

  bool _eligible(Entry entry) =>
      (entry.kind != couponKind ||
          couponStatus(entry.data, DateTime.now().toUtc()) ==
              CouponStatus.available) &&
      cloudPlanPayload(entry.kind, entry.data) != null;

  /// Reads the local store and sorts every entry into what can be copied,
  /// what is already in the cloud and what stays on this device.
  Future<MigrationPreview> preview() async {
    final kinds = <String, MigrationKindPreview>{};
    final localOnly = <String, int>{};
    var privateCount = 0;
    final entries = await _localEntries()
      ..sort((a, b) => a.id.compareTo(b.id));
    for (final entry in entries) {
      final visible = !entry.isPrivate || entry.owner == world.me;
      if (!visible) continue;
      if (entry.isPrivate) privateCount++;
      if (!cloudPlanKinds.contains(entry.kind)) {
        if (!entry.isPrivate) {
          localOnly[entry.kind] = (localOnly[entry.kind] ?? 0) + 1;
        }
        continue;
      }
      final item = kinds[entry.kind] ??= MigrationKindPreview(entry.kind);
      if (plans.row(entry.id) != null) {
        item.inCloud++;
      } else if (entry.isPrivate) {
        item.private++;
      } else if (entry.releaseAt != null) {
        item.sealed++;
      } else if (entry.owner != world.me) {
        item.partner++;
      } else if (!_eligible(entry)) {
        item.unsupported++;
      } else {
        item.ready.add(entry);
        item.bytes += utf8.encode(jsonEncode(entry.data)).length;
      }
    }
    return MigrationPreview(
      {for (final kind in cloudPlanKinds) kind: ?kinds[kind]},
      privateCount: privateCount,
      localOnly: localOnly,
    );
  }

  /// Stages every ready entry of the consented [kinds] into the cloud ledger.
  ///
  /// [allowance] is the number of new cloud records the server still accepts
  /// (from [status]); entries beyond it are counted, not staged. The
  /// checkpoint is saved after every [checkpointEvery] entries and at the end.
  Future<MigrationCheckpoint> run(
    Set<String> kinds, {
    int? allowance,
    void Function(int done, int total)? onProgress,
    bool Function()? canContinue,
    int checkpointEvery = 20,
  }) async {
    final consent = kinds.where(cloudPlanKinds.contains).toSet();
    if (consent.isEmpty) {
      throw const FormatException('Choose at least one kind to copy.');
    }
    final previous = await checkpoint();
    var point = MigrationCheckpoint(
      kinds: {...?previous?.kinds, ...consent},
      staged: [...?previous?.staged],
      dismissed: previous?.dismissed ?? false,
      result: previous?.result,
    );
    var added = 0;
    final already = point.staged.toSet();
    final ready = [
      for (final item in (await preview()).kinds.values)
        if (consent.contains(item.kind)) ...item.ready,
    ];
    await _save(point);
    var room =
        allowance ??
        cloudRecordLimit - plans.rows.length.clamp(0, cloudRecordLimit);
    var over = 0;
    var done = 0;
    onProgress?.call(0, ready.length);
    for (final entry in ready) {
      if (canContinue?.call() == false || plans.closed) break;
      done++;
      if (already.contains(entry.id) || plans.row(entry.id) != null) {
        continue;
      }
      if (room <= 0) {
        over++;
        continue;
      }
      try {
        await plans.stage(entry, entry.data, deleted: false);
      } on FormatException {
        // The ledger refused this entry (for example a full queue). It stays
        // local and is reported as not staged.
        continue;
      }
      room--;
      added++;
      point = point.copyWith(staged: [...point.staged, entry.id]);
      already.add(entry.id);
      if (point.staged.length % checkpointEvery == 0) await _save(point);
      onProgress?.call(done, ready.length);
    }
    final complete = done == ready.length;
    point = point.copyWith(
      stagedAll: complete,
      overAllowance: over,
      // Nothing new to sync keeps an already verified migration finished.
      finished:
          complete && added == 0 && over == 0 && previous?.finished == true,
    );
    await _save(point);
    onProgress?.call(done, ready.length);
    return point;
  }

  /// Compares what was staged with the ledger, the server and the local store.
  Future<MigrationResult> reconcile() async {
    final point = await checkpoint();
    if (point == null) {
      throw const FormatException('Nothing has been copied yet.');
    }
    final local = {for (final entry in await _localEntries()) entry.id};
    var synced = 0, pending = 0, failed = 0, kept = 0;
    final confirmedIds = <String>[];
    for (final id in point.staged) {
      if (local.contains(id)) kept++;
      final row = plans.row(id);
      if (row == null || row.failed || row.conflict != null) {
        failed++;
      } else if (row.queue.isNotEmpty) {
        pending++;
      } else if (!row.entry.deleted) {
        synced++;
        confirmedIds.add(id);
      } else {
        failed++;
      }
    }
    int? confirmed;
    final check = status;
    if (check != null) {
      try {
        var total = 0;
        for (var i = 0; i < confirmedIds.length; i += migrationStatusBatch) {
          final batch = confirmedIds.sublist(
            i,
            (i + migrationStatusBatch).clamp(0, confirmedIds.length),
          );
          final answer = await check(batch);
          final value = answer['confirmed'];
          if (value is! int) throw const FormatException('Invalid status.');
          total += value;
        }
        confirmed = total;
      } on FormatException {
        confirmed = null;
      }
    }
    final result = MigrationResult(
      selected: point.staged.length + point.overAllowance,
      staged: point.staged.length,
      synced: synced,
      pending: pending,
      failed: failed,
      overAllowance: point.overAllowance,
      localKept: kept,
      confirmed: confirmed,
    );
    await _save(
      point.copyWith(
        result: result,
        finished: point.stagedAll && result.complete,
      ),
    );
    return result;
  }

  Future<void> dismiss() async {
    final point =
        await checkpoint() ?? const MigrationCheckpoint(kinds: {}, staged: []);
    await _save(point.copyWith(dismissed: true));
  }

  /// Whether to suggest the wizard after pairing on this device.
  Future<MigrationOffer> offer() async {
    final point = await checkpoint();
    if (point != null && (point.dismissed || point.finished)) {
      return MigrationOffer.none;
    }
    if (point != null && !point.finished) return MigrationOffer.migrate;
    final local = await preview();
    if (local.ready > 0) return MigrationOffer.migrate;
    final cloud = restoreSummary(world, plans);
    return cloud.cloudCount > 0 && local.inCloud == 0
        ? MigrationOffer.restore
        : MigrationOffer.none;
  }
}

/// Counts what the cloud ledger restored on this device and what only exists
/// in this device's local store.
RestoreSummary restoreSummary(
  World world,
  CloudPlans plans, {
  Iterable<Entry> local = const [],
}) {
  final cloud = <String, int>{};
  var pending = 0, review = 0;
  for (final row in plans.rows) {
    if (!e2eeSyncEnabled && e2eeKinds.contains(row.entry.kind)) continue;
    if (row.failed || row.conflict != null) {
      review++;
    } else if (row.queue.isNotEmpty) {
      pending++;
    } else if (!row.entry.deleted) {
      cloud[row.entry.kind] = (cloud[row.entry.kind] ?? 0) + 1;
    }
  }
  final localOnly = <String, int>{};
  var privateCount = 0;
  for (final entry in local) {
    if (entry.deleted || entry.kind == 'space' || plans.row(entry.id) != null) {
      continue;
    }
    if (entry.isPrivate) {
      if (entry.owner == world.me) privateCount++;
      continue;
    }
    localOnly[entry.kind] = (localOnly[entry.kind] ?? 0) + 1;
  }
  return RestoreSummary(
    cloudByKind: cloud,
    pending: pending,
    needsReview: review,
    syncing: plans.syncing || plans.hasMore,
    localOnly: localOnly,
    privateCount: privateCount,
  );
}
