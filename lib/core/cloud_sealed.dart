import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import 'domain.dart';
import 'e2ee.dart';
import 'model.dart';

/// End-to-end encrypted sync of Journal entries, Love Letters, Time
/// Capsules and capsule contributions (migration 0028).
///
/// Plaintext and private keys never leave the device. The ledger below (an
/// outbox, a decrypted mirror and a pull cursor) lives in the vault's
/// encrypted settings, partitioned by account and couple. Private keys live
/// in platform secure storage.
typedef SealedRequest = Future<dynamic> Function(String name, Json params);
typedef SealedUpload = Future<void> Function(String path, File file);
typedef SealedDownload = Future<Uint8List> Function(String path);

enum SealedState {
  /// Not signed in, not paired, or not loaded yet.
  unavailable,

  /// Encrypted sync is off on this device.
  setup,

  /// This device waits for approval from another device of the account or
  /// for the recovery secret.
  awaitingApproval,
  ready,
}

enum SealedSync { none, pending, synced, failed, conflict }

/// Stored in [Entry.data] of a placeholder whose content the server has not
/// released yet, or that this device cannot decrypt.
const sealedPlaceholderKey = 'e2eePlaceholder';

final _uuid = RegExp(r'^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$');
final _mediaName = RegExp(r'^[a-f0-9-]{36}\.[a-z0-9]{1,8}$');

List<int> _bytes(Object? value) =>
    value is String ? base64Decode(value) : const <int>[];

class SealedDevice {
  SealedDevice.read(Json json, this.account)
    : id = json['id'] as String,
      role = json['role'] as String,
      encPublic = _bytes(json['enc_public']),
      certificate = json['certificate'] == null
          ? null
          : _bytes(json['certificate']),
      generation = json['generation'] as int?,
      status = json['status'] as String,
      label = json['label'] as String? ?? '',
      created = DateTime.tryParse(json['created_at'] as String? ?? ''),
      revoked = DateTime.tryParse(json['revoked_at'] as String? ?? '');
  final String id, role, status, label, account;
  final List<int> encPublic;
  final List<int>? certificate;
  final int? generation;
  final DateTime? created, revoked;
  bool get active => status == 'active';
  bool get pending => status == 'pending';
  bool get recovery => role == 'recovery';
}

class SealedPerson {
  SealedPerson.read(Json json)
    : account = json['account'] as String,
      mine = json['mine'] == true,
      signPublic = json['identity'] is Map
          ? _bytes((json['identity'] as Map)['sign_public'])
          : null,
      generation = json['identity'] is Map
          ? (json['identity'] as Map)['generation'] as int?
          : null,
      devices = [
        for (final item in json['devices'] as List? ?? const [])
          SealedDevice.read(Json.from(item as Map), json['account'] as String),
      ];
  final String account;
  final bool mine;
  final List<int>? signPublic;
  final int? generation;
  final List<SealedDevice> devices;
}

class SealedFile {
  const SealedFile(this.name, this.id, this.key, this.size);
  final String name, id, key;
  final int size;
  Json encode() => {'name': name, 'id': id, 'key': key, 'size': size};
  static SealedFile? read(Object? value) {
    if (value is! Map) return null;
    final name = value['name'], id = value['id'], key = value['key'];
    final size = value['size'];
    if (name is! String ||
        !_mediaName.hasMatch(name) ||
        id is! String ||
        !_uuid.hasMatch(id) ||
        key is! String ||
        size is! int ||
        size < 1 ||
        size > e2eeMaxFileBytes) {
      return null;
    }
    try {
      if (base64Decode(key).length != 32) return null;
    } on FormatException {
      return null;
    }
    return SealedFile(name, id, key, size);
  }
}

/// One record in the decrypted mirror.
class SealedRow {
  const SealedRow({
    required this.id,
    required this.kind,
    required this.author,
    required this.revision,
    required this.operation,
    required this.updated,
    this.parent,
    this.releaseAt,
    this.deleted = false,
    this.released = false,
    this.key,
    this.data,
    this.files = const [],
    this.recipients = const [],
    this.problem,
    this.localOperation,
  });
  final String id, kind, author, operation;
  final String? parent, key, problem, localOperation;
  final int revision;
  final DateTime updated;
  final DateTime? releaseAt;
  final bool deleted, released;
  final Json? data;
  final List<SealedFile> files;
  final List<String> recipients;

  Json encode() => {
    'id': id,
    'kind': kind,
    'author': author,
    'revision': revision,
    'operation': operation,
    'updated': updated.toUtc().toIso8601String(),
    'parent': parent,
    'releaseAt': releaseAt?.toUtc().toIso8601String(),
    'deleted': deleted,
    'released': released,
    'key': key,
    'data': data,
    'files': [for (final file in files) file.encode()],
    'recipients': recipients,
    'problem': problem,
    'localOperation': localOperation,
  };

  factory SealedRow.decode(Json json) => SealedRow(
    id: json['id'] as String,
    kind: json['kind'] as String,
    author: json['author'] as String,
    revision: json['revision'] as int,
    operation: json['operation'] as String,
    updated: DateTime.parse(json['updated'] as String),
    parent: json['parent'] as String?,
    releaseAt: DateTime.tryParse(json['releaseAt'] as String? ?? ''),
    deleted: json['deleted'] == true,
    released: json['released'] == true,
    key: json['key'] as String?,
    data: json['data'] is Map ? Json.from(json['data'] as Map) : null,
    files: [
      for (final item in json['files'] as List? ?? const [])
        ?SealedFile.read(item),
    ],
    recipients: List<String>.from(json['recipients'] as List? ?? const []),
    problem: json['problem'] as String?,
    localOperation: json['localOperation'] as String?,
  );

  SealedRow with_({
    List<String>? recipients,
    bool? released,
    String? localOperation,
  }) => SealedRow(
    id: id,
    kind: kind,
    author: author,
    revision: revision,
    operation: operation,
    updated: updated,
    parent: parent,
    releaseAt: releaseAt,
    deleted: deleted,
    released: released ?? this.released,
    key: key,
    data: data,
    files: files,
    recipients: recipients ?? this.recipients,
    problem: problem,
    localOperation: localOperation ?? this.localOperation,
  );
}

/// A local change waiting to be encrypted and uploaded. Its plaintext stays
/// in the encrypted vault until it is sent.
class SealedPending {
  const SealedPending({
    required this.id,
    required this.kind,
    required this.base,
    required this.operation,
    required this.localOperation,
    this.parent,
    this.data = const {},
    this.releaseAt,
    this.removed = false,
    this.attempts = 0,
    this.nextAttempt,
    this.problem,
    this.conflictRevision,
  });
  final String id, kind, operation, localOperation;
  final String? parent, problem;
  final int base, attempts;
  final int? conflictRevision;
  final Json data;
  final DateTime? releaseAt, nextAttempt;
  final bool removed;

  Json encode() => {
    'id': id,
    'kind': kind,
    'base': base,
    'operation': operation,
    'localOperation': localOperation,
    'parent': parent,
    'data': data,
    'releaseAt': releaseAt?.toUtc().toIso8601String(),
    'removed': removed,
    'attempts': attempts,
    'nextAttempt': nextAttempt?.toUtc().toIso8601String(),
    'problem': problem,
    'conflictRevision': conflictRevision,
  };

  factory SealedPending.decode(Json json) => SealedPending(
    id: json['id'] as String,
    kind: json['kind'] as String,
    base: json['base'] as int,
    operation: json['operation'] as String,
    localOperation: json['localOperation'] as String,
    parent: json['parent'] as String?,
    data: Json.from(json['data'] as Map? ?? const {}),
    releaseAt: DateTime.tryParse(json['releaseAt'] as String? ?? ''),
    removed: json['removed'] == true,
    attempts: json['attempts'] as int? ?? 0,
    nextAttempt: DateTime.tryParse(json['nextAttempt'] as String? ?? ''),
    problem: json['problem'] as String?,
    conflictRevision: json['conflictRevision'] as int?,
  );

