import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/enums.dart';

import 'backup.dart';
import 'backup_preferences.dart';
import 'cloud_plans.dart';
import 'coupons.dart';
import 'domain.dart';
import 'partner_care.dart';
import 'passport.dart';
import 'profile.dart';
import 'relationship_book.dart';
import 'scrapbook.dart';
import 'storage.dart';
import 'tree_growth.dart';
import 'virtual_gifts.dart';
import 'voice.dart';
import 'cloud_avatar.dart';

typedef ImportResult = ({int applied, int unchanged, int conflicts});

/// The partner's figure shown during setup, kept until they share their own.
const partnerLookSetting = 'partnerLook';

class World extends ChangeNotifier {
  World(this.vault);
  final Vault vault;
  final Map<String, Entry> _items = {};
  CloudPlans? _cloudPlans;
  final Map<String, Entry> conflicts = {};
  late String localId;
  Timer? _timer;
  Future<void> _tail = Future.value();
  final Json preferences = {};

  String get me => localId;
  String? get language => switch (preferences['language']) {
    'vi' => 'vi',
    'en' => 'en',
    _ => null,
  };
  String? get exchangePeer => preferences['exchangePeer'] as String?;
  bool get exists => space != null;
  Entry? get space => list('space').firstOrNull;
  String get relationshipStart {
    final ledger = _cloudPlans;
    final row = ledger?.row(ledger.couple);
    if (row?.entry.kind == 'counter') {
      final current = row!.conflict ?? (row.failed ? null : row.entry);
      if (current != null && !current.deleted) return current.date;
    }
    return space?.date ?? '';
  }

  Entry? get profile =>
      list('profile').where((entry) => entry.owner == me).firstOrNull;
  Entry? get partner =>
      list('profile').where((entry) => entry.owner != me).firstOrNull;
  String get myName => profile?.title ?? 'You';
  String get partnerName =>
      partner?.title ?? (profile?.data['partner'] as String? ?? 'Your partner');

  /// The couple's relationship title. [defaultSpaceTitle] means "not set".
  String get spaceTitle {
    final title = space?.title.trim() ?? '';
    return title.isEmpty ? defaultSpaceTitle : title;
  }

  Future<Entry> renameSpace(String title) async {
    final current = space;
    final clean = cleanSpaceTitle(title);
    if (current == null) throw StateError('This device has no space yet.');
    if (clean == null) {
      throw const FormatException('Use up to 60 characters for the name.');
    }
    return save(
      'space',
      {'title': clean},
      id: current.id,
      merge: true,
      expectedOperation: current.operation,
    );
  }

  bool _visible(Entry e) => !e.isPrivate || e.owner == me;

  void showCloudPlans(CloudPlans? plans) {
    if (identical(_cloudPlans, plans)) return;
    _cloudPlans = plans;
    notifyListeners();
  }

  void refreshCloudPlans(CloudPlans plans) {
    if (identical(_cloudPlans, plans)) notifyListeners();
  }

  Entry? entry(String id) {
    final item = _cloudPlans?.row(id)?.entry ?? _items[id];
    return item == null || !_visible(item) ? null : item;
  }

  List<Entry> list(
    String kind, {
    bool trash = false,
    bool includeCloud = true,
  }) =>
      [
            ..._items.values.where(
              (item) => !includeCloud || _cloudPlans?.row(item.id) == null,
            ),
            if (includeCloud) ...?_cloudPlans?.rows.map((row) => row.entry),
          ]
          .where((e) => e.kind == kind && e.deleted == trash && _visible(e))
          .toList()
        ..sort((a, b) {
          final byDate = b.date.compareTo(a.date);
          return byDate == 0 ? b.updated.compareTo(a.updated) : byDate;
        });

  Future<T> _serial<T>(Future<T> Function() work) {
    final next = _tail.then((_) => work());
    _tail = next.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return next;
  }

