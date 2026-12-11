// Store server notifications and periodic reconciliation.
//
//   POST /miyori-store-notifications/google     Google Play RTDN via Pub/Sub push.
//        Authenticated by the Pub/Sub OIDC token (audience and push service
//        account pinned by MIYORI_RTDN_AUDIENCE / MIYORI_RTDN_SERVICE_ACCOUNT).
//   POST /miyori-store-notifications/apple      App Store Server Notifications V2.
//        Authenticated by the signed payload's x5c chain to Apple Root CA - G3.
//   POST /miyori-store-notifications/reconcile  pg_cron (x-miyori-cron secret).
//
// Every notification is a trigger only: the purchase is re-read from the
// store API before anything changes. Each notification id is processed at
// most once (miyori_v3_billing_notification_begin/finish).
import {
  appleEnvironment,
  base64Decode,
  purchaseKey,
  unseal,
  verifyAppleJws,
  verifyGoogleOidc,
} from "../_shared/billing_core.ts";
import type { AppleTransaction, Environment, Mapped, Plan } from "../_shared/billing_core.ts";
import {
  acknowledgePlay,
  applyRecord,
  billingConfig,
  googleOidcKeys,
  playVoided,
  readLimited,
  rpc,
  verifyAppleReference,
  verifyPlay,
} from "../_shared/billing_store.ts";
import type { BillingConfig } from "../_shared/billing_store.ts";

const encoder = new TextEncoder();
const maxBody = 64_000;

async function sameSecret(candidate: string, secret: string) {
  const [a, b] = await Promise.all([candidate, secret].map(async (value) =>
    new Uint8Array(await crypto.subtle.digest("SHA-256", encoder.encode(value)))
  ));
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a[i] ^ b[i];
  return diff === 0;
}

async function readJson(request: Request): Promise<Record<string, unknown> | null> {
  const text = await readLimited(request, maxBody);
  if (!text) return null;
  try {
    const value = JSON.parse(text);
    return value && typeof value === "object" && !Array.isArray(value) ? value : null;
  } catch {
    return null;
  }
}

/** Applies a store answer; acknowledges Play purchases the server now knows. */
async function apply(config: BillingConfig, mapped: Mapped, observed: number): Promise<void> {
  if (!mapped.ok) return; // not ours (other product, bundle or environment)
  if (!config.environments.has(mapped.record.environment)) return;
  const outcome = await applyRecord(config, mapped.record, observed);
  if (outcome !== "unknown" && mapped.record.platform === "google" && config.google) {
    await acknowledgePlay(config.google, mapped.record);
  }
}

/** Runs `work` once per notification id. A delivery another worker is still
 * processing gets 503 so the store retries it instead of dropping it. */
async function once(store: "google" | "apple", id: string, work: () => Promise<void>): Promise<Response> {
  if (!/^[A-Za-z0-9._:-]{1,128}$/.test(id)) return new Response(null, { status: 400 });
  const claim = await rpc<{ state: string; lease?: string }>("billing_notification_begin", {
    store,
    notification: id,
  });
  if (claim.state === "done") return new Response(null, { status: 200 });
  if (claim.state !== "claimed" || !claim.lease) return new Response(null, { status: 503 });
  const finish = (succeeded: boolean) =>
    rpc<boolean>("billing_notification_finish", { store, notification: id, attempt: claim.lease, succeeded });
  try {
    await work();
    return new Response(null, { status: await finish(true) ? 200 : 503 });
  } catch {
    await finish(false).catch(() => false);
    return new Response(null, { status: 503 }); // the store retries
  }
}

async function google(request: Request, config: BillingConfig): Promise<Response> {
  const audience = Deno.env.get("MIYORI_RTDN_AUDIENCE") ?? "";
  const email = Deno.env.get("MIYORI_RTDN_SERVICE_ACCOUNT") ?? "";
  const play = config.google;
  if (!play || !audience.startsWith("https://") || !email.includes("@")) return new Response(null, { status: 503 });
  const token = request.headers.get("authorization")?.match(/^Bearer (\S{20,8192})$/i)?.[1];
  if (!token) return new Response(null, { status: 401 });
  const keys = await googleOidcKeys().catch(() => null);
  if (!keys) return new Response(null, { status: 503 });
  if (!await verifyGoogleOidc(token, keys, { audience, email, now: Date.now() })) {
    return new Response(null, { status: 401 });
  }
  const body = await readJson(request);
  const message = body?.message as Record<string, unknown> | undefined;
  if (!message || typeof message.data !== "string" || typeof message.messageId !== "string") {
    return new Response(null, { status: 400 });
  }
  let notification: Record<string, unknown>;
  try {
    notification = JSON.parse(new TextDecoder().decode(base64Decode(message.data)));
  } catch {
    return new Response(null, { status: 400 });
  }
  // Another app's notification on a shared topic: acknowledge and ignore.
  if (notification.packageName !== play.packageName) return new Response(null, { status: 200 });
  return once("google", message.messageId, async () => {
    const sub = notification.subscriptionNotification as Record<string, unknown> | undefined;
    const one = notification.oneTimeProductNotification as Record<string, unknown> | undefined;
    const voided = notification.voidedPurchaseNotification as Record<string, unknown> | undefined;
    const observed = Date.now();
    if (sub && typeof sub.purchaseToken === "string") {
      // RTDN no longer sends the product: Google's answer names it. A
      // replacement (upgrade, downgrade, resubscribe) supersedes the purchase
      // in linkedPurchaseToken inside the same database write.
      await apply(config, await verifyPlay(play, null, sub.purchaseToken), observed);
    } else if (one && typeof one.purchaseToken === "string" && typeof one.sku === "string") {
      if (play.products.get(one.sku) !== "lifetime") return;
      await apply(config, await verifyPlay(play, one.sku, one.purchaseToken), observed);
    } else if (voided && typeof voided.purchaseToken === "string") {
      await voidedPurchase(config, voided.purchaseToken, Number(notification.eventTimeMillis));
    }
    // testNotification and unknown types need no change.
  });
}

