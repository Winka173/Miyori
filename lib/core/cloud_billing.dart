import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'domain.dart' show Json;

/// Couple Premium plans (V3 §14). Storage differs per plan (V3 §9); the
/// creative extras are the same for Monthly and Lifetime.
enum PremiumPlan { free, monthly, lifetime }

/// Why Premium is on: the account's own verified purchase, the current
/// partner's purchase (couple grant), or a Lifetime this device's store
/// verified without a Miyori account (guest mode).
enum PremiumSource { mine, partner, device }

/// Store state of the account's own purchase, as the server last verified it.
enum PremiumState {
  none,
  pending,
  active,
  grace,
  onHold,
  paused,
  expired,
  revoked,
}

const _plans = {
  'free': PremiumPlan.free,
  'monthly': PremiumPlan.monthly,
  'lifetime': PremiumPlan.lifetime,
};
const _states = {
  'none': PremiumState.none,
  'pending': PremiumState.pending,
  'active': PremiumState.active,
  'grace': PremiumState.grace,
  'on_hold': PremiumState.onHold,
  'paused': PremiumState.paused,
  'expired': PremiumState.expired,
  'revoked': PremiumState.revoked,
};
const _sources = {'mine': PremiumSource.mine, 'partner': PremiumSource.partner};
final _uuid = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
);

String _name<T>(Map<String, T> table, T value) =>
    table.entries.firstWhere((entry) => entry.value == value).key;

int? _bytes(Object? value) =>
    value is int && value >= 0 && value <= 1 << 50 ? value : null;

/// The couple's cloud storage allowance and use, from the server.
@immutable
class StorageAllowance {
  const StorageAllowance(this.plan, this.limit, this.used);
  final PremiumPlan plan;
  final int limit, used;
}

/// A verified entitlement answer from `miyori_v3_billing_entitlement` (or the
/// verify function), bound to the account it was fetched for.
@immutable
class CloudEntitlement {
  const CloudEntitlement({
    required this.account,
    required this.plan,
    required this.state,
    required this.checkedAt,
    this.source,
    this.expiresAt,
    this.renewing = false,
    this.ownState = PremiumState.none,
    this.ownPlan,
    this.storage,
    this.limits = const {},
  });

  final String account;
  final PremiumPlan plan;
  final PremiumSource? source;

  /// For [PremiumSource.mine], the purchase state; `active` for a partner
  /// grant; otherwise the state of the account's latest purchase.
  final PremiumState state;
  final DateTime? expiresAt;
  final bool renewing;

  /// The account's own latest purchase, even while a partner grant applies
  /// (for example a Monthly on hold while the partner owns Lifetime).
  final PremiumState ownState;
  final PremiumPlan? ownPlan;
  final StorageAllowance? storage;

  /// Cloud allowance per plan in bytes, from the server's policy table.
  final Map<PremiumPlan, int> limits;

  /// When this device received the answer (device clock).
  final DateTime checkedAt;

  /// How long a cached answer keeps Premium on while the server is
  /// unreachable. Lifetime purchases rarely change, so they last longer. A
  /// partner grant depends on live membership (unpairing ends it), so it is
  /// honored offline for one day only.
  static const offlineWindow = Duration(days: 14);
  static const lifetimeOfflineWindow = Duration(days: 60);
  static const partnerOfflineWindow = Duration(days: 1);

  bool get premium => source != null && plan != PremiumPlan.free;

  /// Premium per this answer at [now]: a subscription stops at its end.
  bool activeAt(DateTime now) {
    if (!premium) return false;
    final end = expiresAt;
    return end == null || now.isBefore(end);
  }

  /// Premium per a cached answer while offline.
  bool honoredAt(DateTime now) {
    if (!activeAt(now) || now.isBefore(checkedAt.subtract(_skew))) {
      return false;
    }
    final window = source == PremiumSource.partner
        ? partnerOfflineWindow
        : plan == PremiumPlan.lifetime
        ? lifetimeOfflineWindow
        : offlineWindow;
    return now.difference(checkedAt) < window;
  }

  static const _skew = Duration(minutes: 10);

