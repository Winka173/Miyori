import 'package:flutter/widgets.dart';
import 'package:local_auth/local_auth.dart';

import 'desk.dart';
import 'model.dart';

typedef DeviceAuthentication = Future<bool> Function(String reason);

enum AppLockFailure { cancelled, unavailable, unexpected }

class AppLock extends ChangeNotifier {
  AppLock(this.world, {DeviceAuthentication? authenticate})
    : _authenticate = authenticate ?? _systemAuthentication,
      _enabled = world.preferences['appLock'] == true,
      _locked = world.preferences['appLock'] == true {
    world.addListener(_readPreference);
  }

  static final _system = LocalAuthentication();

  static Future<bool> _systemAuthentication(String reason) =>
      _system.authenticate(localizedReason: reason);

  final World world;
  final DeviceAuthentication _authenticate;
  bool _enabled, _locked;
  bool _active = true, _busy = false, _disposed = false;
  AppLockFailure? failure;

  bool get enabled => _enabled;
  bool get locked => _enabled && _locked;
  bool get active => _active;
  bool get busy => _busy;
  bool get coversContent => _enabled && (_locked || !_active);

  void _readPreference() {
    final enabled = world.preferences['appLock'] == true;
    if (enabled == _enabled) return;
    _enabled = enabled;
    _locked = enabled;
    failure = null;
    notifyListeners();
  }

  void visibility(AppLifecycleState state) {
    // On a PC another window in front changes nothing; minimised locks.
    _active =
        state == AppLifecycleState.resumed ||
        onPc && state == AppLifecycleState.inactive;
    if (_enabled &&
        (state == AppLifecycleState.hidden ||
            state == AppLifecycleState.paused ||
            state == AppLifecycleState.detached)) {
      _locked = true;
    }
    notifyListeners();
  }

  Future<void> unlock({String reason = 'Unlock your Miyori space'}) async {
    if (!locked || !_active || _busy) return;
    await _verify(reason, () async => _locked = false);
  }

  Future<void> setEnabled(bool enabled, {String? reason}) async {
    if (enabled == _enabled || !_active || locked || _busy) return;
    final owner = world.me;
    await _verify(
      reason ??
          (enabled
              ? 'Turn on the Miyori app lock'
              : 'Turn off the Miyori app lock'),
      () async {
        if (world.me != owner || !world.exists) return;
        await world.setting('appLock', enabled);
        _locked = false;
      },
    );
  }

  Future<void> _verify(
    String reason,
    Future<void> Function() onApproved,
  ) async {
    _busy = true;
    failure = null;
    notifyListeners();
    try {
      final approved = await _authenticate(reason);
      if (_disposed) return;
      if (approved) {
        await onApproved();
      } else {
        failure = AppLockFailure.cancelled;
      }
    } on LocalAuthException catch (error) {
      failure = switch (error.code) {
        LocalAuthExceptionCode.userCanceled ||
        LocalAuthExceptionCode.systemCanceled ||
        LocalAuthExceptionCode.timeout => AppLockFailure.cancelled,
        _ => AppLockFailure.unavailable,
      };
    } catch (_) {
      failure = AppLockFailure.unexpected;
    } finally {
      _busy = false;
      if (!_disposed) notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    world.removeListener(_readPreference);
    super.dispose();
  }
}
