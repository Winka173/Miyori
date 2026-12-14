import 'dart:async';
import 'dart:ui' show Offset;

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'domain.dart';

/// Reads a partner's touch from a broadcast message: a point in 0..1 pad
/// coordinates while the thumb is down, or null when it lifted or the message
/// is malformed.
Offset? touchPoint(Map<String, dynamic> message) {
  final body = message['payload'] is Map
      ? Map<String, dynamic>.from(message['payload'] as Map)
      : message;
  if (body['down'] != true) return null;
  final x = body['x'], y = body['y'];
  if (x is! num || y is! num) return null;
  if (!x.isFinite || !y.isFinite) return null;
  return Offset(x.toDouble().clamp(0, 1), y.toDouble().clamp(0, 1));
}

/// Ways to touch the partner's chibi (Home): stroke its head, poke its
/// cheek, tickle its tummy.
const boopKinds = {'pat', 'poke', 'tickle'};

/// The kind of a chibi touch from a broadcast message, or null.
String? boopKind(Map<String, dynamic> message) {
  final body = message['payload'] is Map
      ? Map<String, dynamic>.from(message['payload'] as Map)
      : message;
  final kind = body['kind'];
  return kind is String && boopKinds.contains(kind) ? kind : null;
}

/// The couple's "together now" channel: a private Realtime channel where each
/// partner shares that they have Miyori open (presence) and, on the Thumb
/// kiss page, where their thumb is (broadcast). Nothing is stored.
///
/// One instance per paired account. Views [attach] while they are shown; the
/// channel is joined only while a view is attached and the app is in the
/// foreground. Home attaches only when the person turned on "Show when we're
/// both here"; opening Thumb kiss is itself the choice to be seen there.
class CloudTouch extends ChangeNotifier {
  CloudTouch({
    required this.client,
    required this.request,
    required this.room,
    required this.me,
  });

  final SupabaseClient client;
  final Future<dynamic> Function(String, Json) request;
  final String room, me;

  RealtimeChannel? _channel;
  final _views = <Object, bool>{};
  bool _closed = false, _foreground = true, _opening = false;
  bool? _trackedKiss;
  bool connected = false;

  /// The partner has Miyori open with a view attached.
  bool partnerOnline = false;

  /// The partner is on the Thumb kiss page.
  bool partnerHere = false;
  String? problem;

  /// The partner's thumb in 0..1 pad coordinates, or null when lifted.
  Offset? partnerTouch;

  /// The partner is holding the two chibis (a hug happens when both are).
  bool partnerHolding = false;

  final _boops = StreamController<String>.broadcast();

  /// Touches the partner gives your chibi: pat, poke or tickle.
  Stream<String> get boops => _boops.stream;
  Timer? _holdStale;

  DateTime _lastSent = DateTime.fromMillisecondsSinceEpoch(0);
  Timer? _pending, _stale;
  Offset? _queued;

  static const _interval = Duration(milliseconds: 80);

  bool get _kiss => _views.values.any((kiss) => kiss);
  bool get _active => !_closed && _foreground && _views.isNotEmpty;

  void _changed() {
    if (!_closed) notifyListeners();
  }

  void attach(Object view, {required bool kiss}) {
    _views[view] = kiss;
    _update();
  }

  void detach(Object view) {
    if (_views.remove(view) != null) _update();
  }

  void foreground(bool active) {
    if (_foreground == active) return;
    _foreground = active;
    _update();
  }

  void _update() {
    if (_active) {
      if (_channel == null) {
        unawaited(_open());
      } else {
        unawaited(_track());
      }
    } else if (_channel != null) {
      _leave();
      _changed();
    }
  }

  Future<void> _open() async {
    if (_opening) return;
    _opening = true;
    try {
      final topic = await request('touch_topic', {'room': room}) as String;
      if (!_active || _channel != null) return;
      final channel = client.channel(
        topic,
        opts: RealtimeChannelConfig(private: true, enabled: true, key: me),
      );
      _channel = channel;
      channel
        ..onPresenceSync((_) => _sync())
        ..onBroadcast(event: 'touch', callback: _received)
        ..onBroadcast(event: 'boop', callback: _booped)
        ..onBroadcast(event: 'hold', callback: _held)
        ..subscribe((status, _) async {
          if (_closed || !identical(channel, _channel)) return;
          connected = status == RealtimeSubscribeStatus.subscribed;
          if (connected) {
            problem = null;
            _trackedKiss = null;
            await _track();
          } else if (status == RealtimeSubscribeStatus.channelError ||
              status == RealtimeSubscribeStatus.timedOut) {
            problem = "Couldn't connect. Check your internet.";
            partnerOnline = partnerHere = false;
            partnerTouch = null;
          }
          _changed();
        });
    } catch (_) {
      if (_closed) return;
      problem = "Couldn't connect. Check your internet.";
      _changed();
    } finally {
      _opening = false;
      // Views may have come or gone while the topic was requested.
      if (!_active && _channel != null) _leave();
    }
  }

