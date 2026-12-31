// Unit tests for the pure billing helpers. They use node:test so they run in
// both runtimes without network:
//   deno test supabase/functions/_shared/billing_core_test.ts
//   node --experimental-strip-types --test supabase/functions/_shared/billing_core_test.ts
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import {
  appleRootG3Sha256,
  base64UrlEncode,
  grants,
  linkedKey,
  mapAppleTransaction,
  mapMicrosoftItems,
  mapPlayProduct,
  mapPlaySubscription,
  microsoftKeyOwner,
  ownership,
  parseEnvironments,
  parseProducts,
  purchaseKey,
  seal,
  unseal,
  verifyAppleJws,
  verifyGoogleOidc,
} from "./billing_core.ts";
import type { AppleTransaction, GoogleJwk, Plan } from "./billing_core.ts";

const fixture = JSON.parse(readFileSync(new URL("./testdata/apple_test_chain.json", import.meta.url), "utf8"));
const now = 1_800_000_000_000; // inside the synthetic monthly period (January 2027)
const products = parseProducts("monthly:test.premium.monthly,lifetime:test.premium.lifetime");
const actor = "30000000-0000-4000-8000-000000000001";
const encoder = new TextEncoder();

test("product and environment allow-lists are strict", () => {
  assert.equal(products.get("test.premium.monthly"), "monthly");
  assert.equal(products.get("test.premium.lifetime"), "lifetime");
  assert.throws(() => parseProducts("yearly:x"));
  assert.throws(() => parseProducts("monthly:bad id"));
  assert.throws(() => parseProducts("monthly:a:b"));
  assert.equal(parseProducts("").size, 0);
  assert.deepEqual([...parseEnvironments(undefined)], ["production"]);
  assert.deepEqual([...parseEnvironments("production,sandbox")].sort(), ["production", "sandbox"]);
  assert.throws(() => parseEnvironments("xcode"));
});

test("ownership requires the caller's account id, except a guest Lifetime when allowed", () => {
  assert.equal(ownership(actor, actor, "monthly", false), "bound");
  assert.equal(ownership(actor.toUpperCase(), actor, "monthly", false), "bound");
  assert.equal(ownership("30000000-0000-4000-8000-000000000002", actor, "lifetime", true), "mismatch");
  assert.equal(ownership(null, actor, "monthly", true), "mismatch");
  assert.equal(ownership(undefined, actor, "lifetime", true), "unbound");
  assert.equal(ownership("", actor, "lifetime", false), "mismatch");
});

test("sealed references round-trip and fail closed on tampering or a wrong key", async () => {
  const key = btoa(String.fromCharCode(...crypto.getRandomValues(new Uint8Array(32))));
  const other = btoa(String.fromCharCode(...crypto.getRandomValues(new Uint8Array(32))));
  const sealed = await seal("play-token.abc", key);
  assert.match(sealed, /^[A-Za-z0-9_-]{24,}$/);
  assert.equal(await unseal(sealed, key), "play-token.abc");
  await assert.rejects(unseal(sealed, other));
  await assert.rejects(unseal(sealed.slice(0, -2) + (sealed.endsWith("A") ? "BB" : "AA"), key));
  await assert.rejects(seal("x", btoa("short")));
  assert.notEqual(await purchaseKey("google", "t"), await purchaseKey("apple", "t"));
  assert.match(await purchaseKey("google", "t"), /^[0-9a-f]{64}$/);
});

