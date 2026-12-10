import 'dart:async';
import 'dart:ui' show PlatformDispatcher;

import 'cloud_push.dart';
import 'domain.dart';
import 'model.dart';

class CloudNotice {
  CloudNotice(Json data)
    : id = data['id'] as String,
      kind = data['kind'] as String,
      record = data['record_id'] as String?,
      created = DateTime.parse(data['created_at'] as String),
      read = data['read_at'] != null;

  final String id, kind;
  final String? record;
  final DateTime created;
  final bool read;
}

class CloudAlerts {
  CloudAlerts({
    required this.world,
    required this.request,
    required this.changed,
    required void Function() onPush,
    required void Function() onOpen,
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
  }

  final World world;
  final Future<dynamic> Function(String, Json) request;
  final void Function() changed;
  late final CloudPush _device;
  List<CloudNotice> notices = const [];
  Json preferences = {};
  bool enabled = false;
  bool busy = false;
  bool _restored = false;
  String? _account;
  String? _couple;
  int _generation = 0;
  bool hasOlder = false;
  bool get available => CloudPush.available;
  int get unread => notices.where((notice) => !notice.read).length;

  void scope(String? account, String? couple) {
    final accountChanged = account != _account;
    if (!accountChanged && couple == _couple) return;
    _account = account;
    _couple = couple;
    notices = const [];
    hasOlder = false;
    _generation++;
    if (accountChanged) {
      enabled = false;
      _restored = false;
      preferences = {};
    }
  }

  Future<void> refresh() async {
    final couple = _couple;
    final account = _account;
    final generation = _generation;
    if (couple != null) {
      final result = await request('inbox', {'room': couple}) as List;
      if (generation != _generation) return;
      final latest = [
        for (final item in result) CloudNotice(Json.from(item as Map)),
      ];
      final older = notices.where(
        (item) =>
            latest.isNotEmpty && item.created.isBefore(latest.last.created),
      );
      notices = [...latest, ...older];
      hasOlder =
          latest.length == 30 && (notices.length == latest.length || hasOlder);
      changed();
    }
    if (available && account != null && !_restored && !busy) {
      unawaited(_restore(account, generation));
    }
  }

  Future<void> read(CloudNotice notice) async {
    final couple = _couple;
    if (couple == null ||
        notice.read ||
        !notices.any((item) => item.id == notice.id)) {
      return;
    }
    await request('mark_notification_read', {
      'room': couple,
      'notification': notice.id,
    });
    if (couple == _couple) await refresh();
  }

  /// Marks every loaded unread notice as read, then refreshes once.
  Future<void> readAll() async {
    final couple = _couple;
    if (couple == null) return;
    final unread = notices.where((notice) => !notice.read).toList();
    if (unread.isEmpty) return;
    for (final notice in unread) {
      if (couple != _couple) return;
      await request('mark_notification_read', {
        'room': couple,
        'notification': notice.id,
      });
    }
    if (couple == _couple) await refresh();
  }

  Future<void> older() async {
    final couple = _couple;
    final last = notices.lastOrNull;
    final generation = _generation;
    if (couple == null || last == null || !hasOlder) return;
    final result = await request('inbox', {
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
    } catch (_) {
      // The next verified reconciliation can retry registration.
    } finally {
      busy = false;
      changed();
    }
  }

  Future<void> _register(String token) async {
    final language =
        world.language ?? PlatformDispatcher.instance.locale.languageCode;
    await request('register_push', {
      'device_token': token,
      'language_tag': language == 'vi' ? 'vi' : 'en',
    });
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
        await world.vault.commit(deleteSettings: [_key(account)]);
      }
    }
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
    scope(null, null);
    unawaited(_device.stop().catchError((Object _) {}));
  }
}
