import 'dart:async';
import 'dart:convert';

import 'calendar.dart';
import 'coupons.dart';
import 'domain.dart';
import 'expenses.dart';
import 'firsts.dart';
import 'partner_care.dart';
import 'passport.dart';
import 'playlist.dart';
import 'shared_notes.dart';
import 'storage.dart';
import 'virtual_gifts.dart';
import 'wishlist.dart';
import 'date_ideas.dart';
import 'cloud_avatar.dart';
import 'cloud_sky.dart';
import 'cloud_memories.dart';

const cloudPlanKinds = {
  'event',
  'goal',
  'milestone',
  'wishlist',
  'notes',
  'playlist',
  'expense',
  firstMomentKind,
  couponKind,
  partnerCareKind,
  passportKind,
  virtualGiftKind,
  dateIdeaKind,
  dateJarKind,
  avatarKind,
  galaxyCloudKind,
  skyMomentKind,
  skyStarKind,
  memoryKind,
  albumKind,
};

const _common = {'title', 'body', 'date', 'category', 'location', 'reminder'};
const _extra = {
  'event': {
    'notes',
    'time',
    'timeMode',
    'timezone',
    'endDate',
    'endTime',
    'endDays',
    'repeat',
    'color',
    'participants',
    'reminderTime',
    'exceptions',
  },
  'goal': {
    'budget',
    'customCategory',
    'priority',
    'checklist',
    'checked',
    'done',
    'status',
    'completed',
    'completionNote',
    'statusBy',
  },
  'milestone': {'celebrated'},
};

Json? cloudPlanPayload(String kind, Json data) {
  if (kind == avatarKind) return avatarCloudPayload(data);
  if (kind == memoryKind) return cloudMemoryPayload(data);
  if (kind == albumKind) return cloudAlbumPayload(data);
  if (skyCloudPayload(kind, data) case final sky?) return sky;
  if (kind == galaxyCloudKind || kind == skyMomentKind || kind == skyStarKind) {
    return null;
  }
  if (kind == dateIdeaKind) return validDateIdea(data) ? data : null;
  if (kind == dateJarKind) return validDateJarPick(data) ? data : null;
  if (kind == virtualGiftKind) return validVirtualGift(data) ? data : null;
  if (kind == partnerCareKind) {
    return validPartnerCare(data, cloud: true) ? data : null;
  }
  if (kind == passportKind) return passportCloudPayload(data);
  if (kind == couponKind) return validCoupon(data, cloud: true) ? data : null;
  if (kind == firstMomentKind) return firstMomentCloudPayload(data);
  if (kind == 'expense') return validExpense(data) ? data : null;
  if (kind == 'playlist') return validPlaylist(data) ? data : null;
  if (kind == 'counter') {
    final date = parseCalendarDay(data['date']);
    return date != null &&
            date.year >= 1900 &&
            data.length == 2 &&
            data['title'] == 'Relationship start date'
        ? data
        : null;
  }
  final allowed = _extra[kind];
  final title = data['title'];
  if (title is! String || title.trim().isEmpty || title.length > 170) {
    return null;
  }
  if (kind == 'wishlist') {
    final output = {...data};
    if (output['media'] is List && (output['media'] as List).isEmpty) {
      output.remove('media');
    }
    for (final field in output.entries) {
      final value = field.value;
      if (value is! String ||
          !(switch (field.key) {
            'title' => true,
            'body' => value.length <= 12000,
            'budget' => value.length <= 120,
            'link' => value.isEmpty || wishLink(value) != null,
            'priority' => wishPriorities.contains(value),
            'status' => wishStatuses.contains(value),
            _ => false,
          })) {
        return null;
      }
    }
    return utf8.encode(jsonEncode(output)).length <= 30000 ? output : null;
  }
  if (kind == 'notes') {
    final body = data['body'];
    final archived = data['archived'];
    final tasks = data['tasks'];
    if (data.keys.any(
          (key) => !const {'title', 'body', 'archived', 'tasks'}.contains(key),
        ) ||
        (data.containsKey('body') &&
            (body is! String || body.length > 12000)) ||
        (data.containsKey('archived') && archived is! bool) ||
        (data.containsKey('tasks') && parseNoteTasks(tasks) == null) ||
        utf8.encode(jsonEncode(data)).length > 30000) {
      return null;
    }
    return data;
  }
  if (allowed == null) return null;
  final output = <String, dynamic>{};
  for (final field in data.entries) {
    if (field.key == 'media' &&
        (field.value == null ||
            field.value is List && (field.value as List).isEmpty)) {
      continue;
    }
    if (!_common.contains(field.key) && !allowed.contains(field.key)) {
      return null;
    }
    final value = field.value;
    if (value == null) continue;
    if (!_planField(field.key, value)) return null;
    output[field.key] = value;
  }
  final date = output['date'];
  if (!(kind == 'goal' && (date == null || date == '')) &&
      parseCalendarDay(date) == null) {
    return null;
  }
  if (utf8.encode(jsonEncode(output)).length > 30000) return null;
  return output;
}

