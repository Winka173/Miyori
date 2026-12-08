import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data' show BytesBuilder;

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as im;
import 'package:supabase_flutter/supabase_flutter.dart';

import 'domain.dart';
import 'storage.dart';

const cloudPhotoMaxBytes = 6000000;
const _chunkBytes = 192 * 1024;
const cloudPhotoBucket = 'miyori-shared-photos';

Future<Uint8List> prepareCloudPhoto(
  String path, {
  bool print = false,
}) => Isolate.run(() {
  final input = File(path);
  if (input.lengthSync() > 24 * 1024 * 1024) {
    throw const FormatException('Choose a photo smaller than 24 MB.');
  }
  final bytes = input.readAsBytesSync();
  final decoder = im.findDecoderForData(bytes);
  final dimensions = decoder?.startDecode(bytes);
  if (dimensions == null || dimensions.width * dimensions.height > 40000000) {
    throw const FormatException('This photo format or size is unsupported.');
  }
  final decoded = decoder!.decodeFrame(0);
  if (decoded == null) {
    throw const FormatException('This photo format or size is unsupported.');
  }
  final oriented = im.bakeOrientation(decoded);
  final longest = max(oriented.width, oriented.height);
  final edge = print ? 4096 : 2048;
  final resized = longest <= edge
      ? oriented
      : im.copyResize(
          oriented,
          width: max(1, (oriented.width * edge / longest).round()),
          height: max(1, (oriented.height * edge / longest).round()),
        );
  final clean = im.Image(width: resized.width, height: resized.height);
  im.fill(clean, color: im.ColorRgb8(255, 255, 255));
  im.compositeImage(clean, resized);
  var output = im.encodeJpg(clean, quality: print ? 91 : 83);
  if (print && output.length > cloudPhotoMaxBytes) {
    output = im.encodeJpg(clean, quality: 80);
  }
  if (output.length > cloudPhotoMaxBytes) {
    throw const FormatException('This photo is too large to share.');
  }
  return output;
});

Future<Uint8List> _prepareThumbnail(Uint8List bytes) => Isolate.run(() {
  final decoded = im.decodeJpg(bytes);
  if (decoded == null) {
    throw const FormatException('This photo could not be opened.');
  }
  final longest = max(decoded.width, decoded.height);
  final preview = longest <= 400
      ? decoded
      : im.copyResize(
          decoded,
          width: max(1, (decoded.width * 400 / longest).round()),
          height: max(1, (decoded.height * 400 / longest).round()),
        );
  return im.encodeJpg(preview, quality: 75);
});

class CloudPhoto {
  CloudPhoto(Json json)
    : id = json['id'] as String,
      caption = json['caption'] as String,
      published = DateTime.parse(json['published_at'] as String),
      bytes = json['size_bytes'] as int,
      mine = json['mine'] == true;

  final String id, caption;
  final DateTime published;
  final int bytes;
  final bool mine;
}

class PhotoUpload {
  const PhotoUpload({
    required this.id,
    required this.operation,
    required this.caption,
    required this.digest,
    required this.parts,
    this.attempts = 0,
    this.problem,
    this.retryAt,
  });

  PhotoUpload.decode(Json json)
    : id = json['id'] as String,
      operation = json['operation'] as String,
      caption = json['caption'] as String,
      digest = json['digest'] as String,
      parts = json['parts'] as int,
      attempts = json['attempts'] as int? ?? 0,
      problem = json['problem'] as String?,
      retryAt = DateTime.tryParse(json['retryAt'] as String? ?? '');

  final String id, operation, caption, digest;
  final int parts, attempts;
  final String? problem;
  final DateTime? retryAt;

  PhotoUpload withState({
    required int attempts,
    String? problem,
    DateTime? retryAt,
    String? operation,
  }) => PhotoUpload(
    id: id,
    operation: operation ?? this.operation,
    caption: caption,
    digest: digest,
    parts: parts,
    attempts: attempts,
    problem: problem,
    retryAt: retryAt,
  );

  Json encode() => {
    'id': id,
    'operation': operation,
    'caption': caption,
    'digest': digest,
    'parts': parts,
    'attempts': attempts,
    'problem': problem,
    'retryAt': retryAt?.toIso8601String(),
  };
}

typedef PhotoRpc = Future<dynamic> Function(String name, Json params);

