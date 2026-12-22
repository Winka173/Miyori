import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive_io.dart' hide Sha256;
import 'package:cryptography/cryptography.dart';
import 'package:path/path.dart' as p;

import 'backup_crypto.dart';
import 'backup_preferences.dart';
import 'couple_journal.dart';
import 'challenges.dart';
import 'coupons.dart';
import 'date_ideas.dart';
import 'domain.dart';
import 'expenses.dart';
import 'firsts.dart';
import 'letters_capsules.dart';
import 'partner_care.dart';
import 'passport.dart';
import 'playlist.dart';
import 'relationship_book.dart';
import 'scrapbook.dart';
import 'storage.dart';
import 'virtual_gifts.dart';
import 'voice.dart';
import 'cloud_avatar.dart';

enum PackagePurpose { backup, transfer }

const transferableKinds = {
  'journal',
  'memory',
  'goal',
  'event',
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
  voiceNoteKind,
  challengeKind,
  scrapbookKind,
  avatarKind,
  'checkin',
  'letter',
  'capsule',
  'ping',
  'daily_answer',
  'booth',
  'booth_frame',
};

const _supportedKinds = {
  ...transferableKinds,
  'space',
  'profile',
  privateCareKind,
  'album',
  'date_idea',
  dateJarKind,
  'availability',
  'booth_local',
  'booth_template',
  'comment',
  'contribution',
  'galaxy',
  'letter_template',
  'location',
  'opened',
  'reaction',
  'response',
  relationshipBookKind,
  'star',
  'tree',
};

final _id = RegExp(r'^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$');
bool isRecordId(String value) => _id.hasMatch(value);

bool canTransfer(Entry entry) =>
    transferableKinds.contains(entry.kind) &&
    !entry.isPrivate &&
    (entry.kind != couponKind ||
        !entry.deleted && entry.data['status'] != 'draft') &&
    (entry.kind != virtualGiftKind || !entry.deleted) &&
    (entry.kind != voiceNoteKind || !entry.deleted) &&
    entry.data['sealed'] != true;

/// Whether a full encrypted backup made by [me] keeps [entry]. Private
/// entries (a private Voice Diary entry and its recording included) go in
/// only for their owner; the partner's private entries never do.
bool canBackUp(Entry entry, String me) => !entry.isPrivate || entry.owner == me;

bool canSendTransfer(Entry entry, String author) =>
    canTransfer(entry) &&
    ((entry.kind != partnerCareKind &&
            entry.kind != virtualGiftKind &&
            entry.kind != voiceNoteKind &&
            entry.kind != avatarKind) ||
        entry.owner == author);

class PackageData {
  const PackageData({
    required this.purpose,
    required this.spaceId,
    required this.author,
    this.recipient,
    required this.entries,
    required this.conflicts,
    required this.preferences,
    this.drafts = const {},
    required this.media,
    required this.staging,
  });
  final PackagePurpose purpose;
  final String? spaceId, author, recipient;
  final List<Entry> entries, conflicts;
  final Json preferences;

  /// Unfinished work of the editors (`draft/...`), backups only.
  final Json drafts;
  final Map<String, String> media;
  final Directory staging;

  Future<void> dispose() => staging.delete(recursive: true);
}

/// Packages the partner opens keep format 2, which every version reads.
/// Backups are format 3: all preferences worth keeping, drafts and photos no
/// entry refers to. Format 1 (plain) and 2 backups can still be opened.
const _transferFormat = 2, _backupFormat = 3;