bool _planField(String key, Object value) => switch (key) {
  'done' || 'celebrated' || 'cancelled' => value is bool,
  'date' || 'endDate' || 'reminder' || 'completed' =>
    value is String && (value.isEmpty || parseCalendarDay(value) != null),
  'endDays' =>
    (value is int || value is String) &&
        RegExp(r'^\d{1,6}$').hasMatch('$value') &&
        (int.tryParse('$value') ?? -1) <= 109865,
  'checked' =>
    value is List &&
        value.length <= 200 &&
        value.every((item) => item is int || item is String),
  'exceptions' =>
    value is Map &&
        value.length <= 120 &&
        value.entries.every(
          (slot) =>
              parseCalendarDay(slot.key) != null &&
              slot.value is Map &&
              (slot.value as Map).entries.every(
                (field) =>
                    field.key is String &&
                    (field.key == 'cancelled' ||
                        occurrenceFields.contains(field.key)) &&
                    field.value != null &&
                    _planField(field.key as String, field.value as Object),
              ),
        ),
  _ => value is String && value.length <= 12000,
};

class CloudPlanAction {
  const CloudPlanAction({required this.entry, required this.base});
  final Entry entry;
  final int base;

  Json encode() => {'entry': entry.toJson(), 'base': base};
  factory CloudPlanAction.decode(Json data) => CloudPlanAction(
    entry: Entry.fromJson(Json.from(data['entry'] as Map)),
    base: data['base'] as int,
  );
}

class CloudPlanRow {
  const CloudPlanRow({
    required this.entry,
    this.queue = const [],
    this.conflict,
    this.failed = false,
  });
  final Entry entry;
  final List<CloudPlanAction> queue;
  final Entry? conflict;
  final bool failed;

  Json encode() => {
    'entry': entry.toJson(),
    'queue': queue.map((op) => op.encode()).toList(),
    if (conflict != null) 'conflict': conflict!.toJson(),
    'failed': failed,
  };

  factory CloudPlanRow.decode(Json value) => CloudPlanRow(
    entry: Entry.fromJson(Json.from(value['entry'] as Map)),
    queue: [
      for (final item in value['queue'] as List? ?? [])
        CloudPlanAction.decode(Json.from(item as Map)),
    ],
    conflict: value['conflict'] is Map
        ? Entry.fromJson(Json.from(value['conflict'] as Map))
        : null,
    failed: value['failed'] == true,
  );
}

typedef PlanPush = Future<Json> Function(CloudPlanAction operation);
typedef PlanPull = Future<Json> Function(int cursor);

class CloudPlans {
  CloudPlans({
    required this.vault,
    required this.account,
    required this.couple,
    required this.localOwner,
    required this.onChanged,
  });
  final Vault vault;
  final String account, couple, localOwner;
  final void Function() onChanged;
  final _rows = <String, CloudPlanRow>{};
  int _cursor = 0;
  bool hasMore = false;
  Future<void> _tail = Future.value();
  Future<void>? _syncing;
  bool _closed = false;