test("Play subscription states map to entitlement states", () => {
  const base = {
    lineItems: [{ productId: "test.premium.monthly", expiryTime: new Date(now + 86_400_000).toISOString(),
      autoRenewingPlan: { autoRenewEnabled: true } }],
    acknowledgementState: "ACKNOWLEDGEMENT_STATE_PENDING",
    externalAccountIdentifiers: { obfuscatedExternalAccountId: actor },
    testPurchase: {},
  };
  const map = (state: string, extra = {}) => {
    const result = mapPlaySubscription("tok", { ...base, subscriptionState: state, ...extra }, products, now);
    assert.equal(result.ok, true);
    return result.ok ? result.record : undefined!;
  };
  const active = map("SUBSCRIPTION_STATE_ACTIVE");
  assert.deepEqual([active.state, active.environment, active.account, active.acknowledged, active.renewing],
    ["active", "sandbox", actor, false, true]);
  assert.equal(grants(active, now), true);
  assert.equal(map("SUBSCRIPTION_STATE_CANCELED").state, "active");
  assert.equal(map("SUBSCRIPTION_STATE_CANCELED", {
    lineItems: [{ ...base.lineItems[0], expiryTime: new Date(now - 1).toISOString() }],
  }).state, "expired");
  const grace = map("SUBSCRIPTION_STATE_IN_GRACE_PERIOD", {
    lineItems: [{ ...base.lineItems[0], expiryTime: new Date(now - 1).toISOString() }],
  });
  assert.equal(grace.state, "grace");
  assert(grace.expiresAt! >= now + 86_400_000);
  assert.equal(grants(grace, now), true);
  assert.equal(map("SUBSCRIPTION_STATE_ON_HOLD").state, "on_hold");
  assert.equal(grants(map("SUBSCRIPTION_STATE_ON_HOLD"), now), false);
  assert.equal(map("SUBSCRIPTION_STATE_PAUSED").state, "paused");
  assert.equal(map("SUBSCRIPTION_STATE_PENDING").state, "pending");
  assert.equal(map("SUBSCRIPTION_STATE_EXPIRED").state, "expired");
  assert.equal(map("SUBSCRIPTION_STATE_ACTIVE", { testPurchase: undefined }).environment, "production");
  assert.equal(map("SUBSCRIPTION_STATE_ACTIVE", { linkedPurchaseToken: "old" }).linkedReference, "old");
  assert.deepEqual(mapPlaySubscription("tok", { ...base, subscriptionState: "SUBSCRIPTION_STATE_UNKNOWN" },
    products, now), { ok: false, reason: "malformed" });
  assert.deepEqual(mapPlaySubscription("tok", {
    ...base, subscriptionState: "SUBSCRIPTION_STATE_ACTIVE",
    lineItems: [{ productId: "test.premium.lifetime", expiryTime: base.lineItems[0].expiryTime }],
  }, products, now), { ok: false, reason: "product" });
});

test("a verified Play replacement uses the previous token's purchase key", async () => {
  const current = "replacement-token";
  const previous = "previous-token";
  const subscription = {
    subscriptionState: "SUBSCRIPTION_STATE_ACTIVE",
    lineItems: [{ productId: "test.premium.monthly", expiryTime: new Date(now + 86_400_000).toISOString() }],
  };
  const keyFor = async (linkedPurchaseToken?: string, subscriptionState = subscription.subscriptionState) => {
    const mapped = mapPlaySubscription(current, { ...subscription, linkedPurchaseToken, subscriptionState },
      products, now);
    assert(mapped.ok);
    return await linkedKey(mapped.record);
  };
  const previousKey = await purchaseKey("google", previous);
  assert.equal(await keyFor(previous), previousKey);
  assert.equal(await keyFor(previous, "SUBSCRIPTION_STATE_EXPIRED"), previousKey);
  assert.equal(await keyFor(previous, "SUBSCRIPTION_STATE_PENDING"), previousKey);
  assert.equal(await keyFor(previous, "SUBSCRIPTION_STATE_PENDING_PURCHASE_CANCELED"), null);
  assert.equal(await keyFor(), null);
  assert.equal(await keyFor(current), null);
});

test("Play one-time Lifetime states", () => {
  const ok = mapPlayProduct("tok", "test.premium.lifetime",
    { purchaseState: 0, acknowledgementState: 1, obfuscatedExternalAccountId: actor }, products);
  assert(ok.ok && ok.record.state === "active" && ok.record.acknowledged && ok.record.environment === "production");
  const refunded = mapPlayProduct("tok", "test.premium.lifetime", { purchaseState: 1, purchaseType: 0 }, products);
  assert(refunded.ok && refunded.record.state === "revoked" && refunded.record.environment === "sandbox");
  const pending = mapPlayProduct("tok", "test.premium.lifetime", { purchaseState: 2 }, products);
  assert(pending.ok && pending.record.state === "pending");
  assert.deepEqual(mapPlayProduct("tok", "test.premium.monthly", { purchaseState: 0 }, products),
    { ok: false, reason: "product" });
  assert.deepEqual(mapPlayProduct("tok", "test.premium.lifetime", { purchaseState: 0, purchaseType: 2 }, products),
    { ok: false, reason: "product" });
});

