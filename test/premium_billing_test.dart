import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miyori/core/model.dart';
import 'package:miyori/core/premium.dart';
import 'package:miyori/core/storage.dart';
import 'package:miyori/ui/design.dart';
import 'package:miyori/ui/paywall.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const me = '30000000-0000-4000-8000-000000000001';
const other = '30000000-0000-4000-8000-000000000002';
const limits = {
  'free': 100000000,
  'monthly': 5000000000,
  'lifetime': 5000000000,
};

Map<String, Object?> answer({
  String plan = 'free',
  String? source,
  String state = 'none',
  String? expires,
  String ownState = 'none',
  String storagePlan = 'free',
}) => {
  'plan': plan,
  'source': source,
  'state': state,
  'expires_at': expires,
  'renewing': expires != null,
  'own_state': ownState,
  'own_plan': null,
  'storage': {'plan': storagePlan, 'limit': limits[storagePlan], 'used': 1234},
  'limits': limits,
  'checked_at': '2026-12-11T00:00:00Z',
};

class FakeBilling implements BillingBackend {
  FakeBilling({this.account = me, this.answers = const []});
  @override
  String? account;
  List<Map<String, Object?>> answers;
  final notifier = ChangeNotifier();
  Object? failure;
  VerifyResult? verdict;
  final proofs = <StoreProof>[];
  int calls = 0;

  @override
  Listenable get changes => notifier;

  @override
  Future<CloudEntitlement> entitlement() async {
    calls++;
    if (failure != null) throw failure!;
    return CloudEntitlement.parse(
      account!,
      answers[(calls - 1) % answers.length],
    )!;
  }

  @override
  Future<VerifyResult> verify(StoreProof proof) async {
    proofs.add(proof);
    if (failure != null) throw failure!;
    return verdict ?? const VerifyResult(VerifyStatus.unavailable);
  }
}

Future<World> open(Directory dir) async {
  final vault = await Vault.open(
    databaseFactoryFfi,
    dir.path,
    SecretKey(newKey()),
  );
  final world = World(vault);
  await world.initialize(tick: false);
  return world;
}

Future<void> close(World world, Directory dir) async {
  world.dispose();
  await world.vault.db.close();
  if (await dir.exists()) await dir.delete(recursive: true);
}