  SealedPending retry({
    int? attempts,
    DateTime? nextAttempt,
    String? problem,
    int? conflictRevision,
    int? base,
  }) => SealedPending(
    id: id,
    kind: kind,
    base: base ?? this.base,
    operation: base != null ? uuid.v4() : operation,
    localOperation: localOperation,
    parent: parent,
    data: data,
    releaseAt: releaseAt,
    removed: removed,
    attempts: attempts ?? 0,
    nextAttempt: nextAttempt,
    problem: problem,
    conflictRevision: conflictRevision,
  );
}

typedef _Recipient = ({String id, List<int> key});

const e2eeSyncEnabled =
    String.fromEnvironment('MIYORI_E2EE_SYNC', defaultValue: 'off') == 'on';

class CloudSealed extends ChangeNotifier {
  CloudSealed({
    required this.world,
    required this.request,
    required this.upload,
    required this.download,
    required this.wake,
    E2eeKeyStore? keys,
    this.cost = RecoveryCost.standard,
    this.zone,
    this.temporary,
    this.enabled = e2eeSyncEnabled,
    Object? owner,
  }) : keys = keys ?? const SecureKeyStore() {
    if (enabled) {
      if (owner != null) _attached[owner] = this;
      world.addListener(_onWorld);
    }
  }

  static final _attached = Expando<CloudSealed>('CloudSealed');

  /// The instance created for [owner] (the app's CloudAccount), if any.
  static CloudSealed? of(Object? owner) =>
      owner == null ? null : _attached[owner];

  /// Removes this device's private keys for [account], for example after the
  /// account is deleted. Encrypted cloud copies stay unreadable afterwards.
  static Future<void> forget(E2eeKeyStore keys, String account) async {
    await keys.delete(_deviceSlot(account));
    await keys.delete(_identitySlot(account));
  }

  static String _deviceSlot(String account) => 'miyori/e2ee/v1/$account/device';
  static String _identitySlot(String account) =>
      'miyori/e2ee/v1/$account/identity';

  final World world;
  final SealedRequest request;
  final SealedUpload upload;
  final SealedDownload download;
  final void Function(Duration) wake;
  final E2eeKeyStore keys;
  final RecoveryCost cost;
  final Future<String> Function()? zone;
  final Directory? temporary;
  final bool enabled;
  final _random = Random();

  String? _account, _room;
  int _generation = 0;
  bool _closed = false, _again = false, _watching = false;
  Future<void> _tail = Future.value();
  Future<void>? _restore, _sync;
  DeviceKey? _device;
  IdentityKey? _identity;
  final _rows = <String, SealedRow>{};
  final _pending = <String, SealedPending>{};
  final _known = <String, ({String account, List<int> key})>{};
  final _checked = <String>{};
  int _cursor = 0;
  Duration _skew = Duration.zero;
  Json? _pin;

  SealedState state = SealedState.unavailable;
  List<SealedPerson> people = const [];
  bool working = false, partnerKeyChanged = false;
  String? problem;

  String? get account => _account;
  String? get coupleId => _room;
  bool get ready => state == SealedState.ready && !_closed;
  String? get deviceId => _device?.id;
  List<int>? get devicePublic => _device?.public;
  bool get partnerVerified => _pin?['verified'] == true && !partnerKeyChanged;
  Future<void> get idle => _tail;
  Iterable<SealedPending> get pending => _pending.values;
  Iterable<SealedRow> get rows => _rows.values;
  SealedPerson? get me => people.where((p) => p.mine).firstOrNull;
  SealedPerson? get partner => people.where((p) => !p.mine).firstOrNull;
  String get _prefix => 'v3-cloud/$_account/e2ee/$_room/';
  String get _pinKey => 'v3-cloud/$_account/e2ee/pin/${partner?.account}';
  bool _valid(int generation) => !_closed && generation == _generation;
  DateTime get serverNow => DateTime.now().toUtc().add(_skew);

  void _changed() {
    if (!_closed) notifyListeners();
  }

  Future<T> _serial<T>(Future<T> Function() action) {
    final next = _tail.then((_) => action());
    _tail = next.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return next;
  }

  /// Follows CloudAccount: [room] is the couple only while paired.
  void scope(String? account, String? room) {
    if (!enabled) return;
    if (_account == account && _room == room) return;
    _account = account;
    _room = room;
    _generation++;
    _rows.clear();
    _pending.clear();
    _known.clear();
    _checked.clear();
    _cursor = 0;
    _device = _identity = null;
    _pin = null;
    people = const [];
    state = SealedState.unavailable;
    _restore = _sync = null;
    partnerKeyChanged = _again = working = false;
    problem = null;
    _changed();
  }

  Future<void> _load(int generation) async {
    final account = _account;
    if (account == null) return;
    final device = await keys.read(_deviceSlot(account));
    final identity = await keys.read(_identitySlot(account));
    final decodedDevice = device == null
        ? null
        : await DeviceKey.decode(device);
    final decodedIdentity = identity == null
        ? null
        : await IdentityKey.decode(identity);
    final stored = _room == null
        ? const <String, dynamic>{}
        : await world.vault.settingsWithPrefix(_prefix);
    final known = await world.vault.settingsWithPrefix(
      'v3-cloud/$account/e2ee/keys/',
    );
    if (!_valid(generation)) return;
    _device = decodedDevice;
    _identity = decodedIdentity;
    for (final item in stored.entries) {
      final name = item.key.substring(_prefix.length);
      if (name == 'cursor') {
        _cursor = item.value as int;
      } else if (name.startsWith('row/')) {
        final row = SealedRow.decode(Json.from(item.value as Map));
        _rows[row.id] = row;
      } else if (name.startsWith('out/')) {
        final out = SealedPending.decode(Json.from(item.value as Map));
        _pending[out.id] = out;
      }
    }
    for (final item in known.values) {
      final value = Json.from(item as Map);
      _known[value['id'] as String] = (
        account: value['account'] as String,
        key: _bytes(value['key']),
      );
    }
    _watching = true;
    _changed();
  }

  Future<void> _ensureLoaded(int generation) =>
      _restore ??= _load(generation).catchError((Object error) {
        _restore = null;
        throw error;
      });

  // Directory and trust ----------------------------------------------------

  Future<void> _directory(int generation) async {
    final result = Json.from(
      await request('e2ee_directory', {'room': _room}) as Map,
    );
    if (!_valid(generation)) return;
    final now = DateTime.tryParse(result['now'] as String? ?? '');
    if (now != null) _skew = now.toUtc().difference(DateTime.now().toUtc());
    people = [
      for (final item in result['accounts'] as List)
        SealedPerson.read(Json.from(item as Map)),
    ];
    final other = partner;
    if (other?.signPublic != null && _account != null) {
      final stored = await world.vault.setting<Object?>(_pinKey, null);
      if (!_valid(generation)) return;
      if (stored is Map) {
        _pin = Json.from(stored);
        partnerKeyChanged =
            base64Encode(other!.signPublic!) != _pin!['sign'] ||
            other.generation != _pin!['generation'] &&
                base64Encode(other.signPublic!) != _pin!['sign'];
      } else {
        // First sight of the partner's identity: pinned, not yet compared.
        _pin = {
          'sign': base64Encode(other!.signPublic!),
          'generation': other.generation,
          'verified': false,
        };
        await world.vault.commit(settings: {_pinKey: _pin!});
        partnerKeyChanged = false;
      }
    }
    await _verifyDevices(generation);
  }

