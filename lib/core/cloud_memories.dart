import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show ChangeNotifier;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'calendar.dart' show parseCalendarDay;
import 'cloud_account.dart';
import 'cloud_media.dart';
import 'cloud_plans.dart';
import 'domain.dart';
import 'storage.dart';

/// Shared Memories in the couple cloud (V3 §12.2). Memories and albums are
/// ordinary shared records: TLS plus server access control, not end-to-end
/// encryption. Private memories are never staged or uploaded.
const memoryKind = 'memory';
const albumKind = 'album';
const cloudMemoryKinds = {memoryKind, albumKind};

const memoryCommentLimit = 500;
const memoryCommentsPerMemory = 200;

/// The fixed reaction set accepted by the server, in display order.
const memoryReactions = ['heart', 'hug', 'laugh', 'wow', 'tears', 'sparkle'];

final _uuidPattern = RegExp(r'^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$');
final _commentForbidden = RegExp(
  r'[\u0001-\u0009\u000b-\u001f\u007f-\u009f\u200e\u200f\u202a-\u202e\u2066-\u2069]',
);

bool _uuidList(Object? value, int maximum) =>
    value is List &&
    value.length <= maximum &&
    value.every((item) => item is String && _uuidPattern.hasMatch(item)) &&
    value.toSet().length == value.length;

const _memoryTextLimits = {
  'title': 170,
  'body': 12000,
  'location': 300,
  'tags': 500,
  'category': 60,
  'customCategory': 60,
};

/// The cloud payload of a shared memory, or null when it cannot be shared
/// as-is. Local-only fields (private links, seal state) are dropped. Local
/// attachments must be uploaded first ([CloudMemories.publish]); a payload
/// that still carries local file names is refused so they never leak.
Json? cloudMemoryPayload(Json data) {
  final media = data['media'];
  if (media is List && media.isNotEmpty) return null;
  final output = <String, dynamic>{};
  for (final field in _memoryTextLimits.entries) {
    final value = data[field.key];
    if (value == null) continue;
    if (value is! String || value.length > field.value) return null;
    if (value.isEmpty && field.key != 'title') continue;
    output[field.key] = value;
  }
  final title = output['title'];
  final date = data['date'];
  if (title is! String ||
      title.trim().isEmpty ||
      date is! String ||
      parseCalendarDay(date) == null) {
    return null;
  }
  output['date'] = date;
  final assets = data['assets'];
  if (assets != null) {
    if (!_uuidList(assets, cloudMediaMaxPerMemory)) return null;
    if ((assets as List).isNotEmpty) {
      output['assets'] = List<String>.from(assets);
    }
  }
  final session = data['boothSession'], print = data['boothPrint'];
  if ((session == null) != (print == null)) return null;
  if (session != null) {
    if (session is! String ||
        print is! String ||
        !_uuidPattern.hasMatch(session) ||
        !_uuidPattern.hasMatch(print)) {
      return null;
    }
    output['boothSession'] = session;
    output['boothPrint'] = print;
  }
  return utf8.encode(jsonEncode(output)).length <= 30000 ? output : null;
}

/// The cloud payload of a shared album. Members must be memory ids; the
/// album shows only the members that are shared memories.
Json? cloudAlbumPayload(Json data) {
  final title = data['title'];
  final body = data['body'];
  final members = data['members'];
  final cover = data['coverMemory'];
  if (title is! String ||
      title.trim().isEmpty ||
      title.length > 170 ||
      (body != null && (body is! String || body.length > 2000)) ||
      (members != null && !_uuidList(members, 500)) ||
      (cover != null && (cover is! String || !_uuidPattern.hasMatch(cover)))) {
    return null;
  }
  return {
    'title': title,
    if (body is String && body.isNotEmpty) 'body': body,
    if (members is List && members.isNotEmpty)
      'members': List<String>.from(members),
    'coverMemory': ?cover,
  };
}