  Future<void> initialize({bool tick = true}) async {
    localId = await vault.setting('localId', '');
    if (localId.isEmpty) {
      localId = uuid.v4();
      await vault.commit(settings: {'localId': localId});
    }
    preferences.addAll(await vault.setting('preferences', <String, dynamic>{}));
    final stored = await vault.readAll();
    final legacyRoom = await vault.setting('room', '');
    if (legacyRoom.isEmpty) {
      _items.addEntries(stored.map((e) => MapEntry(e.id, e)));
      conflicts.addEntries(
        (await vault.readAll('conflicts')).map((e) => MapEntry(e.id, e)),
      );
    } else {
      await _keepLegacyLocalData(stored);
    }
    final grown = addGrowth(preferences, _items.values, space, DateTime.now());
    if (!identical(grown, preferences)) {
      await vault.commit(settings: {'preferences': grown});
      _applyPreferences(grown);
    }
    if (tick) {
      _timer = Timer.periodic(const Duration(minutes: 1), (_) => refreshDate());
    }
  }

  Future<void> _keepLegacyLocalData(List<Entry> stored) async {
    final oldAuthor = await vault.setting('account', '');
    final kept = stored
        .where((e) => e.owner == oldAuthor || e.kind == 'space')
        .map(
          (e) => Entry.fromJson({
            ...e.toJson(),
            'owner': localId,
            'dirty': false,
            'data': {...e.data}..remove('_uploaders'),
          }),
        )
        .toList();
    final nextPrefs = {...preferences, 'legacyLocalUpgrade': true}
      ..remove('widget');
    await vault.commit(
      clearEntries: true,
      entries: kept,
      settings: {
        'room': '',
        'account': '',
        'people': <String>[],
        'syncCursor': 0,
        'syncWriteFailures': <String, dynamic>{},
        'preferences': nextPrefs,
      },
    );
    _items.addEntries(kept.map((e) => MapEntry(e.id, e)));
    preferences
      ..clear()
      ..addAll(nextPrefs);
  }

  void refreshDate() {
    notifyListeners();
    final now = DateTime.now();
    if (identical(
      addGrowth(preferences, list('milestone'), space, now),
      preferences,
    )) {
      return;
    }
    unawaited(
      _serial(() async {
        final grown = addGrowth(preferences, list('milestone'), space, now);
        if (identical(grown, preferences)) return;
        await vault.commit(settings: {'preferences': grown});
        _applyPreferences(grown);
        notifyListeners();
      }).catchError((Object _) {
        // Another scheduler pass can retry the award once storage is available.
      }),
    );
  }

  String singleton(String kind, [String part = '']) =>
      uuid.v5(Namespace.url.value, 'miyori:$localId:$kind:$part');

  Future<void> setting(String name, Object value) => _serial(() async {
    final next = {...preferences, name: value};
    await vault.commit(settings: {'preferences': next});
    preferences[name] = value;
    notifyListeners();
  });