  Future<bool> _certified(SealedPerson person, SealedDevice device) async {
    final sign = person.mine
        ? _identity?.public
        : partnerKeyChanged
        ? null
        : person.signPublic;
    final generation = person.mine ? _identity?.generation : person.generation;
    final certificate = device.certificate;
    if (sign == null ||
        certificate == null ||
        device.generation != generation ||
        (person.mine &&
            base64Encode(person.signPublic ?? const []) !=
                base64Encode(sign))) {
      return false;
    }
    // The memo covers every signed field, so a substituted key, role or
    // account under a known device id is verified again (and fails).
    final memo = [
      person.account,
      device.id,
      device.role,
      base64Encode(device.encPublic),
      base64Encode(certificate),
      base64Encode(sign),
      generation,
    ].join('|');
    if (_checked.contains(memo)) return true;
    final ok = await E2ee.verifyCertificate(
      signPublic: sign,
      certificate: certificate,
      account: person.account,
      device: device.id,
      role: device.role,
      encPublic: device.encPublic,
      generation: generation!,
    );
    if (ok) _checked.add(memo);
    return ok;
  }

  Future<void> _verifyDevices(int generation) async {
    final remember = <String, Object>{};
    for (final person in people) {
      for (final device in person.devices.where((d) => d.active)) {
        if (!await _certified(person, device)) continue;
        final current = _known[device.id];
        if (current == null ||
            base64Encode(current.key) != base64Encode(device.encPublic)) {
          _known[device.id] = (account: person.account, key: device.encPublic);
          remember['v3-cloud/$_account/e2ee/keys/${device.id}'] = {
            'id': device.id,
            'account': person.account,
            'key': base64Encode(device.encPublic),
          };
        }
      }
    }
    if (remember.isNotEmpty && _valid(generation)) {
      await world.vault.commit(settings: remember);
    }
  }

  /// Devices that receive envelopes now: approved and certified devices of
  /// both partners, including recovery keys. A partner whose identity
  /// changed is left out until the new key is accepted; their envelopes are
  /// added later.
  Future<List<_Recipient>> _recipients() async {
    final result = <_Recipient>[];
    for (final person in people) {
      for (final device in person.devices.where((d) => d.active)) {
        if (await _certified(person, device)) {
          result.add((id: device.id, key: device.encPublic));
        }
      }
    }
    return result;
  }

  Future<void> _decideState(int generation) async {
    final mine = me;
    final device = _device;
    final registered = device == null
        ? null
        : mine?.devices.where((d) => d.id == device.id).firstOrNull;
    if (mine == null ||
        device == null ||
        registered == null ||
        registered.status == 'revoked' ||
        mine.signPublic == null) {
      state = SealedState.setup;
      return;
    }
    final identity = _identity;
    final current =
        identity != null &&
        base64Encode(identity.public) == base64Encode(mine.signPublic!) &&
        identity.generation == mine.generation;
    if (!current || !registered.active) {
      if (await _acceptEnrollment(generation, mine)) {
        await _verifyDevices(generation);
        state = registered.active
            ? SealedState.ready
            : SealedState.awaitingApproval;
        if (state == SealedState.ready) return _decideState(generation);
        return;
      }
      state = SealedState.awaitingApproval;
      return;
    }
    state = await _certified(mine, registered)
        ? SealedState.ready
        : SealedState.awaitingApproval;
  }

  Future<bool> _acceptEnrollment(int generation, SealedPerson mine) async {
    final device = _device!;
    final enrollment = await request('e2ee_enrollment', {'device': device.id});
    if (!_valid(generation) || enrollment is! Map) return false;
    try {
      final sender = enrollment['sender'] as String;
      final senderPublic = _bytes(enrollment['sender_public']);
      final identity = await E2ee.openEnrollment(
        device: device,
        account: _account!,
        senderId: sender,
        senderPublic: senderPublic,
        payload: _bytes(enrollment['payload']),
      );
      final senderCertificate = _bytes(enrollment['sender_certificate']);
      final senderRole = mine.devices
          .where((d) => d.id == sender)
          .firstOrNull
          ?.role;
      if (base64Encode(identity.public) != base64Encode(mine.signPublic!) ||
          identity.generation != mine.generation ||
          senderRole != 'device' ||
          !await E2ee.verifyCertificate(
            signPublic: identity.public,
            certificate: senderCertificate,
            account: _account!,
            device: sender,
            role: 'device',
            encPublic: senderPublic,
            generation: identity.generation,
          )) {
        return false;
      }
      await keys.write(_identitySlot(_account!), identity.encode());
      if (!_valid(generation)) return false;
      _identity = identity;
      await request('e2ee_enrollment_clear', {'device': device.id});
      return true;
    } on E2eeFailure {
      return false;
    } on FormatException {
      return false;
    }
  }

  // Refresh ----------------------------------------------------------------

  Future<void> refresh() {
    if (_closed || _account == null) return Future.value();
    if (_sync != null) {
      _again = true;
      return _sync!;
    }
    final generation = _generation;
    return _sync = _reconcile(generation).whenComplete(() {
      if (!_valid(generation)) return;
      _sync = null;
      if (_again) {
        _again = false;
        wake(Duration.zero);
      }
    });
  }

  Future<void> _reconcile(int generation) async {
    try {
      await _ensureLoaded(generation);
      if (!_valid(generation)) return;
      if (_room == null) {
        state = SealedState.unavailable;
        _changed();
        return;
      }
      await _directory(generation);
      if (!_valid(generation)) return;
      await _decideState(generation);
      _changed();
      if (state != SealedState.ready) return;
      await _sendAll(generation);
      await _pull(generation);
      await _reopen(generation);
      await _topUp(generation);
      await _fetchMedia(generation);
      if (_valid(generation)) problem = null;
    } on E2eeFailure catch (error) {
      if (_valid(generation)) problem = error.message;
    } catch (_) {
      if (_valid(generation)) {
        problem = 'Encrypted sync could not be refreshed.';
      }
    } finally {
      _changed();
    }
  }

  // Outbox -----------------------------------------------------------------

  Future<void> _store(
    int generation, {
    Map<String, SealedRow> rows = const {},
    Map<String, SealedPending?> pending = const {},
    int? cursor,
  }) async {
    if (!_valid(generation)) return;
    await world.vault.commit(
      settings: {
        for (final row in rows.entries)
          '${_prefix}row/${row.key}': row.value.encode(),
        for (final item in pending.entries)
          if (item.value != null)
            '${_prefix}out/${item.key}': item.value!.encode(),
        '${_prefix}cursor': ?cursor,
      },
      deleteSettings: [
        for (final item in pending.entries)
          if (item.value == null) '${_prefix}out/${item.key}',
      ],
    );
    if (!_valid(generation)) return;
    _rows.addAll(rows);
    for (final item in pending.entries) {
      if (item.value == null) {
        _pending.remove(item.key);
      } else {
        _pending[item.key] = item.value!;
      }
    }
    if (cursor != null) _cursor = cursor;
    _changed();
  }

  Json _clean(Entry entry) {
    final data = {...entry.data}..remove('_uploaders');
    if (utf8.encode(jsonEncode(data)).length > 150000) {
      throw const FormatException('This entry is too long to sync.');
    }
    for (final name in entry.media) {
      if (!_mediaName.hasMatch(name)) {
        throw const FormatException('An attachment cannot be synced.');
      }
    }
    return data;
  }

