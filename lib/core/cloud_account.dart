import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'cloud_alerts.dart';
import 'cloud_booth.dart';
import 'cloud_distance.dart';
import 'cloud_export.dart';
import 'cloud_love.dart';
import 'cloud_plans.dart';
import 'cloud_link.dart';
import 'cloud_photos.dart';
import 'cloud_presence.dart';
import 'cloud_touch.dart';
import 'cloud_questions.dart';
import 'coupons.dart';
import 'domain.dart';
import 'guest_migration.dart';
import 'model.dart';
import 'cloud_memories.dart';
import 'cloud_sealed.dart';
import 'e2ee.dart' show SecureKeyStore;

import 'package:flutter_timezone/flutter_timezone.dart';

const _projectUrl = String.fromEnvironment('MIYORI_SUPABASE_URL');

/// Sign-in methods offered, as a comma list of `email`, `google` and `apple`.
/// Empty means all three (local and test stacks). Release builds list only the
/// providers configured in Supabase.
const _signInMethods = String.fromEnvironment('MIYORI_SIGN_IN_METHODS');

bool signInOffered(String method) =>
    _signInMethods.isEmpty ||
    _signInMethods.split(',').map((part) => part.trim()).contains(method);
const _publishableKey = String.fromEnvironment(
  'MIYORI_SUPABASE_PUBLISHABLE_KEY',
);

bool _publicKey(String key) {
  if (key.startsWith('sb_publishable_')) return true;
  try {
    final jwt = key.split('.');
    if (jwt.length != 3) return false;
    final claims = jsonDecode(
      utf8.decode(base64Url.decode(base64Url.normalize(jwt[1]))),
    );
    return claims is Map && claims['role'] == 'anon';
  } on FormatException {
    return false;
  }
}

class _SessionStorage extends LocalStorage implements GotrueAsyncStorage {
  const _SessionStorage(this.secure, this.prefix);
  final FlutterSecureStorage secure;
  final String prefix;

  @override
  Future<void> initialize() async {}
  @override
  Future<bool> hasAccessToken() async => await accessToken() != null;
  @override
  Future<String?> accessToken() => secure.read(key: '$prefix/session');
  @override
  Future<void> persistSession(String value) =>
      secure.write(key: '$prefix/session', value: value);
  @override
  Future<void> removePersistedSession() =>
      secure.delete(key: '$prefix/session');
  @override
  Future<String?> getItem({required String key}) =>
      secure.read(key: '$prefix/pkce/$key');
  @override
  Future<void> setItem({required String key, required String value}) =>
      secure.write(key: '$prefix/pkce/$key', value: value);
  @override
  Future<void> removeItem({required String key}) =>
      secure.delete(key: '$prefix/pkce/$key');
}

typedef CloudDeviceSession = ({
  bool current,
  String device,
  DateTime signedIn,
  DateTime lastActive,
});

class CloudAccount extends ChangeNotifier {
  CloudAccount._(this.world, this._client, this._sessionStorage) {
    booth = CloudBooth(
      vault: world.vault,
      client: _client,
      request: _request,
      wake: _schedule,
    );
    photos = CloudPhotos(
      vault: world.vault,
      client: _client,
      request: _request,
      wake: _schedule,
    );
    questions = CloudQuestions(
      vault: world.vault,
      request: _request,
      wake: _schedule,
    );
    love = CloudLove(vault: world.vault, request: _request, wake: _schedule);
    sealed = CloudSealed(
      world: world,
      request: _request,
      upload: (path, file) => _client.storage
          .from('miyori-sealed-files')
          .upload(
            path,
            file,
            fileOptions: const FileOptions(
              contentType: 'application/octet-stream',
            ),
          ),
      download: (path) =>
          _client.storage.from('miyori-sealed-files').download(path),
      wake: _schedule,
      zone: () async => (await FlutterTimezone.getLocalTimezone()).identifier,
      owner: this,
    );
    presence = CloudPresence(client: _client, request: _request);
    distance = CloudDistance(request: _request);
    alerts = CloudAlerts(
      world: world,
      request: _request,
      changed: () {
        if (!_disposed) notifyListeners();
      },
      onPush: () => unawaited(refresh()),
      onOpen: (notice) {
        if (_disposed || !signedIn) return;
        _openInbox = (notice: notice);
        unawaited(refresh());
        notifyListeners();
      },
    );
    _auth = _client.auth.onAuthStateChange.listen(
      (_) => _observeAccount(),
      onError: (Object error, StackTrace trace) {
        if (_disposed) return;
        failure = 'Could not refresh your sign-in. Try again when online.';
        notifyListeners();
      },
    );
    _observeAccount();
  }