  /// Parses a server answer. Returns null for anything malformed.
  static CloudEntitlement? parse(
    String account,
    Object? json, {
    DateTime? receivedAt,
  }) {
    if (json is! Map || !_uuid.hasMatch(account)) return null;
    final plan = _plans[json['plan']];
    final state = _states[json['state']];
    final ownState = _states[json['own_state'] ?? 'none'];
    final rawSource = json['source'];
    final source = rawSource == null ? null : _sources[rawSource];
    if (plan == null ||
        state == null ||
        ownState == null ||
        (rawSource != null && source == null) ||
        (source == null) != (plan == PremiumPlan.free)) {
      return null;
    }
    final rawExpiry = json['expires_at'];
    final expiresAt = rawExpiry is String ? DateTime.tryParse(rawExpiry) : null;
    if (rawExpiry != null && expiresAt == null) return null;
    final ownPlanRaw = json['own_plan'];
    final ownPlan = ownPlanRaw == null ? null : _plans[ownPlanRaw];
    if (ownPlanRaw != null && ownPlan == null) return null;
    final limits = <PremiumPlan, int>{};
    final rawLimits = json['limits'];
    if (rawLimits is Map) {
      for (final entry in rawLimits.entries) {
        final key = _plans[entry.key];
        final value = _bytes(entry.value);
        if (key != null && value != null) limits[key] = value;
      }
    }
    StorageAllowance? storage;
    final rawStorage = json['storage'];
    if (rawStorage is Map) {
      final storagePlan = _plans[rawStorage['plan']];
      final limit = _bytes(rawStorage['limit']);
      final used = _bytes(rawStorage['used']);
      if (storagePlan != null && limit != null && used != null) {
        storage = StorageAllowance(storagePlan, limit, used);
      }
    }
    return CloudEntitlement(
      account: account,
      plan: plan,
      source: source,
      state: state,
      expiresAt: expiresAt?.toUtc(),
      renewing: json['renewing'] == true,
      ownState: ownState,
      ownPlan: ownPlan,
      storage: storage,
      limits: Map.unmodifiable(limits),
      checkedAt: (receivedAt ?? DateTime.now()).toUtc(),
    );
  }

  /// Cache form. Holds plan and state only, no store identifiers.
  Json toJson() => {
    'account': account,
    'plan': _name(_plans, plan),
    'source': source == null ? null : _name(_sources, source!),
    'state': _name(_states, state),
    'expires_at': expiresAt?.toIso8601String(),
    'renewing': renewing,
    'own_state': _name(_states, ownState),
    'own_plan': ownPlan == null ? null : _name(_plans, ownPlan!),
    if (storage != null)
      'storage': {
        'plan': _name(_plans, storage!.plan),
        'limit': storage!.limit,
        'used': storage!.used,
      },
    'limits': {
      for (final entry in limits.entries) _name(_plans, entry.key): entry.value,
    },
    'checked_at': checkedAt.toIso8601String(),
  };

  static CloudEntitlement? fromCache(Object? json) {
    if (json is! Map) return null;
    final account = json['account'];
    final checked = json['checked_at'];
    final at = checked is String ? DateTime.tryParse(checked) : null;
    if (account is! String || at == null) return null;
    return parse(account, json, receivedAt: at);
  }
}

/// What the app sends to `verify-miyori-purchase`. The server asks the store
/// itself; the client never reports state, expiry or ownership.
@immutable
class StoreProof {
  const StoreProof.google({required String this.product, required String token})
    : platform = 'google',
      secret = token;
  const StoreProof.apple({required String transaction})
    : platform = 'apple',
      product = null,
      secret = transaction;

  /// A Store ID key Windows made for this account (see [MicrosoftTickets]).
  const StoreProof.microsoft({required String key})
    : platform = 'microsoft',
      product = null,
      secret = key;

  final String platform;
  final String? product;
  final String secret;

  bool get valid => platform == 'google'
      ? RegExp(r'^[A-Za-z0-9._:-]{10,1024}$').hasMatch(secret) &&
            RegExp(r'^[A-Za-z0-9][A-Za-z0-9._-]{0,149}$').hasMatch(product!)
      : secret.length <= 32768 &&
            RegExp(r'^[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$')
                .hasMatch(secret);

