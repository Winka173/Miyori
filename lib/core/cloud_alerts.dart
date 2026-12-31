import 'dart:async';
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/timezone.dart' as tz;

import 'cloud_push.dart';
import 'domain.dart';
import 'model.dart';
import 'notification_prefs.dart';

class CloudNotice {
  CloudNotice(Json data)
    : id = data['id'] as String,
      kind = data['kind'] as String,
      record = data['record_id'] as String?,
      event = data['event_key'] as String?,
      recordKind = data['record_kind'] as String?,
      category =
          data['category'] as String? ??
          noticeCategoryOf(
            data['kind'] as String,
            data['record_kind'] as String?,
          ),
      created = DateTime.parse(data['created_at'] as String),
      read = data['read_at'] != null;

  final String id, kind, category;
  final String? record, event, recordKind;
  final DateTime created;
  final bool read;

  /// Account security notices are not tied to a shared space.
  bool get security => category == securityCategory;
}

class CloudAlerts {
  CloudAlerts({
    required this.world,
    required this.request,
    required this.changed,
    required void Function() onPush,
    required void Function(String? notice) onOpen,
    this.withdraw = CloudPush.withdraw,
    this.deviceZone = _phoneZone,
  }) {
    _device = CloudPush(
      onMessage: onPush,
      onOpen: onOpen,
      onToken: (token) {
        if (enabled && !busy) {
          unawaited(_register(token).catchError((Object _) {}));
        }
      },
    );
    world.addListener(_followLanguage);
  }

  final World world;
  final Future<dynamic> Function(String, Json) request;
  final void Function() changed;

  /// Removes one notice from the notification shade.
  final Future<void> Function(String notice) withdraw;

  /// This phone's IANA time zone, null when it cannot be read.
  final Future<String?> Function() deviceZone;
  late final CloudPush _device;
  List<CloudNotice> notices = const [];
  Json preferences = {};
  bool enabled = false;
  bool busy = false;
  bool _restored = false;
  String? _token, _registeredLanguage;
  String? _account;
  String? _couple;
  int _generation = 0;
  bool hasOlder = false;

  /// Synced across the account's devices by `notice_summary`.
  int unreadCount = 0;
  Set<String> unreadEvents = const {};

  /// Account notification settings, null until loaded.
  NotificationPrefs? settings;
  bool get available => CloudPush.available;
  bool get signedIn => _account != null;

  /// Whether [enabled] is this phone's real state yet, not the start value.
  bool get known => _restored && !busy;
  bool get paired => _couple != null;
  int get unread => unreadCount;

  void scope(String? account, String? couple) {
    final accountChanged = account != _account;
    if (!accountChanged && couple == _couple) return;
    _account = account;
    _couple = couple;
    // Nothing from a space or account this phone has left stays in the shade.
    _withdraw([
      for (final notice in notices)
        if (accountChanged || !notice.security) notice.id,
    ]);
    notices = const [];
    hasOlder = false;
    unreadCount = 0;
    unreadEvents = const {};
    _generation++;
    if (accountChanged) {
      enabled = false;
      _restored = false;
      preferences = {};
      settings = null;
      _registeredLanguage = _token = null;
    }
  }

  void _withdraw(Iterable<String> notices) {
    for (final notice in notices) {
      unawaited(withdraw(notice).catchError((Object _) {}));
    }
  }

  Future<void> refresh() async {
    final couple = _couple;
    final account = _account;
    final generation = _generation;
    if (account != null) {
      final [list, counts] = await Future.wait([
        request('notices', {'room': couple}),
        request('notice_summary', {'room': couple}),
      ]);
      final result = list as List, summary = counts as Map;
      if (generation != _generation) return;
      unreadCount = (summary['unread'] as num? ?? 0).toInt();
      unreadEvents = {
        for (final event in summary['events'] as List? ?? const [])
          if (event is String) event,
      };
      final latest = [
        for (final item in result) CloudNotice(Json.from(item as Map)),
      ];
      final older = notices.where(
        (item) =>
            latest.isNotEmpty && item.created.isBefore(latest.last.created),
      );
      final unreadBefore = {
        for (final item in notices)
          if (!item.read) item.id,
      };
      final first = notices.isEmpty;
      notices = [...latest, ...older];
      // Read here or on another device: the shade forgets it too.
      _withdraw([
        for (final item in latest)
          if (item.read && (first || unreadBefore.contains(item.id))) item.id,
      ]);
      hasOlder =
          latest.length == 30 && (notices.length == latest.length || hasOlder);
      changed();
      await _remoteAnniversary();
    }
    if (available && account != null && !_restored && !busy) {
      unawaited(_restore(account, generation));
    } else if (_restored && account != null) {
      _followLanguage();
      unawaited(followZone().catchError((Object _) {}));
    }
  }

