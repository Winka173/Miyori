import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:in_app_purchase_android/in_app_purchase_android.dart';

import 'cloud_billing.dart';
import 'desk.dart';
import 'diagnostics.dart';
import 'storage.dart';

export 'cloud_billing.dart'
    show
        BillingBackend,
        CloudEntitlement,
        MicrosoftTickets,
        PremiumPlan,
        PremiumSource,
        PremiumState,
        StorageAllowance,
        StoreProof,
        SupabaseBilling,
        VerifyResult,
        VerifyStatus;

/// Store product ids come from dart-define only. No id or price is
/// hardcoded; prices shown are the store's own `ProductDetails.price`.
const plusProduct = String.fromEnvironment('MIYORI_LIFETIME_PRODUCT');
const plusMonthlyProduct = String.fromEnvironment('MIYORI_MONTHLY_PRODUCT');
const plusSixMonthProduct = String.fromEnvironment('MIYORI_SIXMONTH_PRODUCT');
const plusYearlyProduct = String.fromEnvironment('MIYORI_YEARLY_PRODUCT');

/// The add-on's own 12-letter ID in the Microsoft Store. Without it a Windows
/// build sells nothing; Plus bought on a phone still works there.
const windowsPlusProduct = String.fromEnvironment('MIYORI_WINDOWS_LIFETIME_ID');
const playLicenseKey = String.fromEnvironment('MIYORI_PLAY_LICENSE_KEY');
const termsUrl = String.fromEnvironment('MIYORI_TERMS_URL');
const privacyUrl = String.fromEnvironment('MIYORI_PRIVACY_URL');

/// Remembers the last entitlement the store verified on this device.
abstract interface class EntitlementCache {
  Future<bool> read(String product);
  Future<void> write(String product, bool owned);
}

/// Remembers the last server-verified Couple Premium answer per account, for
/// offline use. Holds plan and state only.
abstract interface class CloudEntitlementCache {
  Future<CloudEntitlement?> readCloud(String account);
  Future<void> writeCloud(CloudEntitlement entitlement);
}

/// Keeps the verified entitlement in the Vault's encrypted settings.
class VaultEntitlementCache implements EntitlementCache, CloudEntitlementCache {
  VaultEntitlementCache(this.vault);
  final Vault vault;
  static const key = 'plusEntitlement';
  static const cloudKey = 'plusCloudEntitlement';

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

  @override
  Future<CloudEntitlement?> readCloud(String account) async {
    final stored = CloudEntitlement.fromCache(
      await vault.setting(cloudKey, <String, dynamic>{}),
    );
    return stored?.account == account ? stored : null;
  }

  @override
  Future<void> writeCloud(CloudEntitlement entitlement) =>
      vault.commit(settings: {cloudKey: entitlement.toJson()});
}

/// Miyori Plus (Couple Premium).
///
/// Two paths:
/// - Guest (no cloud account): the existing Lifetime flow, verified on the
///   device by the store and cached in the vault.
/// - Signed in: purchases carry the account id as obfuscatedAccountId /
///   appAccountToken, the server verifies them with the store, and the
///   server's entitlement (own purchase or the partner's couple grant) is
///   cached for offline use.
///
/// Plus only gates creative extras. Nothing here hides or deletes data.
class Premium extends ChangeNotifier {
  Premium({
    this.cache,
    this.product = plusProduct,
    this.monthlyProductId = plusMonthlyProduct,
    this.sixMonthProductId = plusSixMonthProduct,
    this.yearlyProductId = plusYearlyProduct,
    this.windowsProduct = windowsPlusProduct,
    this.deviceCheck,
    this.hintInterval = const Duration(seconds: 20),
    BillingBackend? billing,
  }) {
    _attachListener(billing);
    _billing = billing;
  }

  /// Optional: keeps Plus unlocked while the store is unreachable. Pass
  /// `VaultEntitlementCache(world.vault)` from the app shell.
  final EntitlementCache? cache;

  /// The Lifetime product id.
  final String product;
  final String monthlyProductId;

  /// Lifetime's Store ID on Windows, where only Lifetime is sold.
  final String windowsProduct;

  /// Whether this build can check Lifetime with the store on the device; null
  /// reads it from the platform and the build's settings.
  final bool? deviceCheck;

  /// The shortest time between two entitlement checks caused by cloud hints.
  final Duration hintInterval;

