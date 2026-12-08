import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:in_app_purchase_android/in_app_purchase_android.dart';

const plusProduct = String.fromEnvironment('MIYORI_LIFETIME_PRODUCT');
const playLicenseKey = String.fromEnvironment('MIYORI_PLAY_LICENSE_KEY');
const termsUrl = String.fromEnvironment('MIYORI_TERMS_URL');
const privacyUrl = String.fromEnvironment('MIYORI_PRIVACY_URL');

class Premium extends ChangeNotifier {
  static const _native = MethodChannel('miyori/billing');
  InAppPurchase get _store => InAppPurchase.instance;
  StreamSubscription<List<PurchaseDetails>>? _subscription;
  Timer? _pendingTimeout;
  Future<void>? _refresh;
  Future<void> _events = Future.value();
  ProductDetails? lifetime;
  String status = '';
  bool active = false, ready = false, waiting = false, _disposed = false;

  bool get configured =>
      plusProduct.isNotEmpty &&
      (Platform.isIOS || Platform.isAndroid && playLicenseKey.isNotEmpty);

  Future<void> initialize() async {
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
    } catch (_) {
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
    active = owned;
    _notify();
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
            active = true;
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