  /// Queues [entry] for encrypted sync to the couple space. Only the author's
  /// shared entries of [e2eeKinds] qualify. Later edits and deletions on this
  /// device follow automatically.
  Future<void> publish(Entry entry) => _serial(() async {
    final generation = _generation;
    if (!ready) {
      throw const FormatException(
        'Turn on encrypted sync in Cloud space first.',
      );
    }
    if (!e2eeKinds.contains(entry.kind) ||
        entry.isPrivate ||
        entry.deleted ||
        entry.owner != world.me) {
      throw const FormatException(
        'Only your own shared entries can be synced.',
      );
    }
    final existing = _rows[entry.id];
    if (existing != null && existing.author != _account) {
      throw const FormatException(
        'Only your own shared entries can be synced.',
      );
    }
    String? parent;
    if (entry.kind == 'contribution') {
      parent = entry.data['capsule'] as String?;
      final capsule = parent == null ? null : _rows[parent];
      if (capsule == null || capsule.deleted || capsule.kind != 'capsule') {
        throw const FormatException('Sync the capsule first.');
      }
    }
    final release = entry.kind == 'letter' || entry.kind == 'capsule'
        ? entry.releaseAt
        : null;
    if (release != null &&
        existing != null &&
        existing.released &&
        release.isAfter(serverNow)) {
      throw const FormatException(
        'This was already delivered and cannot be sealed again.',
      );
    }
    final item = SealedPending(
      id: entry.id,
      kind: entry.kind,
      base: _pending[entry.id]?.base ?? existing?.revision ?? 0,
      operation: uuid.v4(),
      localOperation: entry.operation,
      parent: parent,
      data: _clean(entry),
      releaseAt: release,
    );
    await _store(generation, pending: {entry.id: item});
    wake(Duration.zero);
  });

  /// Removes the cloud copy of a record this device published.
  Future<void> unpublish(String id) => _serial(() async {
    final generation = _generation;
    final row = _rows[id];
    if (!ready || row == null || row.deleted || row.author != _account) return;
    await _store(
      generation,
      pending: {
        id: SealedPending(
          id: id,
          kind: row.kind,
          base: _pending[id]?.base ?? row.revision,
          operation: uuid.v4(),
          localOperation: row.localOperation ?? '',
          parent: row.parent,
          removed: true,
        ),
      },
    );
    wake(Duration.zero);
  });

  /// Rebases a conflicting change onto the cloud revision and sends it again.
  Future<void> keepThisVersion(String id) => _serial(() async {
    final item = _pending[id];
    final revision = item?.conflictRevision;
    if (item == null || revision == null) return;
    await _store(_generation, pending: {id: item.retry(base: revision)});
    wake(Duration.zero);
  });

  Future<void> retry(String id) => _serial(() async {
    final item = _pending[id];
    if (item == null || item.problem == null) return;
    await _store(_generation, pending: {id: item.retry()});
    wake(Duration.zero);
  });

  Future<void> discard(String id) => _serial(() async {
    if (_pending.containsKey(id)) {
      await _store(_generation, pending: {id: null});
    }
  });

  /// Keeps the cloud copy current with local edits of published entries.
  void _onWorld() {
    if (!_watching || !ready || _closed) return;
    final generation = _generation;
    final changes = <String, SealedPending>{};
    for (final row in _rows.values) {
      if (row.author != _account || row.deleted || row.localOperation == null) {
        continue;
      }
      final queued = _pending[row.id];
      final local = world.entry(row.id);
      final gone = local == null || local.deleted || local.isPrivate;
      if (gone) {
        if (queued?.removed == true) continue;
        changes[row.id] = SealedPending(
          id: row.id,
          kind: row.kind,
          base: queued?.base ?? row.revision,
          operation: uuid.v4(),
          localOperation: row.localOperation!,
          parent: row.parent,
          removed: true,
        );
      } else if (local.operation !=
          (queued?.localOperation ?? row.localOperation)) {
        try {
          changes[row.id] = SealedPending(
            id: row.id,
            kind: row.kind,
            base: queued?.base ?? row.revision,
            operation: uuid.v4(),
            localOperation: local.operation,
            parent: row.parent,
            data: _clean(local),
            releaseAt: row.kind == 'letter' || row.kind == 'capsule'
                ? local.releaseAt
                : null,
          );
        } on FormatException {
          continue;
        }
      }
    }
    if (changes.isEmpty) return;
    unawaited(
      _serial(() => _store(generation, pending: changes)).then((_) {
        if (_valid(generation)) wake(Duration.zero);
      }, onError: (Object _) {}),
    );
  }

  Future<void> _sendAll(int generation) async {
    for (final id in _pending.keys.toList()) {
      if (!_valid(generation)) return;
      final item = _pending[id];
      if (item == null || item.problem != null) continue;
      final wait = item.nextAttempt?.difference(DateTime.now().toUtc());
      if (wait != null && wait > Duration.zero) {
        wake(wait);
        continue;
      }
      await _send(item, generation);
    }
  }

  Future<String> _zoneName() async {
    try {
      final name = await (zone?.call() ?? Future.value('UTC'));
      return RegExp(r'^[A-Za-z0-9_+/:-]{1,64}$').hasMatch(name) ? name : 'UTC';
    } catch (_) {
      return 'UTC';
    }
  }

  Directory get _scratch => temporary ?? Directory.systemTemp;

  Future<List<SealedFile>> _uploadFiles(
    SealedPending item,
    int generation,
  ) async {
    final previous = _rows[item.id]?.files ?? const <SealedFile>[];
    final names = List<String>.from(item.data['media'] as List? ?? const []);
    if (names.length > 16) {
      throw const FormatException('Sync supports up to 16 attachments.');
    }
    final result = <SealedFile>[];
    for (final name in names) {
      final reused = previous.where((file) => file.name == name).firstOrNull;
      if (reused != null) {
        result.add(reused);
        continue;
      }
      final source = world.vault.file(name);
      if (!await source.exists()) {
        throw const FormatException('An attachment is missing on this device.');
      }
      if (await source.length() > e2eeMaxFileBytes) {
        throw const FormatException(
          'Encrypted sync supports attachments up to 40 MB each.',
        );
      }
      final id = uuid.v4();
      final key = E2ee.randomBytes(32);
      final sealed = File(p.join(_scratch.path, 'miyori-e2ee-$id.bin'));
      try {
        await E2ee.encryptFile(key, id, source.path, sealed.path);
        final reservation = Json.from(
          await request('sealed_file_prepare', {
            'room': _room,
            'record': item.id,
            'file': id,
            'declared_size': await sealed.length(),
          }) as Map,
        );
        if (!_valid(generation)) throw const FormatException('Cancelled.');
        if (reservation['status'] == 'quota') {
          throw const FormatException(
            'Cloud storage is full. Remove attachments or upgrade first.',
          );
        }
        if (reservation['status'] == 'reserved') {
          await upload(reservation['path'] as String, sealed);
        }
        final finished = Json.from(
          await request('sealed_file_finish', {'room': _room, 'file': id})
              as Map,
        );
        if (finished['status'] != 'ready') {
          throw const FormatException('An attachment could not be uploaded.');
        }
        result.add(
          SealedFile(name, id, base64Encode(key), await source.length()),
        );
      } finally {
        if (await sealed.exists()) await sealed.delete();
      }
    }
    return result;
  }