/// Client check matching the server: 1 to 500 characters, trimmed, no
/// control or bidirectional override characters (line breaks are allowed).
String? cleanMemoryComment(String text) {
  final value = text.trim();
  if (value.isEmpty ||
      value.runes.length > memoryCommentLimit ||
      value.length > memoryCommentLimit * 2 ||
      _commentForbidden.hasMatch(value)) {
    return null;
  }
  return value;
}

class MemoryComment {
  MemoryComment(Json json)
    : id = json['id'] as String,
      body = json['body'] as String,
      mine = json['mine'] == true,
      created = DateTime.parse(json['created_at'] as String),
      edited = DateTime.tryParse(json['edited_at'] as String? ?? '');

  final String id, body;
  final bool mine;
  final DateTime created;
  final DateTime? edited;
}

class MemoryFeedback {
  MemoryFeedback(Json json)
    : comments = [
        for (final item in json['comments'] as List? ?? const [])
          MemoryComment(Json.from(item as Map)),
      ],
      mine = _reaction(json, mine: true),
      partner = _reaction(json, mine: false);

  static String? _reaction(Json json, {required bool mine}) {
    for (final item in json['reactions'] as List? ?? const []) {
      final row = Json.from(item as Map);
      if ((row['mine'] == true) == mine) return row['reaction'] as String?;
    }
    return null;
  }

  final List<MemoryComment> comments;
  final String? mine, partner;
}

/// A memory waiting for its attachments before it is staged as a shared
/// record. Persisted, so a publish survives restarts.
class PendingPublish {
  const PendingPublish({
    required this.memory,
    required this.owner,
    required this.data,
    required this.jobs,
    this.problem,
  });

  factory PendingPublish.decode(Json json) => PendingPublish(
    memory: json['memory'] as String,
    owner: json['owner'] as String,
    data: Json.from(json['data'] as Map),
    jobs: List<String>.from(json['jobs'] as List),
    problem: json['problem'] as String?,
  );

  final String memory, owner;
  final Json data;
  final List<String> jobs;
  final String? problem;

  Json encode() => {
    'memory': memory,
    'owner': owner,
    'data': data,
    'jobs': jobs,
    'problem': problem,
  };
}

typedef MemoryRpc = Future<dynamic> Function(String name, Json params);
typedef MemoryStage = Future<void> Function(Entry entry, Json payload);

/// Publishing, comments and reactions for shared memories.
class CloudMemories extends ChangeNotifier {
  CloudMemories({
    required this.vault,
    required this.media,
    required this.rpc,
    required this.stage,
    required this.isShared,
  });

  final Vault vault;
  final CloudMedia media;
  final MemoryRpc rpc;

  /// Stages a shared record in the couple's plan ledger.
  final MemoryStage stage;

  /// Whether a record id is already in the couple's shared ledger.
  final bool Function(String id) isShared;
  final _feedback = <String, MemoryFeedback>{};
  final _pending = <String, PendingPublish>{};
  String? _account, _room;
  int _generation = 0;
  bool _closed = false;
  Future<void>? _load, _driving;
  Future<void> _edits = Future.value();
  int changes = 0;

  bool get available => _room != null && !_closed;
  String get _prefix => 'v3-memories/$_account/$_room/';
  PendingPublish? pending(String memory) => _pending[memory];
  MemoryFeedback? cached(String memory) => _feedback[memory];
  bool _current(int generation) => !_closed && generation == _generation;

  void _changed() {
    if (_closed) return;
    changes++;
    notifyListeners();
  }

  Future<T> _serial<T>(Future<T> Function() action) {
    final next = _edits.then((_) => action());
    _edits = next.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return next;
  }

  void scope(String? account, String? room) {
    if (_account == account && _room == room) return;
    _account = account;
    _room = room;
    _generation++;
    _feedback.clear();
    _pending.clear();
    _load = _driving = null;
    _changed();
  }

  /// Content-free Realtime hint: comments or reactions changed somewhere.
  void hint() {
    _feedback.clear();
    _changed();
  }

  Future<void> restore() => _load ??= _read(_generation);

  Future<void> _read(int generation) async {
    if (!available) return;
    final stored = await vault.settingsWithPrefix('${_prefix}publish/');
    if (!_current(generation)) return;
    for (final item in stored.values) {
      final value = PendingPublish.decode(Json.from(item as Map));
      _pending[value.memory] = value;
    }
    _changed();
  }