  Future<void> get idle => _tail;
  bool get closed => _closed;
  String get _prefix => 'v3-cloud/$account/$couple/';
  Iterable<CloudPlanRow> get rows => _rows.values;
  Map<String, Entry> get entries => {
    for (final row in rows) row.entry.id: row.entry,
  };
  CloudPlanRow? row(String id) => _rows[id];
  bool get pending => rows.any(
    (row) => row.queue.isNotEmpty && row.conflict == null && !row.failed,
  );
  bool get syncing => _syncing != null;
  int get pendingCount => rows.where((row) => row.queue.isNotEmpty).length;

  Future<T> _serial<T>(Future<T> Function() action) {
    final next = _tail.then((_) => action());
    _tail = next.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return next;
  }

  Future<void> load() => _serial(() async {
    final values = await vault.settingsWithPrefix(_prefix);
    if (_closed) return;
    _cursor = values['${_prefix}cursor'] as int? ?? 0;
    for (final item in values.entries.where(
      (item) => item.key.startsWith('${_prefix}row/'),
    )) {
      final row = CloudPlanRow.decode(Json.from(item.value as Map));
      _rows[row.entry.id] = row;
    }
  });

  /// The ledger is kept encrypted under the account and couple partition. Closing
  /// it immediately hides those entries even if a request is still completing.
  void close() {
    _closed = true;
    _rows.clear();
  }

  Future<void> _commit(Map<String, CloudPlanRow> changed, {int? cursor}) async {
    if (_closed) return;
    await vault.commit(
      settings: {
        for (final row in changed.entries)
          '${_prefix}row/${row.key}': row.value.encode(),
        '${_prefix}cursor': ?cursor,
      },
    );
    if (_closed) return;
    _rows.addAll(changed);
    if (cursor != null) _cursor = cursor;
    onChanged();
  }

  Future<Entry> stage(
    Entry entry,
    Json data, {
    required bool deleted,
    String? expectedOperation,
  }) => _serial(() async {
    if (_closed) throw const FormatException('Cloud space is unavailable.');
    final current = _rows[entry.id];
    if (expectedOperation != null &&
        (current?.entry.operation ?? entry.operation) != expectedOperation) {
      throw const FormatException(
        'This entry changed. Reopen it to edit the latest version.',
      );
    }
    if (current?.conflict != null ||
        current?.failed == true ||
        current?.entry.deleted == true) {
      throw const FormatException(
        'Review the entry in Cloud space before editing it.',
      );
    }
    if (entry.isPrivate || entry.releaseAt != null) {
      throw const FormatException('This entry stays on this device.');
    }
    final payload = cloudPlanPayload(entry.kind, data);
    if (payload == null) {
      throw const FormatException(
        'Only text plans without linked records can be shared in Cloud space.',
      );
    }
    final queue = current?.queue ?? const <CloudPlanAction>[];
    if (queue.length >= 40) {
      throw const FormatException(
        'Sync this entry before making more changes.',
      );
    }
    final base = current?.entry.revision ?? 0;
    final next = Entry(
      id: entry.id,
      kind: entry.kind,
      owner: entry.owner,
      data: payload,
      updated: DateTime.now().toUtc(),
      operation: uuid.v4(),
      revision: base + 1,
      deleted: deleted,
      dirty: true,
    );
    await _commit({
      entry.id: CloudPlanRow(
        entry: next,
        queue: [
          ...queue,
          CloudPlanAction(entry: next, base: base),
        ],
      ),
    });
    return next;
  });

  Entry _decode(Object? value) {
    final encoded = Json.from(value as Map);
    final accountId = encoded['account_id'] as String;
    return Entry(
      id: encoded['id'] as String,
      kind: encoded['kind'] as String,
      owner: accountId == account ? localOwner : accountId,
      data: Json.from(encoded['payload'] as Map),
      updated: DateTime.parse(encoded['updated_at'] as String),
      operation: encoded['operation_id'] as String,
      revision: encoded['revision'] as int,
      deleted: encoded['deleted'] == true,
      dirty: false,
    );
  }

  Future<void> sync({required PlanPush push, required PlanPull pull}) =>
      _syncing ??= _sync(push, pull).whenComplete(() {
        _syncing = null;
        if (!_closed) onChanged();
      });