  Future<Entry> save(
    String kind,
    Json data, {
    String? id,
    bool? personal,
    DateTime? releaseAt,
    bool deleted = false,
    bool replaceRelease = false,
    bool merge = false,
    String? expectedOperation,
    bool createOnly = false,
  }) => _serial(() async {
    final plans = _cloudPlans;
    final shared = id == null ? null : plans?.row(id)?.entry;
    final existing = shared ?? (id == null ? null : _items[id]);
    if (createOnly && existing != null) return existing;
    if (kind == virtualGiftKind) {
      final values = {if (merge) ...?existing?.data, ...data};
      if (existing != null && existing.owner != me ||
          !validVirtualGift(values) ||
          releaseAt != null ||
          existing?.isPrivate == false && !deleted) {
        throw const FormatException('Only the sender can change this gift.');
      }
    }
    if (kind == avatarKind &&
        (existing != null && existing.owner != me ||
            !deleted &&
                !validAvatar({if (merge) ...?existing?.data, ...data}) ||
            releaseAt != null)) {
      throw const FormatException('Only the owner can change this avatar.');
    }
    if (kind == relationshipBookKind &&
        (existing != null && existing.owner != me ||
            (personal ?? existing?.isPrivate ?? false) != true ||
            !deleted &&
                !validBookLayout({if (merge) ...?existing?.data, ...data}) ||
            releaseAt != null)) {
      throw const FormatException('This book layout could not be saved.');
    }
    if (kind == scrapbookKind &&
        !deleted &&
        !validScrapbook({if (merge) ...?existing?.data, ...data})) {
      throw const FormatException('This page could not be saved.');
    }
    if (kind == voiceNoteKind && !deleted) {
      final values = {if (merge) ...?existing?.data, ...data};
      if (existing != null && existing.owner != me ||
          !validVoiceNote(values) ||
          releaseAt != null) {
        throw const FormatException(
          'Only the sender can change this voice note.',
        );
      }
    }
    if (kind == privateCareKind || kind == partnerCareKind) {
      final values = {if (merge) ...?existing?.data, ...data};
      final private = kind == privateCareKind;
      if (existing != null && existing.owner != me ||
          (personal ?? existing?.isPrivate ?? false) != private ||
          !validPartnerCare(values, private: private, cloud: shared != null) ||
          releaseAt != null) {
        throw const FormatException(
          'Only the profile owner can change these details.',
        );
      }
    }
    if (kind == passportKind &&
        !validPassport({
          if (merge) ...?existing?.data,
          ...data,
        }, cloud: shared != null)) {
      throw const FormatException('Check the date and the place details.');
    }
    if (kind == couponKind) {
      final values = {if (merge) ...?existing?.data, ...data};
      final now = shared == null ? DateTime.now() : DateTime.now().toUtc();
      final status = CouponStatus.read(existing?.data['status']);
      final valid = existing == null
          ? validCoupon(values) &&
                values['status'] == 'draft' &&
                personal == true
          : deleted
          ? shared == null &&
                existing.owner == me &&
                status == CouponStatus.archived &&
                !merge &&
                data.length == 1 &&
                data['purged'] == true
          : couponCanChange(
                  existing.data,
                  values,
                  issuer: existing.owner == me,
                  now: now,
                  synced: shared != null,
                ) &&
                // What was never sent comes back as a draft, nothing else does.
                (status != CouponStatus.archived ||
                    existing.isPrivate == (values['status'] == 'draft'));
      if (!valid || releaseAt != null) {
        throw const FormatException(
          'This coupon cannot change to the requested status.',
        );
      }
    }
    if (shared != null) {
      if (shared.kind != kind || personal == true || releaseAt != null) {
        throw const FormatException('This cloud plan must stay shared.');
      }
      return plans!.stage(
        shared,
        {if (merge) ...shared.data, ...data},
        deleted: deleted,
        expectedOperation: expectedOperation,
      );
    }
    if (expectedOperation != null && existing?.operation != expectedOperation) {
      throw const FormatException(
        'This entry changed. Reopen it to edit the latest version.',
      );
    }
    if (existing != null && (existing.kind != kind || !_visible(existing))) {
      throw const FormatException('This entry cannot be edited.');
    }
    if (existing != null &&
        existing.owner != me &&
        personal != null &&
        personal != existing.isPrivate) {
      throw const FormatException('Only the author can change visibility.');
    }
    final next = Entry(
      id: id ?? uuid.v4(),
      kind: kind,
      owner: existing?.owner ?? me,
      data: {if (merge) ...?existing?.data, ...data}..remove('_uploaders'),
      scope: (personal ?? existing?.isPrivate ?? false) ? 'private' : 'shared',
      releaseAt: replaceRelease ? releaseAt : releaseAt ?? existing?.releaseAt,
      deleted: deleted,
      operation: uuid.v4(),
      updated: DateTime.now().toUtc(),
      revision: (existing?.revision ?? 0) + 1,
      ancestors: _ancestors([?existing]),
      dirty: false,
    );
    var grown = addGrowth(
      preferences,
      [next],
      kind == 'space' ? next : space,
      next.updated.toLocal(),
    );
    if (kind == couponKind && existing != null) {
      // Remembered so that bringing it back does not make a used one new.
      final was = 'couponBefore/${next.id}';
      if (next.data['status'] == 'archived') {
        grown = {...grown, was: existing.data['status'] as String};
      } else if (grown.containsKey(was)) {
        grown = {...grown}..remove(was);
      }
    }
    await vault.commit(
      entries: [next],
      settings: {if (!identical(grown, preferences)) 'preferences': grown},
    );
    _applyPreferences(grown);
    _items[next.id] = next;
    notifyListeners();
    return next;
  });