  /// The notice with [id], reloading until it arrives or [limit] has passed.
  /// A tap reaches a sleeping app before the app counts as [open] again, and
  /// nothing can be loaded until it does.
  Future<CloudNotice?> find(
    String id, {
    required bool Function() open,
    required Future<void> Function() reload,
    Duration limit = const Duration(seconds: 12),
  }) async {
    CloudNotice? loaded() =>
        notices.where((notice) => notice.id == id).firstOrNull;
    final clock = Stopwatch()..start();
    while (loaded() == null && clock.elapsed < limit) {
      if (open()) {
        await reload().timeout(limit - clock.elapsed, onTimeout: () {});
      }
      if (loaded() == null) {
        await Future<void>.delayed(const Duration(milliseconds: 150));
      }
    }
    return loaded();
  }

  Future<void> read(CloudNotice notice) async {
    final couple = _couple;
    final generation = _generation;
    if (_account == null ||
        notice.read ||
        !notices.any((item) => item.id == notice.id)) {
      return;
    }
    await request('read_notices', {
      'room': couple,
      'notices': [notice.id],
    });
    if (generation == _generation) await refresh();
  }

  /// Marks every notice up to the newest loaded one as read on all devices.
  Future<void> readAll() async {
    final couple = _couple;
    final generation = _generation;
    final newest = notices.firstOrNull;
    if (_account == null || newest == null || unreadCount == 0) return;
    await request('read_notices', {
      'room': couple,
      'up_to': newest.created.toUtc().toIso8601String(),
    });
    if (generation == _generation) await refresh();
  }

  Future<void> older() async {
    final couple = _couple;
    final last = notices.lastOrNull;
    final generation = _generation;
    if (_account == null || last == null || !hasOlder) return;
    final result = await request('notices', {
      'room': couple,
      'before_time': last.created.toIso8601String(),
      'before_id': last.id,
    }) as List;
    if (generation != _generation) return;
    final known = notices.map((notice) => notice.id).toSet();
    notices = [
      ...notices,
      for (final item in result)
        if (!known.contains((item as Map)['id'])) CloudNotice(Json.from(item)),
    ];
    hasOlder = result.length == 30;
    changed();
  }

  String _key(String account) => 'v3-push/$account';

  /// Loads the account's notification settings and mirrors them on the
  /// device so local reminders follow the same choices. An account that has
  /// never saved settings adopts this device's choices instead.
  Future<NotificationPrefs?> loadSettings({String? zone}) async {
    final generation = _generation;
    if (_account == null) return null;
    final response = await request('notification_settings', {}) as Map?;
    if (generation != _generation || response == null) return settings;
    if (response['saved'] != true) {
      await saveSettings(
        NotificationPrefs.fromSettings(world.preferences),
        zone ?? await deviceZone() ?? _zone(),
      );
      return settings;
    }
    final loaded = NotificationPrefs.fromServer(Json.from(response));
    settings = loaded;
    _savedZone = response['quiet_zone'] as String?;
    await _mirror(loaded);
    changed();
    return loaded;
  }

  String? _savedZone;

  static Future<String?> _phoneZone() async {
    try {
      return (await FlutterTimezone.getLocalTimezone()).identifier;
    } catch (_) {
      return null;
    }
  }

  /// Quiet hours and the anniversary notice follow the phone when it moves to
  /// another time zone.
  Future<void> followZone() async {
    final prefs = settings, saved = _savedZone, generation = _generation;
    if (prefs == null || saved == null || busy) return;
    final zone = await deviceZone();
    if (zone == null || zone == saved || generation != _generation) return;
    // One try per zone, even when the server does not know its name.
    _savedZone = zone;
    await saveSettings(prefs, zone);
  }

  /// The zone to save when the phone does not tell its own.
  String get zone => _savedZone ?? _zone();

  static String _zone() {
    try {
      return tz.local.name;
    } catch (_) {
      return 'UTC';
    }
  }

  /// Saves settings on the account. [zone] is the device's IANA time zone,
  /// used for quiet hours and anniversary timing.
  Future<void> saveSettings(NotificationPrefs prefs, String zone) async {
    final generation = _generation;
    if (_account == null) return;
    final response = await request(
      'set_notification_settings',
      prefs.toServer(zone),
    ) as Map?;
    if (generation != _generation) return;
    settings = response == null
        ? prefs
        : NotificationPrefs.fromServer(Json.from(response));
    _savedZone = zone;
    preferences = {
      ...preferences,
      if (response != null) ...{
        'quiet_start': response['quiet_start'],
        'quiet_end': response['quiet_end'],
        'quiet_zone': response['quiet_zone'],
      },
    };
    await _mirror(settings!);
    changed();
  }