  Future<void> _sync(PlanPush push, PlanPull pull) async {
    for (var sent = 0; sent < 50 && !_closed; sent++) {
      final row = rows
          .where((r) => r.queue.isNotEmpty && r.conflict == null && !r.failed)
          .firstOrNull;
      if (row == null) break;
      final action = row.queue.first;
      final result = await push(action);
      await _serial(() async {
        final current = _rows[action.entry.id];
        if (_closed ||
            current?.queue.firstOrNull?.entry.operation !=
                action.entry.operation) {
          return;
        }
        final active = current!;
        if (result['status'] == 'conflict' || result['status'] == 'rejected') {
          final received = result['record'];
          await _commit({
            action.entry.id: CloudPlanRow(
              entry: active.entry,
              queue: active.queue,
              conflict: received is Map ? _decode(received) : null,
              failed: true,
            ),
          });
          return;
        }
        if (result['status'] != 'applied' && result['status'] != 'duplicate' ||
            result['revision'] != action.base + 1) {
          throw const FormatException(
            'Cloud space returned an unknown result.',
          );
        }
        final remaining = active.queue.skip(1).toList();
        final record = result['record'];
        final accepted = record is Map
            ? _decode(record)
            : action.entry.acknowledged(result['revision'] as int);
        await _commit({
          action.entry.id: CloudPlanRow(
            entry: remaining.isEmpty ? accepted : active.entry,
            queue: remaining,
          ),
        });
      });
    }
    for (var page = 0; page < 20 && !_closed; page++) {
      final requested = _cursor;
      final result = await pull(requested);
      if (_closed) return;
      final next = result['cursor'];
      if (next is! int ||
          next < requested ||
          (next == requested && result['hasMore'] == true)) {
        throw const FormatException('Cloud space returned an invalid cursor.');
      }
      await _serial(() async {
        if (_closed || _cursor != requested) return;
        final changed = <String, CloudPlanRow>{};
        for (final item in result['records'] as List) {
          final cloud = _decode(item);
          final current = _rows[cloud.id];
          final waiting = current?.queue.firstOrNull;
          if (waiting != null) {
            if (cloud.revision > waiting.base &&
                !current!.queue.any(
                  (op) => op.entry.operation == cloud.operation,
                )) {
              changed[cloud.id] = CloudPlanRow(
                entry: current.entry,
                queue: current.queue,
                conflict: cloud,
                failed: true,
              );
            }
          } else if (current == null ||
              cloud.revision > current.entry.revision) {
            changed[cloud.id] = CloudPlanRow(entry: cloud);
          }
        }
        if (next != _cursor || changed.isNotEmpty) {
          await _commit(changed, cursor: next);
        }
      });
      hasMore = result['hasMore'] == true;
      if (!hasMore) break;
    }
  }

  Future<void> useServer(String id) => _serial(() async {
    final conflict = _rows[id]?.conflict;
    if (conflict != null) await _commit({id: CloudPlanRow(entry: conflict)});
  });

  Future<void> discardRejected(String id) => _serial(() async {
    final row = _rows[id];
    if (_closed || row == null || !row.failed || row.conflict != null) return;
    await vault.commit(
      deleteSettings: ['${_prefix}row/$id'],
      settings: {'${_prefix}cursor': 0},
    );
    if (_closed) return;
    _rows.remove(id);
    _cursor = 0;
    onChanged();
  });

  Future<void> keepLocal(String id) => _serial(() async {
    final row = _rows[id];
    final conflict = row?.conflict;
    if (_closed || row == null || conflict == null || conflict.deleted) return;
    final entry = row.entry;
    final next = Entry(
      id: id,
      kind: entry.kind,
      owner: entry.owner,
      data: entry.data,
      updated: DateTime.now().toUtc(),
      operation: uuid.v4(),
      revision: conflict.revision + 1,
      deleted: entry.deleted,
      dirty: true,
    );
    await _commit({
      id: CloudPlanRow(
        entry: next,
        queue: [CloudPlanAction(entry: next, base: conflict.revision)],
      ),
    });
  });
}