  Future<void> _send(SealedPending item, int generation) async {
    final device = _device!;
    final room = _room!;
    try {
      final recipients = await _recipients();
      if (!recipients.any((r) => r.id == device.id)) {
        throw const E2eeFailure('This device is not approved yet.');
      }
      final revision = item.base + 1;
      List<int>? contentKey;
      var files = const <SealedFile>[];
      String? body;
      final envelopes = <Json>[];
      if (!item.removed) {
        files = await _uploadFiles(item, generation);
        contentKey = E2ee.randomBytes(32);
        body = base64Encode(
          await E2ee.encryptRecord(
            contentKey,
            {
              'v': 1,
              'data': item.data,
              'files': [for (final file in files) file.encode()],
            },
            RecordContext(
              couple: room,
              record: item.id,
              kind: item.kind,
              revision: revision,
              author: _account!,
              parent: item.parent,
              releaseAt: item.releaseAt,
            ),
          ),
        );
        for (final recipient in recipients.take(24)) {
          envelopes.add({
            'device': recipient.id,
            'data': base64Encode(
              await E2ee.wrapKey(
                sender: device,
                recipientId: recipient.id,
                recipientPublic: recipient.key,
                contentKey: contentKey,
                couple: room,
                record: item.id,
                revision: revision,
              ),
            ),
          });
        }
      }
      final release = item.releaseAt;
      final future = release != null && release.isAfter(serverNow);
      final result = Json.from(
        await request('sealed_push', {
          'room': room,
          'record': item.id,
          'operation': item.operation,
          'base': item.base,
          'record_kind': item.kind,
          'parent': item.parent,
          'release_time': item.removed
              ? null
              : release?.toUtc().toIso8601String(),
          'zone': future && !item.removed ? await _zoneName() : null,
          'sender': device.id,
          'body': body,
          'envelopes': envelopes,
          'files': item.removed ? null : [for (final file in files) file.id],
          'removed': item.removed,
        }) as Map,
      );
      if (!_valid(generation)) return;
      await _serial(() async {
        if (_pending[item.id]?.operation != item.operation) return;
        final status = result['status'];
        if (status == 'conflict') {
          final record = result['record'];
          await _store(
            generation,
            pending: {
              item.id: item.retry(
                problem: 'This changed on another device.',
                conflictRevision: record is Map
                    ? record['revision'] as int?
                    : null,
              ),
            },
          );
          return;
        }
        if (status != 'applied' && status != 'duplicate') {
          throw const FormatException(
            'Cloud space returned an unknown result.',
          );
        }
        final record = result['record'];
        final view = record is Map
            ? Json.from(record)
            : const <String, dynamic>{};
        final row = SealedRow(
          id: item.id,
          kind: item.kind,
          author: _account!,
          revision: result['revision'] as int? ?? revision,
          operation: item.operation,
          updated:
              DateTime.tryParse(view['updated_at'] as String? ?? '') ??
              DateTime.now().toUtc(),
          parent: item.parent,
          releaseAt: item.removed ? null : release?.toUtc(),
          deleted: item.removed,
          released: view['released'] == true,
          // On a duplicate the committed revision came from an earlier
          // attempt with a different content key; fetch it instead.
          key: contentKey == null || status == 'duplicate'
              ? null
              : base64Encode(contentKey),
          data: item.removed || status == 'duplicate' ? null : item.data,
          files: status == 'duplicate' ? const [] : files,
          recipients: view['recipients'] is List
              ? List<String>.from(view['recipients'] as List)
              : [
                  for (final envelope in envelopes)
                    envelope['device'] as String,
                ],
          localOperation: item.localOperation,
        );
        await _store(
          generation,
          rows: {item.id: row},
          pending: {item.id: null},
        );
      });
    } on FormatException catch (error) {
      await _fail(item, generation, error.message, permanent: true);
    } catch (_) {
      await _fail(item, generation, 'This entry could not be synced.');
    }
  }

  Future<void> _fail(
    SealedPending item,
    int generation,
    String message, {
    bool permanent = false,
  }) => _serial(() async {
    if (!_valid(generation) || _pending[item.id]?.operation != item.operation) {
      return;
    }
    final attempts = item.attempts + 1;
    final retry = !permanent && attempts < 5;
    final delay = Duration(
      seconds: (3 << attempts.clamp(1, 6)) + _random.nextInt(4),
    );
    await _store(
      generation,
      pending: {
        item.id: SealedPending(
          id: item.id,
          kind: item.kind,
          base: item.base,
          operation: item.operation,
          localOperation: item.localOperation,
          parent: item.parent,
          data: item.data,
          releaseAt: item.releaseAt,
          removed: item.removed,
          attempts: attempts,
          nextAttempt: retry ? DateTime.now().toUtc().add(delay) : null,
          problem: retry ? null : message,
        ),
      },
    );
    if (retry && _valid(generation)) wake(delay);
  });

  // Pull and decrypt -------------------------------------------------------

  Future<void> _pull(int generation) async {
    for (var page = 0; page < 20 && _valid(generation); page++) {
      final requested = _cursor;
      final result = Json.from(
        await request('sealed_pull', {
          'room': _room,
          'device': _device!.id,
          'after_cursor': requested,
          'page_limit': 50,
        }) as Map,
      );
      if (!_valid(generation)) return;
      final next = result['cursor'];
      if (next is! int ||
          next < requested ||
          (next == requested && result['hasMore'] == true)) {
        throw const FormatException('Cloud space returned an invalid cursor.');
      }
      final now = DateTime.tryParse(result['now'] as String? ?? '');
      if (now != null) _skew = now.toUtc().difference(DateTime.now().toUtc());
      await _ingestAll(result['records'] as List, generation, cursor: next);
      if (result['hasMore'] != true) break;
    }
  }

  Future<void> _reopen(int generation) async {
    final now = serverNow;
    final ids = [
      for (final row in _rows.values)
        if (!row.deleted &&
            ((!row.released &&
                    (row.releaseAt == null || !row.releaseAt!.isAfter(now))) ||
                (row.released && row.data == null)))
          row.id,
    ].take(50).toList();
    if (ids.isEmpty) return;
    final result = Json.from(
      await request('sealed_open', {
        'room': _room,
        'device': _device!.id,
        'records': ids,
      }) as Map,
    );
    if (!_valid(generation)) return;
    await _ingestAll(result['records'] as List, generation);
  }

  Future<void> _ingestAll(List records, int generation, {int? cursor}) =>
      _serial(() async {
        if (!_valid(generation)) return;
        final changed = <String, SealedRow>{};
        for (final item in records) {
          final row = await _ingest(Json.from(item as Map), _device!);
          if (row != null) changed[row.id] = row;
        }
        // A deleted capsule takes its contributions with it.
        final gone = {
          for (final row in changed.values)
            if (row.deleted && row.kind == 'capsule') row.id,
        };
        if (gone.isNotEmpty) {
          for (final row in _rows.values) {
            if (row.kind == 'contribution' &&
                gone.contains(row.parent) &&
                !row.deleted &&
                !changed.containsKey(row.id)) {
              changed[row.id] = SealedRow(
                id: row.id,
                kind: row.kind,
                author: row.author,
                revision: row.revision,
                operation: row.operation,
                updated: row.updated,
                parent: row.parent,
                deleted: true,
                released: false,
              );
            }
          }
        }
        final dropped = [
          for (final row in changed.values)
            if (row.deleted) ...?_rows[row.id]?.files,
        ];
        if (changed.isNotEmpty || (cursor != null && cursor != _cursor)) {
          await _store(generation, rows: changed, cursor: cursor);
        }
        for (final file in dropped) {
          await _forgetMedia(file);
        }
      });

  RecordContext _context(SealedRow row) => RecordContext(
    couple: _room!,
    record: row.id,
    kind: row.kind,
    revision: row.revision,
    author: row.author,
    parent: row.parent,
    releaseAt: row.releaseAt,
  );

  /// Returns the content key for [json] opened with [device], or null.
  Future<List<int>?> _openKey(Json json, DeviceKey device) async {
    final envelope = json['envelope'];
    final sender = json['sender_device'];
    if (envelope is! String || sender is! String) return null;
    final known = _known[sender];
    // The wrapper is the author's device, or (after a rewrap) one of this
    // account's own devices; both are certified and cached in [_known].
    if (known == null ||
        (known.account != json['account_id'] && known.account != _account)) {
      throw const E2eeFailure('The sender’s device key is not verified.');
    }
    return E2ee.unwrapKey(
      recipient: device.pair,
      recipientId: device.id,
      senderId: sender,
      senderPublic: known.key,
      envelope: base64Decode(envelope),
      couple: _room!,
      record: json['id'] as String,
      revision: json['revision'] as int,
    );
  }