test("App Store JWS: pinned chain, signatures and validity", async () => {
  const options = { now, rootSha256: fixture.rootSha256 };
  const monthly = await verifyAppleJws(fixture.monthly, options);
  assert.equal(monthly?.originalTransactionId, "2000000000000001");
  assert(await verifyAppleJws(fixture.renewal, options));
  const notification = await verifyAppleJws(fixture.notification, options);
  assert.equal(notification?.notificationType, "DID_RENEW");
  // The synthetic root is not Apple's: the default pin rejects it.
  assert.notEqual(fixture.rootSha256, appleRootG3Sha256);
  assert.equal(await verifyAppleJws(fixture.monthly, { now }), null);
  // A key outside the chain, a changed payload, or an expired chain fail.
  assert.equal(await verifyAppleJws(fixture.forged, options), null);
  const [header, , signature] = fixture.monthly.split(".");
  const changed = base64UrlEncode(encoder.encode(JSON.stringify({ ...monthly, appAccountToken: "someone-else" })));
  assert.equal(await verifyAppleJws(`${header}.${changed}.${signature}`, options), null);
  assert.equal(await verifyAppleJws(fixture.monthly, { ...options, now: Date.UTC(2200, 0, 1) }), null);
  // Reordered chain, missing certificates or a different algorithm fail.
  const parsed = JSON.parse(new TextDecoder().decode(
    Uint8Array.from(atob(header.replaceAll("-", "+").replaceAll("_", "/")), (c) => c.charCodeAt(0)),
  ));
  for (const variant of [
    { ...parsed, x5c: [parsed.x5c[1], parsed.x5c[0], parsed.x5c[2]] },
    { ...parsed, x5c: parsed.x5c.slice(0, 2) },
    { ...parsed, x5c: [parsed.x5c[0], parsed.x5c[0], parsed.x5c[2]] },
    { ...parsed, alg: "none" },
  ]) {
    const altered = base64UrlEncode(encoder.encode(JSON.stringify(variant)));
    assert.equal(await verifyAppleJws(`${altered}.${fixture.monthly.split(".")[1]}.${signature}`, options), null);
  }
  assert.equal(await verifyAppleJws("a.b", options), null);
  assert.equal(await verifyAppleJws("x".repeat(40_000), options), null);
});

test("App Store transactions map to entitlement states", async () => {
  const tx = await verifyAppleJws(fixture.monthly, { now, rootSha256: fixture.rootSha256 }) as AppleTransaction;
  const expected = { bundleId: "app.miyori.test", products, environments: parseEnvironments("production,sandbox") };
  const active = mapAppleTransaction(tx, expected, 1, { autoRenewStatus: 1 });
  assert(active.ok);
  if (!active.ok) return;
  assert.deepEqual([active.record.state, active.record.plan, active.record.environment, active.record.account,
    active.record.renewing], ["active", "monthly", "sandbox", actor, true]);
  assert.equal(grants(active.record, now), true);
  const states = [2, 3, 4, 5].map((code) => {
    const result = mapAppleTransaction(tx, expected, code, { gracePeriodExpiresDate: now + 5_000_000_000 });
    return result.ok ? result.record.state : result.reason;
  });
  assert.deepEqual(states, ["expired", "on_hold", "grace", "revoked"]);
  const grace = mapAppleTransaction(tx, expected, 4, { gracePeriodExpiresDate: now + 5_000_000_000 });
  assert(grace.ok && grace.record.expiresAt === now + 5_000_000_000);
  assert.deepEqual(mapAppleTransaction(tx, { ...expected, environments: parseEnvironments("production") }, 1),
    { ok: false, reason: "environment" });
  assert.deepEqual(mapAppleTransaction(tx, { ...expected, bundleId: "app.other" }, 1), { ok: false, reason: "bundle" });
  assert.deepEqual(mapAppleTransaction({ ...tx, inAppOwnershipType: "FAMILY_SHARED" }, expected, 1),
    { ok: false, reason: "ownership" });
  assert.deepEqual(mapAppleTransaction({ ...tx, type: "Non-Consumable" }, expected, 1),
    { ok: false, reason: "product" });
  assert.deepEqual(mapAppleTransaction(tx, { ...expected, products: new Map<string, Plan>() }, 1),
    { ok: false, reason: "product" });
  const revoked = mapAppleTransaction({ ...tx, revocationDate: now }, expected, 1);
  assert(revoked.ok && revoked.record.state === "revoked");
  const lifetimeTx = await verifyAppleJws(fixture.lifetime, { now, rootSha256: fixture.rootSha256 }) as AppleTransaction;
  const lifetime = mapAppleTransaction(lifetimeTx, expected);
  assert(lifetime.ok && lifetime.record.plan === "lifetime" && lifetime.record.state === "active" &&
    lifetime.record.account === null && lifetime.record.expiresAt === null);
  const refunded = mapAppleTransaction({ ...lifetimeTx, revocationDate: now }, expected);
  assert(refunded.ok && refunded.record.state === "revoked" && !grants(refunded.record, now));
});