  Future<Entry> update(Entry value, Json patch) =>
      save(value.kind, patch, id: value.id, merge: true);

  /// Recoverable trash for goals, events, check-ins and milestones. Purged
  /// tombstones and hidden cloud tombstones are left out.
  List<Entry> trashed(String kind) => list(kind, trash: true)
      .where(
        (e) =>
            e.data['purged'] != true &&
            preferences['trashHidden/${e.id}'] != true,
      )
      .toList();

  /// Puts back [before] after [after] replaced it (undo or restore from
  /// trash). Fails if the entry changed again in the meantime.
  Future<Entry> revert(Entry before, {required Entry after}) => save(
    before.kind,
    before.data,
    id: before.id,
    deleted: before.deleted,
    expectedOperation: after.operation,
  );

  Future<Entry> restoreFromTrash(Entry deleted) => save(
    deleted.kind,
    deleted.data,
    id: deleted.id,
    expectedOperation: deleted.operation,
  );

  /// Deletes forever: local content is replaced by an empty tombstone so a
  /// partner's import also drops it. A cloud tombstone is only hidden here;
  /// its shared content was already removed when it was deleted.
  Future<void> purge(Entry deleted) async {
    if (!deleted.deleted) throw StateError('Move the entry to trash first.');
    if (_cloudPlans?.row(deleted.id) != null) {
      await setting('trashHidden/${deleted.id}', true);
      return;
    }
    await save(
      deleted.kind,
      {'purged': true},
      id: deleted.id,
      deleted: true,
      expectedOperation: deleted.operation,
    );
  }

  /// Coupons in Archived, without those deleted from this phone.
  bool couponShown(Entry item) =>
      item.data['status'] != 'archived' ||
      preferences['trashHidden/${item.id}'] != true;

  /// Takes a coupon out of Archived. One that lives in Cloud space stays
  /// archived there and on the partner's phone, so its words come back as a
  /// new draft and the old one leaves the list.
  Future<Entry> bringBackCoupon(Entry item) async {
    if (_cloudPlans?.row(item.id) == null) {
      return save(
        couponKind,
        {
          'status': item.isPrivate
              ? 'draft'
              : preferences['couponBefore/${item.id}'] == 'redeemed'
              ? 'redeemed'
              : 'available',
        },
        id: item.id,
        merge: true,
        expectedOperation: item.operation,
      );
    }
    if (item.owner != me || item.data['status'] != 'archived') {
      throw const FormatException(
        'This coupon cannot change to the requested status.',
      );
    }
    final expired =
        couponStatus({...item.data, 'status': 'available'}, DateTime.now()) ==
        CouponStatus.expired;
    final draft = await save(couponKind, {
      ...item.data,
      'status': 'draft',
      if (expired) 'expiry': '',
    }, personal: true);
    await setting('trashHidden/${item.id}', true);
    return draft;
  }

  /// Deletes an archived coupon. The server and the partner keep theirs
  /// archived, so one from Cloud space or from the partner only leaves this
  /// phone's list; an own one is emptied.
  Future<void> deleteCoupon(Entry item) async {
    if (item.data['status'] != 'archived') {
      throw const FormatException(
        'This coupon cannot change to the requested status.',
      );
    }
    if (_cloudPlans?.row(item.id) != null || item.owner != me) {
      await setting('trashHidden/${item.id}', true);
      return;
    }
    await save(
      couponKind,
      {'purged': true},
      id: item.id,
      deleted: true,
      expectedOperation: item.operation,
    );
  }