  Future<SealedRow?> _ingest(Json json, DeviceKey device) async {
    final id = json['id'] as String;
    final kind = json['kind'] as String;
    if (!_uuid.hasMatch(id) || !e2eeKinds.contains(kind)) return null;
    final revision = json['revision'] as int;
    final existing = _rows[id];
    // Never move backwards: an older revision or tombstone is a rollback.
    if (existing != null && revision < existing.revision) return null;
    final released = json['released'] == true;
    final base = SealedRow(
      id: id,
      kind: kind,
      author: json['account_id'] as String,
      revision: revision,
      operation: json['operation_id'] as String,
      updated: DateTime.parse(json['updated_at'] as String),
      parent: json['parent_id'] as String?,
      releaseAt: DateTime.tryParse(json['release_at'] as String? ?? '')
          ?.toUtc(),
      deleted: json['deleted'] == true,
      released: released,
    );
    final recipients = json['recipients'] is List
        ? List<String>.from(json['recipients'] as List)
        : existing?.recipients ?? const <String>[];
    if (base.deleted) {
      return existing?.deleted == true && existing?.revision == revision
          ? null
          : base;
    }
    final sameRevision =
        existing != null &&
        existing.revision == revision &&
        existing.operation == base.operation;
    if (sameRevision && existing.key != null && existing.data != null) {
      return existing.with_(recipients: recipients, released: released);
    }
    if (!sealedContentVisible(
      serverReleased: released,
      hasCiphertext: json['body'] is String,
      releaseAt: base.releaseAt,
      serverNow: serverNow.add(const Duration(minutes: 2)),
    )) {
      return _row(base, recipients: recipients);
    }
    try {
      final key =
          await _openKey(json, device) ??
          (sameRevision && existing.key != null
              ? base64Decode(existing.key!)
              : null);
      if (key == null) {
        return _row(base, recipients: recipients, problem: 'nokey');
      }
      final payload = await E2ee.decryptRecord(
        key,
        base64Decode(json['body'] as String),
        _context(base),
      );
      final data = payload['data'];
      final files = payload['files'];
      if (payload['v'] != 1 ||
          data is! Map ||
          files is! List ||
          files.length > 16) {
        throw const E2eeFailure('This record is damaged.');
      }
      final parsed = [for (final file in files) SealedFile.read(file)];
      if (parsed.contains(null)) {
        throw const E2eeFailure('This record is damaged.');
      }
      return _row(
        base,
        recipients: recipients,
        key: base64Encode(key),
        data: Json.from(data),
        files: parsed.cast<SealedFile>(),
      );
    } on E2eeFailure {
      return _row(base, recipients: recipients, problem: 'unreadable');
    } on FormatException {
      return _row(base, recipients: recipients, problem: 'unreadable');
    }
  }

  SealedRow _row(
    SealedRow base, {
    List<String> recipients = const [],
    String? key,
    Json? data,
    List<SealedFile> files = const [],
    String? problem,
  }) => SealedRow(
    id: base.id,
    kind: base.kind,
    author: base.author,
    revision: base.revision,
    operation: base.operation,
    updated: base.updated,
    parent: base.parent,
    releaseAt: base.releaseAt,
    deleted: base.deleted,
    released: base.released,
    key: key,
    data: data,
    files: files,
    recipients: recipients,
    problem: problem,
    localOperation: _rows[base.id]?.localOperation,
  );

  /// Deletes a decrypted attachment of a record removed in the cloud, unless
  /// a local entry still uses it.
  Future<void> _forgetMedia(SealedFile file) async {
    if (world.list('journal').any((e) => e.media.contains(file.name)) ||
        world.list('letter').any((e) => e.media.contains(file.name)) ||
        world.list('capsule').any((e) => e.media.contains(file.name)) ||
        world.list('contribution').any((e) => e.media.contains(file.name))) {
      return;
    }
    final local = world.vault.file(file.name);
    if (await local.exists()) await local.delete();
    final thumb = world.vault.thumbnail(file.name);
    if (await thumb.exists()) await thumb.delete();
  }

  /// Adds envelopes for devices approved after a record was written: the
  /// author covers every trusted device, others cover their own devices.
  Future<void> _topUp(int generation, {List<_Recipient>? only}) async {
    final device = _device!;
    final recipients = only ?? await _recipients();
    final batch = <Json>[];
    final added = <String, List<String>>{};
    for (final row in _rows.values) {
      if (row.deleted || row.key == null || batch.length >= 100) continue;
      final mine = row.author == _account;
      if (!mine && !row.released) continue;
      for (final recipient in recipients) {
        if (batch.length >= 100) break;
        if (row.recipients.contains(recipient.id)) continue;
        final owner = _known[recipient.id]?.account;
        if (!mine && owner != _account) continue;
        batch.add({
          'record': row.id,
          'revision': row.revision,
          'device': recipient.id,
          'data': base64Encode(
            await E2ee.wrapKey(
              sender: device,
              recipientId: recipient.id,
              recipientPublic: recipient.key,
              contentKey: base64Decode(row.key!),
              couple: _room!,
              record: row.id,
              revision: row.revision,
            ),
          ),
        });
        (added[row.id] ??= []).add(recipient.id);
      }
    }
    if (batch.isEmpty) return;
    await request('sealed_rewrap', {
      'room': _room,
      'sender': device.id,
      'envelopes': batch,
    });
    if (!_valid(generation)) return;
    await _serial(
      () => _store(
        generation,
        rows: {
          for (final item in added.entries)
            if (_rows[item.key] case final row?)
              item.key: row.with_(
                recipients: {...row.recipients, ...item.value}.toList(),
              ),
        },
      ),
    );
  }

  Future<void> _fetchMedia(int generation) async {
    for (final row in _rows.values.toList()) {
      if (!_valid(generation)) return;
      if (row.deleted ||
          row.data == null ||
          row.author == _account && world.entry(row.id) != null) {
        continue;
      }
      for (final file in row.files) {
        final target = world.vault.file(file.name);
        if (await target.exists()) continue;
        final bytes = await download('$_room/${file.id}.bin');
        if (!_valid(generation)) return;
        final sealed = File(p.join(_scratch.path, 'miyori-e2ee-${file.id}.in'));
        final partial = File('${target.path}.incoming');
        try {
          await sealed.writeAsBytes(bytes, flush: true);
          await E2ee.decryptFile(
            base64Decode(file.key),
            file.id,
            sealed.path,
            partial.path,
          );
          if (await target.exists()) continue;
          await partial.rename(target.path);
          await world.vault.makeThumbnail(file.name);
        } finally {
          if (await sealed.exists()) await sealed.delete();
          if (await partial.exists()) await partial.delete();
        }
      }
    }
  }

  // Keys -------------------------------------------------------------------

  Future<T> _work<T>(Future<T> Function(int generation) action) async {
    final generation = _generation;
    if (_account == null) {
      throw const FormatException('Sign in to Cloud space first.');
    }
    working = true;
    _changed();
    try {
      await _ensureLoaded(generation);
      return await action(generation);
    } finally {
      if (_valid(generation)) {
        working = false;
        _changed();
      }
    }
  }

  void _check(int generation) {
    if (!_valid(generation)) {
      throw const FormatException('Cloud space changed. Try again.');
    }
  }

  Future<DeviceKey> _ensureDevice(int generation, String label) async {
    var device = _device;
    if (device == null) {
      device = await E2ee.newDevice(uuid.v4());
      await keys.write(_deviceSlot(_account!), device.encode());
      _check(generation);
      _device = device;
    }
    await request('e2ee_device_register', {
      'device': device.id,
      'device_role': 'device',
      'enc_public': base64Encode(device.public),
      'label': label.length > 40 ? label.substring(0, 40) : label,
    });
    _check(generation);
    return device;
  }