Future<File> writePackage({
  required Vault vault,
  required Directory working,
  required String password,
  required PackagePurpose purpose,
  required String spaceId,
  required String author,
  String? recipient,
  required List<Entry> entries,
  List<Entry> conflicts = const [],
  Json preferences = const {},
  Json drafts = const {},
}) async {
  final isTransfer = purpose == PackagePurpose.transfer;
  if (entries.isEmpty ||
      (isTransfer &&
          (entries.any((e) => !canSendTransfer(e, author)) ||
              conflicts.isNotEmpty ||
              preferences.isNotEmpty ||
              drafts.isNotEmpty))) {
    throw const FormatException('Select eligible entries to export.');
  }
  final kept = restorablePreferences(preferences);
  final files = <String, String>{};
  var expandedBytes = 0;
  for (final name in {
    ...[...entries, ...conflicts].expand((e) => e.media),
    ...looseMedia(kept, drafts).where(_mediaName),
  }) {
    final attachment = vault.file(name);
    if (await attachment.exists()) {
      final size = await attachment.length();
      if (size > Vault.maxAttachmentBytes) {
        throw const FormatException('An attachment exceeds the export limit.');
      }
      expandedBytes += size;
      files[name] = attachment.path;
    } else if (isTransfer) {
      throw const FormatException('A selected attachment is missing.');
    }
  }
  final manifest = jsonEncode({
    'format': isTransfer ? _transferFormat : _backupFormat,
    'purpose': purpose.name,
    'space': spaceId,
    'author': author,
    'recipient': ?recipient,
    'entries': entries.map((e) => e.toJson()).toList(),
    'conflicts': conflicts.map((e) => e.toJson()).toList(),
    'preferences': kept,
    if (drafts.isNotEmpty) 'drafts': drafts,
  });
  final manifestBytes = utf8.encode(manifest).length;
  if (manifestBytes > _manifestLimit ||
      expandedBytes + manifestBytes > BackupCrypto.maxBytes) {
    throw const FormatException(
      'This package exceeds 512 MB. Export smaller selections of memories.',
    );
  }
  final zip = p.join(working.path, 'content.zip');
  final filename = isTransfer ? 'miyori-share' : 'miyori-backup';
  final target = p.join(
    working.path,
    '$filename-${dayKey(DateTime.now())}.miyori',
  );
  try {
    await Isolate.run(() {
      final writer = ZipFileEncoder()..create(zip);
      try {
        writer.addArchiveFile(ArchiveFile.string('miyori.json', manifest));
        for (final file in files.entries) {
          writer.addFileSync(File(file.value), 'media/${file.key}', 0);
        }
      } finally {
        writer.closeSync();
      }
    });
    await BackupCrypto.seal(zip, target, password);
    return File(target);
  } finally {
    final raw = File(zip);
    if (await raw.exists()) await raw.delete();
  }
}

const _manifestLimit = 12 * 1024 * 1024;

Future<PackageData> readPackage(
  String source,
  Directory working, {
  required String? password,
}) async {
  final staging = await working.createTemp('miyori-import-');
  final zip = p.join(staging.path, 'content.zip');
  var validated = false;
  try {
    final encrypted = await BackupCrypto.isEncrypted(source);
    if (encrypted) {
      if (password == null) {
        throw const FormatException('Enter the passphrase.');
      }
      await BackupCrypto.open(source, zip, password);
    }
    final archivePath = encrypted ? zip : source;
    final result = await Isolate.run(
      () => _extract(archivePath, staging, encrypted: encrypted),
    );
    validated = true;
    return result;
  } on TypeError {
    throw const FormatException('The Miyori package contains invalid records.');
  } finally {
    final raw = File(zip);
    if (await raw.exists()) await raw.delete();
    if (!validated) await staging.delete(recursive: true);
  }
}

