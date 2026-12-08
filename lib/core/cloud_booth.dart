import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data' show BytesBuilder;

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'cloud_photos.dart';
import 'domain.dart';
import 'storage.dart';

const cloudBoothTemplateVersion = 1;
const cloudBoothTemplateCount = 6;
const _chunkSize = 192 * 1024;

enum CloudBoothState {
  invited,
  shooting,
  review,
  completed,
  cancelled,
  expired,
}

class CloudBoothAsset {
  CloudBoothAsset(Json json)
    : id = json['id'] as String,
      slot = json['slot'] as int,
      mine = json['mine'] == true,
      host = json['host'] == true;

  final String id;
  final int slot;
  final bool mine, host;
}

class CloudBoothSession {
  CloudBoothSession(Json json)
    : id = json['id'] as String,
      state = CloudBoothState.values.byName(json['state'] as String),
      version = json['version'] as int,
      template = json['template'] as int,
      revision = json['revision'] as int,
      frames = json['frames'] as int,
      mode = json['mode'] as String,
      instruction = json['instruction'] as String,
      host = json['host'] == true,
      hostReady = json['host_ready'] == true,
      guestReady = json['guest_ready'] == true,
      approved = json['approved'] == true,
      otherApproved = json['other_approved'] == true,
      printId = json['print'] as String?,
      created = DateTime.parse(json['created_at'] as String),
      expires = DateTime.parse(json['expires_at'] as String),
      shootAt = DateTime.tryParse(json['shoot_at'] as String? ?? ''),
      finished = DateTime.tryParse(json['finished_at'] as String? ?? ''),
      assets = [
        for (final value in json['assets'] as List? ?? const [])
          CloudBoothAsset(Json.from(value as Map)),
      ];

  final String id, mode, instruction;
  final CloudBoothState state;
  final int frames, template, version, revision;
  final DateTime created, expires;
  final DateTime? shootAt, finished;
  final bool host, hostReady, guestReady, approved, otherApproved;
  final String? printId;
  final List<CloudBoothAsset> assets;

  bool get supported =>
      version == cloudBoothTemplateVersion &&
      template >= 0 &&
      template < cloudBoothTemplateCount;
  bool get myReady => host ? hostReady : guestReady;
  bool get terminal => switch (state) {
    CloudBoothState.completed ||
    CloudBoothState.cancelled ||
    CloudBoothState.expired => true,
    _ => false,
  };

  CloudBoothAsset? frame(int slot, {required bool fromHost}) => assets
      .where((asset) => asset.slot == slot && asset.host == fromHost)
      .firstOrNull;
}

class BoothUpload {
  BoothUpload(Json json)
    : id = json['id'] as String,
      operation = json['operation'] as String,
      session = json['session'] as String,
      slot = json['slot'] as int,
      revision = json['revision'] as int,
      size = json['size'] as int,
      parts = json['parts'] as int,
      digest = json['digest'] as String,
      attempts = json['attempts'] as int? ?? 0,
      retryAt = DateTime.tryParse(json['retryAt'] as String? ?? ''),
      rebase = json['rebase'] == true,
      invalidPhoto = json['invalidPhoto'] == true,
      problem = json['problem'] as String?;

  final String id, operation, session, digest;
  final int slot, revision, size, parts, attempts;
  final DateTime? retryAt;
  final bool rebase, invalidPhoto;
  final String? problem;

  Json encode() => {
    'id': id,
    'operation': operation,
    'session': session,
    'slot': slot,
    'revision': revision,
    'size': size,
    'parts': parts,
    'digest': digest,
    'attempts': attempts,
    'retryAt': ?retryAt?.toUtc().toIso8601String(),
    if (rebase) 'rebase': true,
    if (invalidPhoto) 'invalidPhoto': true,
    'problem': ?problem,
  };
}

class CloudBooth extends ChangeNotifier {
  CloudBooth({
    required this.vault,
    required this.client,
    required this.request,
    required this.wake,
  });

  final Vault vault;
  final SupabaseClient client;
  final PhotoRpc request;
  final void Function(Duration) wake;
  final _hints = StreamController<void>.broadcast();
  final _queue = <String, BoothUpload>{};
  final _active = <String>{};
  final _random = Random();
  Future<void>? _restoring, _sync;
  Future<void> _writes = Future.value();
  int _generation = 0;
  int _failures = 0;
  String? _account, _room;
  bool _closed = false;

