import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart' show ChangeNotifier;
import 'package:image/image.dart' as im;
import 'package:path/path.dart' as p;
import 'package:supabase_flutter/supabase_flutter.dart';

import 'cloud_photos.dart' show cloudPhotoBucket, prepareCloudPhoto;
import 'domain.dart';
import 'storage.dart';
import 'voice.dart' show isAudio;

/// Private Storage bucket for shared media (migration 202612110029).
const cloudMediaBucket = 'miyori-media';

/// Signed download URLs live this long. They are never stored.
const cloudMediaSignedSeconds = 120;

/// Supabase Storage requires 6 MiB TUS chunks (except the last one).
const cloudMediaChunkBytes = 6 * 1024 * 1024;
const cloudMediaThumbEdge = 480;
const cloudMediaMaxPerMemory = 12;

/// Server-enforced limits, mirrored for clear messages before an upload.
enum CloudMediaKind {
  image('image/jpeg', 'jpg', 6000000, null, 400000),
  audio('audio/mp4', 'm4a', 6000000, 181000, 0),
  video('video/mp4', 'mp4', 50000000, 61000, 400000);

  const CloudMediaKind(
    this.mime,
    this.extension,
    this.maxBytes,
    this.maxDurationMs,
    this.maxThumbBytes,
  );
  final String mime, extension;
  final int maxBytes, maxThumbBytes;
  final int? maxDurationMs;

  static CloudMediaKind? forFile(String name) {
    final extension = p.extension(name).toLowerCase();
    if (extension == '.m4a') return audio;
    if (extension == '.mp4') return video;
    if (isAudio(name) || isVideo(name)) return null;
    return image;
  }
}

String _hex(List<int> bytes) =>
    bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();

Future<String> mediaDigest(Uint8List bytes) =>
    Isolate.run(() async => _hex((await Sha256().hash(bytes)).bytes));

// ISO base media (m4a/mp4) handling. Mirrors supabase/functions/_shared/
// media_checks.ts: the server rejects what scrubIsoMedia would have removed.

const _isoTopLevel = {'ftyp', 'moov', 'mdat', 'free', 'skip', 'wide', 'pdin'};
const _isoContainers = {
  'moov',
  'trak',
  'mdia',
  'minf',
  'stbl',
  'edts',
  'dinf',
  'mvex',
};
const _isoForbidden = {'udta', 'meta', 'uuid', 'XMP_', 'ilst', 'keys'};
const _isoBrands = {
  'M4A ',
  'M4B ',
  'mp41',
  'mp42',
  'isom',
  'iso2',
  'iso4',
  'iso5',
  'iso6',
  'avc1',
  '3gp4',
  '3gp5',
  'dash',
  'MSNV',
};

typedef _Box = ({String type, int start, int header, int end});

String _ascii(Uint8List bytes, int at) =>
    String.fromCharCodes(bytes.sublist(at, at + 4));

List<_Box>? _boxes(Uint8List bytes, ByteData view, int start, int end) {
  final out = <_Box>[];
  var offset = start;
  while (offset < end) {
    if (offset + 8 > end) return null;
    var size = view.getUint32(offset);
    var header = 8;
    if (size == 1) {
      if (offset + 16 > end || view.getUint32(offset + 8) != 0) return null;
      size = view.getUint32(offset + 12);
      header = 16;
    } else if (size == 0) {
      size = end - offset;
    }
    if (size < header || offset + size > end) return null;
    out.add((
      type: _ascii(bytes, offset + 4),
      start: offset,
      header: header,
      end: offset + size,
    ));
    if (out.length > 4096) return null;
    offset += size;
  }
  return out;
}

/// Returns a copy in which metadata boxes (location, device, editing tags)
/// are turned into zero-filled `free` boxes. Sizes and offsets stay the same,
/// so sample tables remain valid and playback is unchanged. Returns null for
/// a file that is not a well-formed MPEG-4 container.
Uint8List? scrubIsoMedia(Uint8List input) {
  final bytes = Uint8List.fromList(input);
  final view = ByteData.sublistView(bytes);
  final top = _boxes(bytes, view, 0, bytes.length);
  if (top == null || top.isEmpty || top.first.type != 'ftyp') return null;
  void blank(_Box box) {
    bytes.setRange(box.start + 4, box.start + 8, 'free'.codeUnits);
    bytes.fillRange(box.start + box.header, box.end, 0);
  }

  bool walk(_Box box, int depth) {
    if (depth > 8) return false;
    final children = _boxes(bytes, view, box.start + box.header, box.end);
    if (children == null) return false;
    for (final child in children) {
      if (_isoForbidden.contains(child.type)) {
        blank(child);
      } else if (_isoContainers.contains(child.type) &&
          !walk(child, depth + 1)) {
        return false;
      }
    }
    return true;
  }

  for (final box in top) {
    if (box.type == 'moov') {
      if (!walk(box, 0)) return null;
    } else if (!_isoTopLevel.contains(box.type)) {
      blank(box);
    }
  }
  return bytes;
}