PackageData _extract(
  String source,
  Directory staging, {
  required bool encrypted,
}) {
  final stream = InputFileStream(source);
  try {
    if (stream.length > BackupCrypto.maxBytes) {
      throw const FormatException('This file is larger than the import limit.');
    }
    final archive = ZipDecoder().decodeStream(stream);
    var expanded = 0;
    final names = <String>{};
    for (final file in archive.files) {
      expanded += file.size;
      if (expanded > BackupCrypto.maxBytes ||
          file.size < 0 ||
          !names.add(file.name) ||
          (!file.isFile) ||
          file.name != 'miyori.json' && !_safeMediaPath(file.name)) {
        throw const FormatException('Invalid or oversized Miyori archive.');
      }
    }
    final manifest = archive.findFile('miyori.json');
    if (manifest == null || manifest.size > _manifestLimit) {
      throw const FormatException(
        'Miyori could not find the package manifest.',
      );
    }
    final raw = Json.from(jsonDecode(utf8.decode(manifest.content)) as Map);
    final format = raw['format'];
    if (encrypted
        ? format != _transferFormat && format != _backupFormat
        : format != 1) {
      throw const FormatException('This Miyori backup version is unsupported.');
    }
    final purpose = format == 1
        ? PackagePurpose.backup
        : PackagePurpose.values
              .where((e) => e.name == raw['purpose'])
              .firstOrNull;
    final space = raw['space'] as String?;
    final author = raw['author'] as String?;
    final recipient = raw['recipient'] as String?;
    if (recipient != null &&
        (!isRecordId(recipient) || purpose != PackagePurpose.transfer)) {
      throw const FormatException('The intended device is invalid.');
    }
    if (purpose == null ||
        format == _backupFormat && purpose != PackagePurpose.backup ||
        format != 1 &&
            (space == null ||
                author == null ||
                !isRecordId(space) ||
                !isRecordId(author))) {
      throw const FormatException('This package has an invalid source.');
    }
    final entries = _entries(raw['entries'] as List);
    final conflicts = _entries(raw['conflicts'] as List? ?? const []);
    final settings = restorablePreferences(
      Json.from(raw['preferences'] as Map? ?? const {}),
    );
    final drafts = Json.from(raw['drafts'] as Map? ?? const {});
    if (!validDrafts(drafts) ||
        looseMedia(settings, drafts).any((name) => !_mediaName(name))) {
      throw const FormatException(
        'The archive contains an invalid Miyori record.',
      );
    }
    if (purpose == PackagePurpose.transfer &&
        (entries.any((e) => !canTransfer(e)) ||
            conflicts.isNotEmpty ||
            (raw['preferences'] as Map? ?? const {}).isNotEmpty ||
            drafts.isNotEmpty)) {
      throw const FormatException(
        'This transfer contains data that cannot be shared.',
      );
    }
    final media = <String, String>{};
    final referenced = {
      ...[...entries, ...conflicts].expand((e) => e.media),
      ...looseMedia(settings, drafts),
    };
    if (encrypted &&
        names.any(
          (name) =>
              name != 'miyori.json' && !referenced.contains(name.substring(6)),
        )) {
      throw const FormatException(
        'This package contains unreferenced attachments.',
      );
    }
    for (final name in referenced) {
      final file = archive.findFile('media/$name');
      if (file == null && purpose == PackagePurpose.backup) continue;
      if (file == null || file.size > Vault.maxAttachmentBytes) {
        throw const FormatException(
          'The package has a missing or oversized attachment.',
        );
      }
      final path = p.join(staging.path, name);
      final output = OutputFileStream(path);
      try {
        file.writeContent(output);
      } finally {
        output.closeSync();
      }
      if (File(path).lengthSync() != file.size) {
        throw const FormatException('An attachment is incomplete.');
      }
      media[name] = path;
    }
    return PackageData(
      purpose: purpose,
      spaceId: space,
      author: author,
      recipient: recipient,
      entries: entries,
      conflicts: conflicts,
      preferences: settings,
      drafts: drafts,
      media: media,
      staging: staging,
    );
  } finally {
    stream.closeSync();
  }
}

bool _safeMediaPath(String path) =>
    path.startsWith('media/') && _mediaName(path.substring(6));

bool _mediaName(String name) {
  final dot = name.indexOf('.');
  return dot == 36 &&
      isRecordId(name.substring(0, dot)) &&
      RegExp(r'^[a-z0-9]{1,8}$').hasMatch(name.substring(dot + 1));
}