test("Pub/Sub OIDC tokens: signature, audience, service account and expiry", async () => {
  const pair = await crypto.subtle.generateKey(
    { name: "RSASSA-PKCS1-v1_5", modulusLength: 2048, publicExponent: new Uint8Array([1, 0, 1]), hash: "SHA-256" },
    true,
    ["sign", "verify"],
  ) as CryptoKeyPair;
  const jwk = await crypto.subtle.exportKey("jwk", pair.publicKey) as JsonWebKey;
  const keys: GoogleJwk[] = [{ kid: "k1", kty: "RSA", n: jwk.n!, e: jwk.e!, alg: "RS256" }];
  const seconds = Math.floor(now / 1000);
  const make = async (claims: Record<string, unknown>, kid = "k1") => {
    const head = base64UrlEncode(encoder.encode(JSON.stringify({ alg: "RS256", kid, typ: "JWT" })));
    const body = base64UrlEncode(encoder.encode(JSON.stringify(claims)));
    const signature = new Uint8Array(await crypto.subtle.sign("RSASSA-PKCS1-v1_5", pair.privateKey,
      encoder.encode(`${head}.${body}`)));
    return `${head}.${body}.${base64UrlEncode(signature)}`;
  };
  const good = { iss: "https://accounts.google.com", aud: "https://example.test/rtdn",
    email: "rtdn-push@example.iam.gserviceaccount.com", email_verified: true, iat: seconds - 10, exp: seconds + 600 };
  const expected = { audience: good.aud, email: good.email, now };
  assert.equal(await verifyGoogleOidc(await make(good), keys, expected), true);
  for (const bad of [
    { ...good, aud: "https://example.test/other" },
    { ...good, email: "someone@example.com" },
    { ...good, email_verified: false },
    { ...good, iss: "https://evil.example" },
    { ...good, exp: seconds - 1 },
  ]) {
    assert.equal(await verifyGoogleOidc(await make(bad), keys, expected), false);
  }
  assert.equal(await verifyGoogleOidc(await make(good, "unknown"), keys, expected), false);
  const token = await make(good);
  assert.equal(await verifyGoogleOidc(token.slice(0, -4) + "AAAA", keys, expected), false);
  assert.equal(await verifyGoogleOidc("not-a-token", keys, expected), false);
});

test("Microsoft: the Store ID key names the account and our app", () => {
  const client = "1d577369-5a3b-4492-8227-393bfef1e13d";
  const claim = "http://schemas.microsoft.com/marketplace/2015/08/claims/key/";
  const good: Record<string, unknown> = {
    [`${claim}clientId`]: client.replaceAll("-", ""), [`${claim}userId`]: actor,
    aud: "https://collections.mp.microsoft.com/v6.0/keys", exp: now / 1000 + 60,
  };
  const make = (claims: object) => `aaa.${base64UrlEncode(encoder.encode(JSON.stringify(claims)))}.bbb`;
  assert.equal(microsoftKeyOwner(make(good), client, now), actor);
  assert.equal(microsoftKeyOwner(make({ ...good, exp: now / 1000 }), client, now), null);
  assert.equal(microsoftKeyOwner(make({ ...good, [`${claim}clientId`]: "other" }), client, now), null);
  assert.equal(microsoftKeyOwner(make({ ...good, [`${claim}userId`]: "me" }), client, now), null);
  assert.equal(microsoftKeyOwner(make({ ...good, aud: "https://purchase.mp.microsoft.com/v6.0/keys" }), client, now), null);
  assert.equal(microsoftKeyOwner("nonsense", client, now), null);
});

test("Microsoft: the owned Lifetime add-on, revoked ones and strangers", () => {
  const sold = parseProducts("lifetime:9NBLGGH5WVP6");
  const item = { productId: "9NBLGGH5WVP6", productType: "Durable", skuType: "Full", status: "Active",
    ownershipType: "OwnedByBeneficiary", transactionId: "4BA5960D-4ec6-4a81-ac20-aafce02ddf31" };
  const owned = mapMicrosoftItems([{ ...item, status: "Revoked" }, item], actor, sold);
  assert(owned.ok && grants(owned.record, now) && owned.record.account === actor &&
    owned.record.reference === "4ba5960d4ec64a81ac20aafce02ddf31" && owned.record.expiresAt === null);
  const refunded = mapMicrosoftItems([{ ...item, status: "Revoked" }], actor, sold);
  assert(refunded.ok && refunded.record.state === "revoked" && !grants(refunded.record, now));
  assert.deepEqual(mapMicrosoftItems([], actor, sold), { ok: false, reason: "product" });
  assert.deepEqual(mapMicrosoftItems([{ ...item, productId: "9NBLGGH42CFD" }], actor, sold), { ok: false, reason: "product" });
  assert.deepEqual(mapMicrosoftItems([{ ...item, skuType: "Trial" }], actor, sold), { ok: false, reason: "product" });
  assert.deepEqual(mapMicrosoftItems([{ ...item, transactionId: "x" }], actor, sold), { ok: false, reason: "malformed" });
  assert.deepEqual(mapMicrosoftItems(undefined, actor, sold), { ok: false, reason: "malformed" });
});
