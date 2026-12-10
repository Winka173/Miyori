import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:in_app_purchase_android/in_app_purchase_android.dart';

import 'diagnostics.dart';
import 'storage.dart';

const plusProduct = String.fromEnvironment('MIYORI_LIFETIME_PRODUCT');
const playLicenseKey = String.fromEnvironment('MIYORI_PLAY_LICENSE_KEY');
const termsUrl = String.fromEnvironment('MIYORI_TERMS_URL');
const privacyUrl = String.fromEnvironment('MIYORI_PRIVACY_URL');

/// Remembers the last entitlement the store verified on this device.
abstract interface class EntitlementCache {
  Future<bool> read(String product);
  Future<void> write(String product, bool owned);
}

/// Keeps the verified entitlement in the Vault's encrypted settings.
class VaultEntitlementCache implements EntitlementCache {
  VaultEntitlementCache(this.vault);
  final Vault vault;
  static const key = 'plusEntitlement';

  @override
  Future<bool> read(String product) async {
    if (product.isEmpty) return false;
    final stored = await vault.setting(key, <String, dynamic>{});
    return stored['product'] == product && stored['owned'] == true;
  }

  @override
  Future<void> write(String product, bool owned) => owned
      ? vault.commit(
          settings: {
            key: {
              'product': product,
              'owned': true,
              'verified': DateTime.now().toUtc().toIso8601String(),
            },
          },
        )
      : vault.commit(deleteSettings: [key]);
}

class Premium extends ChangeNotifier {
  Premium({this.cache, this.product = plusProduct});

  /// Optional: keeps Plus unlocked while the store is unreachable. Pass
  /// `VaultEntitlementCache(world.vault)` from the app shell.
  final EntitlementCache? cache;
  final String product;
  static const _native = MethodChannel('miyori/billing');
  InAppPurchase get _store => InAppPurchase.instance;
  StreamSubscription<List<PurchaseDetails>>? _subscription;
  Timer? _pendingTimeout;
  Future<void>? _refresh;
  Future<void> _events = Future.value();
  ProductDetails? lifetime;
  String status = '';
  bool ready = false, waiting = false, _disposed = false;
  bool? _verified;
  bool _cached = false;

  /// The single Plus check. A fresh store answer wins; until the store
  /// answers (offline, store unavailable) the last verified purchase counts.
  bool get active => _verified ?? _cached;

  bool get configured =>
      plusProduct.isNotEmpty &&
      (Platform.isIOS || Platform.isAndroid && playLicenseKey.isNotEmpty);

  Future<void> initialize() async {
    if (_disposed) return;
    await _loadCache();
    if (!configured || _disposed) return;
    _subscription ??= _store.purchaseStream.listen(
      (orders) => _events = _events.then((_) => _receive(orders)),
      onError: (Object _) {
        _setStatus(
          'The store could not confirm the purchase. Check Restore purchases.',
        );
      },
    );
    await refresh();
  }

  Future<void> refresh() {
    if (!configured || _disposed) return Future.value();
    return _refresh ??= _load().whenComplete(() => _refresh = null);
  }

  Future<void> _load() async {
    try {
      ready = await _store.isAvailable();
      if (!ready) {
        status = 'The app store is temporarily unavailable.';
        return;
      }
      await _checkOwned();
      final offers = await _store.queryProductDetails({plusProduct});
      lifetime = offers.productDetails.firstOrNull;
      status = lifetime == null ? 'Lifetime is unavailable in this store.' : '';
    } catch (error) {
      Diagnostics.record(error, where: 'premium/refresh');
      status = 'Could not refresh store access. Try again shortly.';
    } finally {
      _notify();
    }
  }

