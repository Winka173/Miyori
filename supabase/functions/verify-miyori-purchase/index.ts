// Verifies a store purchase for the signed-in caller and records it.
//
// Request (POST, Authorization: Bearer <user access token>):
//   { "platform": "google", "product": "<product id>", "token": "<purchase token>" }
//   { "platform": "apple", "transaction": "<signed transaction JWS>" }
//   { "platform": "microsoft", "ticket": true } answers { status: "ticket", ticket },
//     which Windows turns into a Store ID key for this account, then
//   { "platform": "microsoft", "key": "<Store ID key>" }
// Response: { status, plan?, state?, entitlement? } where status is
//   verified | pending | inactive | mismatch | owned_elsewhere | rejected |
//   throttled | unavailable | ticket.
//
// The store is always asked directly (Play Developer API, App Store Server
// API, Microsoft Store collections API); nothing the client says about state, expiry or ownership is trusted.
import { grants, linkedKey, ownership, purchaseKey, seal } from "../_shared/billing_core.ts";
import type { StoreRecord } from "../_shared/billing_core.ts";
import {
  acknowledgePlay,
  billingConfig,
  microsoftTicket,
  readLimited,
  rpc,
  StoreError,
  verifyAppleTransaction,
  verifyMicrosoft,
  verifyPlay,
} from "../_shared/billing_store.ts";

const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const reply = (status: string, code: number, extra: Record<string, unknown> = {}) =>
  Response.json({ status, ...extra }, { status: code });

Deno.serve(async (request) => {
  if (request.method !== "POST") return new Response(null, { status: 405 });
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
  const token = request.headers.get("authorization")?.match(/^Bearer (\S{20,4096})$/i)?.[1];
  if (!token || token === serviceKey) return new Response(null, { status: 401 });
  const config = billingConfig();
  if (!config) return reply("unavailable", 503);
  if (Number(request.headers.get("content-length") ?? "0") > 40_000) {
    return new Response(null, { status: 413 });
  }

  // Runs as the caller before the body is read: confirms a live,
  // MFA-complete session and throttles store lookups per account.
  let actor: string | null;
  try {
    actor = await rpc<string | null>("billing_verify_begin", {}, token);
  } catch (error) {
    return error instanceof StoreError && error.kind === "forbidden"
      ? new Response(null, { status: 401 })
      : reply("unavailable", 503);
  }
  if (actor === null) return reply("throttled", 429);
  if (typeof actor !== "string" || !uuid.test(actor)) return new Response(null, { status: 401 });

  const text = await readLimited(request, 40_000);
  if (!text) return reply("rejected", 400);
  let input: Record<string, unknown>;
  try {
    input = JSON.parse(text);
  } catch {
    return reply("rejected", 400);
  }
  if (!input || typeof input !== "object" || Array.isArray(input)) return reply("rejected", 400);

  const observed = Date.now();
  try {
    let mapped;
    if (input.platform === "google" && config.google &&
      typeof input.product === "string" && typeof input.token === "string") {
      mapped = await verifyPlay(config.google, input.product, input.token);
    } else if (input.platform === "apple" && config.apple && typeof input.transaction === "string" &&
      input.transaction.length <= 32_768) {
      mapped = await verifyAppleTransaction(config.apple, config.environments, input.transaction);
    } else if (input.platform === "microsoft" && config.microsoft && input.ticket === true) {
      return reply("ticket", 200, { ticket: await microsoftTicket(config.microsoft) });
    } else if (input.platform === "microsoft" && config.microsoft && typeof input.key === "string") {
      mapped = await verifyMicrosoft(config.microsoft, input.key);
    } else {
      const known = ["google", "apple", "microsoft"].includes(String(input.platform));
      return reply(known ? "unavailable" : "rejected", known ? 503 : 400);
    }
    if (!mapped.ok) {
      return reply(mapped.reason === "ownership" ? "mismatch" : "rejected", 422, { reason: mapped.reason });
    }
    const record: StoreRecord = mapped.record;
    if (!config.environments.has(record.environment)) return reply("rejected", 422, { reason: "environment" });
    const owner = ownership(record.account, actor, record.plan, config.unboundLifetime);
    if (owner === "mismatch") return reply("mismatch", 403);
    const claim = await rpc<{ status: string; entitlement?: unknown }>("billing_claim", {
      actor,
      store: record.platform,
      key_hex: await purchaseKey(record.platform, record.reference),
      product: record.product,
      purchase_plan: record.plan,
      purchase_state: record.state,
      env: record.environment,
      expiry: record.expiresAt === null ? null : new Date(record.expiresAt).toISOString(),
      renewing: record.renewing,
      is_bound: owner === "bound",
      sealed: await seal(record.reference, config.sealKey),
      observed: new Date(observed).toISOString(),
      linked_hex: await linkedKey(record),
    });
    if (claim.status === "owned_elsewhere") return reply("owned_elsewhere", 409);
    if (claim.status === "superseded") {
      return reply("inactive", 200, { plan: record.plan, state: "expired", entitlement: claim.entitlement });
    }
    if (claim.status !== "recorded") return reply("unavailable", 503);
    // Acknowledge only purchases recorded for their owner. The app also
    // acknowledges after this answer; whichever lands first wins.
    if (record.platform === "google" && config.google) await acknowledgePlay(config.google, record);
    const status = grants(record, Date.now()) ? "verified" : record.state === "pending" ? "pending" : "inactive";
    return reply(status, 200, { plan: record.plan, state: record.state, entitlement: claim.entitlement });
  } catch (error) {
    if (error instanceof StoreError && error.kind === "invalid") {
      return reply("rejected", 422, { reason: "malformed" });
    }
    // Aggregate outcome only: never log tokens, transactions or store bodies.
    return reply("unavailable", 503);
  }
});