  Stream<void> get hints => _hints.stream;
  String? get coupleId => _room;
  bool get available => _room != null && !_closed;
  int get generation => _generation;
  Iterable<BoothUpload> queueFor(String id) =>
      _queue.values.where((item) => item.session == id);
  bool uploading(BoothUpload item) => _active.contains(item.id);
  Future<void> get idle => _writes;
  String get _prefix => 'v3-booth/$_account/$_room/';

  bool _current(int generation) => available && generation == _generation;

  void _check(int generation) {
    if (!_current(generation)) {
      throw const FormatException('This Photobooth session is unavailable.');
    }
  }

  void hint() {
    if (!_closed) _hints.add(null);
  }

  void scope(String? account, String? room) {
    if (_account == account && _room == room) return;
    _account = account;
    _room = room;
    _generation++;
    _queue.clear();
    _active.clear();
    _restoring = _sync = null;
    _failures = 0;
    notifyListeners();
    hint();
  }

  Future<dynamic> _call(String name, [Json data = const {}]) async {
    final current = _generation;
    _check(current);
    final response = await request(name, {...data, 'room': _room});
    _check(current);
    return response;
  }

  Future<List<CloudBoothSession>> list([CloudBoothSession? before]) async {
    final result = await _call('booth_list', {
      if (before != null)
        'before_time': before.created.toUtc().toIso8601String(),
      if (before != null) 'before_id': before.id,
    }) as List;
    return result
        .map((row) => CloudBoothSession(Json.from(row as Map)))
        .toList();
  }

  Future<CloudBoothSession> read(String session) async => CloudBoothSession(
    Json.from(await _call('booth_view', {'session': session}) as Map),
  );

  Future<String> invite({
    required String operation,
    required int frames,
    required int template,
    required String mode,
    required String pose,
    DateTime? moment,
  }) async => (await _call('booth_create', {
    'operation': operation,
    'frames': frames,
    'template': template,
    'version': cloudBoothTemplateVersion,
    'shooting_mode': mode,
    'pose': pose,
    if (moment != null) 'moment': moment.toUtc().toIso8601String(),
  })) as String;

  Future<void> act(CloudBoothSession session, String action) async {
    final result = await _call('booth_action', {
      'session': session.id,
      'expected': session.revision,
      'version': cloudBoothTemplateVersion,
      'action': action,
      if (action == 'approve') 'candidate': session.printId,
    });
    hint();
    if (result != 'applied') throw FormatException(_message(result as String?));
  }

  Future<Uint8List> download(CloudBoothAsset asset) async {
    final current = _generation;
    _check(current);
    final result = await client.storage
        .from(cloudPhotoBucket)
        .download('$_room/${asset.id}.jpg')
        .timeout(const Duration(seconds: 25));
    _check(current);
    return result;
  }

  Future<void> _load(int current) async {
    if (!_current(current)) return;
    final result = await vault.settingsWithPrefix('${_prefix}queue/');
    if (!_current(current)) return;
    _queue.addEntries(
      result.values.map((row) {
        final item = BoothUpload(Json.from(row as Map));
        return MapEntry(item.id, item);
      }),
    );
    notifyListeners();
  }

  Future<T> _serial<T>(Future<T> Function() act) {
    final result = _writes.then((_) => act());
    _writes = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }

  Future<void> enqueue(
    CloudBoothSession session,
    int slot,
    Uint8List bytes,
  ) async {
    final current = _generation;
    _check(current);
    if (bytes.isEmpty || bytes.length > cloudPhotoMaxBytes) {
      throw const FormatException('This photo is too large to share.');
    }
    final digest = (await Sha256().hash(bytes)).bytes
        .map((value) => value.toRadixString(16).padLeft(2, '0'))
        .join();
    await (_restoring ??= _load(current));
    await _serial(() async {
      _check(current);
      if (_queue.values.any(
        (item) => item.session == session.id && item.slot == slot,
      )) {
        throw const FormatException(
          'Finish the queued upload for this frame first.',
        );
      }
      if (_queue.length >= 10) {
        throw const FormatException(
          'Finish or remove some queued photos first.',
        );
      }
      final id = uuid.v4();
      final parts = (bytes.length + _chunkSize - 1) ~/ _chunkSize;
      final item = BoothUpload({
        'id': id,
        'operation': uuid.v4(),
        'session': session.id,
        'slot': slot,
        'revision': session.revision,
        'size': bytes.length,
        'parts': parts,
        'digest': digest,
      });
      final prefix = _prefix;
      await vault.commit(
        settings: {
          '${prefix}queue/$id': item.encode(),
          for (var index = 0; index < parts; index++)
            '${prefix}bytes/$id/$index': base64Encode(
              bytes.sublist(
                index * _chunkSize,
                ((index + 1) * _chunkSize).clamp(0, bytes.length),
              ),
            ),
        },
      );
      _check(current);
      _queue[id] = item;
      _failures = 0;
      notifyListeners();
      wake(Duration.zero);
    });
  }

  Future<void> retry(BoothUpload item, CloudBoothSession latest) {
    final current = _generation;
    return _serial(() async {
      _check(current);
      if (_queue[item.id] != item ||
          uploading(item) ||
          item.session != latest.id ||
          latest.terminal ||
          item.invalidPhoto) {
        return;
      }
      final changed = BoothUpload({
        ...item.encode(),
        if (item.rebase) 'operation': uuid.v4(),
        if (item.rebase) 'revision': latest.revision,
        'attempts': 0,
        'retryAt': null,
        'rebase': false,
        'problem': null,
      });
      await vault.commit(
        settings: {'${_prefix}queue/${item.id}': changed.encode()},
      );
      _check(current);
      _queue[item.id] = changed;
      _failures = 0;
      wake(Duration.zero);
      notifyListeners();
    });
  }

  Future<void> discard(BoothUpload item) => _discard(item, _generation);

  Future<void> _discard(BoothUpload item, int current, {bool sent = false}) =>
      _serial(() async {
        if (!_current(current) ||
            _queue[item.id] != item ||
            (uploading(item) && !sent)) {
          return;
        }
        final prefix = _prefix;
        await vault.commit(
          deleteSettings: [
            '${prefix}queue/${item.id}',
            for (var index = 0; index < item.parts; index++)
              '${prefix}bytes/${item.id}/$index',
          ],
        );
        if (_current(current)) {
          _queue.remove(item.id);
          notifyListeners();
        }
      });

  Future<void> refresh() async {
    final current = _generation;
    if (!_current(current)) return;
    try {
      await (_sync ??= _flush(current).whenComplete(() {
        if (_current(current)) _sync = null;
      }));
    } catch (_) {
      if (_current(current)) {
        _restoring = null;
        if (_failures < 5) wake(_backoff(_failures++));
      }
    }
  }

  Future<void> _flush(int current) async {
    await (_restoring ??= _load(current));
    for (final item in [..._queue.values]) {
      if (!_current(current)) return;
      if (_queue[item.id] != item) continue;
      if (item.retryAt case final retry?) {
        final until = retry.difference(DateTime.now());
        if (until > Duration.zero) {
          wake(until);
          continue;
        }
      } else if (item.problem != null) {
        continue;
      }
      try {
        await _send(item, current);
      } catch (_) {
        final attempts = item.attempts + 1;
        final delay = _backoff(attempts);
        await _report(
          item,
          current,
          attempts < 5
              ? 'Photobooth will retry this upload.'
              : 'Upload paused. Try again when connected.',
          attempts: attempts,
          retryAt: attempts < 5 ? DateTime.now().add(delay) : null,
        );
        if (_current(current) && attempts < 5) wake(delay);
      }
    }
    _failures = 0;
  }