/// Duration in milliseconds of a scrubbed m4a or mp4, or null when the server
/// would reject the file (wrong tracks, metadata left, broken boxes).
int? isoMediaDuration(Uint8List bytes, CloudMediaKind kind) {
  if (kind == CloudMediaKind.image) return null;
  final view = ByteData.sublistView(bytes);
  final top = _boxes(bytes, view, 0, bytes.length);
  if (top == null ||
      top.length < 2 ||
      top.first.type != 'ftyp' ||
      top.first.end - top.first.start < 16 ||
      !_isoBrands.contains(_ascii(bytes, top.first.start + top.first.header)) ||
      top.any((box) => !_isoTopLevel.contains(box.type)) ||
      !top.any((box) => box.type == 'mdat')) {
    return null;
  }
  final movies = top.where((box) => box.type == 'moov').toList();
  if (movies.length != 1) return null;
  int? duration;
  final handlers = <String>{};
  bool walk(_Box box, int depth) {
    if (depth > 8) return false;
    final children = _boxes(bytes, view, box.start + box.header, box.end);
    if (children == null) return false;
    for (final child in children) {
      final body = child.start + child.header;
      if (_isoForbidden.contains(child.type)) return false;
      if (child.type == 'mvhd') {
        if (duration != null || child.end - body < 32) return false;
        final version = bytes[body];
        if (version > 1) return false;
        final scale = view.getUint32(body + (version == 1 ? 20 : 12));
        final length = version == 1
            ? view.getUint32(body + 24) * 4294967296 + view.getUint32(body + 28)
            : view.getUint32(body + 16);
        if (scale == 0) return false;
        duration = (length * 1000 / scale).round();
      } else if (child.type == 'hdlr') {
        if (child.end - body < 12) return false;
        if (box.type == 'mdia') handlers.add(_ascii(bytes, body + 8));
      } else if (_isoContainers.contains(child.type) &&
          !walk(child, depth + 1)) {
        return false;
      }
    }
    return true;
  }

  if (!walk(movies.single, 0) || duration == null || duration! < 1) {
    return null;
  }
  if (kind == CloudMediaKind.audio &&
      (!handlers.contains('soun') || handlers.contains('vide'))) {
    return null;
  }
  if (kind == CloudMediaKind.video && !handlers.contains('vide')) return null;
  return duration;
}

/// A clean JPEG preview (no EXIF), at most [cloudMediaThumbEdge] pixels.
Future<Uint8List?> cloudMediaThumbnail(Uint8List source) => Isolate.run(() {
  final decoded = im.decodeImage(source);
  if (decoded == null) return null;
  final oriented = im.bakeOrientation(decoded);
  final longest = max(oriented.width, oriented.height);
  final scaled = longest <= cloudMediaThumbEdge
      ? oriented
      : im.copyResize(
          oriented,
          width: max(
            1,
            (oriented.width * cloudMediaThumbEdge / longest).round(),
          ),
          height: max(
            1,
            (oriented.height * cloudMediaThumbEdge / longest).round(),
          ),
        );
  final clean = im.Image(width: scaled.width, height: scaled.height);
  im.fill(clean, color: im.ColorRgb8(255, 255, 255));
  im.compositeImage(clean, scaled);
  final output = im.encodeJpg(clean, quality: 75);
  return output.length <= CloudMediaKind.image.maxThumbBytes ? output : null;
});

class PreparedMedia {
  const PreparedMedia({
    required this.kind,
    required this.bytes,
    required this.digest,
    this.thumb,
    this.thumbDigest,
    this.durationMs,
  });
  final CloudMediaKind kind;
  final Uint8List bytes;
  final Uint8List? thumb;
  final String digest;
  final String? thumbDigest;
  final int? durationMs;
}