  Json toJson() => platform == 'google'
      ? {'platform': 'google', 'product': product, 'token': secret}
      : platform == 'microsoft'
      ? {'platform': 'microsoft', 'key': secret}
      : {'platform': 'apple', 'transaction': secret};
}

enum VerifyStatus {
  verified,
  pending,
  inactive,
  mismatch,
  ownedElsewhere,
  rejected,
  throttled,
  unavailable,
}

@immutable
class VerifyResult {
  const VerifyResult(this.status, [this.entitlement]);
  final VerifyStatus status;
  final CloudEntitlement? entitlement;

  static const _names = {
    'verified': VerifyStatus.verified,
    'pending': VerifyStatus.pending,
    'inactive': VerifyStatus.inactive,
    'mismatch': VerifyStatus.mismatch,
    'owned_elsewhere': VerifyStatus.ownedElsewhere,
    'rejected': VerifyStatus.rejected,
    'throttled': VerifyStatus.throttled,
    'unavailable': VerifyStatus.unavailable,
  };

  static VerifyResult parse(String account, Object? json) {
    if (json is! Map) return const VerifyResult(VerifyStatus.unavailable);
    final status = _names[json['status']] ?? VerifyStatus.unavailable;
    return VerifyResult(
      status,
      CloudEntitlement.parse(account, json['entitlement']),
    );
  }
}

/// The cloud side of Premium. [SupabaseBilling] is the real one; tests use
/// fakes.
abstract interface class BillingBackend {
  /// The signed-in Supabase account id (a UUID), or null when signed out.
  /// It is also the store's obfuscatedAccountId / appAccountToken.
  String? get account;

  /// Notifies on sign-in, sign-out and cloud refreshes.
  Listenable? get changes;

  Future<CloudEntitlement> entitlement();
  Future<VerifyResult> verify(StoreProof proof);
}

/// A backend that can check Microsoft Store purchases. Windows makes a key for
/// the person's purchases from the server's ticket; the server asks Microsoft
/// with that key.
abstract interface class MicrosoftTickets {
  /// Null while the server has no Microsoft Store access.
  Future<String?> microsoftTicket();
}

class SupabaseBilling implements BillingBackend, MicrosoftTickets {
  SupabaseBilling(this.client, {this.changes});

  /// Uses the client `CloudAccount.open` initialized. Pass the
  /// `CloudAccount` as [changes] so Premium follows sign-in and pairing.
  factory SupabaseBilling.shared({Listenable? changes}) =>
      SupabaseBilling(Supabase.instance.client, changes: changes);

  final SupabaseClient client;
  @override
  final Listenable? changes;

  @override
  String? get account {
    final id = client.auth.currentUser?.id;
    return id != null && _uuid.hasMatch(id) ? id : null;
  }

  @override
  Future<CloudEntitlement> entitlement() async {
    final id = account;
    if (id == null) throw StateError('Signed out');
    final data = await client
        .rpc('miyori_v3_billing_entitlement')
        .timeout(const Duration(seconds: 15));
    return CloudEntitlement.parse(id, data) ??
        (throw const FormatException('Invalid entitlement'));
  }

  @override
  Future<String?> microsoftTicket() async {
    if (account == null) return null;
    try {
      final response = await client.functions
          .invoke(
            'verify-miyori-purchase',
            body: {'platform': 'microsoft', 'ticket': true},
          )
          .timeout(const Duration(seconds: 20));
      final data = response.data;
      return data is Map ? data['ticket'] as String? : null;
    } on FunctionException {
      return null;
    }
  }

  @override
  Future<VerifyResult> verify(StoreProof proof) async {
    final id = account;
    if (id == null || !proof.valid) {
      return const VerifyResult(VerifyStatus.rejected);
    }
    try {
      final response = await client.functions
          .invoke('verify-miyori-purchase', body: proof.toJson())
          .timeout(const Duration(seconds: 30));
      return VerifyResult.parse(id, response.data);
    } on FunctionException catch (error) {
      if (error.status == 401) {
        return const VerifyResult(VerifyStatus.unavailable);
      }
      return VerifyResult.parse(id, error.details);
    }
  }
}