/// Couples use a separate encrypted key prefix, while CloudAccount provides the
/// authenticated lifecycle and reconciles when Realtime signals changes.
class CloudPhotos extends ChangeNotifier {
  CloudPhotos({
    required this.vault,
    required this.client,
    required this.request,
    required this.wake,
  });

  final Vault vault;
  final SupabaseClient client;
  final PhotoRpc request;
  final void Function(Duration) wake;
  final _queue = <String, PhotoUpload>{};
  final _thumbnails = <String, Uint8List>{};
  final _fetching = <String, Future<Uint8List>>{};
  final _random = Random();
  List<CloudPhoto> gallery = [];
  String? _account, _room;
  Future<void>? _sync, _load;
  Future<void> _edits = Future.value();
  int _generation = 0;
  bool _closed = false;
  int viewers = 0;
  int? used, limit;
  bool hasOlder = false;
  bool loading = false;
  String? activeId, activeStatus, problem;

  Iterable<PhotoUpload> get queue => _queue.values;
  bool get available => _room != null && !_closed;
  String? get coupleId => _room;
  String get _prefix => 'v3-photos/$_account/$_room/';
  bool _current(int generation) => !_closed && _generation == generation;

  void _changed() {
    if (!_closed) notifyListeners();
  }

  Future<T> _serial<T>(Future<T> Function() action) {
    final next = _edits.then((_) => action());
    _edits = next.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return next;
  }

  Future<void> get idle => _edits;

  void scope(String? account, String? room) {
    if (_account == account && _room == room) return;
    _account = account;
    _room = room;
    _generation++;
    _queue.clear();
    _thumbnails.clear();
    _fetching.clear();
    gallery = [];
    activeId = activeStatus = problem = null;
    used = limit = null;
    hasOlder = loading = false;
    _sync = _load = null;
    _changed();
  }

  Future<void> _restore() => _load ??= _readQueue();

  Future<void> _readQueue() async {
    final generation = _generation;
    final stored = await vault.settingsWithPrefix('${_prefix}jobs/');
    if (!_current(generation)) return;
    for (final item in stored.values) {
      final upload = PhotoUpload.decode(Json.from(item as Map));
      _queue[upload.id] = upload;
    }
    _changed();
  }

  Future<void> enqueue(Uint8List bytes, String caption) async {
    if (!available) {
      throw const FormatException('Shared photos are unavailable.');
    }
    final generation = _generation;
    await _restore();
    if (bytes.isEmpty ||
        bytes.length > cloudPhotoMaxBytes ||
        caption.runes.length > 160) {
      throw const FormatException('This photo is too large to share.');
    }
    final hash = (await Sha256().hash(bytes)).bytes
        .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
        .join();
    return _serial(() async {
      if (!_current(generation)) {
        throw const FormatException('Shared photos are unavailable.');
      }
      if (_queue.length >= 8) {
        throw const FormatException(
          'Finish or discard an existing upload first.',
        );
      }
      if (_queue.values.any((item) => item.digest == hash)) {
        throw const FormatException(
          'This photo is already in the upload queue.',
        );
      }
      final id = uuid.v4();
      final prefix = _prefix;
      final parts = (bytes.length / _chunkBytes).ceil();
      final upload = PhotoUpload(
        id: id,
        operation: id,
        caption: caption,
        digest: hash,
        parts: parts,
      );
      await vault.commit(
        settings: {
          '${prefix}jobs/$id': upload.encode(),
          for (var i = 0; i < parts; i++)
            '${prefix}blobs/$id/$i': base64Encode(
              Uint8List.sublistView(
                bytes,
                i * _chunkBytes,
                min((i + 1) * _chunkBytes, bytes.length),
              ),
            ),
        },
      );
      if (!_current(generation)) return;
      _queue[id] = upload;
      _changed();
      wake(Duration.zero);
    });
  }

  Future<void> _save(PhotoUpload upload, int generation) => _serial(() async {
    if (!_current(generation) || !_queue.containsKey(upload.id)) return;
    await vault.commit(
      settings: {'${_prefix}jobs/${upload.id}': upload.encode()},
    );
    if (!_current(generation)) return;
    _queue[upload.id] = upload;
    _changed();
  });