  /// Longer subscription periods. The server treats every subscription as
  /// the `monthly` plan (a renewing subscription); only the period differs.
  final String sixMonthProductId, yearlyProductId;

  Set<String> get _subscriptionIds =>
      {monthlyProductId, sixMonthProductId, yearlyProductId}..remove('');
  static const _native = MethodChannel('miyori/billing');
  static const _windowsStore = MethodChannel('miyori/store');
  InAppPurchase get _store => InAppPurchase.instance;
  StreamSubscription<List<PurchaseDetails>>? _subscription;
  Timer? _pendingTimeout, _hint;
  Future<void>? _refresh;
  Future<void>? _cloudRefresh;
  Future<void> _events = Future.value();
  ProductDetails? lifetime, monthly, sixMonths, yearly;

  /// The subscription this phone's store account holds. The server only knows
  /// that there is one, not its period; null when it was bought elsewhere.
  String? _heldSubscription;

  /// Whether [period] is the plan this person pays for. A plan the partner
  /// bought is not theirs.
  bool holds(ProductDetails period) {
    if (!active || source == PremiumSource.partner) return false;
    return period.id == product
        ? plan == PremiumPlan.lifetime
        : plan == PremiumPlan.monthly && period.id == _heldSubscription;
  }

  /// Subscription offers the store returned, shortest period first.
  List<ProductDetails> get subscriptions =>
      [monthly, sixMonths, yearly].nonNulls.toList();
  String status = '';
  bool ready = false, waiting = false, _disposed = false, _initialized = false;
  bool? _verified;
  bool _cached = false;
  BillingBackend? _billing;
  String? _cloudAccount;
  CloudEntitlement? _cloud;
  bool _cloudFresh = false;
  DateTime? _cloudFetched;

  /// The current server entitlement for the signed-in account (fresh, or the
  /// cached one while offline). Null when signed out or never fetched.
  CloudEntitlement? get cloud =>
      _cloud != null && _cloud!.account == account ? _cloud : null;

  /// True when [cloud] came from the server in this session.
  bool get cloudFresh => _cloudFresh && cloud != null;

  bool get _localActive => _verified ?? _cached;

  bool get _cloudActive {
    final current = cloud;
    if (current == null) return false;
    final now = DateTime.now().toUtc();
    return _cloudFresh ? current.activeAt(now) : current.honoredAt(now);
  }

  /// The single Plus check. The account's own or partner's verified
  /// entitlement, or a Lifetime this device's store verified.
  bool get active => _localActive || _cloudActive;

  PremiumSource? get source {
    if (_cloudActive && cloud!.source == PremiumSource.mine) {
      return PremiumSource.mine;
    }
    if (_localActive) return PremiumSource.device;
    return _cloudActive ? cloud!.source : null;
  }

  PremiumPlan get plan {
    if (_cloudActive && cloud!.source == PremiumSource.mine) return cloud!.plan;
    if (_localActive) return PremiumPlan.lifetime;
    return _cloudActive ? cloud!.plan : PremiumPlan.free;
  }

  /// The signed-in Miyori account, used as the store's account token.
  String? get account => _billing?.account;
  bool get signedIn => account != null;

  bool get configured => onPc
      ? windowsProduct.isNotEmpty
      : (product.isNotEmpty || _subscriptionIds.isNotEmpty) &&
            (Platform.isIOS || Platform.isAndroid);

  /// Guests verify Lifetime on the device: iOS via StoreKit 2, Android with
  /// the Play licence key, Windows with the Store licence kept on the PC.
  bool get _deviceVerification =>
      deviceCheck ??
      (onPc && windowsProduct.isNotEmpty ||
          product.isNotEmpty &&
              (Platform.isIOS ||
                  Platform.isAndroid && playLicenseKey.isNotEmpty));

  /// Monthly is sold only to signed-in accounts (it needs the server).
  bool get canBuyMonthly => signedIn && subscriptions.isNotEmpty && ready;
  bool get canBuyLifetime =>
      lifetime != null && ready && (signedIn || _deviceVerification);

  /// Connects (or disconnects, with null) the cloud account. Call when the
  /// app's `CloudAccount` appears or goes away.
  void attach(BillingBackend? billing) {
    if (identical(billing, _billing) || _disposed) return;
    _attachListener(billing);
    _billing = billing;
    _accountChanged();
  }

  void _attachListener(BillingBackend? next) {
    _billing?.changes?.removeListener(_onCloudChanged);
    next?.changes?.addListener(_onCloudChanged);
  }