  /// Turns on encrypted sync on this device. The first device of an
  /// account creates the account identity; later devices wait for approval
  /// or for the recovery secret.
  Future<void> enable({String label = ''}) => _work((generation) async {
    final current = await request('e2ee_directory', {'room': _room});
    _check(generation);
    final self = (Json.from(current as Map)['accounts'] as List)
        .map((item) => SealedPerson.read(Json.from(item as Map)))
        .firstWhere((person) => person.mine);
    final registered = self.devices
        .where((d) => d.id == _device?.id)
        .firstOrNull;
    if (registered?.status == 'revoked') {
      await keys.delete(_deviceSlot(_account!));
      _device = null;
    }
    final device = await _ensureDevice(generation, label);
    if (self.signPublic == null) {
      final identity = await E2ee.newIdentity(1);
      final result = Json.from(
        await request('e2ee_identity_set', {
          'sign_public': base64Encode(identity.public),
          'next_generation': 1,
          'certificates': [
            {
              'device': device.id,
              'certificate': base64Encode(
                await E2ee.certify(
                  identity,
                  account: _account!,
                  device: device.id,
                  role: 'device',
                  encPublic: device.public,
                ),
              ),
            },
          ],
        }) as Map,
      );
      _check(generation);
      if (result['status'] == 'applied') {
        await keys.write(_identitySlot(_account!), identity.encode());
        _check(generation);
        _identity = identity;
      }
    }
    _restore = null;
    _rows.clear();
    _pending.clear();
    await refresh();
  });

  /// Creates a recovery secret and stores the account keys wrapped with it.
  /// The returned secret is shown once and never saved.
  Future<String> createRecoverySecret() => _work((generation) async {
    final identity = _identity;
    if (!ready || identity == null) {
      throw const FormatException('Turn on encrypted sync first.');
    }
    final secret = E2ee.newRecoverySecret();
    final recovery = await E2ee.newDevice(uuid.v4());
    await request('e2ee_device_register', {
      'device': recovery.id,
      'device_role': 'recovery',
      'enc_public': base64Encode(recovery.public),
      'label': '',
    });
    _check(generation);
    await request('e2ee_device_certify', {
      'device': recovery.id,
      'certificate': base64Encode(
        await E2ee.certify(
          identity,
          account: _account!,
          device: recovery.id,
          role: 'recovery',
          encPublic: recovery.public,
        ),
      ),
      'identity_generation': identity.generation,
    });
    _check(generation);
    await _storeRecovery(generation, secret, identity, recovery);
    wake(Duration.zero);
    return secret;
  });

  Future<void> _storeRecovery(
    int generation,
    String secret,
    IdentityKey identity,
    DeviceKey recovery,
  ) async {
    final blob = await E2ee.wrapRecovery(
      secret: secret,
      account: _account!,
      identity: identity,
      recovery: recovery,
      cost: cost,
    );
    _check(generation);
    await request('e2ee_recovery_set', {
      'device': recovery.id,
      'salt': base64Encode(blob.salt),
      'memory': blob.cost.memory,
      'iterations': blob.cost.iterations,
      'parallelism': blob.cost.parallelism,
      'wrapped': base64Encode(blob.wrapped),
      'identity_generation': identity.generation,
    });
    _check(generation);
  }

  /// Restores the account keys on this device with the recovery secret and
  /// re-shares every record the recovery key can open to this device.
  Future<void> restore(String secret) => _work((generation) async {
    final device = await _ensureDevice(generation, '');
    final stored = await request('e2ee_recovery_get', const {});
    _check(generation);
    if (stored is! Map) {
      throw const FormatException(
        'This account has no recovery secret. Approve this device from another device instead.',
      );
    }
    final backup = Json.from(stored);
    final recoveryId = backup['device'] as String;
    final memory = backup['memory'], iterations = backup['iterations'];
    final parallelism = backup['parallelism'];
    final salt = _bytes(backup['salt']), wrapped = _bytes(backup['wrapped']);
    // Check the server-supplied work factors before running Argon2id, so a
    // bad response cannot make this device spend unbounded memory or time.
    final sameAsLocal =
        memory == cost.memory &&
        iterations == cost.iterations &&
        parallelism == cost.parallelism;
    if (!_uuid.hasMatch(recoveryId) ||
        memory is! int ||
        iterations is! int ||
        parallelism is! int ||
        (!sameAsLocal &&
            (memory < 19456 ||
                memory > 262144 ||
                iterations < 1 ||
                iterations > 8 ||
                parallelism < 1 ||
                parallelism > 4)) ||
        salt.length < 16 ||
        salt.length > 32 ||
        wrapped.length < 60 ||
        wrapped.length > 600) {
      throw const FormatException('The stored recovery backup is damaged.');
    }
    final keys0 = await E2ee.unwrapRecovery(
      secret: secret,
      account: _account!,
      recoveryDevice: recoveryId,
      blob: (
        salt: salt,
        cost: RecoveryCost(memory, iterations, parallelism),
        wrapped: wrapped,
      ),
    );
    _check(generation);
    final identity = await E2ee.identityFromSeed(
      keys0.identitySeed,
      keys0.generation,
    );
    final recovery = await E2ee.deviceFromSeed(recoveryId, keys0.recoverySeed);
    final directory = Json.from(
      await request('e2ee_directory', {'room': _room}) as Map,
    );
    _check(generation);
    final self = (directory['accounts'] as List)
        .map((item) => SealedPerson.read(Json.from(item as Map)))
        .firstWhere((person) => person.mine);
    if (base64Encode(self.signPublic ?? const []) !=
            base64Encode(identity.public) ||
        self.generation != identity.generation ||
        base64Encode(recovery.public) != backup['enc_public']) {
      throw const FormatException(
        'This recovery secret belongs to older keys.',
      );
    }
    await request('e2ee_device_certify', {
      'device': device.id,
      'certificate': base64Encode(
        await E2ee.certify(
          identity,
          account: _account!,
          device: device.id,
          role: 'device',
          encPublic: device.public,
        ),
      ),
      'identity_generation': identity.generation,
    });
    _check(generation);
    await keys.write(_identitySlot(_account!), identity.encode());
    _check(generation);
    _identity = identity;
    if (_room != null) {
      await _directory(generation);
      await _rewrapFrom(recovery, generation);
    }
    _restore = null;
    _rows.clear();
    _pending.clear();
    if (_room != null) {
      await world.vault.commit(settings: {'${_prefix}cursor': 0});
    }
    await refresh();
  });

  /// Opens every record addressed to [from] and adds an envelope for this
  /// device. Used by recovery; [from]'s private key is dropped afterwards.
  Future<void> _rewrapFrom(DeviceKey from, int generation) async {
    final device = _device!;
    var cursor = 0;
    for (var page = 0; page < 200; page++) {
      final result = Json.from(
        await request('sealed_pull', {
          'room': _room,
          'device': from.id,
          'after_cursor': cursor,
          'page_limit': 100,
        }) as Map,
      );
      _check(generation);
      final batch = <Json>[];
      for (final item in result['records'] as List) {
        final json = Json.from(item as Map);
        if (json['released'] != true || json['deleted'] == true) continue;
        try {
          final key = await _openKey(json, from);
          if (key == null) continue;
          // Only rewrap a key that really opens the committed record.
          final body = json['body'];
          if (body is! String) continue;
          await E2ee.decryptRecord(
            key,
            base64Decode(body),
            RecordContext(
              couple: _room!,
              record: json['id'] as String,
              kind: json['kind'] as String,
              revision: json['revision'] as int,
              author: json['account_id'] as String,
              parent: json['parent_id'] as String?,
              releaseAt: DateTime.tryParse(json['release_at'] as String? ?? '')
                  ?.toUtc(),
            ),
          );
          batch.add({
            'record': json['id'],
            'revision': json['revision'],
            'device': device.id,
            'data': base64Encode(
              await E2ee.wrapKey(
                sender: device,
                recipientId: device.id,
                recipientPublic: device.public,
                contentKey: key,
                couple: _room!,
                record: json['id'] as String,
                revision: json['revision'] as int,
              ),
            ),
          });
        } on E2eeFailure {
          continue;
        }
      }
      if (batch.isNotEmpty) {
        await request('sealed_rewrap', {
          'room': _room,
          'sender': device.id,
          'envelopes': batch,
        });
        _check(generation);
      }
      final next = result['cursor'] as int;
      if (result['hasMore'] != true || next <= cursor) break;
      cursor = next;
    }
  }