  Future<Object?> _call(String name, Json params) async {
    final room = _room;
    if (room == null) {
      throw const FormatException('Cloud space is unavailable.');
    }
    final generation = _generation;
    final result = await rpc(name, {...params, 'room': room});
    if (!_current(generation)) {
      throw const FormatException('Cloud space is unavailable.');
    }
    return result;
  }

  Future<MemoryFeedback> feedback(String memory, {bool fresh = false}) async {
    final known = _feedback[memory];
    if (known != null && !fresh) return known;
    final result = MemoryFeedback(
      Json.from(await _call('memory_feedback', {'memory': memory}) as Map),
    );
    _feedback[memory] = result;
    return result;
  }

  Future<void> comment(String memory, String text, {String? operation}) async {
    final body = cleanMemoryComment(text);
    if (body == null) {
      throw const FormatException('Write 1 to 500 characters.');
    }
    final result = Json.from(
      await _call('memory_comment', {
        'memory': memory,
        'operation': operation ?? uuid.v4(),
        'message': body,
      }) as Map,
    );
    switch (result['status']) {
      case 'applied' || 'duplicate':
        break;
      case 'full':
        throw const FormatException('This memory has reached 200 comments.');
      case 'rate':
        throw const FormatException('Slow down a little, then try again.');
      default:
        throw const FormatException('The comment could not be saved.');
    }
    _feedback.remove(memory);
    _changed();
  }

  Future<void> editComment(String memory, String id, String text) async {
    final body = cleanMemoryComment(text);
    if (body == null) {
      throw const FormatException('Write 1 to 500 characters.');
    }
    if (await _call('memory_comment_edit', {'comment': id, 'message': body}) !=
        true) {
      throw const FormatException('Only the author can edit this comment.');
    }
    _feedback.remove(memory);
    _changed();
  }

  Future<void> deleteComment(String memory, String id) async {
    if (await _call('memory_comment_delete', {'comment': id}) != true) {
      throw const FormatException('Only the author can delete this comment.');
    }
    _feedback.remove(memory);
    _changed();
  }

  Future<void> react(String memory, String? reaction) async {
    if (reaction != null && !memoryReactions.contains(reaction)) {
      throw const FormatException('Unknown reaction.');
    }
    await _call('memory_react', {'memory': memory, 'reaction': reaction});
    _feedback.remove(memory);
    _changed();
  }

  /// Uploads the memory's attachments, then stages it as a shared record
  /// with the finalized media references. Private, sealed and partner-owned
  /// memories are refused before anything leaves the device.
  Future<void> publish(Entry memory, {required String me}) async {
    if (!available) throw const FormatException('Cloud space is unavailable.');
    if (memory.kind != memoryKind ||
        memory.isPrivate ||
        memory.releaseAt != null ||
        memory.data['sealed'] == true ||
        memory.deleted) {
      throw const FormatException('This memory stays on this device.');
    }
    if (memory.owner != me) {
      throw const FormatException('Only the author can share this memory.');
    }
    if (isShared(memory.id) || _pending.containsKey(memory.id)) {
      throw const FormatException('This memory is already shared.');
    }
    final names = memory.media;
    if (names.length > cloudMediaMaxPerMemory) {
      throw const FormatException('Share up to 12 attachments per memory.');
    }
    final text = cloudMemoryPayload({...memory.data, 'media': const []});
    if (text == null) {
      throw const FormatException('Check the caption and the date first.');
    }
    final generation = _generation;
    await restore();
    final prepared = <PreparedMedia>[];
    for (final name in names) {
      final file = vault.file(name);
      if (!await file.exists()) {
        throw const FormatException('Attachment unavailable on this device.');
      }
      prepared.add(
        await prepareCloudMedia(
          file.path,
          thumbPath: vault.thumbnail(name).path,
        ),
      );
    }
    final total = prepared.fold<int>(
      0,
      (sum, item) => sum + item.bytes.length + (item.thumb?.length ?? 0),
    );
    final quota = media.quota ?? await media.loadQuota();
    if (quota != null && !quota.fits(total)) {
      throw const FormatException(
        'Your couple cloud storage is full. New uploads are paused.',
      );
    }
    if (!_current(generation)) {
      throw const FormatException('Cloud space is unavailable.');
    }
    final jobs = <String>[];
    try {
      for (final item in prepared) {
        jobs.add(await media.enqueue(item, label: memory.id));
      }
    } catch (_) {
      for (final job in jobs) {
        await media.cancel(job);
      }
      rethrow;
    }
    final value = PendingPublish(
      memory: memory.id,
      owner: memory.owner,
      data: text,
      jobs: jobs,
    );
    await _serial(() async {
      if (!_current(generation)) return;
      await vault.commit(
        settings: {'${_prefix}publish/${memory.id}': value.encode()},
      );
      if (!_current(generation)) return;
      _pending[memory.id] = value;
      _changed();
    });
    await drive();
  }