  void _onCloudChanged() {
    if (_disposed) return;
    if (account != _cloudAccount) {
      _accountChanged();
      return;
    }
    // Pairing, unpairing and realtime hints arrive as cloud refreshes.
    final last = _cloudFetched;
    final wait = last == null
        ? Duration.zero
        : hintInterval - DateTime.now().difference(last);
    if (wait <= Duration.zero) {
      unawaited(refreshCloud());
    } else {
      // A hint can bring a renewal or refund seconds after the last check:
      // it waits, it is never dropped.
      _hint ??= Timer(wait, () {
        _hint = null;
        unawaited(refreshCloud());
      });
    }
  }

  void _accountChanged() {
    _cloudAccount = account;
    _cloud = null;
    _cloudFresh = false;
    _cloudFetched = null;
    _toldServer = null;
    _notify();
    if (!_initialized) return;
    unawaited(
      _loadCloudCache().then((_) async {
        await refreshCloud();
        // A purchase made before signing in.
        if (onPc && _localActive) await _tellServer();
      }),
    );
  }

  Future<void> initialize() async {
    if (_disposed) return;
    _initialized = true;
    _cloudAccount = account;
    await _loadCache();
    await _loadCloudCache();
    await refreshCloud();
    if (!configured || _disposed) return;
    if (onPc) return refresh();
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
    if (_disposed) return Future.value();
    final cloudCheck = refreshCloud();
    if (!configured) return cloudCheck;
    return Future.wait([
      cloudCheck,
      _refresh ??= _load().whenComplete(() => _refresh = null),
    ]);
  }

  /// Asks the server for the signed-in account's entitlement.
  Future<void> refreshCloud() {
    final backend = _billing;
    final id = backend?.account;
    if (_disposed || backend == null || id == null) return Future.value();
    return _cloudRefresh ??= () async {
      try {
        final answer = await backend.entitlement();
        if (_disposed || backend.account != id) return;
        await _applyCloud(answer);
      } catch (error) {
        // Offline or unavailable: the cached answer stays in effect.
        Diagnostics.record(error, where: 'premium/cloud');
      } finally {
        _cloudFetched = DateTime.now();
        _cloudRefresh = null;
      }
    }();
  }

  Future<void> _applyCloud(CloudEntitlement answer) async {
    if (answer.account != account) return;
    _cloud = answer;
    _cloudFresh = true;
    _notify();
    final store = cache;
    if (store is CloudEntitlementCache) {
      try {
        await (store as CloudEntitlementCache).writeCloud(answer);
      } catch (error) {
        Diagnostics.record(error, where: 'premium/cloud-cache');
      }
    }
  }

  Future<void> _loadCloudCache() async {
    final store = cache;
    final id = account;
    if (store is! CloudEntitlementCache || id == null) return;
    try {
      final stored = await (store as CloudEntitlementCache).readCloud(id);
      if (stored != null && account == id && !_cloudFresh) {
        _cloud = stored;
        _notify();
      }
    } catch (error) {
      Diagnostics.record(error, where: 'premium/cloud-cache-read');
    }
  }

  Future<void> _load() async {
    if (onPc) {
      await _askWindows('read');
      return;
    }
    try {
      ready = await _store.isAvailable();
      if (!ready) {
        status = 'The app store is temporarily unavailable.';
        return;
      }
      await _checkOwned();
      if (signedIn && Platform.isAndroid) await _syncPending();
      final ids = {product, ..._subscriptionIds}..remove('');
      final offers = await _store.queryProductDetails(ids);
      lifetime = offers.productDetails
          .where((item) => item.id == product)
          .firstOrNull;
      monthly = _baseOffer(offers.productDetails, monthlyProductId);
      sixMonths = _baseOffer(offers.productDetails, sixMonthProductId);
      yearly = _baseOffer(offers.productDetails, yearlyProductId);
      status = lifetime == null && subscriptions.isEmpty
          ? 'Lifetime is unavailable in this store.'
          : '';
    } catch (error) {
      Diagnostics.record(error, where: 'premium/refresh');
      status = 'Could not refresh store access. Try again shortly.';
    } finally {
      _notify();
    }
  }