  static bool get configured =>
      _projectUrl.isNotEmpty || _publishableKey.isNotEmpty;

  static Future<CloudAccount?> open(World world) async {
    if (!configured) return null;
    final uri = Uri.tryParse(_projectUrl);
    final debugLoopback =
        kDebugMode &&
        uri?.scheme == 'http' &&
        const {'127.0.0.1', 'localhost'}.contains(uri?.host);
    if (uri == null ||
        (uri.scheme != 'https' && !debugLoopback) ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        (uri.path.isNotEmpty && uri.path != '/') ||
        !_publicKey(_publishableKey)) {
      throw const FormatException('Invalid cloud configuration.');
    }
    final storage = _SessionStorage(
      const FlutterSecureStorage(),
      'miyori/v3/${uri.authority}',
    );
    final api = await Supabase.initialize(
      url: uri.origin,
      publishableKey: _publishableKey,
      debug: false,
      authOptions: FlutterAuthClientOptions(
        localStorage: storage,
        pkceAsyncStorage: storage,
        detectSessionInUriPredicate: CloudLink.authCallback,
      ),
    );
    return CloudAccount._(world, api.client, storage);
  }

  final World world;
  final SupabaseClient _client;
  final _SessionStorage _sessionStorage;
  late final StreamSubscription<AuthState> _auth;
  late final CloudAlerts alerts;
  late final CloudBooth booth;
  late final CloudPhotos photos;
  late final CloudQuestions questions;
  late final CloudLove love;
  late final CloudSealed sealed;
  late final CloudPresence presence;
  late final CloudDistance distance;
  final _checkinsChanged = StreamController<void>.broadcast();
  Stream<void> get checkinsChanged => _checkinsChanged.stream;
  RealtimeChannel? _changes;
  final _random = Random();
  String? _account;
  String? _room;
  CloudPlans? plans;
  ({String code, DateTime expiry})? invite;
  String? failure;
  DateTime? lastSync;
  Timer? _scheduled;

  /// Rejoins the hint channel after it errors, times out or closes.
  Timer? _rewatch;
  int _watchFailures = 0;
  DateTime? _scheduledAt;
  Future<void>? _refreshing;
  bool _disposed = false;
  bool _foreground = true;
  bool _paired = false;
  bool _reconcileAgain = false;
  ({String? notice})? _openInbox;
  bool _signingOut = false;
  bool _serverNeedsFactor = false;
  int _generation = 0;
  int _attempt = 0;

  String? get email => _client.auth.currentUser?.email;

  /// The provider the account signed up with: `email`, `google` or `apple`.
  String? get provider =>
      _client.auth.currentUser?.appMetadata['provider'] as String?;

  OAuthProvider? get oauthProvider => switch (provider) {
    'google' => OAuthProvider.google,
    'apple' => OAuthProvider.apple,
    _ => null,
  };
  bool get signedIn => _account != null;
  bool get hasRoom => _room != null;

  /// The couple space id, if any (the pairing moment plays once per space).
  String? get room => _room;
  bool get paired => _paired;

  CloudTouch? _touch;