  Future<void> _checkOwned({bool restore = false}) async {
    final bool owned;
    if (Platform.isIOS) {
      owned =
          await _native.invokeMethod<bool>(
            restore ? 'restoreApple' : 'verifyApple',
            {'product': plusProduct},
          ) ??
          false;
    } else {
      final android = _store
          .getPlatformAddition<InAppPurchaseAndroidPlatformAddition>();
      final past = await android.queryPastPurchases();
      if (past.error != null) {
        throw StateError('Purchase inventory unavailable.');
      }
      var verified = false;
      for (final purchase in past.pastPurchases.where(
        (e) => e.productID == plusProduct,
      )) {
        if (purchase.status != PurchaseStatus.purchased &&
            purchase.status != PurchaseStatus.restored) {
          continue;
        }
        if (await _verifyPlay(purchase)) {
          if (purchase.pendingCompletePurchase) {
            await _store.completePurchase(purchase);
          }
          verified = true;
        }
      }
      owned = verified;
    }
    await _remember(owned);
  }

  Future<void> _loadCache() async {
    final store = cache;
    if (store == null) return;
    try {
      _cached = await store.read(product);
    } catch (error) {
      Diagnostics.record(error, where: 'premium/cache-read');
    }
    _notify();
  }

  /// Records an authoritative store answer and updates the cache.
  Future<void> _remember(bool owned) async {
    _verified = owned;
    _notify();
    if (_cached == owned) return;
    _cached = owned;
    try {
      await cache?.write(product, owned);
    } catch (error) {
      Diagnostics.record(error, where: 'premium/cache-write');
    }
  }

  Future<bool> _verifyPlay(PurchaseDetails purchase) async {
    if (purchase is! GooglePlayPurchaseDetails) return false;
    final receipt = purchase.billingClientPurchase;
    return await _native.invokeMethod<bool>('verifyPlay', {
          'data': receipt.originalJson,
          'signature': receipt.signature,
          'product': plusProduct,
          'publicKey': playLicenseKey,
        }) ??
        false;
  }

  Future<void> purchase(ProductDetails product) async {
    if (!ready || waiting || active || product.id != plusProduct) return;
    waiting = true;
    status = '';
    _notify();
    try {
      final started = await _store.buyNonConsumable(
        purchaseParam: PurchaseParam(productDetails: product),
      );
      if (!started) {
        _setStatus('The store could not open checkout.');
      } else if (waiting && !_disposed) {
        _pendingTimeout?.cancel();
        _pendingTimeout = Timer(
          const Duration(minutes: 2),
          () => _setStatus(
            'Waiting for store confirmation. You can check Restore purchases.',
          ),
        );
      }
    } catch (_) {
      _setStatus(
        'Checkout did not complete. You can try again or restore purchases.',
      );
    }
  }

  Future<void> _receive(List<PurchaseDetails> orders) async {
    if (_disposed) return;
    for (final order in orders.where((e) => e.productID == plusProduct)) {
      switch (order.status) {
        case PurchaseStatus.pending:
          _setStatus(
            'Payment is pending. Plus opens after store confirmation.',
          );
        case PurchaseStatus.canceled:
          _setStatus('Purchase cancelled.');
        case PurchaseStatus.error:
          _setStatus(
            'Purchase failed. You can try again or restore purchases.',
          );
        case PurchaseStatus.purchased:
        case PurchaseStatus.restored:
          try {
            final verified = Platform.isIOS
                ? await _native.invokeMethod<bool>('verifyApple', {
                        'product': plusProduct,
                      }) ==
                      true
                : await _verifyPlay(order);
            if (!verified) {
              _setStatus(
                'Miyori could not verify this purchase on the device.',
              );
              continue;
            }
            if (order.pendingCompletePurchase) {
              await _store.completePurchase(order);
            }
            await _remember(true);
            _setStatus('Miyori Plus is active.');
          } catch (_) {
            _setStatus(
              'Confirmation is still pending. Check Restore purchases.',
            );
          }
      }
    }
  }

  Future<void> restore() async {
    if (!ready || waiting) return;
    waiting = true;
    _notify();
    try {
      await _checkOwned(restore: true);
      _setStatus(
        active
            ? 'Your Lifetime access has been restored.'
            : 'The store did not find a Lifetime purchase.',
      );
    } catch (_) {
      _setStatus(
        'Restore is unavailable right now. Try again from your store account.',
      );
    }
  }

  void _setStatus(String message) {
    _pendingTimeout?.cancel();
    waiting = false;
    status = message;
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _pendingTimeout?.cancel();
    _subscription?.cancel();
    super.dispose();
  }
}