  /// Talks to the Microsoft Store. Lifetime is a Durable add-on; Windows keeps
  /// its licence for the Microsoft account, so it is right offline too.
  Future<String> _askWindows(String method) async {
    var answer = 'unavailable';
    try {
      final state = await _windowsStore.invokeMapMethod<String, Object?>(
        method,
        {'product': windowsProduct},
      );
      answer = state?['status'] as String? ?? answer;
      final price = state?['price'] as String? ?? '';
      if (price.isNotEmpty) {
        lifetime = ProductDetails(
          id: product,
          title: state?['title'] as String? ?? '',
          description: '',
          price: price,
          // The Store gives the price as text only.
          rawPrice: 0,
          currencyCode: '',
        );
      }
      ready = lifetime != null;
      status = ready || answer == 'owned'
          ? ''
          : 'The app store is temporarily unavailable.';
      if (answer == 'owned') {
        await _remember(true);
      } else if (answer == 'ready') {
        await _remember(false);
      }
    } catch (error) {
      Diagnostics.record(error, where: 'premium/windows');
      status = 'Could not refresh store access. Try again shortly.';
    } finally {
      _notify();
    }
    if (answer == 'owned') await _tellServer(always: method != 'read');
    return answer;
  }

  DateTime? _toldServer;

  /// Records a Microsoft Store purchase with the signed-in account, so the
  /// partner and the cloud space get Plus too. Again once a day, which is how
  /// a refund reaches the server.
  Future<void> _tellServer({bool always = false}) async {
    final backend = _billing;
    final id = account;
    final last = _toldServer;
    if (id == null ||
        backend is! MicrosoftTickets ||
        !always &&
            last != null &&
            DateTime.now().difference(last) < const Duration(days: 1)) {
      return;
    }
    try {
      final ticket = await (backend as MicrosoftTickets).microsoftTicket();
      if (ticket == null || _disposed || account != id) return;
      final key = await _windowsStore.invokeMethod<String>('key', {
        'ticket': ticket,
        'account': id,
      });
      if (key == null || key.isEmpty || account != id) return;
      final result = await verifyProof(StoreProof.microsoft(key: key));
      if (result != VerifyStatus.unavailable) _toldServer = DateTime.now();
    } catch (error) {
      Diagnostics.record(error, where: 'premium/windows-proof');
    }
  }

  /// Play lists one entry per subscription offer; the base plan (no offer
  /// id) is the plain price for the period.
  ProductDetails? _baseOffer(List<ProductDetails> items, String id) {
    if (id.isEmpty) return null;
    final matching = items.where((item) => item.id == id);
    for (final item in matching) {
      if (item is GooglePlayProductDetails) {
        final offers = item.productDetails.subscriptionOfferDetails;
        final index = item.subscriptionIndex;
        if (offers != null &&
            index != null &&
            index < offers.length &&
            offers[index].offerId == null) {
          return item;
        }
      }
    }
    return matching.firstOrNull;
  }

  /// Play purchases that were never acknowledged (the app closed before the
  /// server answered) are sent to the server again. So is a subscription Play
  /// still holds while the server says Free: its renewal notice is late.
  Future<void> _syncPending() async {
    final android = _store
        .getPlatformAddition<InAppPurchaseAndroidPlatformAddition>();
    final past = await android.queryPastPurchases();
    if (past.error != null) return;
    await _cloudRefresh;
    final behind = cloudFresh && !_cloudActive;
    _heldSubscription = past.pastPurchases
        .where(
          (e) =>
              _subscriptionIds.contains(e.productID) &&
              e.status == PurchaseStatus.purchased,
        )
        .firstOrNull
        ?.productID;
    for (final order in past.pastPurchases.where(
      (e) =>
          _ours(e.productID) &&
          e.status == PurchaseStatus.purchased &&
          (e.pendingCompletePurchase ||
              behind && _subscriptionIds.contains(e.productID)),
    )) {
      final proof = _proof(order);
      if (proof == null) continue;
      final result = await verifyProof(proof);
      if (order.pendingCompletePurchase &&
          (result == VerifyStatus.verified ||
              result == VerifyStatus.inactive)) {
        await _store.completePurchase(order);
      }
    }
  }