  Future<void> _send(BoothUpload item, int current) async {
    final prefix = _prefix;
    _active.add(item.id);
    notifyListeners();
    try {
      final reservation = await _call('booth_reserve', {
        'session': item.session,
        'operation': item.operation,
        'slot': item.slot,
        'version': cloudBoothTemplateVersion,
        'expected': item.revision,
        'digest': item.digest,
        'bytes': item.size,
      }) as Map;
      final status = reservation['status'] as String?;
      if (status == 'ready') {
        await _discard(item, current, sent: true);
        hint();
        return;
      }
      if (status != 'reserved') {
        await _report(
          item,
          current,
          _message(status),
          rebase: const {'conflict', 'removed', 'expired'}.contains(status),
        );
        return;
      }
      final data = BytesBuilder(copy: false);
      for (var index = 0; index < item.parts; index++) {
        _check(current);
        final chunk = await vault.setting(
          '${prefix}bytes/${item.id}/$index',
          '',
        );
        if (chunk.isEmpty) {
          throw const FormatException('The local photo draft is missing.');
        }
        data.add(base64Decode(chunk));
      }
      _check(current);
      try {
        await client.storage
            .from(cloudPhotoBucket)
            .uploadBinary(
              reservation['path'] as String,
              data.takeBytes(),
              fileOptions: const FileOptions(
                contentType: 'image/jpeg',
                cacheControl: '0',
              ),
              retryAttempts: 0,
            )
            .timeout(const Duration(seconds: 45));
      } on StorageException catch (error) {
        if (!const {'409', 'Duplicate'}.contains(error.statusCode)) rethrow;
      }
      _check(current);
      await client.functions
          .invoke(
            'miyori-photos',
            body: {'room': _room, 'photo': reservation['id']},
          )
          .timeout(const Duration(seconds: 25));
      await _discard(item, current, sent: true);
      hint();
    } on FormatException catch (error) {
      await _report(item, current, error.message);
    } on FunctionException catch (error) {
      if (error.status == 422) {
        await _report(
          item,
          current,
          'This photo could not be verified. Choose another photo.',
          invalidPhoto: true,
        );
      } else if (error.status == 403 || error.status == 409) {
        // The worker may have committed before its response was interrupted.
        final state =
            await _call('booth_view', {'session': item.session}) as Map;
        if (state['revision'] == item.revision) rethrow;
        // Replay the original reservation before deciding whether it was saved.
        final replay = await _call('booth_reserve', {
          'session': item.session,
          'operation': item.operation,
          'slot': item.slot,
          'version': cloudBoothTemplateVersion,
          'expected': item.revision,
          'digest': item.digest,
          'bytes': item.size,
        }) as Map;
        if (replay['status'] == 'ready') {
          await _discard(item, current, sent: true);
        } else {
          await _report(item, current, _message('conflict'), rebase: true);
        }
        hint();
      } else {
        rethrow;
      }
    } on StorageException catch (error) {
      if (error.statusCode != '403' && error.statusCode != '400') rethrow;
      final latest = await read(item.session);
      if (latest.revision == item.revision && !latest.terminal) rethrow;
      await _report(item, current, _message('conflict'), rebase: true);
      hint();
    } finally {
      if (_current(current)) {
        _active.remove(item.id);
        notifyListeners();
      }
    }
  }

  Duration _backoff(int attempts) =>
      Duration(seconds: (2 << attempts.clamp(0, 5)) + _random.nextInt(4));

  Future<void> _report(
    BoothUpload item,
    int current,
    String problem, {
    bool rebase = false,
    bool invalidPhoto = false,
    int? attempts,
    DateTime? retryAt,
  }) => _serial(() async {
    if (!_current(current) || _queue[item.id] != item) return;
    final changed = BoothUpload({
      ...item.encode(),
      'problem': problem,
      'rebase': rebase,
      'invalidPhoto': invalidPhoto,
      'attempts': attempts ?? item.attempts,
      'retryAt': retryAt?.toUtc().toIso8601String(),
    });
    await vault.commit(
      settings: {'${_prefix}queue/${item.id}': changed.encode()},
    );
    if (_current(current)) {
      _queue[item.id] = changed;
      notifyListeners();
    }
  });

  String _message(String? code) => switch (code) {
    'conflict' || 'removed' =>
      'Photobooth changed. Review the latest session before trying again.',
    'frames' => 'Add every frame before sending your set.',
    'version' => 'Update Miyori to open this Photobooth template.',
    'quota' => 'Your shared photo storage is full.',
    'busy' => 'Wait for the previous photos to finish uploading.',
    'expired' => 'This Photobooth session or upload expired.',
    _ => 'This Photobooth session is unavailable.',
  };

  @override
  void dispose() {
    _closed = true;
    _generation++;
    _queue.clear();
    _active.clear();
    unawaited(_hints.close());
    super.dispose();
  }
}