  Future<void> _mirror(NotificationPrefs prefs) async {
    final local = prefs.toSettings();
    for (final entry in local.entries) {
      final current = world.preferences[entry.key];
      final same = current is List && entry.value is List
          ? current.join(',') == (entry.value as List).join(',')
          : current == entry.value;
      if (!same) await world.setting(entry.key, entry.value);
    }
    await _remoteAnniversary();
  }

  /// Lets the device skip its same-day anniversary reminder while the
  /// server will push it to this device.
  Future<void> _remoteAnniversary() async {
    final covered =
        enabled &&
        _couple != null &&
        (settings?.allows('anniversaries') ?? true);
    if ((world.preferences[remoteAnniversaryKey] == true) != covered) {
      await world.setting(remoteAnniversaryKey, covered);
    }
  }

  Future<void> _restore(String account, int generation) async {
    busy = true;
    try {
      final stored = await world.vault.setting(_key(account), false);
      final response = await request('push_preferences', {}) as Map?;
      if (generation != _generation) return;
      preferences = response == null ? {} : Json.from(response);
      if (stored && preferences['partner_updates'] == true) {
        final token = await _device.start(requestPermission: false);
        if (generation != _generation) return;
        if (token != null) {
          await _register(token);
          if (generation != _generation) return;
          enabled = true;
        }
      }
      _restored = true;
      await loadSettings();
    } catch (_) {
      // The next verified reconciliation can retry registration.
    } finally {
      busy = false;
      changed();
    }
  }

  String get _language =>
      (world.language ?? PlatformDispatcher.instance.locale.languageCode) ==
          'vi'
      ? 'vi'
      : 'en';

  Future<void> _register(String token) async {
    final language = _language;
    _token = token;
    _registeredLanguage = language;
    try {
      await request('register_push', {
        'device_token': token,
        'language_tag': language,
      });
    } catch (_) {
      _registeredLanguage = null;
      rethrow;
    }
  }

  /// The server writes the push text, so it learns a new app language at once.
  void _followLanguage() {
    final token = _token;
    if (!enabled || busy || token == null || _registeredLanguage == _language) {
      return;
    }
    unawaited(_register(token).catchError((Object _) {}));
  }

  Future<void> disable(String account, {bool signedOut = false}) async {
    final registered =
        enabled || await world.vault.setting(_key(account), false);
    enabled = false;
    if (registered) {
      try {
        await request(
          'unregister_push',
          {},
        ).timeout(const Duration(seconds: 5));
      } catch (_) {
        if (!signedOut) rethrow;
      } finally {
        try {
          await _device.stop(revoke: true).timeout(const Duration(seconds: 8));
        } catch (_) {
          // The worker rejects revoked sessions and removes provider-rejected tokens.
        }
        _token = _registeredLanguage = null;
        await world.vault.commit(deleteSettings: [_key(account)]);
      }
    }
    await _remoteAnniversary();
  }

  Future<void> setDevicePush(bool value) async {
    final account = _account;
    final generation = _generation;
    if (account == null || !available || busy) return;
    busy = true;
    try {
      if (!value) {
        await disable(account);
      } else {
        final token = await _device.start(requestPermission: true);
        if (generation != _generation) return;
        if (token == null) {
          throw const FormatException(
            'Allow notifications in Android settings to enable partner updates.',
          );
        }
        await _register(token);
        if (generation != _generation) return;
        await quietHours(
          preferences['quiet_start'] as String?,
          preferences['quiet_end'] as String?,
          preferences['quiet_zone'] as String? ?? 'UTC',
        );
        if (generation != _generation) return;
        await world.vault.commit(settings: {_key(account): true});
        enabled = true;
        await _remoteAnniversary();
      }
      _restored = true;
    } finally {
      busy = false;
      changed();
    }
  }

  Future<void> quietHours(String? start, String? end, String zone) async {
    final account = _account;
    if (account == null) return;
    final newPrefs = {
      'enabled': true,
      'start_at': start,
      'end_at': end,
      'zone': zone,
    };
    await request('set_push', newPrefs);
    if (account != _account) return;
    preferences = {
      'partner_updates': true,
      'quiet_start': start,
      'quiet_end': end,
      'quiet_zone': zone,
    };
    changed();
  }

  void dispose() {
    world.removeListener(_followLanguage);
    // Closing the app is not leaving the space: the shade stays as it is.
    notices = const [];
    scope(null, null);
    unawaited(_device.stop().catchError((Object _) {}));
  }
}