  Future<void> _finish(PhotoUpload upload, int generation) => _serial(() async {
    if (!_current(generation) || !_queue.containsKey(upload.id)) return;
    final prefix = _prefix;
    await vault.commit(
      deleteSettings: [
        '${prefix}jobs/${upload.id}',
        for (var i = 0; i < upload.parts; i++) '${prefix}blobs/${upload.id}/$i',
      ],
    );
    if (!_current(generation)) return;
    _queue.remove(upload.id);
    _changed();
  });

  Future<void> retry(PhotoUpload upload) async {
    await _save(upload.withState(attempts: 0), _generation);
    wake(Duration.zero);
  }

  Future<void> discard(PhotoUpload upload) async {
    final room = _room;
    if (room == null) return;
    final generation = _generation;
    await _finish(upload, generation);
    if (!_current(generation)) return;
    try {
      await request('photo_remove', {
        'room': room,
        'operation': upload.operation,
      });
    } catch (_) {
      // Expiration GC releases a reservation if the device is offline.
    }
    wake(Duration.zero);
  }

  Future<void> remove(CloudPhoto photo) async {
    final room = _room;
    if (room == null ||
        !photo.mine ||
        !gallery.any((item) => item.id == photo.id)) {
      return;
    }
    final generation = _generation;
    await request('photo_remove', {'room': room, 'photo': photo.id});
    if (!_current(generation)) return;
    gallery.removeWhere((item) => item.id == photo.id);
    _thumbnails.remove(photo.id);
    _changed();
    wake(Duration.zero);
  }

  Future<void> refresh() {
    if (!available) return Future.value();
    final generation = _generation;
    return _sync ??= _reconcile(generation).whenComplete(() {
      if (!_current(generation)) return;
      _sync = null;
      _changed();
    });
  }

  Future<void> _reconcile(int generation) async {
    try {
      await _restore();
      if (!_current(generation)) return;
      for (final upload in _queue.values.toList()) {
        if (!_current(generation)) return;
        if (upload.problem != null && upload.retryAt == null) continue;
        if (upload.retryAt?.isAfter(DateTime.now()) == true) {
          wake(upload.retryAt!.difference(DateTime.now()));
          continue;
        }
        await _send(upload, generation);
      }
      if (_current(generation) && viewers > 0) await _page(generation);
    } catch (_) {
      if (!_current(generation)) return;
      _load = null;
      problem = 'Shared photos could not be refreshed.';
    }
  }

  Future<void> _send(PhotoUpload upload, int generation) async {
    final room = _room!;
    final prefix = _prefix;
    bool active() => _current(generation) && _queue.containsKey(upload.id);
    activeId = upload.id;
    activeStatus = 'Preparing upload…';
    _changed();
    try {
      final reservation = Json.from(
        await request('photo_prepare', {
          'room': room,
          'operation': upload.operation,
          'digest': upload.digest,
          'description': upload.caption,
        }) as Map,
      );
      if (!active()) return;
      switch (reservation['status']) {
        case 'ready':
          await _finish(upload, generation);
          return;
        case 'quota':
          await _save(
            upload.withState(
              attempts: upload.attempts,
              problem: 'Your shared photo storage is full.',
            ),
            generation,
          );
          return;
        case 'expired' || 'removed' || 'purged':
          await _save(
            upload.withState(
              attempts: 0,
              operation: uuid.v4(),
              problem: 'This upload expired. Try again.',
            ),
            generation,
          );
          return;
        case 'reserved':
          break;
        default:
          throw const FormatException(
            'This photo is waiting for a previous upload.',
          );
      }
      final id = reservation['id'] as String;
      final path = reservation['path'] as String;
      final bytes = BytesBuilder(copy: false);
      for (var part = 0; part < upload.parts; part++) {
        final fragment = await vault.setting(
          '${prefix}blobs/${upload.id}/$part',
          '',
        );
        if (!active()) return;
        if (fragment.isEmpty) {
          throw const FormatException('The local photo draft is missing.');
        }
        bytes.add(base64Decode(fragment));
      }
      activeStatus = 'Uploading photo…';
      _changed();
      try {
        await client.storage
            .from(cloudPhotoBucket)
            .uploadBinary(
              path,
              bytes.takeBytes(),
              fileOptions: const FileOptions(
                contentType: 'image/jpeg',
                cacheControl: '0',
              ),
              retryAttempts: 0,
            )
            .timeout(const Duration(seconds: 45));
      } on StorageException catch (error) {
        // A previous response may have been lost after the immutable upload.
        if (error.statusCode != '409' && error.statusCode != 'Duplicate') {
          rethrow;
        }
      }
      if (!active()) return;
      activeStatus = 'Verifying photo…';
      _changed();
      await client.functions
          .invoke('miyori-photos', body: {'room': room, 'photo': id})
          .timeout(const Duration(seconds: 25));
      if (active()) await _finish(upload, generation);
    } on FunctionException catch (error) {
      if (!active()) return;
      if (error.status == 422) {
        await _save(
          upload.withState(
            attempts: upload.attempts,
            problem: 'This photo could not be verified. Choose another photo.',
          ),
          generation,
        );
      } else {
        await _retryLater(upload, generation);
      }
    } catch (_) {
      if (active()) await _retryLater(upload, generation);
    } finally {
      if (_current(generation)) {
        activeId = activeStatus = null;
        _changed();
      }
    }
  }