  /// Device-side Lifetime check (guest path, and a fallback when the server
  /// is unreachable).
  Future<void> _checkOwned({bool restore = false}) async {
    if (!_deviceVerification) return;
    final bool owned;
    if (Platform.isIOS) {
      owned =
          await _native.invokeMethod<bool>(
            restore ? 'restoreApple' : 'verifyApple',
            {'product': product},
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
        (e) => e.productID == product,
      )) {
        if (purchase.status != PurchaseStatus.purchased &&
            purchase.status != PurchaseStatus.restored) {
          continue;
        }
        if (await _verifyPlay(purchase)) {
          if (purchase.pendingCompletePurchase && !signedIn) {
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
      if (_cached && !_deviceVerification) {
        // Kept by an older version, which could never take it back.
        _cached = false;
        await store.write(product, false);
      }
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
    if (purchase is! GooglePlayPurchaseDetails || playLicenseKey.isEmpty) {
      return false;
    }
    final receipt = purchase.billingClientPurchase;
    return await _native.invokeMethod<bool>('verifyPlay', {
          'data': receipt.originalJson,
          'signature': receipt.signature,
          'product': product,
          'publicKey': playLicenseKey,
        }) ??
        false;
  }

  bool _ownsPlan(PremiumPlan wanted) =>
      source != null && source != PremiumSource.partner && plan == wanted;

  Future<void> purchase(ProductDetails item) async {
    if (!ready || waiting) return;
    final isMonthly = _subscriptionIds.contains(item.id);
    final isLifetime = product.isNotEmpty && item.id == product;
    if (!isMonthly && !isLifetime) return;
    if (isMonthly && (!signedIn || _ownsPlan(PremiumPlan.monthly))) return;
    if (isLifetime &&
        (_ownsPlan(PremiumPlan.lifetime) ||
            (!signedIn && !_deviceVerification))) {
      return;
    }
    waiting = true;
    status = '';
    _notify();
    if (onPc) {
      final answer = await _askWindows('buy');
      _setStatus(switch (answer) {
        'owned' => 'Miyori Plus is active.',
        'canceled' => 'Purchase cancelled.',
        _ => 'Purchase failed. You can try again or restore purchases.',
      });
      return;
    }
    try {
      final started = await _store.buyNonConsumable(
        purchaseParam: PurchaseParam(
          productDetails: item,
          // obfuscatedAccountId (Play) / appAccountToken (App Store): lets the
          // server check the purchase belongs to this Miyori account.
          applicationUserName: account,
        ),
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

  bool _ours(String id) =>
      id.isNotEmpty && (id == product || _subscriptionIds.contains(id));

  StoreProof? _proof(PurchaseDetails order) {
    if (order is GooglePlayPurchaseDetails) {
      return StoreProof.google(
        product: order.productID,
        token: order.billingClientPurchase.purchaseToken,
      );
    }
    final signed = order.verificationData.serverVerificationData;
    return Platform.isIOS && signed.isNotEmpty
        ? StoreProof.apple(transaction: signed)
        : null;
  }

  Future<void> _receive(List<PurchaseDetails> orders) async {
    if (_disposed) return;
    for (final order in orders.where((e) => _ours(e.productID))) {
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
          if (signedIn) {
            await _confirmWithServer(order);
          } else {
            await _confirmOnDevice(order);
          }
      }
    }
  }

  /// Guest path: Lifetime verified by the store on this device.
  Future<void> _confirmOnDevice(PurchaseDetails order) async {
    if (order.productID != product) {
      _setStatus('Sign in to Miyori to subscribe to Plus.');
      return;
    }
    try {
      final verified = Platform.isIOS
          ? await _native.invokeMethod<bool>('verifyApple', {
                  'product': product,
                }) ==
                true
          : await _verifyPlay(order);
      if (!verified) {
        _setStatus('Miyori could not verify this purchase on the device.');
        return;
      }
      if (order.pendingCompletePurchase) {
        await _store.completePurchase(order);
      }
      await _remember(true);
      _setStatus('Miyori Plus is active.');
    } catch (_) {
      _setStatus('Confirmation is still pending. Check Restore purchases.');
    }
  }

  /// Signed-in path: the server verifies with the store and records it.
  Future<void> _confirmWithServer(PurchaseDetails order) async {
    final proof = _proof(order);
    final result = proof == null
        ? VerifyStatus.rejected
        : await verifyProof(proof);
    if (result == VerifyStatus.verified &&
        _subscriptionIds.contains(order.productID)) {
      _heldSubscription = order.productID;
    }
    final finish = switch (result) {
      VerifyStatus.verified ||
      VerifyStatus.inactive ||
      VerifyStatus.mismatch ||
      VerifyStatus.ownedElsewhere => true,
      _ => false,
    };
    try {
      if (finish && order.pendingCompletePurchase) {
        await _store.completePurchase(order);
      }
    } catch (error) {
      Diagnostics.record(error, where: 'premium/complete');
    }
    // Without a device check nothing could take this back after a refund; the
    // server's answer (cached for offline use) opens Plus then.
    if (result == VerifyStatus.verified &&
        order.productID == product &&
        _deviceVerification) {
      await _remember(true);
    }
    if (result == VerifyStatus.unavailable &&
        order.productID == product &&
        _deviceVerification) {
      // The server is unreachable: a Lifetime the device can verify still
      // opens Plus now; the server records it on the next refresh.
      await _confirmOnDevice(order);
      return;
    }
    _setStatus(statusFor(result, order.status == PurchaseStatus.restored));
  }

  /// Sends a purchase to the server for verification and applies the
  /// answer. Returns the server's verdict.
  Future<VerifyStatus> verifyProof(StoreProof proof) async {
    final backend = _billing;
    final id = backend?.account;
    if (backend == null || id == null) return VerifyStatus.unavailable;
    try {
      final result = await backend.verify(proof);
      if (_disposed || backend.account != id) return result.status;
      final answer = result.entitlement;
      if (answer != null) {
        await _applyCloud(answer);
      } else if (result.status == VerifyStatus.verified ||
          result.status == VerifyStatus.pending ||
          result.status == VerifyStatus.inactive) {
        await refreshCloud();
      }
      return result.status;
    } catch (error) {
      Diagnostics.record(error, where: 'premium/verify');
      return VerifyStatus.unavailable;
    }
  }

  /// User-facing status line for a server verdict (localized by the UI).
  static String statusFor(
    VerifyStatus result,
    bool restored,
  ) => switch (result) {
    VerifyStatus.verified =>
      restored ? 'Your purchase has been restored.' : 'Miyori Plus is active.',
    VerifyStatus.pending =>
      'Payment is pending. Plus opens after store confirmation.',
    VerifyStatus.inactive =>
      'This subscription has ended. Your memories stay safe.',
    VerifyStatus.mismatch =>
      'This purchase was made for a different Miyori account.',
    VerifyStatus.ownedElsewhere =>
      'This purchase is already linked to another Miyori account.',
    VerifyStatus.rejected => 'Miyori could not verify this purchase. Contact support if you were charged.',
    VerifyStatus.throttled => 'Too many checks. Try again in a few minutes.',
    VerifyStatus.unavailable =>
      'Confirmation is still pending. Check Restore purchases.',
  };

  Future<void> restore() async {
    if (waiting) return;
    if (!ready) {
      // Partner grants and server records restore without the store.
      if (signedIn) await refreshCloud();
      return;
    }
    waiting = true;
    _notify();
    if (onPc) {
      await _askWindows('restore');
      if (signedIn) await refreshCloud();
      _setStatus(
        active
            ? 'Your Lifetime access has been restored.'
            : 'The store did not find a Lifetime purchase.',
      );
      return;
    }
    try {
      if (!signedIn) {
        await _checkOwned(restore: true);
        _setStatus(
          active
              ? 'Your Lifetime access has been restored.'
              : 'The store did not find a Lifetime purchase.',
        );
        return;
      }
      if (Platform.isIOS) {
        // Restored transactions arrive on the purchase stream and are sent
        // to the server from there.
        await _store.restorePurchases(applicationUserName: account);
        await refreshCloud();
        _setStatus(
          active
              ? 'Your purchase has been restored.'
              : 'Checking your store purchases…',
        );
        return;
      }
      final android = _store
          .getPlatformAddition<InAppPurchaseAndroidPlatformAddition>();
      final past = await android.queryPastPurchases();
      if (past.error != null) {
        throw StateError('Purchase inventory unavailable.');
      }
      VerifyStatus? last;
      for (final order in past.pastPurchases.where(
        (e) => _ours(e.productID) && e.status == PurchaseStatus.purchased,
      )) {
        final proof = _proof(order);
        if (proof == null) continue;
        last = await verifyProof(proof);
        if ((last == VerifyStatus.verified || last == VerifyStatus.inactive) &&
            order.pendingCompletePurchase) {
          await _store.completePurchase(order);
        }
      }
      await refreshCloud();
      _setStatus(
        active
            ? 'Your purchase has been restored.'
            : last == null
            ? 'The store did not find a purchase for this account.'
            : statusFor(last, true),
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
    _billing?.changes?.removeListener(_onCloudChanged);
    _pendingTimeout?.cancel();
    _hint?.cancel();
    _subscription?.cancel();
    super.dispose();
  }
}