  Future<void> _track() async {
    final channel = _channel;
    final kiss = _kiss;
    if (channel == null || !connected || _trackedKiss == kiss) return;
    _trackedKiss = kiss;
    try {
      await channel.track({'kiss': kiss});
    } catch (_) {
      _trackedKiss = null;
    }
  }

  void _sync() {
    final channel = _channel;
    if (_closed || channel == null) return;
    final others = channel.presenceState().where((state) => state.key != me);
    partnerOnline = others.isNotEmpty;
    partnerHere = others.any(
      (state) => state.presences.any((p) => p.payload['kiss'] == true),
    );
    if (!partnerHere) partnerTouch = null;
    _changed();
  }

  void _received(Map<String, dynamic> message) {
    if (_closed) return;
    partnerTouch = touchPoint(message);
    // A lost "lifted" message must not leave a ghost thumb on the pad.
    _stale?.cancel();
    if (partnerTouch != null) {
      _stale = Timer(const Duration(seconds: 3), () {
        partnerTouch = null;
        _changed();
      });
    }
    _changed();
  }

  void _booped(Map<String, dynamic> message) {
    final kind = boopKind(message);
    if (_closed || kind == null) return;
    _boops.add(kind);
  }

  void _held(Map<String, dynamic> message) {
    if (_closed) return;
    final body = message['payload'] is Map
        ? Map<String, dynamic>.from(message['payload'] as Map)
        : message;
    partnerHolding = body['down'] == true;
    // A lost release must not leave the partner holding forever.
    _holdStale?.cancel();
    if (partnerHolding) {
      _holdStale = Timer(const Duration(seconds: 6), () {
        partnerHolding = false;
        _changed();
      });
    }
    _changed();
  }

  /// Touches the partner's chibi on their phone. False when they are not
  /// here right now (the caller then sends a Love Ping instead).
  bool boop(String kind) {
    if (_closed || !connected || !partnerOnline || !boopKinds.contains(kind)) {
      return false;
    }
    _broadcast('boop', {'kind': kind});
    return true;
  }

  /// Shares that I am holding the chibis (or let go).
  void hold(bool down) {
    if (_closed || !connected) return;
    _broadcast('hold', {'down': down});
  }

  void _broadcast(String event, Json payload) {
    final channel = _channel;
    if (channel == null) return;
    unawaited(
      channel
          .sendBroadcastMessage(event: event, payload: payload)
          .then<void>((_) {}, onError: (Object _, StackTrace _) {}),
    );
  }

  /// Shares my thumb ([point] in 0..1 pad coordinates), or that it lifted.
  /// Moves are throttled; a lift is sent at once.
  void send(Offset? point) {
    if (_closed || !connected) return;
    if (point == null) {
      _pending?.cancel();
      _pending = null;
      _queued = null;
      _push({'down': false});
      return;
    }
    _queued = point;
    final wait = _interval - DateTime.now().difference(_lastSent);
    if (wait <= Duration.zero) {
      _flush();
    } else {
      _pending ??= Timer(wait, _flush);
    }
  }

  void _flush() {
    _pending = null;
    final point = _queued;
    if (point == null) return;
    _queued = null;
    _push({'down': true, 'x': point.dx, 'y': point.dy});
  }

  void _push(Json payload) {
    final channel = _channel;
    if (channel == null) return;
    _lastSent = DateTime.now();
    unawaited(
      channel
          .sendBroadcastMessage(event: 'touch', payload: payload)
          .then<void>((_) {}, onError: (Object _, StackTrace _) {}),
    );
  }

  void _leave() {
    _pending?.cancel();
    _stale?.cancel();
    final channel = _channel;
    _channel = null;
    connected = partnerOnline = partnerHere = partnerHolding = false;
    partnerTouch = null;
    _holdStale?.cancel();
    _trackedKiss = null;
    if (channel != null) {
      unawaited(
        client
            .removeChannel(channel)
            .then<void>((_) {}, onError: (Object _, StackTrace _) {}),
      );
    }
  }

  @override
  void dispose() {
    _closed = true;
    _views.clear();
    _leave();
    unawaited(_boops.close());
    super.dispose();
  }
}