  Future<void> localSpace(
    String name,
    String partner,
    DateTime start, {
    String? photo,
    Json? avatar,
    Json? partnerLook,
  }) => _serial(() async {
    if (exists || _items.isNotEmpty) {
      throw StateError('This device already has a space.');
    }
    final now = DateTime.now().toUtc();
    final entries = [
      Entry(
        id: singleton('space'),
        kind: 'space',
        owner: me,
        data: {'title': defaultSpaceTitle, 'date': dayKey(start)},
        updated: now,
        operation: uuid.v4(),
        dirty: false,
      ),
      Entry(
        id: singleton('profile', me),
        kind: 'profile',
        owner: me,
        data: {
          'title': name,
          'partner': partner,
          'avatar': Json.from(avatar ?? const {'skin': 0}),
          'media': [?photo],
        },
        updated: now,
        operation: uuid.v4(),
        dirty: false,
      ),
    ];
    var grown = addGrowth(preferences, entries, entries.first, now.toLocal());
    if (partnerLook != null) {
      grown = {...grown, partnerLookSetting: partnerLook};
    }
    await vault.commit(
      entries: entries,
      deleteSettings: ['draft/onboarding'],
      settings: {if (!identical(grown, preferences)) 'preferences': grown},
    );
    _applyPreferences(grown);
    _items.addEntries(entries.map((e) => MapEntry(e.id, e)));
    notifyListeners();
  });

  Future<void> writeDraft(String key, String owner, Json? data) =>
      _serial(() async {
        if (owner != me ||
            !key.startsWith('draft/') ||
            (key == 'draft/onboarding' && exists)) {
          return;
        }
        if (data == null) {
          await vault.commit(deleteSettings: [key]);
        } else {
          await vault.commit(settings: {key: data});
        }
      });

  Future<void> eraseLocal() => _serial(() async {
    final plans = _cloudPlans;
    plans?.close();
    _cloudPlans = null;
    if (plans != null) await plans.idle;
    final newAuthor = uuid.v4();
    await vault.commit(
      clearEntries: true,
      clearSettings: true,
      settings: {'localId': newAuthor, 'preferences': <String, dynamic>{}},
    );
    localId = newAuthor;
    _items.clear();
    conflicts.clear();
    preferences.clear();
    notifyListeners();
    await vault.cleanMedia({});
  });

  /// Writes everything this device keeps for its owner into one encrypted
  /// file: entries, conflicts, preferences, drafts and their attachments.
  Future<File> writeBackup({
    required Directory working,
    required String password,
  }) async {
    final home = space;
    if (home == null) throw const FormatException('Create a space first.');
    final drafts = await vault.settingsWithPrefix('draft/')
      ..remove('draft/onboarding');
    return writePackage(
      vault: vault,
      working: working,
      password: password,
      purpose: PackagePurpose.backup,
      spaceId: home.id,
      author: me,
      entries: [
        for (final entry in await vault.readAll())
          if (canBackUp(entry, me)) entry,
      ],
      conflicts: conflicts.values.toList(),
      preferences: {...preferences},
      drafts: {
        for (final MapEntry(:key, :value) in drafts.entries)
          if (validDrafts({key: value})) key: value,
      },
    );
  }

