import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import 'domain.dart';

class SharedDistanceSample {
  SharedDistanceSample(Json data)
    : lat = (data['lat_tenths'] as int) / 10,
      lon = (data['lon_tenths'] as int) / 10,
      accuracyKm = data['accuracy_km'] as int,
      zone = data['time_zone'] as String,
      shared = DateTime.parse(data['shared_at'] as String),
      age = Duration(seconds: data['age_seconds'] as int),
      remaining = Duration(seconds: data['expires_in'] as int);

  final double lat, lon;
  final int accuracyKm;
  final String zone;
  final DateTime shared;
  final Duration age, remaining;

  bool get stale => age >= const Duration(hours: 6);
}

class CloudDistance extends ChangeNotifier {
  CloudDistance({required this.request});
  final Future<dynamic> Function(String, Json) request;

  String? _account, _room;
  int _generation = 0;
  bool _closed = false;
  bool loading = false;
  int viewers = 0;
  bool _refreshAgain = false;
  Timer? _expiry;
  String? problem;
  SharedDistanceSample? mine, partner;

  String? get coupleId => _room;
  bool get available => !_closed && _room != null;
  bool _current(int generation) => available && generation == _generation;

  void _changed() {
    if (!_closed) notifyListeners();
  }

  void scope(String? account, String? room) {
    if (account == _account && room == _room) return;
    _account = account;
    _room = room;
    _generation++;
    _expiry?.cancel();
    loading = _refreshAgain = false;
    mine = partner = null;
    problem = null;
    _changed();
  }

  Future<void> share(
    double lat,
    double lon,
    int accuracyKm,
    String zone,
  ) async {
    final room = _room;
    if (room == null || !available) {
      throw const FormatException('Shared distance is unavailable.');
    }
    if (!lat.isFinite || !lon.isFinite || lat.abs() > 90 || lon.abs() > 180) {
      throw const FormatException('Invalid coordinates.');
    }
    try {
      await request('distance_share', {
        'room': room,
        'latitude': (lat * 10).round(),
        'longitude': (lon * 10).round(),
        'km': accuracyKm.clamp(11, 2000),
        'zone': zone,
      });
    } on PostgrestException catch (error) {
      if (error.code == '54000') {
        throw const FormatException(
          'Wait 30 seconds before sharing a new place.',
        );
      }
      rethrow;
    }
    if (_room == room) await refresh();
  }

  Future<void> revoke() async {
    final room = _room;
    final generation = _generation;
    if (room == null) return;
    await request('distance_revoke', {'room': room});
    if (!_current(generation)) return;
    mine = partner = null;
    _expiry?.cancel();
    _changed();
    await refresh();
  }

  Future<void> refresh() async {
    final room = _room;
    final generation = _generation;
    if (room == null || !available || viewers < 1) return;
    if (loading) {
      _refreshAgain = true;
      return;
    }
    loading = true;
    _changed();
    try {
      final result = await request('distance_state', {'room': room}) as Map;
      if (!_current(generation)) return;
      final own = result['mine'];
      final other = result['partner'];
      mine = own is Map ? SharedDistanceSample(Json.from(own)) : null;
      partner = own is Map && other is Map
          ? SharedDistanceSample(Json.from(other))
          : null;
      _expiry?.cancel();
      final deadlines = [
        if (mine != null) mine!.remaining,
        if (partner != null) partner!.remaining,
      ]..sort();
      if (deadlines.isNotEmpty) {
        _expiry = Timer(deadlines.first, () {
          mine = partner = null;
          _changed();
          unawaited(refresh());
        });
      }
      problem = null;
    } catch (_) {
      if (!_current(generation)) return;
      mine = partner = null;
      _expiry?.cancel();
      problem = 'Shared distance could not be refreshed.';
    } finally {
      if (_current(generation)) {
        loading = false;
        _changed();
        if (_refreshAgain) {
          _refreshAgain = false;
          unawaited(refresh());
        }
      }
    }
  }

  @override
  void dispose() {
    _closed = true;
    _expiry?.cancel();
    scope(null, null);
    super.dispose();
  }
}