  /// The couple's shared "together now" channel, or null when not paired.
  /// Views attach and detach; the account owns and disposes it.
  CloudTouch? touch() {
    final room = _room, account = _account;
    final current = _touch;
    if (!_paired || room == null || account == null || _disposed) {
      _touch = null;
      current?.dispose();
      return null;
    }
    if (current != null && current.room == room && current.me == account) {
      return current;
    }
    current?.dispose();
    return _touch = CloudTouch(
      client: _client,
      request: _request,
      room: room,
      me: account,
    )..foreground(_foreground);
  }

  bool get refreshing => _refreshing != null;
  bool get needsFactor {
    if (!signedIn) return false;
    final level = _client.auth.mfa.getAuthenticatorAssuranceLevel();
    return level.currentLevel != AuthenticatorAssuranceLevels.aal2 &&
        (_serverNeedsFactor ||
            level.nextLevel == AuthenticatorAssuranceLevels.aal2);
  }

  Future<List<Factor>> factorList() async =>
      (await _client.auth.mfa.listFactors().timeout(
        const Duration(seconds: 15),
      )).totp;

  Future<AuthMFAEnrollResponse> enrollFactor() => _client.auth.mfa
      .enroll(factorType: FactorType.totp, issuer: 'Miyori')
      .timeout(const Duration(seconds: 15));

  Future<void> verifyFactor(String id, String code) async {
    await _client.auth.mfa
        .challengeAndVerify(factorId: id, code: code)
        .timeout(const Duration(seconds: 15));
    if (_disposed) return;
    _serverNeedsFactor = false;
    _watch();
    await refresh();
  }

  Future<void> removeFactor(String id) async {
    await _client.auth.mfa.unenroll(id).timeout(const Duration(seconds: 15));
    if (!_disposed) await refresh();
  }

  /// The push that was just tapped, once. Its notice id may be unknown.
  ({String? notice})? takePushOpen() {
    final opened = _openInbox;
    _openInbox = null;
    return opened;
  }

  /// The notice behind a tapped push, reloading the inbox when it is newer
  /// than the loaded one. Null when it cannot be read in time.
  Future<CloudNotice?> pushedNotice(String id) => alerts.find(
    id,
    open: () => _foreground && signedIn && !_disposed,
    reload: refresh,
  );

  Future<dynamic> _request(String name, [Json params = const {}]) async {
    final token = _client.auth.currentSession?.accessToken;
    try {
      return await _client
          .rpc('miyori_v3_$name', params: params)
          .timeout(const Duration(seconds: 15));
    } on PostgrestException catch (error) {
      if (!_disposed &&
          token != null &&
          token == _client.auth.currentSession?.accessToken &&
          error.code == '42501' &&
          error.message == 'Cloud sign-in has ended') {
        unawaited(signOut().catchError((Object _) {}));
      }
      rethrow;
    }
  }

  Future<List<CloudDeviceSession>> deviceSessions() async {
    final rows = await _request('device_sessions') as List;
    return [
      for (final row in rows)
        (
          current: row['current_device'] == true,
          device: row['device'] as String,
          signedIn: DateTime.parse(row['created_at'] as String),
          lastActive: DateTime.parse(row['last_active_at'] as String),
        ),
    ];
  }

  Future<List<CloudDeviceSession>> signOutOtherDevices() async {
    final user = _account;
    final before = await deviceSessions();
    if (user != _account || user == null || _disposed) {
      throw const FormatException('Cloud space is unavailable.');
    }
    if (before.length <= 1) return before;
    await _client.auth
        .signOut(scope: SignOutScope.others)
        .timeout(const Duration(seconds: 15));
    if (user != _account || _disposed) {
      throw const FormatException('Cloud space is unavailable.');
    }
    return deviceSessions();
  }

  void _observeAccount() {
    if (_disposed || _signingOut) return;
    final next = _client.auth.currentUser?.id;
    if (next != _account) {
      _stopWatching();
      _account = next;
      _serverNeedsFactor = false;
      _invalidate();
      failure = null;
      _watch();
    }
    if (needsFactor) {
      _stopWatching();
      _invalidate();
      notifyListeners();
      return;
    }
    unawaited(refresh());
    notifyListeners();
  }