List<Entry> _entries(List raw) {
  final seen = <String>{};
  return raw.map((value) {
    final e = Entry.fromJson(Json.from(value as Map));
    if (!isRecordId(e.id) ||
        !isRecordId(e.owner) ||
        !isRecordId(e.operation) ||
        !seen.add(e.id) ||
        !_supportedKinds.contains(e.kind) ||
        (e.kind == 'playlist' &&
            (!validPlaylist(e.data) || e.media.isNotEmpty)) ||
        !{'shared', 'private'}.contains(e.scope) ||
        e.ancestors.length > 32 ||
        e.ancestors.any((id) => !isRecordId(id)) ||
        e.media.any((name) => !_mediaName(name)) ||
        e.data['title'] != null && e.data['title'] is! String ||
        e.data['body'] != null && e.data['body'] is! String ||
        e.data['date'] != null &&
            !(e.kind == 'goal' && e.data['date'] == '') &&
            !_validCivilDate(e.data['date']) ||
        !_validPayload(e)) {
      throw const FormatException(
        'The archive contains an invalid Miyori record.',
      );
    }
    return e;
  }).toList();
}

bool _validCivilDate(Object? value) {
  if (value is! String || value.length != 10) return false;
  final date = DateTime.tryParse(value);
  return date != null && dayKey(date) == value;
}

bool _validPayload(Entry e) {
  final data = e.data;
  if (data['sealed'] == true) return true; // Previously redacted legacy rows.
  switch (e.kind) {
    case virtualGiftKind:
      return validVirtualGift(data);
    case avatarKind:
      return !e.isPrivate && e.media.isEmpty && validAvatar(data);
    case scrapbookKind:
      return validScrapbook(data);
    case relationshipBookKind:
      return e.isPrivate && e.media.isEmpty && validBookLayout(data);
    case challengeKind:
      return !e.isPrivate && e.media.isEmpty && validChallenge(data);
    case voiceNoteKind:
      return !e.isPrivate && validVoiceNote(data);
    case privateCareKind:
      return e.isPrivate &&
          e.media.isEmpty &&
          validPartnerCare(data, private: true);
    case partnerCareKind:
      return !e.isPrivate && e.media.isEmpty && validPartnerCare(data);
    case passportKind:
      return validPassport(data);
    case couponKind:
      return e.media.isEmpty &&
          (erasedCoupon(e) || !e.deleted && validCoupon(data));
    case firstMomentKind:
      return validFirstMoment(data);
    case 'expense':
      return e.media.isEmpty && validExpense(data);
    case 'letter':
      return validLetter(data);
    case 'capsule':
      return validCapsule(data);
    case 'journal':
      return validJournal(e);
    case 'profile':
      return data['avatar'] == null || data['avatar'] is Map;
    case 'location':
      final lat = data['lat'], lon = data['lon'];
      return e.deleted ||
          lat is num && lon is num && lat.abs() <= 90 && lon.abs() <= 180;
    case 'booth':
    case 'booth_local':
      final frames = data['frames'];
      if (frames is! int ||
          frames < 2 ||
          frames > 8 ||
          frames.isOdd ||
          !SessionPhase.values.any((phase) => phase.name == data['phase']) ||
          DateTime.tryParse(data['expires'] as String? ?? '') == null) {
        return false;
      }
      return ['first', 'second'].every(
            (key) => (data[key] as List? ?? const []).every(e.media.contains),
          ) &&
          (data['result'] == null || e.media.contains(data['result']));
    default:
      return true;
  }
}

Future<bool> sameAttachment(File a, File b) async {
  if (await a.length() != await b.length()) return false;
  Future<Hash> digest(File file) async {
    final sink = Sha256().newHashSink();
    await for (final bytes in file.openRead()) {
      sink.add(bytes);
    }
    sink.close();
    return sink.hash();
  }

  return await digest(a) == await digest(b);
}