  /// Shares a finished remote Photobooth print as a shared memory. The record
  /// id is the session id, so the print is saved at most once per couple and
  /// the print itself is not copied.
  Future<void> publishBoothPrint({
    required String session,
    required String print,
    required String title,
    required String date,
    required String me,
  }) async {
    if (!available) throw const FormatException('Cloud space is unavailable.');
    if (isShared(session)) {
      throw const FormatException('This print is already a shared memory.');
    }
    final payload = cloudMemoryPayload({
      'title': title,
      'date': date,
      'category': 'Photobooth',
      'boothSession': session,
      'boothPrint': print,
    });
    if (payload == null) {
      throw const FormatException('This print cannot be shared.');
    }
    await stage(
      Entry(
        id: session,
        kind: memoryKind,
        owner: me,
        data: payload,
        updated: DateTime.now().toUtc(),
        operation: '',
      ),
      payload,
    );
  }

  /// Stages every pending memory whose uploads have all finished.
  Future<void> drive() {
    if (!available) return Future.value();
    final generation = _generation;
    return _driving ??= _drive(generation).whenComplete(() {
      if (_current(generation)) _driving = null;
    });
  }

  Future<void> _drive(int generation) async {
    await restore();
    await media.restore();
    for (final value in _pending.values.toList()) {
      if (!_current(generation)) return;
      final jobs = [for (final id in value.jobs) media.job(id)];
      if (jobs.any((job) => job == null)) {
        await _note(
          value,
          'An upload was cancelled. Share it again.',
          generation,
        );
        continue;
      }
      final blocked = jobs.where((job) => job!.blocked != null).firstOrNull;
      if (blocked != null) {
        await _note(value, blocked.problem, generation);
        continue;
      }
      if (!jobs.every((job) => job!.done)) continue;
      final data = {
        ...value.data,
        'assets': [for (final job in jobs) job!.asset!],
      }..removeWhere((key, item) => item is List && item.isEmpty);
      final payload = cloudMemoryPayload(data);
      if (payload == null) {
        await _note(value, 'This memory cannot be shared.', generation);
        continue;
      }
      if (!isShared(value.memory)) {
        await stage(
          Entry(
            id: value.memory,
            kind: memoryKind,
            owner: value.owner,
            data: payload,
            updated: DateTime.now().toUtc(),
            operation: '',
          ),
          payload,
        );
      }
      await _finish(value, generation);
    }
  }

  Future<void> _note(PendingPublish value, String? problem, int generation) =>
      _serial(() async {
        if (!_current(generation) || value.problem == problem) return;
        final next = PendingPublish(
          memory: value.memory,
          owner: value.owner,
          data: value.data,
          jobs: value.jobs,
          problem: problem,
        );
        await vault.commit(
          settings: {'${_prefix}publish/${value.memory}': next.encode()},
        );
        if (!_current(generation)) return;
        _pending[value.memory] = next;
        _changed();
      });

  Future<void> _finish(PendingPublish value, int generation) async {
    await _serial(() async {
      if (!_current(generation)) return;
      await vault.commit(deleteSettings: ['${_prefix}publish/${value.memory}']);
      if (!_current(generation)) return;
      _pending.remove(value.memory);
      _changed();
    });
    for (final job in value.jobs) {
      await media.forget(job);
    }
  }