  void _hidePlans() {
    plans?.close();
    plans = null;
    world.showCloudPlans(null);
    lastSync = null;
  }

  void _invalidate() {
    _generation++;
    _scheduled?.cancel();
    _refreshing = null;
    _room = null;
    _paired = false;
    invite = null;
    _attempt = 0;
    _reconcileAgain = false;
    _openInbox = null;
    alerts.scope(_account, null);
    photos.scope(_account, null);
    booth.scope(_account, null);
    questions.scope(_account, null);
    love.scope(_account, null);
    sealed.scope(_account, null);
    presence.scope(_account, null);
    distance.scope(_account, null);
    _hidePlans();
  }

  void _watch() {
    final account = _account;
    if (account == null ||
        !_foreground ||
        _changes != null ||
        _disposed ||
        needsFactor) {
      return;
    }
    final channel = _client.channel(
      'miyori-v3:$account',
      opts: const RealtimeChannelConfig(private: true),
    );
    _changes = channel;
    void reconcile() {
      if (!identical(channel, _changes) || !_foreground) return;
      if (_refreshing == null) {
        _schedule(const Duration(milliseconds: 400));
      } else {
        _reconcileAgain = true;
      }
    }

    channel.onBroadcast(event: 'changed', callback: (_) => reconcile());
    channel.onBroadcast(event: 'inbox', callback: (_) => reconcile());
    channel.onBroadcast(event: 'photos', callback: (_) => reconcile());
    channel.onBroadcast(
      event: 'booth',
      callback: (_) {
        if (identical(channel, _changes) && _foreground && !_disposed) {
          booth.hint();
        }
        reconcile();
      },
    );
    channel.onBroadcast(event: 'questions', callback: (_) => reconcile());
    channel.onBroadcast(event: 'love', callback: (_) => reconcile());
    if (e2eeSyncEnabled) {
      channel.onBroadcast(event: 'sealed', callback: (_) => sealed.refresh());
    }
    channel.onBroadcast(
      event: 'memories',
      callback: (_) => CloudMemoryHub.of(this)?.hint(),
    );
    channel.onBroadcast(
      event: 'media',
      callback: (_) => CloudMemoryHub.of(this)?.hint(),
    );
    channel.onBroadcast(
      event: 'checkins',
      callback: (_) {
        if (identical(channel, _changes) && _foreground && !_disposed) {
          _checkinsChanged.add(null);
        }
      },
    );
    channel.onBroadcast(
      event: 'distance',
      callback: (_) {
        if (identical(channel, _changes) && _foreground) {
          unawaited(distance.refresh());
        }
      },
    );
    channel.onBroadcast(
      event: 'presence_changed',
      callback: (_) {
        if (identical(channel, _changes) && _foreground) {
          unawaited(presence.refresh());
        }
      },
    );
    channel.subscribe((status, _) {
      if (!identical(channel, _changes)) return;
      if (status == RealtimeSubscribeStatus.subscribed) {
        _watchFailures = 0;
        reconcile();
        booth.hint();
        if (!_disposed) _checkinsChanged.add(null);
        return;
      }
      // A dropped channel used to stay dropped: hints (a partner's ping,
      // a shared memory) then waited for a push or a manual refresh.
      _stopWatching();
      if (!_foreground || _disposed) return;
      final wait = Duration(seconds: min(60, 2 << min(_watchFailures, 5)));
      _watchFailures++;
      _rewatch?.cancel();
      _rewatch = Timer(wait, () {
        if (!_foreground || _disposed) return;
        _watch();
        unawaited(refresh());
      });
    });
  }

  void _stopWatching() {
    final channel = _changes;
    _changes = null;
    if (channel != null) {
      unawaited(
        _client
            .removeChannel(channel)
            .then<void>((_) {}, onError: (Object _, StackTrace _) {}),
      );
    }
  }