  Future<ImportResult> importPackage(PackageData archive) => _serial(() async {
    final backup = archive.purpose == PackagePurpose.backup;
    final fresh = _items.isEmpty;
    if (fresh && !backup) {
      throw const FormatException(
        'Create your local space before importing shared items.',
      );
    }
    if (backup &&
        !fresh &&
        (space?.id != archive.spaceId || me != archive.author)) {
      throw const FormatException(
        'This backup belongs to another space or device owner. Import a shared package here, or restore this backup on a fresh installation.',
      );
    }

    if (!backup) {
      final peer = archive.author;
      final blocked = preferences['blockedExchanges'] as List? ?? const [];
      if (peer == null ||
          peer == me ||
          blocked.contains(peer) ||
          (exchangePeer != null && exchangePeer != peer) ||
          (archive.recipient != null && archive.recipient != me) ||
          archive.entries.any((e) => e.owner != me && e.owner != peer)) {
        throw const FormatException(
          'This package belongs to a different partner or device.',
        );
      }
    }
    final newAuthor = backup && fresh ? archive.author ?? me : me;
    final changed = <Entry>[];
    final competing = <Entry>[];
    final cleared = <String>[];
    final visible = archive.entries.where(
      (e) => !e.isPrivate || e.owner == newAuthor || archive.author == null,
    );
    for (final original in visible) {
      if (!backup &&
          (original.kind == partnerCareKind ||
              original.kind == virtualGiftKind ||
              original.kind == voiceNoteKind ||
              original.kind == avatarKind) &&
          original.owner != archive.author) {
        throw const FormatException(
          'Only the original author can send this item.',
        );
      }
      if (!backup && !canTransfer(original)) {
        throw const FormatException('This transfer includes personal content.');
      }
      final incoming = Entry.fromJson({
        ...original.toJson(),
        'owner': archive.author == null ? newAuthor : original.owner,
        'dirty': false,
        'data': {...original.data}..remove('_uploaders'),
      });
      final local = _items[incoming.id];
      if (local == null) {
        if (!backup &&
            incoming.kind == couponKind &&
            !validCouponImport(null, incoming, archive.author!)) {
          throw const FormatException(
            'Open the original coupon before importing its response.',
          );
        }
        changed.add(incoming);
        continue;
      }
      if (local.kind != incoming.kind ||
          local.owner != incoming.owner ||
          !backup && local.isPrivate) {
        continue;
      }
      if (local.operation == incoming.operation ||
          local.ancestors.contains(incoming.operation) ||
          conflicts[incoming.id]?.operation == incoming.operation) {
        continue;
      }
      if (!backup &&
          incoming.kind == couponKind &&
          !validCouponImport(local, incoming, archive.author!)) {
        throw const FormatException(
          'This coupon response no longer matches the saved coupon.',
        );
      }
      if (incoming.ancestors.contains(local.operation)) {
        changed.add(incoming);
        cleared.add(incoming.id);
      } else {
        competing.add(incoming);
      }
    }
    if (backup && fresh) {
      competing.addAll(
        archive.conflicts.where((e) => !e.isPrivate || e.owner == newAuthor),
      );
      if (!changed.any((e) => e.kind == 'space' && !e.deleted)) {
        throw const FormatException('This backup has no relationship space.');
      }
    }

    final settings = <String, Object>{};
    final restoredPrefs = backup && fresh
        ? restorablePreferences(archive.preferences)
        : !backup && exchangePeer == null
        ? {...preferences, 'exchangePeer': archive.author}
        : null;
    if (fresh) settings['localId'] = newAuthor;
    final grown = addGrowth(
      restoredPrefs ?? preferences,
      changed,
      changed.where((e) => e.kind == 'space' && !e.deleted).firstOrNull ??
          space,
      DateTime.now(),
    );
    if (!identical(grown, preferences)) settings['preferences'] = grown;
    if (backup && fresh) settings.addAll(Map.from(archive.drafts));
    final installed = <File>[];
    try {
      for (final name in {
        ...[...changed, ...competing].expand((e) => e.media),
        if (backup && fresh) ...looseMedia(grown, archive.drafts),
      }) {
        final source = archive.media[name];
        if (source == null) continue;
        final target = vault.file(name);
        if (await target.exists()) {
          if (!await sameAttachment(File(source), target)) {
            throw const FormatException(
              'An attachment conflicts with a local file. No entries were changed.',
            );
          }
          continue;
        }
        final temporary = File(p.join(vault.mediaRoot.path, '$name.incoming'));
        try {
          await File(source).copy(temporary.path);
          installed.add(await temporary.rename(target.path));
        } finally {
          if (await temporary.exists()) await temporary.delete();
        }
      }
      await vault.commit(
        entries: changed,
        conflicts: competing,
        settings: settings,
        clearConflicts: cleared,
        deleteSettings: [if (backup && fresh) 'draft/onboarding'],
      );
    } catch (_) {
      for (final file in installed) {
        if (await file.exists()) await file.delete();
      }
      rethrow;
    }
    localId = newAuthor;
    _applyPreferences(grown);
    _items.addEntries(changed.map((e) => MapEntry(e.id, e)));
    for (final id in cleared) {
      conflicts.remove(id);
    }
    conflicts.addEntries(competing.map((e) => MapEntry(e.id, e)));
    notifyListeners();
    return (
      applied: changed.length,
      unchanged:
          archive.entries.length -
          changed.length -
          (fresh ? 0 : competing.length),
      conflicts: competing.length,
    );
  });