/// Prepares a local attachment for the shared cloud: images are re-encoded
/// (orientation baked in, EXIF and GPS dropped), m4a and mp4 files have their
/// metadata boxes blanked and their duration checked. Videos were already
/// compressed when they were added to the app; there is no second pass.
Future<PreparedMedia> prepareCloudMedia(
  String path, {
  String? thumbPath,
}) async {
  final kind = CloudMediaKind.forFile(path);
  if (kind == null) {
    throw const FormatException(
      'Only photos, m4a voice recordings and mp4 videos can be shared.',
    );
  }
  late Uint8List bytes;
  Uint8List? thumb;
  int? duration;
  if (kind == CloudMediaKind.image) {
    bytes = await prepareCloudPhoto(path);
    thumb = await cloudMediaThumbnail(bytes);
  } else {
    final file = File(path);
    if (await file.length() > kind.maxBytes) {
      throw FormatException(
        kind == CloudMediaKind.video
            ? 'Shared videos can be up to 50 MB.'
            : 'Shared voice recordings can be up to 6 MB.',
      );
    }
    final scrubbed = scrubIsoMedia(await file.readAsBytes());
    duration = scrubbed == null ? null : isoMediaDuration(scrubbed, kind);
    if (scrubbed == null || duration == null) {
      throw const FormatException('This recording format is unsupported.');
    }
    if (duration > kind.maxDurationMs!) {
      throw FormatException(
        kind == CloudMediaKind.video
            ? 'Shared videos can be up to 60 seconds.'
            : 'Shared voice recordings can be up to 3 minutes.',
      );
    }
    bytes = scrubbed;
    if (kind == CloudMediaKind.video && thumbPath != null) {
      final preview = File(thumbPath);
      if (await preview.exists()) {
        thumb = await cloudMediaThumbnail(await preview.readAsBytes());
      }
    }
  }
  return PreparedMedia(
    kind: kind,
    bytes: bytes,
    digest: await mediaDigest(bytes),
    thumb: thumb,
    thumbDigest: thumb == null ? null : await mediaDigest(thumb),
    durationMs: duration,
  );
}

/// Finalized media metadata from `media_info`.
class CloudMediaInfo {
  CloudMediaInfo(Json json)
    : id = json['id'] as String,
      kind = CloudMediaKind.values.byName(json['kind'] as String),
      bytes = (json['bytes'] as num).toInt(),
      hasThumb = json['thumb'] == true,
      durationMs = (json['duration_ms'] as num?)?.toInt(),
      mine = json['mine'] == true,
      path = json['path'] as String,
      thumbPath = json['thumb_path'] as String?;

  final String id, path;
  final String? thumbPath;
  final CloudMediaKind kind;
  final int bytes;
  final int? durationMs;
  final bool hasThumb, mine;
}

class CloudQuota {
  CloudQuota(Json json)
    : plan = json['plan'] as String? ?? 'free',
      used = (json['used'] as num).toInt(),
      limit = (json['limit'] as num).toInt(),
      plans = {
        for (final item in (json['plans'] as Map? ?? const {}).entries)
          '${item.key}': (item.value as num).toInt(),
      };

  final String plan;
  final int used, limit;
  final Map<String, int> plans;
  bool get full => used >= limit;
  bool fits(int bytes) => used + bytes <= limit;
}

/// A queued upload. Prepared bytes live in an app-private staging file; this
/// record lives in the encrypted settings table under the account and couple.
class MediaJob {
  const MediaJob({
    required this.id,
    required this.operation,
    required this.kind,
    required this.size,
    required this.digest,
    this.thumbSize = 0,
    this.thumbDigest,
    this.durationMs,
    this.label = '',
    this.asset,
    this.location,
    this.attempts = 0,
    this.problem,
    this.blocked,
    this.retryAt,
  });

  factory MediaJob.decode(Json json) => MediaJob(
    id: json['id'] as String,
    operation: json['operation'] as String,
    kind: CloudMediaKind.values.byName(json['kind'] as String),
    size: json['size'] as int,
    digest: json['digest'] as String,
    thumbSize: json['thumbSize'] as int? ?? 0,
    thumbDigest: json['thumbDigest'] as String?,
    durationMs: json['durationMs'] as int?,
    label: json['label'] as String? ?? '',
    asset: json['asset'] as String?,
    location: json['location'] as String?,
    attempts: json['attempts'] as int? ?? 0,
    problem: json['problem'] as String?,
    blocked: json['blocked'] as String?,
    retryAt: DateTime.tryParse(json['retryAt'] as String? ?? ''),
  );

  final String id, operation, digest, label;
  final CloudMediaKind kind;
  final int size, thumbSize, attempts;
  final int? durationMs;
  final String? thumbDigest, asset, location, problem;

  /// 'quota' or 'invalid': the job waits for the person, never retries alone.
  final String? blocked;
  final DateTime? retryAt;

  bool get done => asset != null;

  MediaJob copy({
    String? operation,
    String? asset,
    String? location,
    bool clearLocation = false,
    int? attempts,
    String? problem,
    String? blocked,
    DateTime? retryAt,
  }) => MediaJob(
    id: id,
    operation: operation ?? this.operation,
    kind: kind,
    size: size,
    digest: digest,
    thumbSize: thumbSize,
    thumbDigest: thumbDigest,
    durationMs: durationMs,
    label: label,
    asset: asset ?? this.asset,
    location: clearLocation ? null : location ?? this.location,
    attempts: attempts ?? this.attempts,
    problem: problem,
    blocked: blocked,
    retryAt: retryAt,
  );