  void foreground(bool active) {
    if (_disposed || active == _foreground) return;
    _foreground = active;
    presence.foreground(active);
    _touch?.foreground(active);
    _scheduled?.cancel();
    _rewatch?.cancel();
    if (active) {
      _attempt = 0;
      _watchFailures = 0;
      _watch();
      unawaited(refresh());
    } else {
      _stopWatching();
      unawaited(_sendWaiting());
    }
  }

  /// Something shared just before the phone was put away still goes out now;
  /// waiting for the next opening would keep it, and its notice, from the
  /// partner for hours.
  Future<void> _sendWaiting() async {
    await _refreshing;
    final account = _account;
    if (account == null ||
        _disposed ||
        _foreground ||
        needsFactor ||
        plans?.pending != true) {
      return;
    }
    await _send();
  }

  void _schedule(Duration delay) {
    if (!_foreground || !signedIn || _disposed) return;
    final deadline = DateTime.now().add(delay);
    if (_scheduled?.isActive == true &&
        _scheduledAt?.isBefore(deadline) == true) {
      return;
    }
    _scheduled?.cancel();
    _scheduledAt = deadline;
    _scheduled = Timer(delay, () {
      _scheduledAt = null;
      if (_refreshing != null) {
        _reconcileAgain = true;
      } else {
        unawaited(refresh());
      }
    });
  }

  Future<void> refresh() {
    final account = _account;
    if (account == null || _disposed || !_foreground || needsFactor) {
      return Future.value();
    }
    return _send();
  }

  Future<void> _send() {
    final account = _account;
    if (account == null) return Future.value();
    if (_refreshing != null) return _refreshing!;
    final generation = _generation;
    _scheduled?.cancel();
    _reconcileAgain = false;
    final result = _refresh(account, generation);
    _refreshing = result;
    notifyListeners();
    return result;
  }

  Future<void> _refresh(String account, int generation) async {
    bool active() => !_disposed && generation == _generation;
    try {
      final membership = await _request('membership') as Map?;
      if (!active()) return;
      final room = membership?['id'] as String?;
      final paired = membership?['paired'] == true;
      if (room != _room || !paired || plans?.closed == true) _hidePlans();
      if (room != _room || paired) invite = null;
      _room = room;
      _paired = paired;
      alerts.scope(account, paired ? room : null);
      photos.scope(account, paired ? room : null);
      booth.scope(account, paired ? room : null);
      questions.scope(account, paired ? room : null);
      love.scope(account, paired ? room : null);
      sealed.scope(account, paired ? room : null);
      unawaited(sealed.refresh());
      presence.scope(account, paired ? room : null);
      distance.scope(account, paired ? room : null);
      if (room != null && paired) {
        final ledger =
            plans ??
            CloudPlans(
              vault: world.vault,
              account: account,
              couple: room,
              localOwner: world.me,
              onChanged: () {
                final visible = plans;
                if (!active() || visible == null) return;
                world.refreshCloudPlans(visible);
                if (!visible.syncing && visible.pending && failure == null) {
                  _schedule(const Duration(seconds: 2));
                }
                notifyListeners();
              },
            );
        if (plans == null) {
          await ledger.load();
          if (!active()) {
            ledger.close();
            return;
          }
          plans = ledger;
          world.showCloudPlans(ledger);
          notifyListeners();
        }
        await ledger.sync(
          push: (action) async {
            final record = action.entry;
            try {
              return Json.from(
                await _request('push_plan', {
                  'room': room,
                  'entity': record.id,
                  'op': record.operation,
                  'base': action.base,
                  'kind': record.kind,
                  'values_json': record.data,
                  'removed': record.deleted,
                }) as Map,
              );
            } on PostgrestException catch (error) {
              if (const {'22023', '23505', '54000'}.contains(error.code)) {
                return {'status': 'rejected'};
              }
              rethrow;
            }
          },
          pull: (cursor) async => Json.from(
            await _request('pull_plans', {
              'room': room,
              'after_cursor': cursor,
              'page_limit': 100,
            }) as Map,
          ),
        );
        if (!active()) return;
        if (ledger.pending || ledger.hasMore) {
          _schedule(const Duration(seconds: 2));
        } else {
          lastSync = DateTime.now();
        }
      }
      if (!active()) return;
      await alerts.refresh();
      if (!active()) return;
      unawaited(photos.refresh());
      unawaited(booth.refresh());
      unawaited(questions.refresh());
      unawaited(love.refresh());
      unawaited(presence.refresh());
      unawaited(distance.refresh());
      failure = null;
      _attempt = 0;
    } on PostgrestException catch (error) {
      if (!active()) return;
      if (error.code == '42501' || error.code == 'PGRST301') {
        _room = null;
        _paired = false;
        invite = null;
        alerts.scope(_account, null);
        photos.scope(_account, null);
        booth.scope(_account, null);
        questions.scope(_account, null);
        love.scope(_account, null);
        sealed.scope(_account, null);
        presence.scope(_account, null);
        distance.scope(_account, null);
        _hidePlans();
      }
      if (error.message == 'Second factor required') {
        _serverNeedsFactor = true;
        failure = null;
        _stopWatching();
        return;
      }
      _retry();
    } catch (_) {
      if (active()) _retry();
    } finally {
      if (active()) {
        _refreshing = null;
        if (_reconcileAgain && failure == null) {
          _schedule(const Duration(milliseconds: 400));
        }
        notifyListeners();
      }
    }
  }