void main() {
  setUpAll(sqfliteFfiInit);

  group('CloudEntitlement', () {
    test('parses server answers strictly', () {
      final partner = CloudEntitlement.parse(
        me,
        answer(plan: 'monthly', source: 'partner', state: 'active'),
      )!;
      expect(partner.premium, isTrue);
      expect(partner.source, PremiumSource.partner);
      expect(partner.limits[PremiumPlan.lifetime], 5000000000);
      expect(partner.storage!.used, 1234);
      for (final bad in [
        answer(plan: 'monthly'), // premium without a source
        answer(source: 'mine'), // a source without a paid plan
        answer(plan: 'yearly', source: 'mine'),
        answer(plan: 'monthly', source: 'stolen', state: 'active'),
        answer(plan: 'monthly', source: 'mine', state: 'unknown'),
        answer(plan: 'monthly', source: 'mine', expires: 'soon'),
      ]) {
        expect(CloudEntitlement.parse(me, bad), isNull, reason: '$bad');
      }
      expect(CloudEntitlement.parse('not-a-uuid', answer()), isNull);
      expect(CloudEntitlement.parse(me, 'free'), isNull);
    });

    test('subscriptions end on time and cached answers expire offline', () {
      final now = DateTime.utc(2026, 12, 11, 12);
      final monthly = CloudEntitlement.parse(
        me,
        answer(
          plan: 'monthly',
          source: 'mine',
          state: 'active',
          expires: '2026-12-20T00:00:00Z',
        ),
        receivedAt: now,
      )!;
      expect(monthly.activeAt(now), isTrue);
      expect(monthly.activeAt(DateTime.utc(2026, 12, 21)), isFalse);
      expect(monthly.honoredAt(now.add(const Duration(days: 5))), isTrue);
      final lifetime = CloudEntitlement.parse(
        me,
        answer(plan: 'lifetime', source: 'mine', state: 'active'),
        receivedAt: now,
      )!;
      final partner = CloudEntitlement.parse(
        me,
        answer(plan: 'lifetime', source: 'partner', state: 'active'),
        receivedAt: now,
      )!;
      final later = now.add(const Duration(days: 30));
      expect(lifetime.honoredAt(later), isTrue);
      expect(partner.honoredAt(later), isFalse);
      expect(partner.honoredAt(now.add(const Duration(hours: 12))), isTrue);
      expect(partner.honoredAt(now.add(const Duration(hours: 25))), isFalse);
      expect(lifetime.honoredAt(now.add(const Duration(days: 61))), isFalse);
      // A clock set far back does not extend a cached answer.
      expect(partner.honoredAt(now.subtract(const Duration(days: 2))), isFalse);
      final restored = CloudEntitlement.fromCache(monthly.toJson())!;
      expect(restored.account, me);
      expect(restored.plan, PremiumPlan.monthly);
      expect(restored.expiresAt, monthly.expiresAt);
      expect(restored.checkedAt, monthly.checkedAt);
      expect(restored.storage!.limit, 100000000);
    });

    test('store proofs carry only the store identifiers', () {
      const google = StoreProof.google(
        product: 'test.premium.monthly',
        token: 'token.abcdefghijk',
      );
      expect(google.valid, isTrue);
      expect(google.toJson(), {
        'platform': 'google',
        'product': 'test.premium.monthly',
        'token': 'token.abcdefghijk',
      });
      expect(
        const StoreProof.google(product: 'bad id', token: 'x').valid,
        isFalse,
      );
      expect(const StoreProof.apple(transaction: 'a.b.c').valid, isTrue);
      expect(const StoreProof.apple(transaction: 'a.b').valid, isFalse);
    });
  });

  group('Premium with a cloud account', () {
    late Directory dir;
    late World world;
    setUp(() async {
      dir = await Directory.systemTemp.createTemp('miyori-billing');
      world = await open(dir);
    });
    tearDown(() => close(world, dir));

    test('a partner grant unlocks Plus and is cached per account', () async {
      final cache = VaultEntitlementCache(world.vault);
      final billing = FakeBilling(
        answers: [
          answer(
            plan: 'monthly',
            source: 'partner',
            state: 'active',
            storagePlan: 'monthly',
          ),
        ],
      );
      final premium = Premium(cache: cache, product: '', billing: billing);
      await premium.initialize();
      expect(premium.active, isTrue);
      expect(premium.source, PremiumSource.partner);
      expect(premium.plan, PremiumPlan.monthly);
      expect(premium.cloudFresh, isTrue);
      premium.dispose();

      // Offline: the cached answer keeps Plus on for the same account only.
      final offline = FakeBilling()..failure = const SocketException('off');
      final cached = Premium(cache: cache, product: '', billing: offline);
      await cached.initialize();
      expect(cached.active, isTrue);
      expect(cached.cloudFresh, isFalse);
      cached.dispose();

      final stranger = FakeBilling(account: other)
        ..failure = const SocketException('off');
      final elsewhere = Premium(cache: cache, product: '', billing: stranger);
      await elsewhere.initialize();
      expect(elsewhere.active, isFalse);
      elsewhere.dispose();
    });

    test('unpair or sign-out ends a partner grant', () async {
      final billing = FakeBilling(
        answers: [
          answer(plan: 'lifetime', source: 'partner', state: 'active'),
          answer(ownState: 'none'),
        ],
      );
      final premium = Premium(
        cache: VaultEntitlementCache(world.vault),
        product: '',
        billing: billing,
      );
      await premium.initialize();
      expect(premium.active, isTrue);
      await premium.refreshCloud(); // the server now answers Free (unpaired)
      expect(premium.active, isFalse);
      expect(premium.plan, PremiumPlan.free);

      billing.answers = [
        answer(plan: 'lifetime', source: 'partner', state: 'active'),
      ];
      await premium.refreshCloud();
      expect(premium.active, isTrue);
      billing.account = null; // signed out
      billing.notifier.notifyListeners();
      await pumpEventQueue();
      expect(premium.active, isFalse);
      expect(premium.signedIn, isFalse);
      premium.dispose();
    });

    test('an expired cached subscription does not unlock Plus', () async {
      final cache = VaultEntitlementCache(world.vault);
      await cache.writeCloud(
        CloudEntitlement.parse(
          me,
          answer(
            plan: 'monthly',
            source: 'mine',
            state: 'active',
            expires: '2020-01-01T00:00:00Z',
          ),
        )!,
      );
      final premium = Premium(
        cache: cache,
        product: '',
        billing: FakeBilling()..failure = const SocketException('off'),
      );
      await premium.initialize();
      expect(premium.cloud, isNotNull);
      expect(premium.active, isFalse);
      premium.dispose();
    });

    test('server verification applies the verified entitlement', () async {
      final billing = FakeBilling(answers: [answer()]);
      final premium = Premium(
        cache: VaultEntitlementCache(world.vault),
        product: '',
        billing: billing,
      );
      await premium.initialize();
      expect(premium.active, isFalse);

      billing.verdict = VerifyResult(
        VerifyStatus.verified,
        CloudEntitlement.parse(
          me,
          answer(plan: 'lifetime', source: 'mine', state: 'active'),
        ),
      );
      const proof = StoreProof.google(
        product: 'test.premium.lifetime',
        token: 'token.abcdefghijk',
      );
      expect(await premium.verifyProof(proof), VerifyStatus.verified);
      expect(premium.active, isTrue);
      expect(premium.source, PremiumSource.mine);
      expect(premium.plan, PremiumPlan.lifetime);
      expect(billing.proofs.single.toJson()['token'], 'token.abcdefghijk');

      billing.verdict = const VerifyResult(VerifyStatus.ownedElsewhere);
      expect(await premium.verifyProof(proof), VerifyStatus.ownedElsewhere);
      billing.failure = const SocketException('off');
      expect(await premium.verifyProof(proof), VerifyStatus.unavailable);
      expect(premium.active, isTrue, reason: 'no lock-out on errors');
      for (final status in VerifyStatus.values) {
        expect(Premium.statusFor(status, false), isNotEmpty);
      }
      premium.dispose();
    });

    test(
      'guests keep the device Lifetime flow without a cloud account',
      () async {
        final cache = VaultEntitlementCache(world.vault);
        await cache.write('plus.lifetime', true);
        final premium = Premium(
          cache: cache,
          product: 'plus.lifetime',
          deviceCheck: true,
        );
        await premium.initialize();
        expect(premium.active, isTrue);
        expect(premium.source, PremiumSource.device);
        expect(premium.signedIn, isFalse);
        expect(premium.canBuyMonthly, isFalse);
        expect(
          await premium.verifyProof(
            const StoreProof.apple(transaction: 'a.b.c'),
          ),
          VerifyStatus.unavailable,
        );
        premium.dispose();
      },
    );

    test('a change right after a check is asked for again', () async {
      final billing = FakeBilling(
        answers: [
          answer(),
          answer(
            plan: 'monthly',
            source: 'mine',
            state: 'active',
            expires: '2099-01-01T00:00:00Z',
          ),
        ],
      );
      final premium = Premium(
        product: '',
        billing: billing,
        hintInterval: const Duration(milliseconds: 60),
      );
      await premium.initialize();
      expect(premium.active, isFalse);
      billing.notifier.notifyListeners();
      billing.notifier.notifyListeners();
      expect(billing.calls, 1);
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(billing.calls, 2);
      expect(premium.active, isTrue);
      premium.dispose();
    });

    test('a refunded Lifetime does not stay open on the device', () async {
      // Written by a version that had no way to check it again.
      final cache = VaultEntitlementCache(world.vault);
      await cache.write('plus.lifetime', true);
      final premium = Premium(
        cache: cache,
        product: 'plus.lifetime',
        deviceCheck: false,
        billing: FakeBilling(answers: [answer(ownState: 'revoked')]),
      );
      await premium.initialize();
      expect(premium.active, isFalse);
      expect(await cache.read('plus.lifetime'), isFalse);
      premium.dispose();
    });
  });

  group('Paywall', () {
    Future<void> show(WidgetTester tester, Premium premium) async {
      await tester.pumpWidget(
        PremiumScope(
          premium: premium,
          child: MaterialApp(
            theme: miyoriTheme(Brightness.light),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: true),
              child: child!,
            ),
            home: const Paywall(),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('shows a partner grant and storage per plan', (tester) async {
      final premium = Premium(
        product: '',
        billing: FakeBilling(
          answers: [
            answer(
              plan: 'monthly',
              source: 'partner',
              state: 'active',
              storagePlan: 'monthly',
              ownState: 'on_hold',
            ),
          ],
        ),
      );
      await tester.runAsync(premium.initialize);
      addTearDown(premium.dispose);
      await show(tester, premium);
      expect(find.text('Shared by your partner'), findsOneWidget);
      expect(
        find.text('Your partner shares Plus with you while you are paired.'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Your subscription payment is on hold'),
        findsOneWidget,
      );
      await tester.scrollUntilVisible(
        find.text('Plus Lifetime: 5 GB'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Free: 100 MB'), findsOneWidget);
      expect(find.text('Plus subscription: 5 GB'), findsOneWidget);
      expect(
        find.text('Sign in to Miyori to subscribe to Plus.'),
        findsNothing,
      );
    });

    testWidgets('guests see the local flow and no cloud promises', (
      tester,
    ) async {
      final premium = Premium(product: '');
      await tester.runAsync(premium.initialize);
      addTearDown(premium.dispose);
      await show(tester, premium);
      await tester.scrollUntilVisible(
        find.text('Sign in to Miyori to subscribe to Plus.'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(
        find.text(
          'Purchases are unavailable in this build.',
          skipOffstage: false,
        ),
        findsOneWidget,
      );
      await tester.dragUntilVisible(
        find.text('Cloud storage needs a Miyori account.'),
        find.byType(ListView),
        const Offset(0, -200),
      );
      expect(find.byType(CandyButton), findsNothing);
    });
  });

  test('storage labels use decimal units like the stores', () {
    expect(storageLabel(100000000), '100 MB');
    expect(storageLabel(5000000000), '5 GB');
    expect(storageLabel(1000000000), '1 GB');
    expect(storageLabel(1500000000), '1.5 GB');
    expect(storageLabel(1234), '1.2 KB');
  });
}