  Json encode() => {
    'id': id,
    'operation': operation,
    'kind': kind.name,
    'size': size,
    'digest': digest,
    'thumbSize': thumbSize,
    'thumbDigest': thumbDigest,
    'durationMs': durationMs,
    'label': label,
    'asset': asset,
    'location': location,
    'attempts': attempts,
    'problem': problem,
    'blocked': blocked,
    'retryAt': retryAt?.toIso8601String(),
  };
}

/// Result of the finalize Edge Function.
enum MediaVerdict { ready, waiting, expired, invalid }

/// Network operations, injectable for tests.
abstract class MediaTransport {
  Future<dynamic> rpc(String name, Json params);

  /// Starts a TUS upload and returns its location, or null when the object
  /// already exists (a previous attempt completed).
  Future<String?> startUpload(String path, int size, String mime);

  /// The confirmed offset of a TUS upload, or null when it is gone.
  Future<int?> uploadOffset(String location);

  /// Sends one chunk and returns the new offset.
  Future<int> sendChunk(String location, int offset, Uint8List chunk);
  Future<void> abandonUpload(String location);
  Future<void> putSmall(String path, Uint8List bytes, String mime);
  Future<MediaVerdict> finalize(String room, String asset);
  Future<Uint8List> download(String path, int maxBytes);
  Future<Uint8List> downloadPhoto(String path);
}

/// Supabase implementation: TUS resumable uploads to Storage (the Dart SDK
/// has no TUS client, so the protocol is spoken directly over dart:io),
/// signed URLs for reads and the miyori-media Edge Function to finalize.
class SupabaseMediaTransport implements MediaTransport {
  SupabaseMediaTransport(this.client);
  final SupabaseClient client;
  final _http = HttpClient()..connectionTimeout = const Duration(seconds: 20);

  StorageFileApi get _files => client.storage.from(cloudMediaBucket);
  Uri get _endpoint => Uri.parse('${_files.url}/upload/resumable');

  Map<String, String> get _headers {
    final token = client.auth.currentSession?.accessToken;
    if (token == null) throw const FormatException('Sign in first.');
    return {
      ..._files.headers,
      'authorization': 'Bearer $token',
      'tus-resumable': '1.0.0',
    };
  }

  Uri _location(String value) {
    final target = _endpoint.resolve(value);
    final base = _endpoint;
    if (target.scheme != base.scheme ||
        target.host != base.host ||
        target.port != base.port) {
      throw const FormatException('Unexpected upload location.');
    }
    return target;
  }

  Future<HttpClientResponse> _send(
    String method,
    Uri uri,
    Map<String, String> headers, [
    Uint8List? body,
  ]) async {
    final request = await _http.openUrl(method, uri);
    headers.forEach(request.headers.set);
    if (body != null) {
      request.contentLength = body.length;
      request.add(body);
    }
    return request.close().timeout(const Duration(seconds: 60));
  }

  @override
  Future<dynamic> rpc(String name, Json params) => client
      .rpc('miyori_v3_$name', params: params)
      .timeout(const Duration(seconds: 15));

  @override
  Future<String?> startUpload(String path, int size, String mime) async {
    String encode(String value) => base64Encode(utf8.encode(value));
    final response = await _send('POST', _endpoint, {
      ..._headers,
      'upload-length': '$size',
      'upload-metadata': [
        'bucketName ${encode(cloudMediaBucket)}',
        'objectName ${encode(path)}',
        'contentType ${encode(mime)}',
        'cacheControl ${encode('3600')}',
      ].join(','),
      'x-upsert': 'false',
    });
    await response.drain<void>();
    if (response.statusCode == 409) return null;
    final location = response.headers.value('location');
    if (response.statusCode != 201 || location == null) {
      throw HttpException('Upload could not start (${response.statusCode}).');
    }
    return _location(location).toString();
  }

  @override
  Future<int?> uploadOffset(String location) async {
    final response = await _send('HEAD', _location(location), _headers);
    await response.drain<void>();
    if (const {403, 404, 410}.contains(response.statusCode)) return null;
    final offset = int.tryParse(response.headers.value('upload-offset') ?? '');
    if (response.statusCode >= 300 || offset == null) {
      throw HttpException('Upload status failed (${response.statusCode}).');
    }
    return offset;
  }

  @override
  Future<int> sendChunk(String location, int offset, Uint8List chunk) async {
    final response = await _send('PATCH', _location(location), {
      ..._headers,
      'upload-offset': '$offset',
      'content-type': 'application/offset+octet-stream',
    }, chunk);
    await response.drain<void>();
    final next = int.tryParse(response.headers.value('upload-offset') ?? '');
    if (response.statusCode != 204 || next == null) {
      throw HttpException('Upload chunk failed (${response.statusCode}).');
    }
    return next;
  }

  @override
  Future<void> abandonUpload(String location) async {
    final response = await _send('DELETE', _location(location), _headers);
    await response.drain<void>();
  }