  void _retry() {
    failure = 'Cloud space is unavailable. You can try again.';
    if (_attempt < 5 && _foreground) {
      final delay = (3 << _attempt++) + _random.nextInt(3);
      _schedule(Duration(seconds: delay));
    }
  }

  Future<void> requestCode(String address) =>
      _client.auth.signInWithOtp(email: address);

  Future<void> verifyCode(String address, String code) async {
    await _client.auth.verifyOTP(
      email: address,
      token: code,
      type: OtpType.email,
    );
  }

  Future<void> requestDeletionCode() {
    final address = email;
    if (!signedIn || address == null) {
      throw const FormatException('A verified email address is required.');
    }
    return _client.auth
        .signInWithOtp(email: address, shouldCreateUser: false)
        .timeout(const Duration(seconds: 15));
  }

  Future<void> verifyDeletionCode(String code) async {
    final address = email;
    final account = _account;
    if (address == null || account == null) {
      throw const FormatException('Sign in to continue.');
    }
    final result = await _client.auth
        .verifyOTP(email: address, token: code, type: OtpType.email)
        .timeout(const Duration(seconds: 15));
    if (_disposed ||
        result.user?.id != account ||
        _client.auth.currentUser?.id != account) {
      throw const FormatException('Sign in to continue.');
    }
  }

  Future<String?> deletionReceipt() => _sessionStorage.secure.read(
    key: '${_sessionStorage.prefix}/deletion-receipt',
  );

  Future<String> deletionStatus(String receipt) async {
    final publicApi = SupabaseClient(
      _projectUrl,
      _publishableKey,
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );
    try {
      return await publicApi
              .rpc(
                'miyori_v3_account_deletion_status',
                params: {'receipt': receipt},
              )
              .timeout(const Duration(seconds: 15))
          as String;
    } finally {
      await publicApi.dispose();
    }
  }

  Future<String> deleteAccount(String receipt) async {
    final removedAccount = _account;
    if (removedAccount == null || needsFactor) {
      throw const FormatException('Verify your sign-in first.');
    }
    await _sessionStorage.secure.write(
      key: '${_sessionStorage.prefix}/deletion-receipt',
      value: receipt,
    );
    String result;
    try {
      result = await _request('request_account_deletion', {
        'receipt': receipt,
      }) as String;
    } catch (_) {
      // Recover an acknowledgement lost after the transaction committed.
      result = await deletionStatus(receipt);
      if (result == 'unknown') rethrow;
    }
    // The server already revoked all sessions. A failed network sign-out
    // must not change the outcome shown to the user.
    try {
      await signOut();
    } catch (_) {
      await _sessionStorage.removePersistedSession();
    }
    try {
      await world.vault.clearCloudAccount(removedAccount);
      await CloudSealed.forget(const SecureKeyStore(), removedAccount);
    } catch (_) {
      // Cloud deletion is already queued. Settings still offers device erasure.
    }
    return result;
  }