  void _applyPreferences(Json next) {
    if (identical(next, preferences)) return;
    preferences
      ..clear()
      ..addAll(next);
  }

  Future<void> detachPartner() => _serial(() async {
    final peer = exchangePeer;
    if (peer == null) return;
    final imported = _items.values
        .where((entry) => entry.owner == peer)
        .map((e) => e.id)
        .toList();
    final blocked = {
      ...List<String>.from(
        preferences['blockedExchanges'] as List? ?? const [],
      ),
      peer,
    };
    final next = {...preferences, 'blockedExchanges': blocked.toList()}
      ..remove('exchangePeer');
    if (next['treeGrowth'] != null) {
      next['treeGrowth'] = encodeGrowth(
        readGrowth(next['treeGrowth']).where((mark) => mark.owner != peer),
      );
    }
    await vault.commit(
      deleteEntries: imported,
      clearConflicts: conflicts.keys,
      settings: {'preferences': next},
    );
    for (final id in imported) {
      _items.remove(id);
    }
    conflicts.clear();
    preferences
      ..clear()
      ..addAll(next);
    notifyListeners();
  });

  Future<void> resolve(Entry conflict, {required bool useIncoming}) =>
      _serial(() async {
        final queued = conflicts[conflict.id];
        final local = entry(conflict.id);
        if (queued?.operation != conflict.operation || local == null) return;
        final chosen = useIncoming ? conflict : local;
        final resolved = Entry.fromJson({
          ...chosen.toJson(),
          'operation': uuid.v4(),
          'updated': DateTime.now().toUtc().toIso8601String(),
          'revision':
              (local.revision > conflict.revision
                  ? local.revision
                  : conflict.revision) +
              1,
          'ancestors': _ancestors([local, conflict]),
          'dirty': false,
        });
        final grown = addGrowth(preferences, [resolved], space, DateTime.now());
        await vault.commit(
          entries: [resolved],
          clearConflicts: [conflict.id],
          settings: {if (!identical(grown, preferences)) 'preferences': grown},
        );
        _applyPreferences(grown);
        _items[resolved.id] = resolved;
        conflicts.remove(conflict.id);
        notifyListeners();
      });

  static List<String> _ancestors(List<Entry> history) => {
    ...history.map((entry) => entry.operation),
    ...history.expand((entry) => entry.ancestors),
  }.take(32).toList();

  // Local file availability is checked by the caller. Legacy records may
  // reference originals that were never downloaded before the migration.
  Future<bool> getMedia(Entry entry, String name) async =>
      _visible(entry) &&
      entry.media.contains(name) &&
      await vault.file(name).exists();

  List<Entry> get timeline => [
    ...list('milestone').where((e) => !e.isPrivate),
    ...list('memory').where((e) => !e.isPrivate),
    ...list('goal')
        .where((e) => GoalStatus.of(e) == GoalStatus.completed && !e.isPrivate),
    ...list('capsule').where(
      (e) =>
          !e.isPrivate && !e.sealed(DateTime.now()) && e.data['sealed'] != true,
    ),
  ]..sort((a, b) => b.date.compareTo(a.date));

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}