  /// Gives up a pending publish and cancels its unfinished uploads. Already
  /// finalized media is released by the server's orphan cleanup.
  Future<void> abandon(String memory) async {
    final value = _pending[memory];
    if (value == null) return;
    final generation = _generation;
    for (final job in value.jobs) {
      await media.cancel(job);
      await media.forget(job);
    }
    await _serial(() async {
      if (!_current(generation)) return;
      await vault.commit(deleteSettings: ['${_prefix}publish/$memory']);
      if (!_current(generation)) return;
      _pending.remove(memory);
      _changed();
    });
  }

  @override
  void dispose() {
    _closed = true;
    scope(null, null);
    super.dispose();
  }
}

/// Attaches shared media and memories to a [CloudAccount] without changing
/// it: the scope follows the account's paired ledger and work is scheduled
/// on a local timer. CloudAccount can later own these objects directly.
class CloudMemoryHub {
  CloudMemoryHub._(this.account, this.media, this.memories) {
    account.addListener(_follow);
    media.addListener(_mediaChanged);
    _follow();
  }

  static final _hubs = Expando<CloudMemoryHub>('miyori-memory-hub');
  static Directory? _support, _temporary;

  /// Resolves app-private directories once; call before [of] in the app.
  static Future<void> prepare() async {
    _support ??= await getApplicationSupportDirectory();
    _temporary ??= await getTemporaryDirectory();
  }

  /// The hub for [account], or null before [prepare] finished.
  static CloudMemoryHub? of(CloudAccount account) {
    final known = _hubs[account];
    if (known != null) return known;
    final support = _support, temporary = _temporary;
    if (support == null || temporary == null) return null;
    final client = Supabase.instance.client;
    late final CloudMemoryHub hub;
    final media = CloudMedia(
      vault: account.world.vault,
      transport: SupabaseMediaTransport(client),
      staging: Directory(p.join(support.path, 'v3-media-outbox')),
      cache: Directory(p.join(temporary.path, 'v3-media-cache')),
      wake: (delay) => hub.wake(delay),
    );
    final memories = CloudMemories(
      vault: account.world.vault,
      media: media,
      rpc: (name, params) => client
          .rpc('miyori_v3_$name', params: params)
          .timeout(const Duration(seconds: 15)),
      stage: (entry, payload) => hub._stage(entry, payload),
      isShared: (id) => account.plans?.row(id) != null,
    );
    hub = CloudMemoryHub._(account, media, memories);
    return _hubs[account] = hub;
  }

  final CloudAccount account;
  final CloudMedia media;
  final CloudMemories memories;
  Timer? _timer;
  CloudPlans? _ledger;

  Future<void> _stage(Entry entry, Json payload) async {
    final ledger = account.plans;
    if (ledger == null || ledger.closed) {
      throw const FormatException('Cloud space is unavailable.');
    }
    await ledger.stage(entry, payload, deleted: false);
    unawaited(account.refresh());
  }

  void _follow() {
    final ledger = account.plans;
    final scope = ledger == null || ledger.closed ? null : ledger;
    media.scope(scope?.account, scope?.couple);
    memories.scope(scope?.account, scope?.couple);
    if (scope != null && !identical(scope, _ledger)) {
      _ledger = scope;
      wake(Duration.zero);
      unawaited(media.loadQuota().catchError((Object _) => null));
    } else if (scope == null) {
      _ledger = null;
      _timer?.cancel();
    }
  }

  void _mediaChanged() {
    if (memories.available) unawaited(memories.drive().catchError((_) {}));
  }

  /// Content-free Realtime hints ('media', 'memories').
  void hint() {
    media.hint();
    memories.hint();
    wake(Duration.zero);
  }

  void wake(Duration delay) {
    _timer?.cancel();
    _timer = Timer(delay, () {
      if (!media.available) return;
      unawaited(
        media.refresh().then((_) => memories.drive()).catchError((Object _) {}),
      );
    });
  }
}