  Future<bool> signInWith(OAuthProvider provider) =>
      _client.auth.signInWithOAuth(
        provider,
        redirectTo: CloudLink.auth.toString(),
        authScreenLaunchMode: LaunchMode.externalApplication,
        // Google otherwise reuses the browser's last account without asking,
        // so a second person on a shared device could never sign in.
        queryParams: provider == OAuthProvider.google
            ? const {'prompt': 'select_account'}
            : null,
      );

  Future<void> signOut() async {
    if (_signingOut) return;
    _signingOut = true;
    final ledger = plans;
    final account = _account;
    _account = null;
    _stopWatching();
    _invalidate();
    notifyListeners();
    try {
      if (ledger != null) await ledger.idle;
      await photos.idle;
      await booth.idle;
      await questions.idle;
      await love.idle;
      await sealed.idle;
      try {
        if (account != null && alerts.available) {
          await alerts.disable(account, signedOut: true);
        }
      } finally {
        await _client.auth
            .signOut(scope: SignOutScope.local)
            .timeout(const Duration(seconds: 15));
      }
    } finally {
      _signingOut = false;
    }
  }

  Future<void> _refreshAfter(Future<dynamic> Function() change) async {
    final generation = _generation;
    await change();
    await _refreshing;
    if (!_disposed && generation == _generation) await refresh();
  }

  Future<void> startCouple() => _refreshAfter(() => _request('create_couple'));

  Future<void> createInvite() async {
    final room = _room;
    if (room == null || _paired) return;
    final result = await _request('create_invite', {'room': room}) as Map;
    if (!_disposed && room == _room && !_paired) {
      invite = (
        code: result['code'] as String,
        expiry: DateTime.parse(result['expiresAt'] as String),
      );
      notifyListeners();
    }
  }

  Future<void> cancelInvite() => _refreshAfter(() async {
    final room = _room;
    if (room == null) return;
    await _request('cancel_invite', {'room': room});
    if (room == _room) invite = null;
  });

  Future<String> join(String code) async {
    late String status;
    await _refreshAfter(() async {
      final result = await _request('join_couple', {'code': code}) as Map;
      status = result['status'] as String;
    });
    return status;
  }

  Future<void> leave() async {
    final room = _room;
    final generation = _generation;
    if (room == null) return;
    await _request('leave_couple', {'room': room});
    if (!_disposed && generation == _generation && room == _room) {
      _invalidate();
      notifyListeners();
      await refresh();
    }
  }

  Iterable<Entry> get publishable sync* {
    final ledger = plans;
    if (ledger == null || ledger.closed) return;
    for (final kind in cloudPlanKinds) {
      yield* world
          .list(kind)
          .where(
            (entry) =>
                entry.owner == world.me &&
                !entry.isPrivate &&
                entry.releaseAt == null &&
                ledger.row(entry.id) == null &&
                (kind != couponKind ||
                    couponStatus(entry.data, DateTime.now().toUtc()) ==
                        CouponStatus.available) &&
                cloudPlanPayload(kind, entry.data) != null,
          );
    }
  }

  Future<void> publish(String id, String expectedOperation) async {
    final ledger = plans;
    final entry = world.entry(id);
    if (ledger == null ||
        entry == null ||
        entry.operation != expectedOperation ||
        !publishable.any((candidate) => candidate.id == id)) {
      throw const FormatException(
        'This entry changed. Reopen it to edit the latest version.',
      );
    }
    await ledger.stage(entry, entry.data, deleted: false);
    _schedule(const Duration(seconds: 2));
  }