  @override
  Future<void> putSmall(String path, Uint8List bytes, String mime) async {
    // Send the file as the body so Storage can authorize its exact size.
    final response = await _send(
      'POST',
      Uri.parse('${_files.url}/object/$cloudMediaBucket/$path'),
      {
        ..._headers,
        'content-type': mime,
        'cache-control': 'max-age=3600',
        'x-upsert': 'false',
      },
      bytes,
    );
    if (response.statusCode < 300 || response.statusCode == 409) {
      await response.drain<void>();
      return;
    }
    try {
      final error = jsonDecode(await utf8.decoder.bind(response).join());
      if (error is Map &&
          (error['statusCode'].toString() == '409' ||
              error['error'] == 'Duplicate')) {
        return;
      }
    } on FormatException {
      // Some Storage gateways return plain text for errors.
    }
    throw HttpException('Thumbnail upload failed (${response.statusCode}).');
  }

  @override
  Future<MediaVerdict> finalize(String room, String asset) async {
    try {
      await client.functions
          .invoke('miyori-media', body: {'room': room, 'asset': asset})
          .timeout(const Duration(seconds: 60));
      return MediaVerdict.ready;
    } on FunctionException catch (error) {
      final details = error.details;
      final status = details is Map ? details['status'] : null;
      if (error.status == 422) return MediaVerdict.invalid;
      if (error.status == 409) {
        return status == 'waiting'
            ? MediaVerdict.waiting
            : MediaVerdict.expired;
      }
      rethrow;
    }
  }

  @override
  Future<Uint8List> download(String path, int maxBytes) async {
    final url = await _files
        .createSignedUrl(path, cloudMediaSignedSeconds)
        .timeout(const Duration(seconds: 15));
    final response = await _send('GET', Uri.parse(url), const {});
    if (response.statusCode != 200 || response.contentLength > maxBytes) {
      await response.drain<void>();
      throw HttpException('Download failed (${response.statusCode}).');
    }
    final builder = BytesBuilder(copy: false);
    await for (final part in response.timeout(const Duration(seconds: 60))) {
      builder.add(part);
      if (builder.length > maxBytes) {
        throw const HttpException('Download is larger than expected.');
      }
    }
    return builder.takeBytes();
  }

  @override
  Future<Uint8List> downloadPhoto(String path) => client.storage
      .from(cloudPhotoBucket)
      .download(path)
      .timeout(const Duration(seconds: 25));
}

/// Shared media uploads and reads for the current account and couple.
class CloudMedia extends ChangeNotifier {
  CloudMedia({
    required this.vault,
    required this.transport,
    required this.staging,
    required this.cache,
    required this.wake,
  });

  final Vault vault;
  final MediaTransport transport;

  /// App-private directories: staged upload bytes and downloaded copies.
  /// Cache entries can be evicted at any time; local originals are separate.
  final Directory staging, cache;
  final void Function(Duration) wake;
  final _jobs = <String, MediaJob>{};
  final _progress = <String, double>{};
  final _cancelled = <String>{};
  final _info = <String, CloudMediaInfo>{};
  final _thumbs = <String, Uint8List>{};
  final _fetching = <String, Future<Object>>{};
  final _random = Random();
  String? _account, _room;
  int _generation = 0;
  bool _closed = false;
  Future<void>? _load, _sync;
  Future<void> _edits = Future.value();
  CloudQuota? quota;
  String? problem;

  bool get available => _room != null && !_closed;
  String? get room => _room;
  Iterable<MediaJob> get jobs => _jobs.values;
  MediaJob? job(String id) => _jobs[id];
  double? progress(String id) => _progress[id];
  String get _prefix => 'v3-media/$_account/$_room/';
  Directory get _staged =>
      Directory(p.join(staging.path, '$_account', '$_room'));
  Directory get _cached => Directory(p.join(cache.path, '$_account', '$_room'));
  bool _current(int generation) => !_closed && generation == _generation;
  Future<void> get idle => _edits;

  void _changed() {
    if (!_closed) notifyListeners();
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
    _jobs.clear();
    _progress.clear();
    _cancelled.clear();
    _info.clear();
    _thumbs.clear();
    _fetching.clear();
    _load = _sync = null;
    quota = null;
    problem = null;
    _changed();
  }

  Future<void> restore() => _load ??= _readJobs(_generation);

  Future<void> _readJobs(int generation) async {
    if (!available) return;
    final stored = await vault.settingsWithPrefix('${_prefix}jobs/');
    if (!_current(generation)) return;
    for (final item in stored.values) {
      final job = MediaJob.decode(Json.from(item as Map));
      _jobs[job.id] = job;
    }
    _changed();
  }

  File _file(String id, {bool thumb = false}) =>
      File(p.join(_staged.path, thumb ? '$id.thumb' : '$id.bin'));