  /// Approves another device of this account after the person compared its
  /// code, hands it the account identity and shares existing records.
  ///
  /// [shown] is the public key whose code the user compared; approval fails
  /// if the directory now lists a different key for that device.
  Future<void> approve(String deviceId, {List<int>? shown}) => _work((
    generation,
  ) async {
    final identity = _identity;
    final device = _device;
    final target = me?.devices
        .where((d) => d.id == deviceId && d.pending && d.role == 'device')
        .firstOrNull;
    if (!ready ||
        identity == null ||
        device == null ||
        target == null ||
        (shown != null &&
            base64Encode(shown) != base64Encode(target.encPublic))) {
      throw const FormatException('This device cannot be approved.');
    }
    await request('e2ee_device_certify', {
      'device': target.id,
      'certificate': base64Encode(
        await E2ee.certify(
          identity,
          account: _account!,
          device: target.id,
          role: 'device',
          encPublic: target.encPublic,
        ),
      ),
      'identity_generation': identity.generation,
    });
    _check(generation);
    await request('e2ee_enroll', {
      'device': target.id,
      'sender': device.id,
      'payload': base64Encode(
        await E2ee.sealEnrollment(
          sender: device,
          account: _account!,
          device: target.id,
          devicePublic: target.encPublic,
          identity: identity,
        ),
      ),
    });
    _check(generation);
    if (_room != null) {
      await _directory(generation);
      await _topUp(generation, only: [(id: target.id, key: target.encPublic)]);
    }
    wake(Duration.zero);
  });

  /// Revokes a device. It keeps what it already decrypted, but receives no
  /// envelopes for new or changed records.
  Future<void> revoke(String deviceId) => _work((generation) async {
    await request('e2ee_device_revoke', {'device': deviceId});
    _check(generation);
    if (deviceId == _device?.id) {
      await keys.delete(_deviceSlot(_account!));
      await keys.delete(_identitySlot(_account!));
      _device = _identity = null;
    }
    await refresh();
  });

  /// Replaces the account identity. This device and a new recovery key are
  /// certified; every other device of the account loses access until it is
  /// approved again. Returns the new recovery secret, shown once.
  Future<String> rotateKeys() => _work((generation) async {
    final device = _device;
    final current = me;
    if (device == null || current?.generation == null) {
      throw const FormatException('Turn on encrypted sync first.');
    }
    final identity = await E2ee.newIdentity(current!.generation! + 1);
    final recovery = await E2ee.newDevice(uuid.v4());
    await request('e2ee_device_register', {
      'device': recovery.id,
      'device_role': 'recovery',
      'enc_public': base64Encode(recovery.public),
      'label': '',
    });
    _check(generation);
    Future<Json> certificate(DeviceKey key, String role) async => {
      'device': key.id,
      'certificate': base64Encode(
        await E2ee.certify(
          identity,
          account: _account!,
          device: key.id,
          role: role,
          encPublic: key.public,
        ),
      ),
    };
    final result = Json.from(
      await request('e2ee_identity_set', {
        'sign_public': base64Encode(identity.public),
        'next_generation': identity.generation,
        'certificates': [
          await certificate(device, 'device'),
          await certificate(recovery, 'recovery'),
        ],
      }) as Map,
    );
    _check(generation);
    if (result['status'] != 'applied') {
      throw const FormatException('Your keys changed. Refresh and try again.');
    }
    await keys.write(_identitySlot(_account!), identity.encode());
    _check(generation);
    _identity = identity;
    _checked.clear();
    final secret = E2ee.newRecoverySecret();
    await _storeRecovery(generation, secret, identity, recovery);
    await refresh();
    return secret;
  });

  /// Accepts the partner's current identity after comparing safety numbers.
  /// Records written meanwhile are re-shared with their devices.
  Future<void> trustPartner() => _work((generation) async {
    final other = partner;
    if (other?.signPublic == null) return;
    _pin = {
      'sign': base64Encode(other!.signPublic!),
      'generation': other.generation,
      'verified': true,
    };
    await world.vault.commit(settings: {_pinKey: _pin!});
    _check(generation);
    partnerKeyChanged = false;
    _checked.clear();
    await refresh();
  });

  Future<String?> safetyNumber() async {
    final mine = me, other = partner;
    if (mine?.signPublic == null || other?.signPublic == null) return null;
    return E2ee.safetyNumber(
      mine!.account,
      mine.signPublic!,
      other!.account,
      other.signPublic!,
    );
  }

  // Reading ----------------------------------------------------------------

  SealedSync syncOf(String id) {
    final item = _pending[id];
    if (item != null) {
      if (item.conflictRevision != null) return SealedSync.conflict;
      return item.problem == null ? SealedSync.pending : SealedSync.failed;
    }
    final row = _rows[id];
    return row != null && !row.deleted && row.author == _account
        ? SealedSync.synced
        : SealedSync.none;
  }

  Entry? _entry(SealedRow row) {
    if (row.deleted) return null;
    // Content shows only while the server reports it released; a cached
    // copy is hidden again if that changes.
    final placeholder = row.data == null || !row.released;
    return Entry(
      id: row.id,
      kind: row.kind,
      owner: row.author == _account ? world.me : row.author,
      data: placeholder
          ? {
              'title': '',
              sealedPlaceholderKey: row.problem ?? 'sealed',
              if (!row.released) 'sealed': true,
              if (row.parent != null) 'capsule': row.parent,
            }
          : {
              ...row.data!,
              if (row.kind == 'contribution' && row.parent != null)
                'capsule': row.parent,
            },
      updated: row.updated,
      operation: row.operation,
      releaseAt: row.releaseAt,
      revision: row.revision,
      dirty: false,
    );
  }

  /// A record from the encrypted space that is not stored locally.
  Entry? entry(String id) {
    if (!ready || world.entry(id) != null) return null;
    final row = _rows[id];
    return row == null ? null : _entry(row);
  }

  bool hasReadableCapsule(String id) {
    final row = _rows[id];
    return ready &&
        row != null &&
        row.kind == 'capsule' &&
        !row.deleted &&
        row.released &&
        row.data != null;
  }

  /// Records of [kind] from the encrypted space that are not stored
  /// locally, including sealed placeholders.
  List<Entry> list(String kind) {
    if (!ready) return const [];
    return [
      for (final row in _rows.values)
        if (row.kind == kind && world.entry(row.id) == null) ?_entry(row),
    ];
  }

  @override
  void dispose() {
    _closed = true;
    if (enabled) world.removeListener(_onWorld);
    super.dispose();
  }
}

/// Local entries of [kind] merged with the encrypted space, newest first.
List<Entry> withSealed(World world, CloudSealed? sealed, String kind) {
  final local = world.list(kind);
  final ids = {for (final entry in local) entry.id};
  return [
    ...local,
    ...?sealed?.list(kind).where((entry) => !ids.contains(entry.id)),
  ]..sort((a, b) {
    final byDate = b.date.compareTo(a.date);
    return byDate == 0 ? b.updated.compareTo(a.updated) : byDate;
  });
}

/// A local entry or, failing that, one from the encrypted space.
Entry? entryWithSealed(World world, CloudSealed? sealed, String id) =>
    world.entry(id) ?? sealed?.entry(id);