  /// The guest to cloud migration for the current couple ledger. The server
  /// check (`miyori_v3_migration_status`) returns counts only.
  GuestMigration guestMigration(CloudPlans ledger) => GuestMigration(
    world: world,
    plans: ledger,
    status: (ids) async {
      if (_disposed || !identical(plans, ledger) || ledger.closed) {
        throw const FormatException('Cloud space is unavailable.');
      }
      return Json.from(
        await _request('migration_status', {'room': ledger.couple, 'ids': ids})
            as Map,
      );
    },
  );

  /// New cloud records the couple can still create, or null when unknown.
  Future<int?> migrationAllowance(CloudPlans ledger) async {
    try {
      final status = await guestMigration(ledger).status!(const []);
      final limit = status['recordLimit'], used = status['records'];
      if (limit is! int || used is! int) return null;
      return (limit - used - ledger.pendingCount).clamp(0, limit);
    } catch (_) {
      // Offline or an older server: the migration falls back to a local cap.
      return null;
    }
  }

  /// Non-secret server feature flags. Missing or unreachable flags fall back
  /// to [defaults], so an outage never hides data or bypasses a check.
  Future<Map<String, bool>> featureFlags({
    Map<String, bool> defaults = const {},
  }) async {
    if (!signedIn) return defaults;
    try {
      final flags = await _request('feature_flags');
      return {
        ...defaults,
        if (flags is Map)
          for (final flag in flags.entries)
            if (flag.key is String && flag.value is bool)
              flag.key as String: flag.value as bool,
      };
    } catch (_) {
      return defaults;
    }
  }

  Future<void> shareStartDate(
    CloudPlans ledger,
    DateTime date,
    String expectedOperation,
  ) async {
    if (!identical(plans, ledger) || ledger.closed) {
      throw const FormatException('Cloud space is unavailable.');
    }
    final data = {'title': 'Relationship start date', 'date': dayKey(date)};
    final entry =
        ledger.row(ledger.couple)?.entry ??
        Entry(
          id: ledger.couple,
          kind: 'counter',
          owner: world.me,
          data: data,
          operation: '',
          updated: DateTime.now().toUtc(),
        );
    if (entry.kind != 'counter') {
      throw const FormatException('This entry cannot be edited.');
    }
    await ledger.stage(
      entry,
      data,
      deleted: false,
      expectedOperation: expectedOperation,
    );
    _schedule(const Duration(seconds: 2));
  }

  Future<File> exportCouple(
    CloudPlans ledger,
    Directory working, {
    required String password,
    required bool includePhotos,
    required bool Function() canContinue,
  }) {
    final generation = _generation;
    return CloudExport(
      room: ledger.couple,
      account: ledger.account,
      request: _request,
      active: () =>
          !_disposed &&
          generation == _generation &&
          identical(plans, ledger) &&
          !ledger.closed &&
          canContinue(),
      download: (id) => _client.storage
          .from(cloudPhotoBucket)
          .download('${ledger.couple}/$id.jpg')
          .timeout(const Duration(seconds: 35)),
    ).write(working, password: password, includePhotos: includePhotos);
  }

  Future<dynamic> checkinRequest(
    CloudPlans ledger,
    String action, [
    Json params = const {},
  ]) async {
    void checkMembership() {
      if (_disposed || !identical(plans, ledger) || ledger.closed) {
        throw const FormatException('Cloud space is unavailable.');
      }
    }

    checkMembership();
    final data = await _request('checkin_$action', {
      ...params,
      'room': ledger.couple,
    });
    checkMembership();
    return data;
  }

  @override
  void dispose() {
    _disposed = true;
    _rewatch?.cancel();
    _touch?.dispose();
    _touch = null;
    unawaited(_checkinsChanged.close());
    alerts.dispose();
    photos.dispose();
    booth.dispose();
    questions.dispose();
    love.dispose();
    sealed.dispose();
    presence.dispose();
    distance.dispose();
    _auth.cancel();
    _scheduled?.cancel();
    _stopWatching();
    plans?.close();
    super.dispose();
  }
}