  /// Queues prepared media. Returns the job id. Uploads start right away and
  /// continue after restarts until they finish, are cancelled or are blocked.
  Future<String> enqueue(PreparedMedia media, {String label = ''}) async {
    if (!available) throw const FormatException('Cloud space is unavailable.');
    final generation = _generation;
    await restore();
    final kind = media.kind;
    if (media.bytes.length < 32 ||
        media.bytes.length > kind.maxBytes ||
        (media.thumb?.length ?? 0) > kind.maxThumbBytes) {
      throw const FormatException('This attachment is too large to share.');
    }
    final known = quota;
    if (known != null &&
        !known.fits(media.bytes.length + (media.thumb?.length ?? 0))) {
      throw const FormatException(
        'Your couple cloud storage is full. New uploads are paused.',
      );
    }
    return _serial(() async {
      if (!_current(generation)) {
        throw const FormatException('Cloud space is unavailable.');
      }
      if (_jobs.values.where((job) => !job.done).length >= 24) {
        throw const FormatException(
          'Finish or cancel some uploads before adding more.',
        );
      }
      final id = uuid.v4();
      await _staged.create(recursive: true);
      await _file(id).writeAsBytes(media.bytes, flush: true);
      if (media.thumb != null) {
        await _file(id, thumb: true).writeAsBytes(media.thumb!, flush: true);
      }
      final job = MediaJob(
        id: id,
        operation: id,
        kind: kind,
        size: media.bytes.length,
        digest: media.digest,
        thumbSize: media.thumb?.length ?? 0,
        thumbDigest: media.thumbDigest,
        durationMs: media.durationMs,
        label: label,
      );
      await vault.commit(settings: {'${_prefix}jobs/$id': job.encode()});
      if (!_current(generation)) return id;
      _jobs[id] = job;
      _changed();
      wake(Duration.zero);
      return id;
    });
  }

  Future<void> _save(MediaJob job, int generation) => _serial(() async {
    if (!_current(generation) || !_jobs.containsKey(job.id)) return;
    await vault.commit(settings: {'${_prefix}jobs/${job.id}': job.encode()});
    if (!_current(generation)) return;
    _jobs[job.id] = job;
    _changed();
  });

  Future<void> _deleteStaged(String id) async {
    for (final file in [_file(id), _file(id, thumb: true)]) {
      if (await file.exists()) await file.delete();
    }
  }

  /// Drops a finished or cancelled job record and its staged bytes.
  Future<void> forget(String id) {
    final generation = _generation;
    return _serial(() async {
      if (!_current(generation) || !_jobs.containsKey(id)) return;
      await vault.commit(deleteSettings: ['${_prefix}jobs/$id']);
      await _deleteStaged(id);
      if (!_current(generation)) return;
      _jobs.remove(id);
      _progress.remove(id);
      _cancelled.remove(id);
      _changed();
    });
  }

  /// Cancels an unfinished upload: stops between chunks, releases the server
  /// reservation and removes the staged copy. Local originals stay.
  Future<void> cancel(String id) async {
    final job = _jobs[id];
    final room = _room;
    if (job == null || room == null || job.done) return;
    _cancelled.add(id);
    final location = job.location;
    await forget(id);
    try {
      if (location != null) await transport.abandonUpload(location);
    } catch (_) {
      // The server expires the incomplete upload.
    }
    try {
      await transport.rpc('media_remove', {
        'room': room,
        'operation': job.operation,
      });
    } catch (_) {
      // The cleanup job releases an expired reservation.
    }
  }

  Future<void> retry(String id) async {
    final job = _jobs[id];
    if (job == null || job.done) return;
    await _save(job.copy(attempts: 0), _generation);
    wake(Duration.zero);
  }

  Future<CloudQuota?> loadQuota() async {
    final room = _room;
    if (room == null) return null;
    final generation = _generation;
    final result = CloudQuota(
      Json.from(await transport.rpc('media_quota', {'room': room}) as Map),
    );
    if (!_current(generation)) return null;
    quota = result;
    _changed();
    return result;
  }

  Future<void> refresh() {
    if (!available) return Future.value();
    final generation = _generation;
    return _sync ??= _drain(generation).whenComplete(() {
      if (_current(generation)) {
        _sync = null;
        _changed();
      }
    });
  }

  Future<void> _drain(int generation) async {
    try {
      await restore();
      for (final job in _jobs.values.toList()) {
        if (!_current(generation)) return;
        if (job.done || job.blocked != null) continue;
        if (job.problem != null && job.retryAt == null) continue;
        if (job.retryAt?.isAfter(DateTime.now()) == true) {
          wake(job.retryAt!.difference(DateTime.now()));
          continue;
        }
        await _send(job, generation);
      }
      problem = null;
    } catch (_) {
      if (_current(generation)) {
        _load = null;
        problem = 'Shared media could not be refreshed.';
      }
    }
  }