  Future<void> _retryLater(PhotoUpload upload, int generation) async {
    final attempts = upload.attempts + 1;
    final delay = Duration(
      seconds: (2 << attempts.clamp(1, 5)) + _random.nextInt(4),
    );
    await _save(
      upload.withState(
        attempts: attempts,
        problem: attempts >= 5
            ? 'Upload paused. Tap Retry to continue.'
            : 'Waiting to retry…',
        retryAt: attempts >= 5 ? null : DateTime.now().add(delay),
      ),
      generation,
    );
    if (attempts < 5 && _current(generation)) wake(delay);
  }

  Future<void> older() => _page(_generation, append: true);

  Future<void> _page(int generation, {bool append = false}) async {
    final room = _room;
    if (room == null || loading || (append && (!hasOlder || gallery.isEmpty))) {
      return;
    }
    final firstSize = gallery.length;
    final last = append ? gallery.last : null;
    loading = true;
    _changed();
    try {
      final page = Json.from(
        await request('photo_list', {
          'room': room,
          if (last != null)
            'before_time': last.published.toUtc().toIso8601String(),
          if (last != null) 'before_id': last.id,
        }) as Map,
      );
      if (!_current(generation)) return;
      final loaded = (page['photos'] as List)
          .map((item) => CloudPhoto(Json.from(item as Map)))
          .toList();
      gallery = [
        if (append) ...gallery,
        ...loaded.where(
          (item) =>
              !append || !gallery.any((existing) => existing.id == item.id),
        ),
      ];
      if (!append && firstSize > gallery.length) {
        final visible = gallery.map((photo) => photo.id).toSet();
        _thumbnails.removeWhere((id, _) => !visible.contains(id));
      }
      used = page['used'] as int;
      limit = page['limit'] as int;
      hasOlder = loaded.length == 25;
      problem = null;
    } catch (_) {
      if (_current(generation)) {
        problem = 'Shared photos could not be refreshed.';
      }
    } finally {
      if (_current(generation)) {
        loading = false;
        _changed();
      }
    }
  }

  Future<Uint8List> image(CloudPhoto photo, {bool thumbnail = false}) async {
    final room = _room;
    if (room == null || !gallery.any((item) => item.id == photo.id)) {
      throw const FormatException('Shared photos are unavailable.');
    }
    final generation = _generation;
    Future<Uint8List> download() async {
      final bytes = await client.storage
          .from(cloudPhotoBucket)
          .download('$room/${photo.id}.jpg')
          .timeout(const Duration(seconds: 25));
      if (!_current(generation)) {
        throw const FormatException('Shared photos are unavailable.');
      }
      return bytes;
    }

    if (!thumbnail) return download();
    final previous = _thumbnails.remove(photo.id);
    if (previous != null) {
      _thumbnails[photo.id] = previous;
      return previous;
    }
    return _fetching.putIfAbsent(photo.id, () async {
      try {
        final photoData = await download();
        final scaled = await _prepareThumbnail(photoData);
        if (!_current(generation)) {
          throw const FormatException('Shared photos are unavailable.');
        }
        _thumbnails[photo.id] = scaled;
        while (_thumbnails.length > 24) {
          _thumbnails.remove(_thumbnails.keys.first);
        }
        return scaled;
      } finally {
        if (_current(generation)) _fetching.remove(photo.id);
      }
    });
  }

  @override
  void dispose() {
    _closed = true;
    scope(null, null);
    super.dispose();
  }
}
