import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'domain.dart';

enum PartnerStatus {
  working('Working'),
  sleeping('Sleeping'),
  studying('Studying'),
  eating('Eating'),
  busy('Busy'),
  missing('Missing you');

  const PartnerStatus(this.label);
  final String label;

  static PartnerStatus? read(Object? key) =>
      values.where((item) => item.name == key).firstOrNull;
}

class CloudPresence extends ChangeNotifier {
  CloudPresence({required this.client, required this.request});

  final SupabaseClient client;
  final Future<dynamic> Function(String, Json) request;
  final _views = <Object>{};
  bool _foreground = true, _unlocked = true, _closed = false;
  bool _subscribed = false, _loaded = false, _again = false;
  int _generation = 0;
  String? _room, _account, _topic, _publishedLease;
  RealtimeChannel? _channel;
  Future<void>? _checking;
  Timer? _heartbeat, _expiry;
  PartnerStatus? mine, partner;
  String? problem;

  bool get _active =>
      !_closed &&
      _room != null &&
      _foreground &&
      _unlocked &&
      _views.isNotEmpty;
  bool get ready => _active && _loaded;

  void _changed() {
    if (!_closed) notifyListeners();
  }

  void scope(String? account, String? room) {
    if (_account == account && _room == room) return;
    _account = account;
    _room = room;
    _reset();
    mine = null;
    _changed();
    unawaited(refresh());
  }

  void visibleOn(Object view, bool visible) {
    final wasActive = _active;
    if (visible) {
      _views.add(view);
    } else {
      _views.remove(view);
    }
    _visibilityChanged(wasActive);
  }

  void foreground(bool active) {
    final wasActive = _active;
    _foreground = active;
    _visibilityChanged(wasActive);
  }

  void unlocked(bool active) {
    final wasActive = _active;
    _unlocked = active;
    _visibilityChanged(wasActive);
  }

  void _visibilityChanged(bool wasActive) {
    if (wasActive == _active) return;
    if (_active) {
      unawaited(refresh());
    } else {
      _reset();
      _changed();
    }
  }

  void _reset() {
    _generation++;
    _loaded = false;
    _checking = null;
    _again = false;
    problem = null;
    _disconnect();
  }

  void _disconnect() {
    final channel = _channel;
    _channel = null;
    _topic = _publishedLease = null;
    _subscribed = false;
    _heartbeat?.cancel();
    _heartbeat = null;
    _expiry?.cancel();
    partner = null;
    if (channel != null) {
      unawaited(
        client
            .removeChannel(channel)
            .then<void>((_) {}, onError: (Object _, StackTrace _) {}),
      );
    }
  }

  Future<void> set(PartnerStatus? status) async {
    final room = _room;
    final generation = _generation;
    if (room == null || !ready) return;
    await request('presence_set', {'room': room, 'status': status?.name});
    if (!_active || _generation != generation) return;
    mine = status;
    if (status == null) _disconnect();
    _changed();
    await refresh();
  }

  Future<void> refresh() {
    if (!_active) return Future.value();
    if (_checking != null) {
      _again = true;
      return _checking!;
    }
    final generation = _generation;
    return _checking = _refresh(generation).whenComplete(() {
      if (_generation != generation) return;
      _checking = null;
      if (_again) {
        _again = false;
        unawaited(refresh());
      }
    });
  }

  Future<void> _refresh(int generation) async {
    bool current() => _active && _generation == generation;
    try {
      final data = await request('presence_state', {
        'room': _room!,
        if (_subscribed && _publishedLease == null) 'renew_lease': true,
      }) as Map;
      if (!current()) return;
      mine = PartnerStatus.read(data['mine']);
      _loaded = true;
      problem = null;
      final topic = data['topic'] as String?;
      if (_topic != topic) {
        _disconnect();
        if (topic != null) _join(topic, generation);
      } else if (_subscribed) {
        _applyPartner(data);
        if (data['lease'] case final String lease) {
          await _publish(lease, generation);
        }
      }
    } catch (_) {
      if (!current()) return;
      partner = null;
      problem = 'Partner status is unavailable.';
    } finally {
      if (current()) _changed();
    }
  }

  void _join(String topic, int generation) {
    final channel = client.channel(
      topic,
      opts: const RealtimeChannelConfig(private: true, enabled: true),
    );
    _topic = topic;
    _channel = channel;
    bool current() =>
        _active && _generation == generation && identical(channel, _channel);
    channel.onPresenceSync((_) {
      if (current() && _subscribed) {
        unawaited(refresh());
      }
    });
    channel.subscribe((status, _) {
      if (!current()) return;
      _subscribed = status == RealtimeSubscribeStatus.subscribed;
      _publishedLease = null;
      _heartbeat?.cancel();
      if (_subscribed) {
        unawaited(refresh());
        _heartbeat = Timer.periodic(
          const Duration(seconds: 40),
          (_) => unawaited(_renew(generation)),
        );
      } else {
        partner = null;
        _changed();
      }
    });
  }

  Future<void> _renew(int generation) async {
    if (!_active || !_subscribed || _generation != generation) return;
    try {
      final data = await request('presence_state', {
        'room': _room!,
        'renew_lease': true,
      }) as Map;
      if (!_active || _generation != generation) return;
      if (data['topic'] != _topic || data['lease'] is! String) {
        await refresh();
        return;
      }
      await _publish(data['lease'] as String, generation);
      if (_generation != generation) return;
      _applyPartner(data);
    } catch (_) {
      if (_generation != generation) return;
      partner = null;
    }
    if (_generation == generation) _changed();
  }

  Future<void> _publish(String lease, int generation) async {
    final channel = _channel;
    if (channel == null || !_subscribed || _publishedLease == lease) return;
    final result = await channel.track({'lease': lease});
    if (_generation == generation &&
        identical(channel, _channel) &&
        result == ChannelResponse.ok) {
      _publishedLease = lease;
    }
  }

  void _applyPartner(Map data) {
    final connected =
        _channel
            ?.presenceState()
            .expand((group) => group.presences)
            .map((item) => item.payload['lease'])
            .toSet() ??
        {};
    final permitted = (data['active_leases'] as List? ?? []).any(
      connected.contains,
    );
    final ttl = data['ttl'] as int? ?? 0;
    partner = permitted && ttl > 0 ? PartnerStatus.read(data['partner']) : null;
    _expiry?.cancel();
    if (partner != null) {
      _expiry = Timer(Duration(seconds: ttl.clamp(1, 100)), () {
        partner = null;
        _changed();
      });
    }
  }

  @override
  void dispose() {
    _closed = true;
    _views.clear();
    _reset();
    super.dispose();
  }
}