  Future<void> _send(MediaJob initial, int generation) async {
    final room = _room!;
    var job = initial;
    bool active() =>
        _current(generation) &&
        _jobs.containsKey(job.id) &&
        !_cancelled.contains(job.id);
    try {
      final ticket = Json.from(
        await transport.rpc('media_reserve', {
          'room': room,
          'operation': job.operation,
          'media_kind': job.kind.name,
          'bytes': job.size,
          'digest': job.digest,
          'thumb': job.thumbSize,
          'thumb_digest': job.thumbDigest,
          'duration': job.durationMs,
        }) as Map,
      );
      if (!active()) return;
      switch (ticket['status']) {
        case 'ready':
          await _complete(job, ticket['id'] as String, generation);
          return;
        case 'quota':
          if (ticket['limit'] is num) {
            quota = CloudQuota({
              'plan': quota?.plan ?? 'free',
              'used': ticket['used'],
              'limit': ticket['limit'],
              'plans': quota?.plans ?? const {},
            });
          }
          await _save(
            job.copy(
              blocked: 'quota',
              problem:
                  'Your couple cloud storage is full. New uploads are paused.',
            ),
            generation,
          );
          return;
        case 'expired':
          await _save(
            job.copy(operation: uuid.v4(), clearLocation: true, attempts: 0),
            generation,
          );
          wake(Duration.zero);
          return;
        case 'busy' || 'rate':
          await _later(job, generation);
          return;
        case 'reserved':
          break;
        default:
          throw const FormatException('Unknown reservation status.');
      }
      final asset = ticket['id'] as String;
      final path = ticket['path'] as String;
      final thumbPath = ticket['thumb_path'] as String?;
      final file = _file(job.id);
      if (!await file.exists()) {
        await _save(
          job.copy(
            blocked: 'invalid',
            problem: 'The prepared copy is missing. Share it again.',
          ),
          generation,
        );
        return;
      }
      var offset = 0;
      var location = job.location;
      if (location != null) {
        final confirmed = await transport.uploadOffset(location);
        if (confirmed == null) {
          location = null;
        } else {
          offset = confirmed;
        }
      }
      var uploaded = false;
      if (location == null) {
        location = await transport.startUpload(path, job.size, job.kind.mime);
        if (location == null) {
          uploaded = true;
        } else {
          job = job.copy(location: location);
          await _save(job, generation);
        }
      }
      if (!uploaded) {
        final reader = await file.open();
        try {
          while (offset < job.size) {
            if (!active()) return;
            _progress[job.id] = offset / job.size;
            _changed();
            await reader.setPosition(offset);
            final chunk = await reader.read(
              min(cloudMediaChunkBytes, job.size - offset),
            );
            final next = await transport.sendChunk(location!, offset, chunk);
            if (next <= offset || next > job.size) {
              throw const FormatException('Upload offset mismatch.');
            }
            offset = next;
          }
        } finally {
          await reader.close();
        }
      }
      if (!active()) return;
      _progress[job.id] = 1;
      _changed();
      if (thumbPath != null) {
        final thumb = _file(job.id, thumb: true);
        if (!await thumb.exists()) {
          throw const FormatException('The prepared preview is missing.');
        }
        await transport.putSmall(
          thumbPath,
          await thumb.readAsBytes(),
          'image/jpeg',
        );
      }
      if (!active()) return;
      switch (await transport.finalize(room, asset)) {
        case MediaVerdict.ready:
          await _complete(job, asset, generation);
        case MediaVerdict.waiting:
          await _later(job, generation);
        case MediaVerdict.expired:
          await _save(
            job.copy(operation: uuid.v4(), clearLocation: true, attempts: 0),
            generation,
          );
          wake(Duration.zero);
        case MediaVerdict.invalid:
          await _save(
            job.copy(
              blocked: 'invalid',
              problem: 'This attachment could not be verified.',
            ),
            generation,
          );
      }
    } catch (_) {
      if (active()) await _later(job, generation);
    } finally {
      if (_current(generation)) {
        _progress.remove(job.id);
        _changed();
      }
    }
  }

  Future<void> _complete(MediaJob job, String asset, int generation) async {
    await _save(job.copy(asset: asset, clearLocation: true), generation);
    await _deleteStaged(job.id);
  }

  Future<void> _later(MediaJob job, int generation) async {
    final attempts = job.attempts + 1;
    final delay = Duration(
      seconds: (2 << attempts.clamp(1, 6)) + _random.nextInt(5),
    );
    await _save(
      job.copy(
        attempts: attempts,
        problem: attempts >= 6
            ? 'Upload paused. Tap Retry to continue.'
            : 'Waiting to retry…',
        retryAt: attempts >= 6 ? null : DateTime.now().add(delay),
      ),
      generation,
    );
    if (attempts < 6 && _current(generation)) wake(delay);
  }