/** Refund or chargeback: confirm with the store before revoking. */
async function voidedPurchase(config: BillingConfig, token: string, eventTime: number) {
  const play = config.google!;
  const observed = Date.now();
  const key = await purchaseKey("google", token);
  const product = await rpc<string | null>("billing_product", { store: "google", key_hex: key });
  if (!product) return; // never claimed here
  const plan = play.products.get(product);
  if (!plan) return;
  const mapped = await verifyPlay(play, product, token);
  if (!mapped.ok) return;
  if (plan === "lifetime" && mapped.record.state === "active") {
    const since = (Number.isFinite(eventTime) ? eventTime : Date.now()) - 3 * 86_400_000;
    if (await playVoided(play, token, since)) mapped.record.state = "revoked";
  }
  // A revoked Lifetime stays revoked in the database (see store_write).
  await apply(config, mapped, observed);
}

async function apple(request: Request, config: BillingConfig): Promise<Response> {
  const store = config.apple;
  if (!store) return new Response(null, { status: 503 });
  const body = await readJson(request);
  if (typeof body?.signedPayload !== "string") return new Response(null, { status: 400 });
  const payload = await verifyAppleJws(body.signedPayload, { now: Date.now() });
  if (!payload) return new Response(null, { status: 401 });
  const data = payload.data as Record<string, unknown> | undefined;
  const id = payload.notificationUUID;
  if (typeof id !== "string") return new Response(null, { status: 400 });
  if (!data) return new Response(null, { status: 200 }); // summary notifications carry no purchase
  const environment = appleEnvironment(data.environment);
  if (environment === "production" && !store.appId) return new Response(null, { status: 503 });
  if (data.bundleId !== store.bundleId || !environment || !config.environments.has(environment) ||
    (environment === "production" && String(data.appAppleId) !== store.appId)) {
    return new Response(null, { status: 200 }); // not ours; nothing to retry
  }
  return once("apple", id, async () => {
    if (payload.notificationType === "TEST" || typeof data.signedTransactionInfo !== "string") return;
    const tx = await verifyAppleJws(data.signedTransactionInfo, { now: Date.now() }) as AppleTransaction | null;
    if (!tx || typeof tx.originalTransactionId !== "string" || typeof tx.productId !== "string") {
      throw new Error("unverifiable transaction");
    }
    const plan = store.products.get(tx.productId);
    if (!plan) return;
    const observed = Date.now();
    await apply(config, await verifyAppleReference(store, config.environments, environment,
      tx.originalTransactionId, plan), observed);
  });
}

type Due = { platform: "google" | "apple"; product_id: string; plan: Plan; environment: Environment;
  reference_sealed: string; key_hex: string };

async function reconcile(request: Request, config: BillingConfig): Promise<Response> {
  const secret = Deno.env.get("MIYORI_BILLING_CRON_SECRET");
  if (!secret || secret.length < 32 || !await sameSecret(request.headers.get("x-miyori-cron") ?? "", secret)) {
    return new Response(null, { status: 403 });
  }
  const due = await rpc<Due[]>("billing_due", { quantity: 20 });
  let checked = 0;
  for (const item of due) {
    try {
      const reference = await unseal(item.reference_sealed, config.sealKey);
      const observed = Date.now();
      let mapped: Mapped | null = null;
      if (item.platform === "google" && config.google) {
        mapped = await verifyPlay(config.google, item.product_id, reference, item.environment);
      } else if (item.platform === "apple" && config.apple) {
        mapped = await verifyAppleReference(config.apple, config.environments, item.environment, reference, item.plan);
      }
      if (!mapped?.ok) throw new Error("not verifiable now");
      await applyRecord(config, mapped.record, observed);
      if (mapped.record.platform === "google" && config.google) await acknowledgePlay(config.google, mapped.record);
      checked++;
    } catch {
      await rpc("billing_release", { store: item.platform, key_hex: item.key_hex }).catch(() => {});
    }
  }
  return Response.json({ due: due.length, checked }, { status: checked === due.length ? 200 : 207 });
}

Deno.serve(async (request) => {
  if (request.method !== "POST") return new Response(null, { status: 405 });
  const config = billingConfig();
  if (!config) return new Response(null, { status: 503 });
  const route = new URL(request.url).pathname.split("/").filter(Boolean).at(-1);
  try {
    if (route === "google") return await google(request, config);
    if (route === "apple") return await apple(request, config);
    if (route === "reconcile") return await reconcile(request, config);
    return new Response(null, { status: 404 });
  } catch {
    // Aggregate failure only. Never log payloads, tokens or account ids.
    return new Response(null, { status: 503 });
  }
});