  /// Metadata for finalized assets this couple can read; unknown ids are
  /// simply missing from the result.
  Future<List<CloudMediaInfo>> info(Iterable<String> ids) async {
    final room = _room;
    if (room == null) {
      throw const FormatException('Cloud space is unavailable.');
    }
    final generation = _generation;
    final wanted = ids.toSet();
    final missing = wanted.where((id) => !_info.containsKey(id)).toList();
    for (var start = 0; start < missing.length; start += 40) {
      final rows = await transport.rpc('media_info', {
        'room': room,
        'assets': missing.sublist(start, min(start + 40, missing.length)),
      }) as List;
      if (!_current(generation)) {
        throw const FormatException('Cloud space is unavailable.');
      }
      for (final row in rows) {
        final item = CloudMediaInfo(Json.from(row as Map));
        _info[item.id] = item;
      }
    }
    return [for (final id in ids) ?_info[id]];
  }

  Future<Uint8List> thumbnail(CloudMediaInfo item) async {
    final room = _room;
    final path = item.thumbPath;
    if (room == null || path == null) {
      throw const FormatException('No preview for this attachment.');
    }
    final generation = _generation;
    final cached = _thumbs.remove(item.id);
    if (cached != null) return _thumbs[item.id] = cached;
    final bytes = await (_fetching.putIfAbsent('thumb/${item.id}', () async {
      try {
        return await transport.download(path, item.kind.maxThumbBytes);
      } finally {
        if (_current(generation)) _fetching.remove('thumb/${item.id}');
      }
    })) as Uint8List;
    if (!_current(generation)) {
      throw const FormatException('Cloud space is unavailable.');
    }
    _thumbs[item.id] = bytes;
    while (_thumbs.length > 40) {
      _thumbs.remove(_thumbs.keys.first);
    }
    return bytes;
  }

  /// A downloaded copy in the eviction-bounded cache. Cache files are not
  /// originals and may disappear; local Memories keep their own files.
  Future<File> original(CloudMediaInfo item) async {
    final room = _room;
    if (room == null) {
      throw const FormatException('Cloud space is unavailable.');
    }
    final generation = _generation;
    final target = File(
      p.join(_cached.path, '${item.id}.${item.kind.extension}'),
    );
    if (await target.exists() && await target.length() == item.bytes) {
      await target.setLastModified(DateTime.now());
      return target;
    }
    return (await _fetching.putIfAbsent('file/${item.id}', () async {
      try {
        final bytes = await transport.download(item.path, item.kind.maxBytes);
        if (!_current(generation)) {
          throw const FormatException('Cloud space is unavailable.');
        }
        await _cached.create(recursive: true);
        await target.writeAsBytes(bytes, flush: true);
        await _evict();
        return target;
      } finally {
        if (_current(generation)) _fetching.remove('file/${item.id}');
      }
    })) as File;
  }

  Future<void> _evict({int budget = 300 * 1000 * 1000}) async {
    if (!await cache.exists()) return;
    final files = <File, FileStat>{};
    await for (final entity in cache.list(recursive: true)) {
      if (entity is File) files[entity] = await entity.stat();
    }
    var total = files.values.fold<int>(0, (sum, stat) => sum + stat.size);
    final oldest = files.keys.toList()
      ..sort((a, b) => files[a]!.modified.compareTo(files[b]!.modified));
    for (final file in oldest) {
      if (total <= budget) break;
      total -= files[file]!.size;
      await file.delete();
    }
  }

  /// The approved Photobooth print of this couple (shared photo storage).
  Future<Uint8List> boothPrint(String print) async {
    final room = _room;
    if (room == null) {
      throw const FormatException('Cloud space is unavailable.');
    }
    final generation = _generation;
    final bytes = await transport.downloadPhoto('$room/$print.jpg');
    if (!_current(generation)) {
      throw const FormatException('Cloud space is unavailable.');
    }
    return bytes;
  }

  /// Removes one of the caller's finalized assets from the cloud. Its bytes
  /// stay charged until cleanup deletes the object.
  Future<bool> remove(String asset) async {
    final room = _room;
    if (room == null) return false;
    final removed =
        await transport.rpc('media_remove', {'room': room, 'asset': asset}) ==
        true;
    _info.remove(asset);
    _thumbs.remove(asset);
    if (removed) unawaited(loadQuota().catchError((Object _) => null));
    return removed;
  }

  /// Clears everything visible for the current scope, for example after a
  /// Realtime hint about removed media.
  void hint() {
    _info.clear();
    _changed();
  }

  @override
  void dispose() {
    _closed = true;
    scope(null, null);
    super.dispose();
  }
}
